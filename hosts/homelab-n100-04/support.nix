# Support role (plan rev 5, phase 5): the fleet's shared services move here
# from homelab-um773-01, one stack at a time. doco-cd polls Dealdodo/scraper,
# like homelab-um773-01's, but deploys only the stacks in
# .doco-cd.support.yaml (`target: support` below), never the velomo app.
#
# Published ports are reachable over the tailnet only: the DOCKER-USER guard
# (components/nixos/virtualization/docker.nix) drops new connections from the
# LAN, and the tailnet policy decides who on tailscale0 gets through.
{config, ...}: let
  # doco-cd hardcodes /data; the host path must match (see
  # hosts/homelab-um773-01/services/doco.nix).
  dataDir = "/data";
in {
  imports = [../../components/nixos/virtualization];

  components.virtualization.docker.enable = true;

  # The hub (and later Alloy) reach this host's own beszel-agent and
  # node_exporter at its tailnet IP, but from a compose bridge (br-*), not
  # tailscale0, and the bridges are deliberately untrusted. Open just those
  # two ports from them, as on homelab-um773-01. -I so they land before
  # nixos-fw's final refuse rule.
  networking.firewall.extraCommands = ''
    ip46tables -I nixos-fw -i br+ -p tcp --dport 9100 -j nixos-fw-accept
    ip46tables -I nixos-fw -i br+ -p tcp --dport 45876 -j nixos-fw-accept
  '';

  systemd.tmpfiles.rules = [
    "d ${dataDir} 0750 root root - -"
    # Beszel hub data (its SSH key is the one every agent trusts,
    # hosts/beszel-agent.nix). Copied from homelab-um773-01 at the move.
    "d /var/lib/beszel/hub 0750 root root - -"
    # The observability stack's data, one directory per service (rustfs,
    # loki, tempo, mimir, grafana, alertmanager, alloy). Copied from
    # homelab-um773-01's volumes at the move, owners kept.
    "d /var/lib/observability 0750 root root - -"
    # zot's registry storage, copied from homelab-um773-01's zot_data volume.
    "d /var/lib/zot 0750 root root - -"
  ];

  # Same reason as on homelab-um773-01: the /run/agenix bind mount pins one
  # agenix generation, so restart doco-cd after each activation.
  system.activationScripts.doco-cd-remount-agenix = {
    deps = ["agenix" "agenixChown"];
    text = ''
      if [ -d /run/systemd/system ]; then
        ${config.systemd.package}/bin/systemctl --no-block try-restart docker-doco-cd.service || true
      fi
    '';
  };

  virtualisation.oci-containers.backend = "docker";
  virtualisation.oci-containers.containers.doco-cd = {
    image = "ghcr.io/kimdre/doco-cd:0.141.0";
    autoStart = true;
    extraOptions = ["--init"];
    environment = {
      TZ = "Europe/Amsterdam";
      LOG_LEVEL = "info";
      GIT_ACCESS_TOKEN_FILE = "/run/doco/git-token";
      GIT_AUTH_DOMAINS = ''
        - domains: [github.com]
      '';
      POLL_CONFIG = ''
        - url: https://github.com/Dealdodo/scraper.git
          reference: main
          interval: 180
          target: support
      '';
    };
    volumes = [
      "/var/run/docker.sock:/var/run/docker.sock"
      "${dataDir}:${dataDir}"
      "${config.age.secrets."homelab-n100-04/doco-git-token".path}:/run/doco/git-token:ro"
      "/run/agenix:/run/agenix:ro"
    ];
  };
}
