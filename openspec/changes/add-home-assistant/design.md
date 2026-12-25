# Design

## Context

- homelab-n100-04 (N100, 12 GB) is the support host: doco-cd for the support
  stacks, observability (RustFS, Loki, Tempo, Mimir, Grafana, Alertmanager, Alloy),
  zot and the Beszel hub. It already has `alertmanager-slack-url` and
  `healthchecks-ping-url` in agenix.
- Networking today: systemd-networkd, DHCP on `en*` (enp1s0/enp2s0), nothing open
  except on tailscale0. `components/nixos/virtualization/docker.nix` drops new
  connections to Docker-published ports from anything but bridges, lo and
  tailscale0. Host-network containers aren't affected by that chain; they're
  governed by `nixos-fw` like native services.
- The house already has two Thread networks (UniFi's Matter tab): Google's (an
  Android device) and tado's OpenThread network (tado-bridge-x, tado-wst-x). Matter devices,
  tado among them, are already in use and work today. UniFi shows "0 devices"
  only because these are hidden Thread networks it can't look into. Home Assistant
  joins as an extra controller (multi-admin) and doesn't replace the existing
  ones or re-pair anything.
- Existing pattern to copy: `hosts/homelab-n100-02/static-site.nix` (remotely
  managed cloudflared, `TUNNEL_TOKEN` env file, hardened unit) and
  `hosts/homelab-um773-01/services/data-backup.nix` (rclone in a locked-down
  container, env file 0600, Slack on failure).

## Goals / Non-Goals

**Goals:**
- Everything that can be declared lives in Nix: containers, images pinned by digest,
  networking, firewall, tunnel, backup timer and secrets.
- Losing the host costs a reinstall and a restore, never a re-pair.

**Non-Goals:**
- Declaring Home Assistant's integrations, dashboards or automations in Nix. They
  stay UI-managed and are covered by the backup.
- Bluetooth, Z-Wave, ESPHome dashboards, add-on-style extras, HACS. Each can come
  later without changing this design.
- An Alloy/Blackbox probe on Home Assistant. Probes are defined in Dealdodo/scraper
  (infra/support), not here, so that's a follow-up there.
- Moving the existing tado or Google Thread devices onto Home Assistant's Thread network.

## Decisions

### D1. Containers for Home Assistant, Zigbee2MQTT, Matter server and OTBR; native Mosquitto
Home Assistant runs as `ghcr.io/home-assistant/home-assistant` through
`virtualisation.oci-containers` with `--network=host`. NixOS's `services.home-assistant`
needs every integration's Python dependencies declared in Nix, so adding an
integration from the UI fails until someone edits Nix. For Home Assistant that's
the wrong trade. Zigbee2MQTT, `python-matter-server` and OTBR are containers for
the same reason: they move fast and upstream ships the images. Mosquitto is stable
and has a good NixOS module, so it's native (`services.mosquitto`). Its password
file comes from agenix. All images are pinned `tag@sha256`, and an update is a
reviewed digest bump with a manual Home Assistant backup first.

*Alternatives:* the fully native NixOS modules (Home Assistant + Zigbee2MQTT): the
integration and dependency problem above. HAOS in a VM: the supervisor and add-ons
would duplicate what NixOS already does, and backups would go through HAOS's own path.

### D2. VLAN 30 as a tagged sub-interface, no default route
A `vlan30` netdev on the current uplink. The UniFi port profile becomes native =
current LAN, tagged = 30. DHCPv4 on vlan30 with `UseGateway=false`/`UseDNS=false`.
IPv6 RA accepted with `UseGateway=false`, but route information options (RIO) are
accepted with prefix length up to 64. That's how Linux learns the routes to Thread
networks behind tado's, Google's and our own border routers. Without it, Matter
over Thread commissions but then times out. networkd processes RA in userspace, so
Docker turning on IPv6 forwarding doesn't silence it.

*Alternative:* a second NIC (enp2s0) as an access port on VLAN 30. That avoids the
trunk but needs a second cable, and it changes the `en*` match to per-port names.
Kept as a fallback if the switch port can't be a trunk.

### D3. Firewall on vlan30: TCP 8123 and UDP only
`networking.firewall.interfaces.vlan30`: TCP 8123 (Home Assistant; Cast devices fetch
TTS/media from it, and device webhooks), and all UDP. The matter.js server docs
(`docs/os_requirements.md`) say not to filter Matter by UDP port: devices advertise
their ports over mDNS and the controller uses an ephemeral one. On this host UDP is
mDNS, SSDP, Matter and tailscaled's WireGuard, which authenticates every packet.
Nothing else is open on vlan30, TCP is where the support stacks live, and the
DOCKER-USER guard still drops vlan30 traffic to published ports. Mosquitto binds
to 127.0.0.1. The Matter server's websocket (5580) binds to 127.0.0.1. The
Zigbee2MQTT frontend (8080) is opened on tailscale0 only. UDP conntrack timeouts go
to 3700 s, so reports from battery devices every few minutes aren't dropped as
stale flows. IPv6 forwarding stays off, so RFC 4191 reachability probing keeps
Thread routes failing over between border routers. resolved answers no
mDNS/LLMNR on vlan30.

### D4. Zigbee2MQTT talks to the SLZB-06 over TCP
`serial.port: tcp://<slzb-zigbee>:6638`, `adapter: ember` (or `zstack`, matching the
coordinator firmware), with a DHCP reservation and a DNS name on VLAN 30. MQTT
discovery into Home Assistant. Zigbee2MQTT's config is seeded from Nix on first
start only, because Zigbee2MQTT writes device state back into its configuration.
Secrets (MQTT password, network key) go in a separate `secret.yaml`.

### D5. Thread: our own border router on USB, next to the existing ones
The Matter server reaches devices on tado's and Google's Thread networks through
their border routers, over the RIO routes from D2. Home Assistant's own network
runs on the second SLZB-06M over **USB**:
- **Firmware:** SMLIGHT's "Matter-over-Thread" (OpenThread RCP), radio mode
  "Thread to remote OTBR", 460800 baud, no hardware flow control.
- **Border router:** OTBR from `ghcr.io/ownbee/hass-otbr-docker`, which is Home
  Assistant's OTBR app with standalone start scripts. The official app only runs
  under the Supervisor, and the `openthread/otbr` image is the Ubuntu 18.04 CI
  image.

Consequences, accepted:
- **Privileged, host network.** OTBR creates `wpan0`, sets routes and manages its
  own ip6tables chains and ipsets in `FORWARD`. Its REST API on 8081 has no auth
  and the image hardcodes `--rest-listen-address ::`, so it is closed with a
  `raw`-table DROP on every interface but `lo`. A `nixos-fw` rule is not enough:
  Tailscale's `ts-input` chain accepts all of `tailscale0` before `nixos-fw` runs. The web UI and NAT64 are off.
- **`net.ipv6.conf.all.forwarding = 1`.** A border router has to forward between
  `wpan0` and `vlan30`. The kernel then skips RFC 4191 probing, so failover of
  routes to *other* border routers' networks (tado's) is slower. This reverses
  the earlier forwarding=0 choice.
