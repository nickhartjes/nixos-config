# Flake checks for Hartzner's status pipeline and the sites on homelab-n100-02.
#   nix build .#checks.x86_64-linux.hartzner-status-exporter   (unit tests)
#   nix build .#checks.x86_64-linux.hartzner-status-filter     (jq filter cases)
#   nix build .#checks.x86_64-linux.hartzner-sites             (two-VM test)
{pkgs}: let
  inherit (pkgs) lib;
  hartzner = import ./hosts.nix;
  allowJson = builtins.toJSON hartzner.hosts;

  # Stands in for the Beszel hub: makes a fixture database (times relative to
  # now) and keeps it open in WAL mode, writing now and then, as the hub does.
  fakeHub = pkgs.writeText "fake-beszel-hub.py" ''
    import sys, time, json, sqlite3
    from datetime import datetime, timedelta, timezone
    from pathlib import Path
    sys.path.insert(0, "${./.}")
    import test_exporter as t
    now = datetime.now(timezone.utc)
    db = Path("/var/lib/beszel/hub/data.db")
    t.make_db(
        db,
        systems=[
            ("s02", "homelab-n100-02", "up", t.leaky_info(u=3542400, cpu=7.14, mp=38.25), now),
            ("s03", "homelab-n100-03", "down", t.leaky_info(u=9, cpu=55, mp=66), now - timedelta(hours=3)),
            ("shz", "hz-cloud-01", "up", t.leaky_info(u=1, cpu=1, mp=1), now),
        ],
        stats=[("s02", 3.0, "20m", now - timedelta(hours=2)), ("s02", 5.0, "20m", now - timedelta(minutes=30))],
    )
    conn = sqlite3.connect(db)
    conn.execute("PRAGMA journal_mode=WAL")
    while True:
        conn.execute("UPDATE systems SET updated = updated WHERE id = 's02'")
        conn.commit()
        time.sleep(5)
  '';

  testScript = ''
    import json
    import re

    def head(host, path, source=None):
        """Status line and headers (lower-case names) for a request through nginx."""
        out = web.succeed(
            f"curl -s -o /dev/null -D - -H 'Host: {host}' 'http://127.0.0.1:8787{path}'"
        )
        lines = out.replace("\r", "").strip().split("\n")
        status = int(lines[0].split()[1])
        headers = {}
        for line in lines[1:]:
            name, _, value = line.partition(":")
            headers.setdefault(name.strip().lower(), []).append(value.strip())
        return status, headers

    def expect(host, path, status, **want):
        got, headers = head(host, path)
        assert got == status, f"{host}{path}: {got} != {status}"
        for name, value in want.items():
            name = name.replace("_", "-")
            assert headers.get(name) == [value], f"{host}{path} {name}: {headers.get(name)}"
        assert headers.get("x-content-type-options") == ["nosniff"], f"{host}{path}: no nosniff"
        return headers

    start_all()

    # ---- Exporter (homelab-n100-04) against a live WAL database.
    exporter.wait_for_unit("multi-user.target")
    exporter.succeed("install -d -m 0750 /var/lib/beszel/hub")
    exporter.succeed("systemd-run --unit fake-hub ${pkgs.python3}/bin/python3 -I ${fakeHub}")
    exporter.wait_until_succeeds("test -e /var/lib/beszel/hub/data.db-shm")
    exporter.succeed("systemctl start hartzner-status-export.service")
    doc = json.loads(exporter.succeed("cat /var/lib/hartzner-status/public/status.json"))
    assert [h["id"] for h in doc["hosts"]] == ${allowJson}, doc
    by_id = {h["id"]: h for h in doc["hosts"]}
    assert by_id["homelab-n100-02"]["cpuPercent"] == 7.1, doc
    assert by_id["homelab-n100-02"]["cpu24h"] == [3.0, 5.0], doc
    assert by_id["homelab-n100-03"]["online"] is False, doc
    assert "hz-cloud-01" not in json.dumps(doc)
    exporter.succeed("systemctl list-timers | grep hartzner-status-export")

    # ---- The port is closed off tailscale0 (here: eth1 stands in for the LAN).
    web.wait_for_unit("multi-user.target")
    web.fail("curl -sf --max-time 5 http://${hartzner.exporterAddress}:${toString hartzner.port}/status.json")
    # Open it on eth1 as the firewall does on tailscale0, then the socket
    # filter still refuses any source but the fetcher's address.
    exporter.succeed("iptables -I nixos-fw -i eth1 -s ${hartzner.fetcherAddress} -p tcp --dport ${toString hartzner.port} -j nixos-fw-accept")
    web.fail("curl -sf --max-time 5 --interface 192.168.1.2 http://${hartzner.exporterAddress}:${toString hartzner.port}/status.json")
    web.succeed("curl -sf --max-time 5 http://${hartzner.exporterAddress}:${toString hartzner.port}/status.json")
    web.fail("curl -sf --max-time 5 http://${hartzner.exporterAddress}:${toString hartzner.port}/")

    # ---- Fetch on homelab-n100-02, then nginx.
    web.succeed("systemctl start hartzner-status-fetch.service")
    served = json.loads(web.succeed("cat /var/lib/hartzner-status/status.json"))
    assert served == doc, (served, doc)
    # A failed fetch keeps the old file.
    exporter.succeed("systemctl stop static-web-server.socket static-web-server.service")
    web.fail("systemctl start hartzner-status-fetch.service")
    assert json.loads(web.succeed("cat /var/lib/hartzner-status/status.json")) == doc

    web.wait_for_unit("nginx.service")
    web.wait_for_open_port(8787)
    # tmpfiles made `current` -> trace; both designs are deployed side by side.
    assert web.succeed("readlink /var/www/nickhartjes.nl/current").strip() == "trace"
    for d in ["trace", "boxes"]:
        r = f"/var/www/nickhartjes.nl/{d}"
        web.succeed(
            f"install -d -o nh {r}/cv/tok123 {r}/_astro {r}/projects/velomo",
            f"echo home-{d} > {r}/index.html",
            f"echo missing > {r}/404.html",
            f"echo cv > {r}/cv/tok123/index.html",
            f"echo velomo > {r}/projects/velomo/index.html",
            f"echo 'x' > {r}/_astro/app.js",
        )
    web.succeed(
        "install -d -o nh /var/www/rondigo.cc/nl /var/www/rondigo.cc/en",
        "echo picker > /var/www/rondigo.cc/index.html",
        "echo nl > /var/www/rondigo.cc/nl/index.html",
        "echo en > /var/www/rondigo.cc/en/index.html",
    )

    h = expect("nickhartjes.nl", "/", 200)
    assert h["referrer-policy"] == ["strict-origin-when-cross-origin"], h
    assert "frame-ancestors 'none'" in h["content-security-policy"][0], h
    assert h["strict-transport-security"] == ["max-age=31536000"], h
    assert re.fullmatch(r"nginx;dur=[0-9]+", h["server-timing"][0]), h["server-timing"]
    expect("nickhartjes.nl", "/projects/velomo", 200)
    expect("nickhartjes.nl", "/projects/velomo/", 200)
    expect("nickhartjes.nl", "/_astro/app.js", 200, cache_control="public, max-age=31536000, immutable")
    h = expect("nickhartjes.nl", "/status.json", 200, cache_control="no-cache")
    assert h["content-type"][0].startswith("application/json"), h
    assert "server-timing" in h, h
    body = web.succeed("curl -s -H 'Host: nickhartjes.nl' http://127.0.0.1:8787/status.json")
    assert json.loads(body) == doc

    for path in ["/cv/tok123/", "/cv/tok123"]:
        h = expect("nickhartjes.nl", path, 200, x_robots_tag="noindex, nofollow", referrer_policy="no-referrer")
    for path in ["/cv/", "/cv", "/cv/wrong/", "/cv/wrong", "/_astro/", "/nope"]:
        expect("nickhartjes.nl", path, 404)
    assert "missing" in web.succeed("curl -s -H 'Host: nickhartjes.nl' http://127.0.0.1:8787/cv/")
    assert "tok123" not in web.succeed("curl -s -H 'Host: nickhartjes.nl' http://127.0.0.1:8787/cv/")

    # The design switch (`just nickhartjes-design`): an atomic symlink swap, live at once.
    assert "home-trace" in web.succeed("curl -s -H 'Host: nickhartjes.nl' http://127.0.0.1:8787/")
    web.succeed("cd /var/www/nickhartjes.nl && su nh -s /bin/sh -c 'ln -sfn boxes .current.new && mv -T .current.new current'")
    assert "home-boxes" in web.succeed("curl -s -H 'Host: nickhartjes.nl' http://127.0.0.1:8787/")
    expect("nickhartjes.nl", "/cv/tok123/", 200, x_robots_tag="noindex, nofollow")
    expect("nickhartjes.nl", "/status.json", 200, cache_control="no-cache")
    # A re-run of tmpfiles keeps the choice.
    web.succeed("systemd-tmpfiles --create")
    assert web.succeed("readlink /var/www/nickhartjes.nl/current").strip() == "boxes"

    expect("www.nickhartjes.nl", "/x?y=1", 301, location="https://nickhartjes.nl/x?y=1")
    expect("rondigo.cc", "/", 200)
    expect("rondigo.cc", "/nl/", 200)
    expect("rondigo.nl", "/", 302, location="/nl/")
    expect("rondigo.be", "/", 302, location="/nl/")
    expect("rondigo.de", "/", 302, location="/en/")
    expect("rondigo.de", "/nl/", 200)
    expect("rondigo.eu", "/a?b=1", 301, location="https://rondigo.cc/a?b=1")
    h = expect("rondigo.cc", "/en", 200)
    assert "default-src 'none'" in h["content-security-policy"][0], h
    # Any other name (rondigo.app included): the old default site, unchanged.
    assert head("rondigo.app", "/")[0] == 200
    assert "old-site" in web.succeed("curl -s -H 'Host: rondigo.app' http://127.0.0.1:8787/")
  '';
