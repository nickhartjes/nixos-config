# Tasks

## 1. Prerequisites outside the repo

- [ ] 1.1 Check memory headroom on homelab-n100-04 in Beszel (7-day peak). Verify that at least 2.5 GB is free at peak, or stop and decide on placement again
- [ ] 1.2 In UniFi, give homelab-n100-04's switch port native = current LAN, tagged = VLAN 30, and make sure VLAN 30 has IPv6 RA/SLAAC. Verify that a VLAN 30 client gets a global or ULA IPv6 address
- [ ] 1.3 Plug the Zigbee SLZB-06 into VLAN 30 over Ethernet/PoE, set it to Zigbee coordinator mode, note its firmware (Ember/Z-Stack), and add a DHCP reservation. Verify `nc -zv <ip> 6638` from a VLAN 30 client
- [ ] 1.4 Check which VLAN tado-bridge-x and the Google border router are on (UniFi client list). Verify both are on VLAN 30, or note which one has to move

## 2. VLAN 30 interface and firewall

- [x] 2.1 Add the `vlan30` netdev/network to `hosts/homelab-n100-04/configuration.nix` (D2: DHCPv4 without gateway/DNS, RA without default route, RIO accepted). Verify with `just deploy homelab-n100-04`: `ip -br addr show vlan30` shows an address and `ip route` / `ip -6 route` have no default via vlan30
- [ ] 2.2 Add the vlan30 firewall rules (D3) in a new `hosts/homelab-n100-04/home-assistant.nix`, imported from `default.nix`, with comments explaining each port. Verify that `nmap -sT -p- <vlan30-ip>` from a VLAN 30 client shows only 8123/tcp open (UDP is open on vlan30 by design, D3)
- [ ] 2.3 Add `home-assistant` to homelab-n100-04's roles in `hosts/registry.nix`. Verify that `nix flake check` passes

## 3. Home Assistant and remote access

- [ ] 3.1 Add the Home Assistant container (D1: pinned digest, host network, `/var/lib/home-assistant:/config`, TZ, `--memory=2g`) and the seeded `configuration.yaml` (D6). Verify on deploy: `http://<vlan30-ip>:8123` shows onboarding, and `configuration.yaml` isn't overwritten on a second deploy
- [x] 3.2 Onboard: create the owner user, enable TOTP for it, set the location/unit system. In Settings → System → Network, set the external/internal URLs and the HTTP server's reverse proxy (trusted proxies 127.0.0.1, ::1), IP ban and 5 login attempts, then confirm within 5 minutes (D6). Verify that logging out and back in asks for the TOTP code, and that `https://ha.hartj.es` no longer returns 400
- [x] 3.3 Create the remotely managed Cloudflare tunnel with `ha.hartj.es → http://127.0.0.1:8123`. Add `secrets/homelab-n100-04/ha-tunnel.env.age` (`TUNNEL_TOKEN=`, created by piping into `agenix -e` on stdin) to `secrets/secrets.nix` and `hosts/homelab-n100-04/secrets.nix`. Verify that `nix eval` of the secret path succeeds
- [ ] 3.4 Add the `ha-tunnel` systemd unit, gated on the secret existing (same shape as `site-tunnel`). Verify that `https://ha.hartj.es` loads over mobile data and the companion app connects
- [ ] 3.5 Add the Cloudflare WAF rule that blocks `ha.hartj.es` outside NL. Verify with a VPN exit outside NL that you get a Cloudflare block page, and from NL that the app still works
- [ ] 3.6 Verify the IP ban: 6 failed logins from one test client through the tunnel ban that client (`ip_bans.yaml` shows its real IP, not 127.0.0.1). Remove the ban afterwards

## 4. MQTT and Zigbee

- [ ] 4.1 Add `services.mosquitto` on 127.0.0.1:1883 with users `homeassistant` and `zigbee2mqtt`, with passwords from new agenix secrets. Verify that `mosquitto_sub` without credentials is refused and with credentials works
- [ ] 4.2 Add the Zigbee2MQTT container (D4: pinned, host network, `/var/lib/zigbee2mqtt:/app/data`, seeded config, `serial.port: tcp://…:6638`, adapter from 1.3, frontend on 127.0.0.1 only and reachable through tailscale0, `--memory=512m`). Verify that the Zigbee2MQTT log shows the coordinator started and the frontend opens over the tailnet only
- [ ] 4.3 Add the MQTT integration in Home Assistant and pair one Zigbee device. Verify that its entities appear in Home Assistant and survive `systemctl restart docker-zigbee2mqtt`