- **The DOCKER-USER guard returns `wpan0` traffic to `FORWARD`,** so OTBR's chains
  decide even after a Docker restart puts DOCKER-USER first again.

In Home Assistant, the Thread network becomes the preferred one. Its credentials
are shared to Android (companion app → Sync Thread credentials), so new Matter
devices join it.

### D6. Home Assistant config: seeded once, HTTP settings in the UI
On first start, `configuration.yaml` is seeded (tmpfiles `C`, only if missing) with
`default_config:`, the usual includes, and `homeassistant: packages:
!include_dir_named nix` for any settings Nix may own later.

The reverse-proxy settings can't come from Nix. Since 2026.8 Home Assistant
configures the HTTP server in the UI only (Settings → System → Network → HTTP
server). An `http:` block in YAML is imported once as a pending change, which
reverts unless an admin confirms it within 5 minutes, and is ignored after that.
That's what happened on the first deploy. So these are set in the UI: reverse
proxy (X-Forwarded-For) on, trusted proxies `127.0.0.1` and `::1`, IP ban on,
login attempts 5. They live in `.storage` and come back with a Home Assistant
backup. `external_url: https://ha.hartj.es` and `internal_url:
http://<vlan30-ip>:8123` are set in the same Network page, so Cast devices fetch
media from an address they can reach.

*Alternative considered:* writing the setting into `.storage` from Nix. That's
undocumented internal state that Home Assistant rewrites, and it would fight the
confirmation mechanism. Rejected.

### D7. Remote access: remotely managed cloudflared, no Access
The same unit shape as `site-tunnel`. The token env file (`TUNNEL_TOKEN=`, not
`CLOUDFLARED_TUNNEL_TOKEN`) is in agenix, and the public hostname `ha.hartj.es` maps
to `http://127.0.0.1:8123` with WebSockets on (the default). Cloudflare Access is
left out: the companion app can't complete an Access login, and service tokens
can't be set in the app. Compensating controls: per-user TOTP, Home Assistant IP
bans (real client IP via X-Forwarded-For from cloudflared, trusted only from
loopback), and a WAF custom rule that blocks `ha.hartj.es` outside NL (and any
travel countries added by hand).

