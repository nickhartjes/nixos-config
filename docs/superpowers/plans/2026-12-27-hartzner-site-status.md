# Hartzner: live status and sites on homelab-n100-02 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prepare (not deploy) the homelab side of the new nickhartjes.nl: a Beszel → `status.json` exporter on homelab-n100-04, its delivery to homelab-n100-02 over the tailnet, nginx vhosts for nickhartjes.nl and the Rondigo coming-soon page, and deploy recipes.

**Architecture:** The exporter is a Python (stdlib) oneshot on homelab-n100-04 that opens the Beszel hub's PocketBase SQLite file read-only, with no network, and writes an allowlisted `status.json`. A static-web-server on homelab-n100-04 serves only that file on tailscale0:9788, to homelab-n100-02's tailnet IP only. homelab-n100-02 **pulls** it every 2 minutes, re-validates and re-filters it with jq, and nginx serves it at `/status.json` from outside the rsynced site root. New nginx vhosts route by Host behind the existing localhost-only listener (127.0.0.1:8787).

**Tech Stack:** NixOS modules, Python 3 stdlib (`sqlite3`, `json`), jq, curl, static-web-server, nginx, NixOS VM tests, just.

**Spec:** `/tmp/claude-1001/-home-nh-projects-personal-nickhartjes-nl/9b3a4b88-a4d6-4de8-8b30-78989b38bb13/scratchpad/handoff/2026-12-27-nickhartjes-nl-redesign-design.md` ("Live status contract", "Hosting"); `~/projects/personal/cycling-hub/decisions/0016-rondigo-name-logo-colours.md`.

## Decisions (and why)

- **Read SQLite, not the Beszel API.** In Beszel 0.21.2 every system belongs to the admin user (no `users` in `infra/beszel/config.yml`), so an API reader needs either the admin password or changes in Dealdodo/scraper (`SHARE_ALL_SYSTEMS` or per-system users). A read-only file open with `PrivateNetwork=true` needs no credential at all and cannot send anything anywhere. Cost: coupling to Beszel's tables (`systems`, `system_stats`), which are the same PocketBase collections the API exposes; the image is pinned, and a schema change makes the exporter fail closed (old file stays, the site shows it stale).
- **Pull, not push.** The tailnet policy currently blocks n100-02 ↔ n100-04 both ways (checked: :22, :9100, :8090 all time out), so either direction needs one grant. Pull needs a grant to one port that serves already-public data and no credential anywhere; push would need an SSH key on n100-04 that can write to the internet-facing host plus a grant to n100-02:22. n100-02 also re-filters, so it never publishes more than the allowlist even if n100-04 were compromised.
- **Tunnel.** nickhartjes.nl and the rondigo zones live in the Cloudflare account that OpenTofu manages, where the `homelab-n100-02` tunnel (956756d8-…) already runs on this host (bladmuziek-tunnel.service). The site tunnel (`site-tunnel`) is in another account (bladmuziek.nix comment), so it cannot serve these zones. Routing: add ingress rules to the OpenTofu `homelab-n100-02` tunnel → `http://127.0.0.1:8787`. Nothing in this repo changes for that.
- **Rondigo language by host:** `rondigo.cc` serves the root page (language picker, canonical); `rondigo.nl` and `rondigo.be` `/` → 302 `/nl/`; `rondigo.de` `/` → 302 `/en/` (until German exists); `rondigo.eu` → 301 `https://rondigo.cc$request_uri`; `.app` not served. 302 because .de changes later.

## Global Constraints

- Hosts, exactly and in this order: `homelab-n100-02`, `homelab-um773-01`, `homelab-n100-03`, `homelab-n100-04`, `homelab-n100-01`. Never hz-cloud-01, homelab-5900x-01, wsl-t3, laptops.
- Contract: `{"version": 1, "lab": "hartzner", "generatedAt": ISO-8601 UTC "Z", "hosts": [{id, online, lastSeen, uptimeSeconds, cpuPercent, memPercent, cpu24h}]}`; any field but `id` may be null; `cpu24h` ≤ 24 hourly averages, oldest first.
- No new LAN or internet ports. nginx stays on 127.0.0.1:8787. Port 9788 only on tailscale0, only from 100.101.27.10 (homelab-n100-02).
- Credentials via agenix only (this design needs none).
- `/cv/*`: `X-Robots-Tag: noindex, nofollow`, `Referrer-Policy: no-referrer`; `/cv/`, `/cv` and wrong tokens 404; no autoindex. `/status.json`: `Cache-Control: no-cache`.
- Deploy builds with `npm run test:pii`, never `npm run build`.
- No `nixos-rebuild switch`, no deploy, no DNS/Cloudflare changes.

## Review Focus