## 5. Matter and Thread

- [ ] 5.1 Add the Matter server container (pinned, host network, `/var/lib/matter-server:/data`, websocket on 127.0.0.1:5580, `--memory=512m`) and the Matter integration in Home Assistant pointing at `ws://127.0.0.1:5580/ws`. Verify that the integration loads without errors
- [ ] 5.2 Commission one Matter-over-Wi-Fi device. Verify that it's controllable and still responds after `reboot` of the host
- [ ] 5.3 Share a tado X device to Home Assistant from the tado app (multi-admin). Verify that `ip -6 route` on the host shows the tado Thread prefix via tado-bridge-x, and the device responds after a host reboot
- [ ] 5.4 Decide how the Thread SLZB-06 connects (D5: check SMLIGHT's network-RCP docs; USB by default) and note the outcome in `home-assistant.nix`. Verify that the stick enumerates (`ls -l /dev/serial/by-id/`) or answers on its RCP port
- [ ] 5.5 Add the OTBR container (pinned, host network, NET_ADMIN, `/dev/net/tun`, the device from 5.4, backbone vlan30, web/REST on 127.0.0.1 or tailscale0 only, `/var/lib/otbr`), plus the Thread and OTBR integrations in Home Assistant, and set Home Assistant's network as preferred. Verify that `wpan0` is up, Home Assistant's Thread panel shows the network as preferred, and the 2.2 port scan from VLAN 30 still shows nothing new
- [ ] 5.6 Commission one Matter-over-Thread device onto Home Assistant's network. Verify that it's controllable and survives a host reboot

## 6. Backups

- [ ] 6.1 Create the dedicated S3 bucket and a key scoped to put/list/get/delete objects in it, plus a healthchecks.io check (period 1 day, grace 2 h). Add `ha-backup-s3.env` and `ha-backup-healthcheck-url` to agenix. Verify that the secrets decrypt on the host (`ls -l /run/agenix/homelab-n100-04/`)
- [ ] 6.2 In Home Assistant, turn on automatic backups (daily 04:00, keep 7, encrypted). Save the emergency kit in the password manager. Verify that a backup appears in `/var/lib/home-assistant/backups/` the next morning, or right away with "Back up now"
- [ ] 6.3 Add `home-assistant-backup.service` + timer (D8 steps 1–5) and a Slack notify unit modelled on `pgbackrest-notify@`, with the Home Assistant data directories it covers listed in a comment. Verify with `systemctl start home-assistant-backup` that it succeeds, the bucket has `home-assistant/ha/` and `home-assistant/state/` objects, and healthchecks.io shows a ping
- [ ] 6.4 Verify the failure paths: with a wrong S3 key, the run fails and Slack gets a message; touching the newest backup back to 2 days ago makes the job fail on the freshness check. Restore both afterwards
- [ ] 6.5 Save an age identity that can decrypt the archive in the password manager next to the emergency kit. Verify by decrypting one archive with that identity alone (`age -d -i … | tar t`)
- [ ] 6.6 Write the restore runbook in `hosts/homelab-n100-04/HOME-ASSISTANT.md` (like homelab-um773-01's BACKUPS.md): fresh host → deploy → fetch from the bucket → decrypt the archive into `/var/lib/{zigbee2mqtt,matter-server,otbr}` → onboarding "Restore from backup" with the emergency kit. Verify by following it as written in 7.1

## 7. Integration checks

- [ ] 7.1 Restore drill: on a scratch instance (homelab-5900x-01 or a VM, Zigbee2MQTT pointed at no adapter), restore the latest backup and archive using only the runbook, the bucket and the password manager. Verify that users, integrations and automations are present and that Zigbee2MQTT's `coordinator_backup.json` and device database match production. Fix the runbook where it was wrong
- [ ] 7.2 Full reboot test of homelab-n100-04. Verify that within 5 minutes Home Assistant, the Zigbee device, the Wi-Fi and Thread Matter devices and the tado device all respond, and `https://ha.hartj.es` works

## Workflow follow-up

- Follow-up in Dealdodo/scraper: add an Alloy/Blackbox probe on `http://homelab-n100-04:8123/manifest.json` with an Alertmanager rule.
- Archive the change after review and once 7.1 and 7.2 pass.