*Alternative:* Tailscale only. That's tighter, but it needs Tailscale on every
phone. Rejected on request; it's still a one-line change if the tunnel ends up as
more risk than it's worth.

### D8. Backups: Home Assistant's own backup + an age-encrypted state archive, rclone to a dedicated bucket
- Home Assistant automatic backup, set up in the UI (Settings → System → Backups):
  daily at 04:00, keep 7 locally, encrypted with the key Home Assistant generates.
  The emergency kit goes in the password manager, never in agenix: a key the host
  can decrypt doesn't protect against the host being compromised, and losing the
  host must not lose the key. It's the format onboarding's "Restore from backup"
  accepts, which is why it's preferred over copying `/config`.
- `home-assistant-backup.service` at 04:30 (timer `Persistent=true`,
  `RandomizedDelaySec=10m`):
  1. Fail if the newest `/var/lib/home-assistant/backups/*.tar` is older than 26 h.
  2. Briefly stop Zigbee2MQTT, Matter server and OTBR (seconds), tar their data
     dirs, start them again. That makes the archive consistent, and Zigbee2MQTT
     flushes its coordinator backup on stop.
  3. Encrypt the tar with `age` to the two framework-13 SSH public keys already
     listed in `secrets/secrets.nix`. The host has no key that can decrypt it.
  4. rclone (pinned image, `--read-only`, `--cap-drop ALL`, env file 0600 as in
     data-backup.nix) copies new Home Assistant backups and the archive to
     `s3://<bucket>/home-assistant/{ha,state}/`, then `delete --min-age 30d`.
  5. On success, ping a dedicated healthchecks.io check (period 1 day, grace 2 h).
     On failure, `OnFailure=` a Slack notify unit built like `pgbackrest-notify@`,
     using this host's `alertmanager-slack-url`.
- A dedicated bucket and key, not velomo's pgBackRest bucket: home data in the
  company's bucket would mix lifecycles and access. The key can put, list and
  delete objects in that bucket only.

## Risks / Trade-offs

- [The support host gets a leg on the untrusted IoT VLAN] → Only the D3 ports open
  on vlan30, nothing binds 0.0.0.0 without a firewall rule, verified with a port
  scan from a VLAN 30 client. If this still feels wrong, the clean fix is a
  dedicated box for Home Assistant. The design moves as-is, because it's one host
  module.
- [A public login page on the internet] → TOTP for every user, IP bans, WAF country
  block, and images updated promptly on security releases.
- [Matter over Thread fails silently without RIO routes] → An explicit verification
  task: `ip -6 route` shows the Thread prefixes via the border routers, and a
  tado X device responds after a host reboot.
- [Multiple Thread networks (tado, Google, ours)] → Accepted. Matter works across
  them as long as the border routers are on VLAN 30. Merging them is a non-goal.
- [Memory on a 12 GB host shared with Mimir/Loki/Tempo] → Check headroom in Beszel
  before deploying; set `--memory` limits per container (Home Assistant 2 GB, the
  others 512 MB).
- [The archive key lives only on framework-13 (two keys)] → Restore needs one of
  them. Back up an age identity in the password manager next to the Home Assistant
  emergency kit.
- [Stopping Zigbee2MQTT nightly] → It's a few seconds at 04:30, and Zigbee devices
  keep working on their own bindings in the meantime.

## Migration Plan

Fresh install, nothing to migrate. Roll out in phases, each one deployable and
reversible with `just deploy homelab-n100-04` from the previous commit:
1. VLAN 30 interface + firewall.
2. Home Assistant + tunnel.
3. Mosquitto + Zigbee2MQTT.
4. Matter server.
5. OTBR.
6. Backups + restore drill. The backup timer goes in with phase 2 and grows with
   each phase, so nothing runs unbacked.

Rollback for a phase: revert the module, deploy. State stays in
`/var/lib/{home-assistant,zigbee2mqtt,matter-server,otbr}`.

## Open Questions

- ISP IPv6 on VLAN 30 is optional: Matter uses link-local addresses and the Thread
  border routers announce their own ULA prefixes. The Matter devices already
  working show IPv6 isn't blocked on their network.
- Are tado-bridge-x and the Google border router on VLAN 30? If one is on another
  VLAN, its Thread devices won't be reachable until it moves.
- The S3 provider for the home bucket (Hetzner Object Storage, Backblaze B2, AWS).
  Any S3-compatible one works; only the env file changes.
- Which firmware the Zigbee SLZB-06 runs (EmberZNet vs Z-Stack), which sets the
  Zigbee2MQTT `adapter`.