- Beszel not running / DB absent or locked → exporter exits non-zero, leaves the previous file; never writes a half file. → `test_missing_db_raises_and_keeps_old_file`.
- A host that is down still has stale `info` numbers in Beszel → must publish `online: false` and null metrics, not old numbers as live. → `test_offline_host_has_no_metrics`.
- Beszel `info` grows fields (hostname, kernel, OS, filesystems) → none may leak. → `test_only_allowlisted_fields`.
- n100-04 serves something hostile (extra hosts, strings in numeric fields, HTML in timestamps, huge file) → n100-02 drops it. → jq filter check cases `hostile` and `bad-version`.
- `/cv/` reached with and without slash, wrong token, directory → 404, never 403 or a redirect to `http://…:8787`. → VM test assertions.

---

### Task 1: Exporter (homelab-n100-04)

**Files:**
- Create: `hosts/hartzner-status/hosts.nix` (shared constants), `hosts/hartzner-status/exporter.py`, `hosts/hartzner-status/test_exporter.py`, `hosts/homelab-n100-04/hartzner-status.nix`
- Modify: `hosts/homelab-n100-04/default.nix` (import), `flake.nix` (`checks`), create `hosts/hartzner-status/checks.nix`

**Interfaces:**
- Produces `hosts.nix`: `{ hosts = [ …five ids… ]; port = 9788; fetcherAddress = "100.101.27.10"; exporterAddress = "100.87.171.44"; }`.
- Produces `exporter.py`: `build_status(db_path: str, allow: list[str], now: datetime) -> dict` and CLI `exporter.py --db PATH --out PATH --host ID…` (atomic write: temp file in the same dir, `os.replace`, mode 0644).
- Produces `checks.nix`: `{pkgs}: { hartzner-status-exporter = …; hartzner-status-filter = …; hartzner-sites = …; }`, wired as `checks.x86_64-linux` in `flake.nix`.

Beszel 0.21.2 facts the code relies on: tables `systems(id, name, status, info, updated)` with `status ∈ {up, down, paused, pending}` and `info` JSON keys `u` (uptime s), `cpu`, `mp`; `system_stats(system, stats, type, created)` with `stats` JSON key `cpu`, `type='20m'` kept 24 h; timestamps stored as `YYYY-MM-DD HH:MM:SS.sssZ`. DB at `/var/lib/beszel/hub/data.db`.

Mapping: `online` = `status=='up'`, `false` for `down`, `null` otherwise or if absent; `lastSeen` = `updated` as `YYYY-MM-DDTHH:MM:SSZ`; metrics only when online, rounded (uptime int, percents 1 decimal); `cpu24h` = mean of 20m `cpu` per UTC hour over the last 24 h, oldest first, last 24 buckets, 1 decimal. A host missing from the DB → `{"id": h, "online": null, …all null, "cpu24h": []}`.

