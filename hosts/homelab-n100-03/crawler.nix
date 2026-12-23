# Crawler role (plan rev 5, phase 6): velomo's Chrome pool. Four headless
# Chrome containers speak CDP on host ports 9222..9225. homelab-um773-01's
# scraper-app connects to them over the tailnet with
#   PLAYWRIGHT_REMOTE_URLS=http://<n100-03 tailnet IP>:9222,...:9225
# (IP literals: Chrome's /json rejects a Host header that isn't an IP).
#
# CDP has no authentication, so:
#   - only homelab-um773-01's tailnet address reaches the ports; the LAN, the rest
#     of the tailnet and IPv6 don't;
#   - the browsers reach only the public internet: no LAN, no tailnet, no
#     link-local (they load whatever page a crawl points them at).
{
  config,
  lib,
  pkgs,
  ...
}: let
  image = "chromedp/headless-shell:148.0.7778.97@sha256:313ed7255ae1e155fb157631a6d4c0eb8b65bbe06de9e704ed834399bdf678ff";
  network = "crawl";
  bridge = "br-crawl";
  subnet = "172.31.222.0/24";
  # homelab-um773-01's tailnet IPv4: the only CDP client.
  client = "100.101.241.107";
  firstPort = 9222;
  count = 4;
  lastPort = firstPort + count - 1;
  ports = "${toString firstPort}:${toString lastPort}";

  # Destinations the browsers must not open connections to.
  privateV4 = [
    "0.0.0.0/8"
    "10.0.0.0/8"
    "100.64.0.0/10" # tailnet (CGNAT)
    "127.0.0.0/8"
    "169.254.0.0/16" # link-local
    "172.16.0.0/12" # includes the crawl bridge and other docker networks
    "192.168.0.0/16"
    "224.0.0.0/4"
  ];

  docker = "${config.virtualisation.docker.package}/bin/docker";

  container = n: {
    "chromium-${toString n}" = {
      inherit image;
      cmd = ["--remote-allow-origins=*"];
      ports = ["0.0.0.0:${toString (firstPort + n - 1)}:9222"];
      extraOptions = [
        "--network=${network}"
        "--shm-size=2g"
        # About 1.5 GB each under load on homelab-um773-01; four of these fit 12 GB.
        "--memory=2560m"
        "--memory-swap=2560m"
        "--pids-limit=1024"
      ];
    };
  };
in {
  imports = [../../components/nixos/virtualization];

  components.virtualization.docker.enable = true;

  virtualisation.oci-containers.backend = "docker";
  virtualisation.oci-containers.containers = lib.mkMerge (map container (lib.range 1 count));

  # A named bridge so the egress rules below can match on it.
  systemd.services.docker-network-crawl = {
    description = "Docker network for the Chrome pool";
    after = ["docker.service"];
    requires = ["docker.service"];
    before = map (n: "docker-chromium-${toString n}.service") (lib.range 1 count);
    requiredBy = map (n: "docker-chromium-${toString n}.service") (lib.range 1 count);
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      ${docker} network inspect ${network} >/dev/null 2>&1 || \
        ${docker} network create \
          --driver bridge \
          --subnet ${subnet} \
          -o com.docker.network.bridge.name=${bridge} \
          ${network}
    '';
  };

  # mangle PREROUTING runs before Docker's DNAT and before tailscaled's
  # ts-forward ACCEPT (which skips DOCKER-USER), and the NixOS firewall
  # doesn't flush it. The rules are removed and re-added so a reload doesn't
  # stack duplicates.
  networking.firewall.extraCommands = let
    ingress = [
      # CDP from the tailnet: homelab-um773-01 only.
      "-i tailscale0 -p tcp -m multiport --dports ${ports} ! -s ${client} -j DROP"
      # CDP from the LAN: nobody. (Loopback stays open, for checks on the host.)
      "-i en+ -p tcp -m multiport --dports ${ports} -j DROP"
    ];
    ingress6 = [
      "-p tcp -m multiport --dports ${ports} -j DROP"
    ];
    # New connections only: replies to homelab-um773-01 stay ESTABLISHED.
    egress = map (d: "-i ${bridge} -m conntrack --ctstate NEW -d ${d} -j DROP") privateV4;
    egress6 = ["-i ${bridge} -j DROP"];
    apply = cmd: rules:
      lib.concatMapStrings (r: ''
        while ${cmd} -t mangle -D PREROUTING ${r} 2>/dev/null; do :; done
        ${cmd} -t mangle -A PREROUTING ${r}
      '')
      rules;
  in ''
    ${apply "iptables" (ingress ++ egress)}
    ${apply "ip6tables" (ingress6 ++ egress6)}
  '';
}
