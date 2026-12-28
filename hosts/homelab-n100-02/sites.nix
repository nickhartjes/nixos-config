# nickhartjes.nl and the Rondigo coming-soon page, on the static site's nginx
# (static-site.nix: 127.0.0.1:8787 only). Cloudflare Tunnel keeps the Host
# header, so the vhosts route by name; the old "static-site" vhost stays the
# default for any other name.
#
# Files arrive by rsync as nh (`just deploy-nickhartjes-nl`,
# `just deploy-rondigo-coming-soon`). nickhartjes.nl is built twice, once per
# design, into /var/www/nickhartjes.nl/{trace,boxes}; nginx serves the `current`
# symlink, which `just nickhartjes-design` swaps (no open_file_cache, so the
# swap is live on the next request). status.json lives outside the site root
# (hartzner-status.nix writes it), so an rsync --delete never removes it.
#
# These headers replace the site's public/_headers (a GitHub Pages/Cloudflare
# Pages file nginx does not read).
#
# Rondigo addresses (cycling-hub decisions/0016): rondigo.cc is the main site
# (the root page links both languages); .nl and .be 301 to its Dutch page, .de
# to English until a German page exists; .eu and www. forward to .cc; .app is for the apps only
# and is not served here.
{lib, ...}: let
  nickhartjesRoot = "/var/www/nickhartjes.nl";
  nickhartjesServed = "${nickhartjesRoot}/current";
  rondigoRoot = "/var/www/rondigo.cc";
  statusFile = "/var/lib/hartzner-status/status.json";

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
    # The coming-soon page has no JavaScript and no forms.
    rondigo = lib.concatStringsSep "; " [
      "default-src 'none'"
      "style-src 'self' 'unsafe-inline'"
      "img-src 'self' data:"
      "font-src 'self'"
      "base-uri 'none'"
      "form-action 'none'"
      "frame-ancestors 'none'"
    ];
  };

  # A location with its own add_header loses every inherited one, so each
  # such location repeats the full set. `always`: 404s and redirects too.
  headers = {
    csp,
    referrer ? "strict-origin-when-cross-origin",
    hsts ? "max-age=31536000",
  }: ''
    add_header Server-Timing "nginx;dur=$hartzner_request_ms" always;
    add_header Content-Security-Policy "${csp}" always;
    add_header Referrer-Policy ${referrer} always;
    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options DENY always;
    add_header Permissions-Policy "camera=(), microphone=(), geolocation=(), browsing-topics=()" always;
    add_header Cross-Origin-Opener-Policy same-origin always;
    add_header Strict-Transport-Security "${hsts}" always;
  '';

  # Directory-style URLs without autoindex: a directory with no index.html
  # answers 404, never 403, and nginx never redirects to its own
  # http://...:8787 address.
  staticServer = ''
    absolute_redirect off;
    error_page 404 /404.html;
    error_page 403 =404 /404.html;
  '';

  # includeSubDomains: the zone's only web names are the apex and www (both via
  # the tunnel, HTTPS only); the other records are mail (MX/DKIM/TXT).
  nickhartjesHsts = "max-age=31536000; includeSubDomains";
  nickhartjesHeaders = headers {
    csp = csp.nickhartjes;
    hsts = nickhartjesHsts;
  };
  rondigoHeaders = headers {csp = csp.rondigo;};

  # rondigo.cc serves the page; every other Rondigo address 301s to it, so
  # search engines see one copy (the pages' canonical and hreflang name .cc).
  rondigo = {
    root = rondigoRoot;
    extraConfig = staticServer + rondigoHeaders;
    locations = {
      "/".tryFiles = "$uri $uri/index.html =404";
      # One URL per language page.
      "= /nl".return = "301 /nl/";
      "= /en".return = "301 /en/";
    };
  };
  # A country address opens its language on .cc; any deeper path keeps its path.
  rondigoRedirect = {
    rootTo ? null,
  }: {
    extraConfig = rondigoHeaders;
    locations =
      {
        "/".return = "301 https://rondigo.cc$request_uri";
      }
      // lib.optionalAttrs (rootTo != null) {
        "= /".return = "301 https://rondigo.cc${rootTo}";
      };
  };
