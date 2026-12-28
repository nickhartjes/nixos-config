# The Caddy that serves every site on homelab-n100-02 (static-site.nix,
# sites.nix). Each site is a `http://<name>:8787` block bound to 127.0.0.1:
# cloudflared is the only client, it talks plain HTTP and keeps the Host header,
# and Cloudflare terminates TLS, so there is no ACME and no HTTPS listener.
#
# The snippets below keep the behaviour the sites had under nginx: the same
# gzip rules, Content-Types without a charset parameter, nginx-style redirect
# and error bodies, and a Server-Timing header in whole milliseconds.
#
# The admin API listens on a unix socket only Caddy can open (`systemctl reload
# caddy` uses it), never on a TCP port another local user could reach.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.caddy;

  # nginx's gzip_types (recommendedGzipSettings) plus text/html, which nginx
  # always compresses. `*` lets a charset parameter through.
  gzipTypes = [
    "text/html"
    "application/atom+xml"
    "application/geo+json"
    "application/javascript"
    "application/json"
    "application/ld+json"
    "application/manifest+json"
    "application/rdf+xml"
    "application/rss+xml"
    "application/vnd.api+json"
    "application/vnd.ms-fontobject"
    "application/wasm"
    "application/x-javascript"
    "application/x-rss+xml"
    "application/x-web-app-manifest+json"
    "application/xhtml+xml"
    "application/xliff+xml"
    "application/xml"
    "font/collection"
    "font/otf"
    "font/ttf"
    "image/bmp"
    "image/svg+xml"
    "image/vnd.microsoft.icon"
    "image/x-icon"
    "image/x-ms-bmp"
    "text/cache-manifest"
    "text/calendar"
    "text/css"
    "text/csv"
    "text/javascript"
    "text/markdown"
    "text/plain"
    "text/vcard"
    "text/vnd.rim.location.xloc"
    "text/vtt"
    "text/x-component"
    "text/x-cross-domain-policy"
    "text/xml"
  ];

  # nginx's built-in page for a status, without its "nginx" footer.
  statusPage = status: ''
    <html>
    <head><title>${status}</title></head>
    <body>
    <center><h1>${status}</h1></center>
    </body>
    </html>
  '';

  # `caddy fmt` (what the module runs) only checks syntax; adapt and provision
  # the whole config so a bad directive or placeholder fails the build. Log
  # files and the admin socket point into the build dir; nothing listens.
  validated =
    pkgs.runCommand "caddy-config-validated" {
      nativeBuildInputs = [cfg.package];
    } ''
      export HOME=$TMPDIR XDG_DATA_HOME=$TMPDIR XDG_CONFIG_HOME=$TMPDIR
      sed -e "s#/var/log/caddy/#$TMPDIR/#g" -e "s#/run/caddy/#$TMPDIR/#g" \
        ${cfg.configFile} > Caddyfile
      caddy validate --adapter caddyfile --config Caddyfile
      touch $out
    '';
in {
  services.caddy = {
    enable = true;
    globalConfig = ''
      auto_https off
      admin unix//run/caddy/admin.sock|0600
      grace_period 10s
      servers {
        protocols h1
      }
    '';

    extraConfig = ''
      # Request time in whole milliseconds (nginx's $request_time map did the
      # same); the placeholder is only resolved when a header uses it.
      (server_timing) {
        map {http.request.duration_ms} {request_ms} {
          ~^([0-9]+)(\.[0-9]*)?$ "''${1}"
          default 0
        }
        header >Server-Timing "caddy;dur={request_ms}"
      }

      # On every response, the error pages included.
      (plain) {
        # Cloudflare replaces it anyway; nginx sent only "nginx".
        header -Server
        # Go adds "; charset=utf-8" to text/* types; nginx sent none.
        header >Content-Type "; charset=utf-8$" ""
      }
      # nginx's gzip: these types, from 256 bytes (Caddy compresses above
      # minimum_length), with Vary: Accept-Encoding whenever it would compress.
      (common) {
        import plain
        encode {
          gzip 5
          minimum_length 255
          match {
            ${lib.concatMapStringsSep "\n      " (t: "header Content-Type ${t}*") gzipTypes}
          }
        }
      }

      # Serve the file (a directory: its index.html only, as nginx's index;
      # Caddy would also try index.txt). file_server adds Vary: Accept-Encoding to every file;
      # dropping it here, inside encode, leaves encode's own (nginx's rule).
      (serve) {
        route {
          header -Vary
          file_server {
            disable_canonical_uris
            index index.html
          }
        }
      }
      # The site's error page (args[0]) as a 404, as nginx's error_page did
      # (no Accept-Ranges on it).
      (error_page) {
        route {
          header -Vary
          header -Accept-Ranges
          rewrite * {args[0]}
          file_server {
            disable_canonical_uris
            index index.html
            status 404
          }
        }
      }

      # A 301 with nginx's body and Content-Type. args[0]: the Location.
      (moved) {
        header Location "{args[0]}"
        header Content-Type text/html
        respond <<HTML
          ${lib.replaceStrings ["\n"] ["\n    "] (statusPage "301 Moved Permanently")}HTML 301
      }

      # Any other error (405, ...): nginx's built-in page for that status,
      # short and never compressed. file_server set Allow and Vary first.
      (status_page) {
        import plain
        header -Allow
        header -Vary
        header Content-Type text/html
        respond <<HTML
          ${lib.replaceStrings ["\n"] ["\n    "] (statusPage "{err.status_code} {err.status_text}")}HTML {err.status_code}
      }
    '';
  };

  # Go reads its extension -> Content-Type table from /etc/mime.types; give
  # Caddy the one nginx used (mailcap), so robots.txt, fonts and .ico keep
  # their types. Only inside the unit: on the host, systemd leaves an empty
  # /etc/mime.types as the mount point, so other programs still see no table.
  systemd.services.caddy.serviceConfig = {
    BindReadOnlyPaths = ["${pkgs.mailcap}/etc/mime.types:/etc/mime.types"];
    RuntimeDirectory = "caddy";
    RuntimeDirectoryMode = "0750";
    # The hardening nginx had; Caddy binds a port above 1024, so no
    # capabilities at all.
    AmbientCapabilities = lib.mkForce "";
    CapabilityBoundingSet = "";
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    PrivateMounts = true;
    PrivateTmp = true;
    ProcSubset = "pid";
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    ProtectSystem = "strict";
    RemoveIPC = true;
    RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    SystemCallArchitectures = "native";
    SystemCallFilter = ["~@cpu-emulation @debug @keyring @mount @obsolete @privileged @setuid"];
    UMask = "0027";
  };

  system.checks = [validated];
}