in {
  hartzner-status-exporter = pkgs.runCommand "hartzner-status-exporter-tests" {} ''
    cp ${./exporter.py} exporter.py
    cp ${./test_exporter.py} test_exporter.py
    ${pkgs.python3}/bin/python3 -I test_exporter.py -v
    touch $out
  '';

  hartzner-status-filter = pkgs.runCommand "hartzner-status-filter-tests" {nativeBuildInputs = [pkgs.jq pkgs.bash];} ''
    bash ${./test-filter.sh} ${lib.escapeShellArg allowJson}
    touch $out
  '';

  hartzner-sites = pkgs.testers.runNixOSTest {
    name = "hartzner-sites";
    nodes = {
      exporter = {
        imports = [../homelab-n100-04/hartzner-status.nix];
        networking.interfaces.eth1.ipv4.addresses = [
          {
            address = hartzner.exporterAddress;
            prefixLength = 8;
          }
        ];
      };
      web = {
        imports = [
          ../homelab-n100-02/hartzner-status.nix
          ../homelab-n100-02/sites.nix
        ];
        networking.interfaces.eth1.ipv4.addresses = [
          {
            address = hartzner.fetcherAddress;
            prefixLength = 8;
          }
        ];
        users.users.nh = {
          isNormalUser = true;
          group = "users";
        };
        # The part of static-site.nix that sites.nix builds on (the rest is
        # the tunnel and its agenix secret).
        services.nginx = {
          enable = true;
          defaultListen = [
            {
              addr = "127.0.0.1";
              port = 8787;
            }
          ];
          virtualHosts."static-site" = {
            default = true;
            root = pkgs.writeTextDir "index.html" "old-site";
          };
        };
      };
    };
    inherit testScript;
  };
}
