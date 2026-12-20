{
  config,
  pkgs,
  lib,
  ...
}: let
  # Created by hand once the Strava API app exists (rakazo-mcp/README.md);
  # until then the overlay is linked but its secret is not decrypted.
  stravaMcpSecret = ../../secrets/homelab-n100-02/rakazo-strava-mcp.env.age;
  stravaMcpReady = builtins.pathExists stravaMcpSecret;
  googleHealthMcpSecret = ../../secrets/homelab-n100-02/rakazo-google-health-mcp.env.age;
  googleHealthMcpReady = builtins.pathExists googleHealthMcpSecret;
in {
  # ---- Rakazo (self-hosted persistent AI bots), next to Nod.
  # The app itself is NOT managed here: it runs from upstream's published
  # images via Docker Compose in ~/rakazo as nh (like Nod in ~/nod), pinned
  # with RAKAZO_IMAGE_TAG in ~/rakazo/.env. This module only provides the
  # root-owned pieces that compose stack needs:
  #   1. the restricted-egress firewall for bot computers (below), and
  #   2. tailnet HTTPS on :9443 (see tailscale-serve in configuration.nix).
  #
  # Rakazo is also public at https://rakazo.hartj.es, through the bladmuziek-n100
  # Cloudflare Tunnel (bladmuziek.nix; the hostname -> http://localhost:5173 is
  # set in the hartj.es Cloudflare dashboard). Hosted MCP servers such as Composio
  # must reach its OAuth callback, which Rakazo always builds from WEB_ORIGIN, so
  # ~/rakazo/.env has WEB_ORIGIN, BETTER_AUTH_URL and API_URL set to that origin,
  # RAKAZO_ALLOWED_HOSTS listing both hostnames, and RAKAZO_EXTRA_AUTH_ORIGINS
  # set to the tailnet origin so :9443 keeps working. Rakazo's own login is the
  # only protection on the public address; keep SIGNUPS_ENABLED=false.
  #
  # Bot computers are sibling containers on rakazo-c* bridges. Without these
  # rules (SANDBOX_COMPUTER_EGRESS=open) a bot can reach the host, the LAN and
  # everything on docker0 - OneCLI's credential vault and both Postgres
  # instances listen on 172.17.0.1. With them, computers keep public-internet
  # egress only. ~/rakazo/.env must say SANDBOX_COMPUTER_EGRESS=restricted.
  #
  # Upstream's script installs itself to /usr/local/sbin plus a hand-written
  # unit, which NixOS would not keep. Here the script is vendored (pinned to
  # the Rakazo release in .env, currently v0.38.0) and only its idempotent
  # `--apply` mode runs. Re-vendor it from infra/compose/ when bumping Rakazo:
  #   curl -fsSLo hosts/homelab-n100-02/rakazo-restrict-computer-egress.sh \
  #     https://raw.githubusercontent.com/elie222/rakazo/<tag>/infra/compose/restrict-computer-egress.sh
  #
  # Rules go into INPUT and DOCKER-USER. partOf/wantedBy docker re-applies them
  # whenever dockerd (re)starts. DOCKER-USER is also rebuilt on every firewall
  # (re)load by the guard in components/nixos/virtualization/docker.nix, which
  # drops NEW connections from any bridge but docker0/br+. That cut computers
  # off the internet entirely and wiped the drops, so the firewall's own
  # extraCommands (below) put both back on each reload.
  # ---- Self-hosted MCP servers (rakazo-mcp/README.md). The compose overlay and
  # its build contexts are linked read-only into ~/rakazo/mcp; .env opts in with
  # COMPOSE_FILE=docker-compose.images.yml:mcp/compose.yml. Their secrets are env
  # files in ~/rakazo/secrets, so the stack moves to another machine as a whole.
  systemd.tmpfiles.rules = [
    "L+ /home/nh/rakazo/mcp - - - - ${./rakazo-mcp}"
    "d /home/nh/rakazo/secrets 0700 nh users - -"
  ];

  age.secrets = lib.mkMerge [
    (lib.mkIf stravaMcpReady {
      "homelab-n100-02/rakazo-strava-mcp.env" = {
        file = stravaMcpSecret;
        path = "/home/nh/rakazo/secrets/strava-mcp.env";
        owner = "nh";
        mode = "400";
      };
    })
    (lib.mkIf googleHealthMcpReady {
      "homelab-n100-02/rakazo-google-health-mcp.env" = {
        file = googleHealthMcpSecret;
        path = "/home/nh/rakazo/secrets/google-health-mcp.env";
        owner = "nh";
        mode = "400";
      };
    })
  ];

  systemd.services.rakazo-computer-egress = {
    description = "Restrict Rakazo bot-computer egress (rakazo-c* bridges)";
    after = ["docker.service" "firewall.service"];
    wants = ["docker.service"];
    partOf = ["docker.service"];
    wantedBy = ["multi-user.target" "docker.service"];
    path = [
      # Same iptables (nft shim) the NixOS firewall and dockerd use.
      config.networking.firewall.package
      pkgs.coreutils
      pkgs.gawk
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.bash}/bin/bash ${./rakazo-restrict-computer-egress.sh} --apply";
    };
  };

  # Let rakazo-c* through the docker.nix guard (public internet only), then put
  # upstream's destination drops back above that RETURN: the script inserts its
  # rules at the head of DOCKER-USER. If it fails, take the RETURN out again so
  # computers stay offline instead of reaching the host or the LAN.
  #
  # Tailscale's ts-forward chain runs in FORWARD before DOCKER-USER and accepts
  # everything leaving on tailscale0, so the 100.64.0.0/10 and fc00::/7 drops
  # never see tailnet traffic. Drop it in mangle PREROUTING first, as the CI
  # runner namespaces do (github-runner.nix); the firewall does not flush mangle.
  networking.firewall.extraCommands = lib.mkAfter ''
    iptables -t mangle -C PREROUTING -i rakazo-c+ -d 100.64.0.0/10 -j DROP 2>/dev/null \
      || iptables -t mangle -I PREROUTING -i rakazo-c+ -d 100.64.0.0/10 -j DROP
    ip6tables -t mangle -C PREROUTING -i rakazo-c+ -d fd7a:115c:a1e0::/48 -j DROP 2>/dev/null \
      || ip6tables -t mangle -I PREROUTING -i rakazo-c+ -d fd7a:115c:a1e0::/48 -j DROP
    ip46tables -I DOCKER-USER -i rakazo-c+ -j RETURN
    if ! PATH=${lib.makeBinPath [config.networking.firewall.package pkgs.coreutils pkgs.gawk]}:$PATH \
      ${pkgs.bash}/bin/bash ${./rakazo-restrict-computer-egress.sh} --apply; then
      ip46tables -D DOCKER-USER -i rakazo-c+ -j RETURN 2>/dev/null || true
      echo "rakazo-computer-egress: rules not applied, bot computers stay offline" >&2
    fi
  '';
}
