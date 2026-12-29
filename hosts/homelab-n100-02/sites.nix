# nickhartjes.nl and the Rondigo coming-soon page, on the static site's Caddy
# (caddy.nix, static-site.nix: 127.0.0.1:8787 only). Cloudflare Tunnel keeps the Host
# header, so the vhosts route by name; the old "static-site" vhost stays the
# default for any other name.
#
# Files arrive by rsync as nh (`just deploy-nickhartjes-nl`,
# `just deploy-rondigo-coming-soon`). nickhartjes.nl is built twice, once per
# design, into /var/www/nickhartjes.nl/{trace,boxes}; Caddy serves the `current`
# symlink, which `just nickhartjes-design` swaps (Caddy caches no file lookups,
# so the swap is live on the next request). status.json lives outside the site root
# (hartzner-status.nix writes it), so an rsync --delete never removes it.
#
# These headers replace the site's public/_headers (a GitHub Pages/Cloudflare
# Pages file Caddy does not read).
#
# Rondigo addresses (cycling-hub decisions/0016): rondigo.cc is the main site
# (the root page links both languages); .nl and .be 301 to its Dutch page, .de
# to English until a German page exists; .eu and www. forward to .cc; .app is for the apps only
# and is not served here.
{
  config,
  lib,
  ...
}: let
  nickhartjesRoot = "/var/www/nickhartjes.nl";
  nickhartjesServed = "${nickhartjesRoot}/current";
  rondigoRoot = "/var/www/rondigo.cc";
  statusDir = "/var/lib/hartzner-status";

  csp = {
    # Astro may inline small scripts and styles; the site has no user content.
    nickhartjes = lib.concatStringsSep "; " [
      "default-src 'self'"
      "script-src 'self' 'unsafe-inline'"
      "style-src 'self' 'unsafe-inline'"
      "img-src 'self' data:"
      "font-src 'self'"
      "connect-src 'self'"
      "object-src 'none'"
      "base-uri 'self'"
      "form-action 'self'"
      "frame-ancestors 'none'"
    ];
    # The coming-soon page has no JavaScript, no forms, no inline styles and no
    # data: images (cycling-hub deploy/rondigo-coming-soon/rondigo-headers.conf).
    rondigo = lib.concatStringsSep "; " [
      "default-src 'none'"
      "style-src 'self'"
      "img-src 'self'"
      "font-src 'self'"
      "base-uri 'none'"
      "form-action 'none'"
      "frame-ancestors 'none'"
    ];
  };

  # Set when the response goes out, so an error page gets only the set its
  # handle_errors block names (as nginx's error_page went to location /).
  # Referrer-Policy only if no inner block (/cv/) has set its own.
  headers = {
    csp,
    hsts ? "max-age=31536000",
    permissions ? "camera=(), microphone=(), geolocation=(), browsing-topics=()",
  }: ''
    header ?Referrer-Policy strict-origin-when-cross-origin
    header {
      defer
      Content-Security-Policy "${csp}"
      X-Content-Type-Options nosniff
      X-Frame-Options DENY
      Permissions-Policy "${permissions}"
      Cross-Origin-Opener-Policy same-origin
      Strict-Transport-Security "${hsts}"
    }
  '';

  # includeSubDomains: the zone's only web names are the apex and www (both via
  # the tunnel, HTTPS only); the other records are mail (MX/DKIM/TXT).
  nickhartjesHsts = "max-age=31536000; includeSubDomains";
  nickhartjesHeaders = headers {
    csp = csp.nickhartjes;
    hsts = nickhartjesHsts;
  };
  # Without browsing-topics: Chromium logs an unknown feature as a console error.
  rondigoHeaders = headers {
    csp = csp.rondigo;
    permissions = "camera=(), microphone=(), geolocation=()";
  };

  # Directory-style URLs without listings: a directory with no index.html
  # answers 404, and a redirect within the site is relative (never
  # http://...:8787). 404s (and a 403, say an unreadable file) get the site's
  # own 404 page, status 404, with the site-wide headers.
  staticSite = {
    root,
    siteHeaders,
    routes,
  }: ''
    root * ${root}
    import common
    import server_timing
    ${siteHeaders}
    route {
      ${routes}
    }
    handle_errors 404 403 {
      root * ${root}
      import common
      import server_timing
      ${siteHeaders}
      import error_page /404.html
    }
    handle_errors {
      import server_timing
      ${siteHeaders}
      import status_page
    }
  '';
  # nginx also matched the name with a trailing dot (an absolute DNS name).
  vhost = name: extraConfig: {
    "http://${name}:8787" = {
      serverAliases = ["http://${name}.:8787"];
      listenAddresses = ["127.0.0.1"];
      logFormat = import ./caddy-access-log.nix config.services.caddy.logDir name;
      inherit extraConfig;
    };
  };

  # rondigo.cc serves the page; every other Rondigo address 301s to it, so
  # search engines see one copy (the pages' canonical and hreflang name .cc).
  rondigo = staticSite {
    root = rondigoRoot;
    siteHeaders = rondigoHeaders;
    routes = ''
      # One URL per language page.
      @nl path /nl
      handle @nl {
        import moved /nl/
      }
      @en path /en
      handle @en {
        import moved /en/
      }
      @file file {path} {path}/index.html
      handle @file {
        rewrite * {file_match.relative}
        import serve
      }
      error 404
    '';
  };
  # A country address opens its language on .cc; any deeper path keeps its path.
  rondigoRedirect = {
    rootTo ? null,
  }:
    ''
      import common
      import server_timing
      ${rondigoHeaders}
    ''
    + lib.optionalString (rootTo != null) ''
      @root path /
      handle @root {
        import moved https://rondigo.cc${rootTo}
      }
    ''
    + ''
      handle {
        import moved https://rondigo.cc{uri}
      }
    '';
