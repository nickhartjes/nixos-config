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
  # nickhartjes.nl and the Rondigo coming-soon page share this nginx.
  imports = [./sites.nix];

  # ---- A static site, published through a Cloudflare Tunnel.
  # Files are pushed by rsync (as nh) into /var/www/site; nginx serves them on
  # localhost only. cloudflared dials out to Cloudflare, so there is no inbound
  # port and the home IP stays hidden. The tunnel is remotely managed: which
  # public hostname maps to http://127.0.0.1:8787 is set in the Cloudflare
  # dashboard, not here, and the token lives in agenix.

  systemd.tmpfiles.rules = [
    "d /var/www 0755 root root - -"
    "d /var/www/site 0755 nh users - -"
  ];

  services.nginx = {
    enable = true;
    recommendedGzipSettings = true;
    recommendedOptimisation = true;
    # Only ever reached through the tunnel; never on the LAN or tailnet.
    defaultListen = [
      {
        addr = "127.0.0.1";
        port = 8787;
      }
    ];
    virtualHosts."static-site" = {
      default = true;
      root = "/var/www/site";
      extraConfig = ''
        # nginx listens on 127.0.0.1:8787 behind the tunnel: a relative Location
        # would otherwise become http://<host>:8787/... (as in sites.nix).
        absolute_redirect off;
        # Astro builds /tool as tool.html (trailingSlash: never, format: file).
        location / {
          try_files $uri $uri.html $uri/ =404;
        }
        # One URL per page: the canonical is the clean one, so /jq.html and
        # /index.html 301 there. try_files above serves the file in place, so
        # this only matches .html URLs a visitor actually asked for.
        # Serve / in place: the index directive would rewrite it to /index.html,
        # which the next block redirects back to / (a loop).
        location = / {
          try_files /index.html =404;
        }
        location = /index.html {
          return 301 /$is_args$args;
        }
        # Page names only (no \r or \n in $1, which gixy checks for splitting).
        location ~ ^(/[A-Za-z0-9/_-]+)\.html$ {
          return 301 $1$is_args$args;
        }
        # The site's own 404 page (exact match, so the .html redirect skips it).
        error_page 404 /404.html;
        location = /404.html {
          internal;
        }
        # A nested add_header drops every inherited one, so repeat them here.
        location /_astro/ {
          add_header Cache-Control "public, max-age=31536000, immutable";
          add_header X-Content-Type-Options nosniff always;
          add_header Referrer-Policy strict-origin-when-cross-origin always;
          add_header Strict-Transport-Security "max-age=31536000" always;
        }
        add_header X-Content-Type-Options nosniff always;
        add_header Referrer-Policy strict-origin-when-cross-origin always;
        add_header Strict-Transport-Security "max-age=31536000" always;
      '';
    };
  };

  age.secrets = lib.mkIf tunnelReady {
    "homelab-n100-02/site-tunnel.env" = {
      file = tunnelSecret;
      owner = "root";
      mode = "400";
    };
  };

  systemd.services.site-tunnel = lib.mkIf tunnelReady {
    description = "Cloudflare Tunnel for the static site";
    after = ["network-online.target" "nginx.service"];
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
