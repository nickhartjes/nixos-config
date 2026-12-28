{
  config,
  pkgs,
  lib,
  ...
}: let
  # The tunnel only exists once its token secret has been created
  # (`agenix -e homelab-n100-02/site-tunnel.env.age`, contents: TUNNEL_TOKEN=<token>).
  # Until then this module serves the site on localhost only.
  tunnelSecret = ../../secrets/homelab-n100-02/site-tunnel.env.age;
  tunnelReady = builtins.pathExists tunnelSecret;
in {
  # nickhartjes.nl and the Rondigo coming-soon page share this Caddy.
  imports = [
    ./caddy.nix
    ./sites.nix
    (import ./default-site.nix {root = "/var/www/site";})
  ];

  # ---- A static site, published through a Cloudflare Tunnel.
  # Files are pushed by rsync (as nh) into /var/www/site; Caddy serves them on
  # localhost only. cloudflared dials out to Cloudflare, so there is no inbound
  # port and the home IP stays hidden. The tunnel is remotely managed: which
  # public hostname maps to http://127.0.0.1:8787 is set in the Cloudflare
  # dashboard, not here, and the token lives in agenix.

  systemd.tmpfiles.rules = [
    "d /var/www 0755 root root - -"
    "d /var/www/site 0755 nh users - -"
  ];

  age.secrets = lib.mkIf tunnelReady {
    "homelab-n100-02/site-tunnel.env" = {
      file = tunnelSecret;
      owner = "root";
      mode = "400";
    };
  };

  systemd.services.site-tunnel = lib.mkIf tunnelReady {
    description = "Cloudflare Tunnel for the static site";
    after = ["network-online.target" "caddy.service"];
    wants = ["network-online.target"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      # TUNNEL_TOKEN comes from the env file; cloudflared reads it for `tunnel run`.
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run";
      EnvironmentFile = config.age.secrets."homelab-n100-02/site-tunnel.env".path;
      DynamicUser = true;
      Restart = "always";
      RestartSec = "10s";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      RestrictNamespaces = true;
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
      CapabilityBoundingSet = "";
    };
  };
}
