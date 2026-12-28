# commandlinewizard.sh, the default site: any Host that no other block names
# (static-site.nix serves it from /var/www/site; the hartzner-sites VM test
# from a fixture). Redirects are relative (no http://<host>:8787 in a
# Location), as with nginx's absolute_redirect off, and built only from the
# cleaned path (path_regexp sees it cleaned), so a request like
# /%2Fevil.com%2F..%2Ffonts answers /fonts/, never //evil.com/...
{root}: {config, ...}: let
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
  services.caddy.virtualHosts."http://:8787" = {
    listenAddresses = ["127.0.0.1"];
    logFormat = import ./caddy-access-log.nix config.services.caddy.logDir "static-site";
    extraConfig = ''
      root * ${root}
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

        # A directory: /dir/ serves its index.html (nginx went on to 301 to
        # /dir/index, which serves the same file), else 403 (no listing);
        # /dir 301s to /dir/.
        @dirindex {
          path */
          file {path}index.html
        }
        handle @dirindex {
          rewrite * {file_match.relative}
          import serve
        }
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
        @dir {
          path_regexp dir ^(/[^/\\](?:.*[^/])?)$
          file {path}/
        }
        handle @dir {
          import moved {re.dir.1}/{http.request.uri.prefixed_query}
        }
        error 404
      }

      handle_errors 404 {
        root * ${root}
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
}