in {
  systemd.tmpfiles.rules = [
    "d ${nickhartjesRoot} 0755 nh users - -"
    # Only if missing: never undoes `just nickhartjes-design`.
    "L ${nickhartjesServed} - - - - trace"
    "d ${rondigoRoot} 0755 nh users - -"
  ];

  services.nginx = {
    # Server-Timing wants milliseconds; $request_time is seconds with three
    # decimals (time spent in nginx until the headers go out).
    appendHttpConfig = ''
      map $request_time $hartzner_request_ms {
        "~^0\.0*(?<ms>[0-9]+)$" $ms;
        "~^(?<s>[1-9][0-9]*)\.(?<ms>[0-9]{3})$" $s$ms;
        default 0;
      }
    '';

    virtualHosts."nickhartjes.nl" = {
      root = nickhartjesServed;
      extraConfig = staticServer + nickhartjesHeaders;
      locations = {
        # Astro writes /page/index.html (or page.html with format: file).
        # The site uses trailingSlash: 'always', so /blog answers 301 /blog/
        # instead of serving the same page at two URLs. The regex needs a
        # last character that is not "/", so /blog/ itself never loops.
        "/" = {
          tryFiles = "$uri $uri/index.html $uri.html =404";
          extraConfig = ''
            if (-f $request_filename/index.html) {
              rewrite ^(.+[^/])$ $1/ permanent;
            }
          '';
        };

        # The Hugo site (gh-pages branch, last built 2022) had /en/ and Dutch
        # pages, two posts (posts/hugo-cms-hosten-op-github-pages/,
        # en/posts/hosting-hugo-cms-on-github-pages/), snippets, taxonomy
        # pages and RSS feeds under these prefixes. None of it exists in the
        # Astro site; send every old URL to the home page.
        "~ ^/(en|nl|over|contact|posts|snippets|projecten|categories|tags|series)(/|$)".return = "301 /";
        # Hugo's sitemaps (Search Console may still have them registered).
        # Regexes match in file order: this one must precede the /en/ one.
        "~ ^/(en/|nl/)?sitemap\\.xml$" = {
          priority = 900;
          return = "301 /sitemap-index.xml";
        };
        "= /index.xml".return = "301 /";
        # No /projects/ index page; the list is the home page's Work section.
        "= /projects".return = "301 /#work";
        "= /projects/".return = "301 /#work";

        "/_astro/".extraConfig =
          ''
            add_header Cache-Control "public, max-age=31536000, immutable" always;
          ''
          + nickhartjesHeaders;

        # Written by hartzner-status-fetch, never part of a deploy.
        "= /status.json" = {
          alias = statusFile;
          extraConfig =
            ''
              default_type application/json;
              add_header Cache-Control "no-cache" always;
            ''
            + nickhartjesHeaders;
        };

        # The CV lives at /cv/<token>/. Only the real token's files exist, so a
        # wrong token falls through to 404; the directory itself never lists
        # or confirms anything.
        "= /cv".return = "404";
        "= /cv/".return = "404";
        "/cv/" = {
          tryFiles = "$uri $uri/index.html =404";
          extraConfig =
            ''
              add_header X-Robots-Tag "noindex, nofollow" always;
              add_header Cache-Control "private, no-store" always;
            ''
            + headers {
              csp = csp.nickhartjes;
              referrer = "no-referrer";
              hsts = nickhartjesHsts;
            };
        };
      };
    };

    virtualHosts."www.nickhartjes.nl" = {
      extraConfig = nickhartjesHeaders;
      locations."/".return = "301 https://nickhartjes.nl$request_uri";
    };

    virtualHosts."rondigo.cc" = rondigo;
    virtualHosts."rondigo.nl" = rondigoRedirect {rootTo = "/nl/";};
    virtualHosts."rondigo.be" = rondigoRedirect {rootTo = "/nl/";};
    virtualHosts."rondigo.de" = rondigoRedirect {rootTo = "/en/";};
    virtualHosts."rondigo.eu" = rondigoRedirect {};
    # Only reached once the www. names have DNS records and tunnel routes.
    virtualHosts."www.rondigo.cc" = rondigoRedirect {};
    virtualHosts."www.rondigo.nl" = rondigoRedirect {rootTo = "/nl/";};
  };
}