- [ ] **Step 1: Write `test_exporter.py`** (unittest; builds a fixture DB with the subset schema) with: `test_shape` (version 1, lab, generatedAt format, host ids == allowlist order), `test_only_allowlisted_hosts` (hz-cloud-01 / homelab-5900x-01 rows absent), `test_only_allowlisted_fields` (info carries `h`,`k`,`m`,`os`,`efs`; each host's keys == the seven contract keys), `test_online_metrics` (u=3542400, cpu=7.14, mp=38.25 → 3542400, 7.1, 38.2), `test_offline_host_has_no_metrics`, `test_missing_host_is_unknown`, `test_cpu24h_hourly_oldest_first` (three 20m rows in one hour averaged; rows older than 24 h and type 10m ignored), `test_bad_info_json_is_null`, `test_missing_db_raises_and_keeps_old_file`, `test_cli_writes_atomically_0644`.
- [ ] **Step 2:** `python3 -m unittest hosts/hartzner-status/test_exporter.py` → fails (no module).
- [ ] **Step 3:** Implement `exporter.py`; open with `sqlite3.connect(f"file:{db}?mode=ro", uri=True)`.
- [ ] **Step 4:** Tests pass; also check the read-only open of a live WAL DB on a read-only mount (`unshare -rm` + `mount -o remount,ro,bind`) while a writer holds it.
- [ ] **Step 5:** `hosts/homelab-n100-04/hartzner-status.nix`: `systemd.services.hartzner-status-export` (oneshot, root with `CapabilityBoundingSet=""`, `PrivateNetwork`, `IPAddressDeny=any`, `ProtectSystem=strict`, `StateDirectory=hartzner-status`, writes `/var/lib/hartzner-status/public/status.json`), timer `OnBootSec=1min`, `OnUnitActiveSec=2min`; `services.static-web-server` root `/var/lib/hartzner-status/public` on `[::]:9788`, no directory listing; firewall `iptables -I nixos-fw -i tailscale0 -s 100.101.27.10 -p tcp --dport 9788 -j nixos-fw-accept` (not `allowedTCPPorts`).
- [ ] **Step 6:** `nix build .#checks.x86_64-linux.hartzner-status-exporter` and `.#nixosConfigurations.homelab-n100-04.config.system.build.toplevel` pass. Commit.

### Task 2: Fetch on homelab-n100-02

**Files:** Create `hosts/hartzner-status/filter.jq`, `hosts/hartzner-status/filter-cases/*.json`, `hosts/homelab-n100-02/hartzner-status.nix`; modify `hosts/homelab-n100-02/default.nix`, `checks.nix`.

**Interfaces:** Consumes `hosts.nix`. Produces `/var/lib/hartzner-status/status.json` (user `hartzner-status`, dir 0755, file 0644), read by Task 3's nginx.

- [ ] **Step 1:** Filter cases (input → expected): `good` (passes unchanged), `hostile` (extra host dropped, extra keys dropped, string cpuPercent → null, `lastSeen: "<script>"` → null, cpu24h with strings filtered and capped at 24), `bad-version` (jq exits non-zero). Check `hartzner-status-filter` runs `jq --argjson allow … -f filter.jq` over each.
- [ ] **Step 2:** Check fails (no filter). **Step 3:** write `filter.jq`. **Step 4:** check passes.
- [ ] **Step 5:** Service `hartzner-status-fetch`: `curl --fail --silent --max-time 10 --max-filesize 65536 http://100.87.171.44:9788/status.json`, filter, write temp, `mv` into place; failure leaves the old file. `IPAddressAllow=100.87.171.44`, `IPAddressDeny=any`, static user, hardening. Timer every 2 min.
- [ ] **Step 6:** Build homelab-n100-02 toplevel. Commit.

### Task 3: nginx sites on homelab-n100-02

**Files:** Create `hosts/homelab-n100-02/sites.nix`; modify `static-site.nix` (import + tmpfiles); VM test in `checks.nix`.

**Interfaces:** Roots `/var/www/nickhartjes.nl`, `/var/www/rondigo.cc` (nh:users 0755). `/status.json` → alias `/var/lib/hartzner-status/status.json`.

Vhosts: `nickhartjes.nl` (try_files `$uri $uri/index.html $uri.html =404`, `error_page 404 /404.html`, `/_astro/` immutable, `/cv/` rules, `= /status.json` no-cache); `www.nickhartjes.nl` → 301 apex; `rondigo.cc`, `rondigo.nl`, `rondigo.be`, `rondigo.de`, `rondigo.eu` as in Decisions. Existing `static-site` stays the default server, unchanged. `absolute_redirect off` everywhere. Headers on every response (`always`): `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin` (cv: `no-referrer`), `X-Frame-Options: DENY`, `Permissions-Policy: camera=(), microphone=(), geolocation=(), browsing-topics=()`, `Cross-Origin-Opener-Policy: same-origin`, `Strict-Transport-Security: max-age=31536000`, a CSP per site, `Server-Timing: nginx;dur=<ms>` from `$request_time` via a `map` (seconds.millis → integer ms).

- [ ] **Step 1:** VM test `hartzner-sites` (one node: nginx defaults from static-site + `sites.nix`, fixture files): asserts `/cv/<tok>/` 200 with both cv headers; `/cv/`, `/cv`, `/cv/wrong/`, `/cv/wrong` 404; `/status.json` 200 + `Cache-Control: no-cache` + JSON; `Server-Timing` matches `^nginx;dur=\d+$`; `X-Content-Type-Options` on a 404; www → 301 `https://nickhartjes.nl/x`; `rondigo.nl /` → 302 `/nl/`; `rondigo.de /` → 302 `/en/`; `rondigo.eu /a?b` → 301 `https://rondigo.cc/a?b`; `rondigo.cc /` 200 root page; unknown Host → old static-site.
- [ ] **Step 2:** Test fails. **Step 3:** write `sites.nix`. **Step 4:** test passes.
- [ ] **Step 5:** Build homelab-n100-02. Commit.

### Task 4: Deploy recipes

**Files:** Modify `justfile`.

- [ ] `deploy-nickhartjes-nl SITE="~/projects/personal/nickhartjes.nl"`: refuse a dirty tree unless `ALLOW_DIRTY=1`; `npm ci` if no `node_modules`; `npm run test:pii`; refuse if `dist/status.json` or `dist/index.html` missing/present wrongly; `rsync -az --delete --chmod=D755,F644 dist/ homelab-n100-02:/var/www/nickhartjes.nl/`.
- [ ] `deploy-rondigo-coming-soon SRC="~/projects/personal/cycling-hub/deploy/rondigo-coming-soon"`: run its `check.py` if present; rsync to `/var/www/rondigo.cc/` excluding `check.py`, `README.md`, `*.example`, `og.html`, `__pycache__`.
- [ ] `just --list` parses; `just --dry-run` shows the commands. Commit.

### Task 5: Verify and PR

- [ ] `nix flake check` (or, if other hosts fail for unrelated reasons, the three checks + both toplevels), `alejandra --check`.
- [ ] PR against main listing (a) tunnel ingress, (b) DNS, (c) GitHub Pages, (d) agenix secrets (none), plus the tailnet grant and cutover order.
