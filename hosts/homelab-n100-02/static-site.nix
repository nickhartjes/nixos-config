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

  # On every response (redirects and errors too), set as it goes out.
  headers = ''
    header {
      defer
      X-Content-Type-Options nosniff
      Referrer-Policy strict-origin-when-cross-origin
      Strict-Transport-Security "max-age=31536000"
    }
  '';
in {
  # nickhartjes.nl and the Rondigo coming-soon page share this Caddy.
  imports = [./caddy.nix ./sites.nix];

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

  # The default site: any Host that no other block names. Redirects are
  # relative (no http://<host>:8787 in a Location), as with nginx's
  # absolute_redirect off.
  services.caddy.virtualHosts."http://:8787" = {
    listenAddresses = ["127.0.0.1"];
    logFormat = "output file ${config.services.caddy.logDir}/access-static-site.log";
    extraConfig = ''
      root * /var/www/site
      import common
      ${headers}

      route {
        # The site's own 404 page is only ever an error page.
        error /404.html 404

        # Astro builds /tool as tool.html (trailingSlash: never, format: file).
        # One URL per page: the canonical is the clean one, so /jq.html and
        # /index.html 301 there (query kept). Page names only: no dots.
        @index path /index.html
        handle @index {
          import moved /{http.request.uri.prefixed_query}
        }
        @html path_regexp html ^(/[A-Za-z0-9/_-]+)\.html$
        handle @html {
          import moved {re.html.1}{http.request.uri.prefixed_query}
        }

        @root path /
        handle @root {
          rewrite * /index.html
          import serve
        }

        # A directory: no listing (403), and /dir 301s to /dir/.
        @listing {
          path */
          file {path}/
        }
        error @listing 403

        # Hashed assets: cached for good (not on errors).
        @astro path /_astro/*
        header @astro {
          defer
          Cache-Control "public, max-age=31536000, immutable"
        }

        @page {
          not path /_astro/*
          file {path} {path}.html
        }
        @asset {
          path /_astro/*
          file {path}
        }
        handle @page {
          rewrite * {file_match.relative}
          import serve
        }
        handle @asset {
          import serve
        }
        @dir file {path}/
        handle @dir {
          import moved {path}/{http.request.uri.prefixed_query}
        }
        error 404
      }

      handle_errors 404 {
        root * /var/www/site
        import common
        ${headers}
        import error_page /404.html
      }
      handle_errors {
        ${headers}
        import status_page
      }
    '';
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