in {
  imports = [./caddy.nix];

  systemd.tmpfiles.rules = [
    "d ${nickhartjesRoot} 0755 nh users - -"
    # Only if missing: never undoes `just nickhartjes-design`.
    "L ${nickhartjesServed} - - - - trace"
    "d ${rondigoRoot} 0755 nh users - -"
  ];

  services.caddy.virtualHosts = lib.mkMerge [
    (vhost "nickhartjes.nl" (staticSite {
      root = nickhartjesServed;
      siteHeaders = nickhartjesHeaders;
      routes = ''
        # The CV lives at /cv/<token>/. Only the real token's files exist, so a
        # wrong token falls through to 404; the directory itself never lists
        # or confirms anything.
        @cvdir path /cv /cv/
        error @cvdir 404

        # The Hugo site (gh-pages branch, last built 2022) had /en/ and Dutch
        # pages, two posts (posts/hugo-cms-hosten-op-github-pages/,
        # en/posts/hosting-hugo-cms-on-github-pages/), snippets, taxonomy
        # pages and RSS feeds under these prefixes. None of it exists in the
        # Astro site; send every old URL to the home page, and Hugo's
        # sitemaps (Search Console may still have them) to the new one.
        @indexxml path /index.xml
        handle @indexxml {
          import moved /
        }
        # No /projects/ index page; the list is the home page's Work section.
        @projects path /projects /projects/
        handle @projects {
          import moved /#work
        }

        # Written by hartzner-status-fetch, never part of a deploy.
        @status path /status.json
        handle @status {
          header {
            defer
            Cache-Control no-cache
          }
          root * ${statusDir}
          import serve
        }

        @sitemap path_regexp ^/(en/|nl/)?sitemap\.xml$
        handle @sitemap {
          import moved /sitemap-index.xml
        }
        @hugo path_regexp ^/(en|nl|over|contact|posts|snippets|projecten|categories|tags|series)(/|$)
        handle @hugo {
          import moved /
        }

        @astro path /_astro/*
        handle @astro {
          header {
            defer
            Cache-Control "public, max-age=31536000, immutable"
          }
          import serve
        }

        @cv path /cv/*
        handle @cv {
          header ?Referrer-Policy no-referrer
          header {
            defer
            X-Robots-Tag "noindex, nofollow"
            Cache-Control "private, no-store"
          }
          @cvfile file {path} {path}/index.html
          handle @cvfile {
            rewrite * {file_match.relative}
            import serve
          }
          error 404
        }

        # Astro writes /page/index.html (or page.html with format: file).
        # The site uses trailingSlash: 'always', so /blog answers 301 /blog/
        # instead of serving the same page at two URLs.
        # The Location comes from the cleaned path (path_regexp sees it
        # cleaned, as nginx's $uri), never the raw one: /%2Fevil.com%2F..%2Fblog
        # answers /blog/, not //evil.com/../blog/.
        @slash {
          path_regexp slash ^(/[^/\\](?:.*[^/])?)$
          file {path}/index.html
        }
        handle @slash {
          import moved {re.slash.1}/{http.request.uri.prefixed_query}
        }
        @page file {path} {path}/index.html {path}.html
        handle @page {
          rewrite * {file_match.relative}
          import serve
        }
        error 404
      '';
    }))

    (vhost "www.nickhartjes.nl" ''
      import common
      import server_timing
      ${nickhartjesHeaders}
      handle {
        import moved https://nickhartjes.nl{uri}
      }
    '')

    (vhost "rondigo.cc" rondigo)
    (vhost "rondigo.nl" (rondigoRedirect {rootTo = "/nl/";}))
    (vhost "rondigo.be" (rondigoRedirect {rootTo = "/nl/";}))
    (vhost "rondigo.de" (rondigoRedirect {rootTo = "/en/";}))
    (vhost "rondigo.eu" (rondigoRedirect {}))
    # Only reached once the www. names have DNS records and tunnel routes.
    (vhost "www.rondigo.cc" (rondigoRedirect {}))
    (vhost "www.rondigo.nl" (rondigoRedirect {rootTo = "/nl/";}))
  ];
}
