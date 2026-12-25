# Home Assistant on homelab-n100-04: operations and restore

Module: `home-assistant.nix`. Networking: `configuration.nix` (vlan30).
Design: `openspec/changes/add-home-assistant/design.md` (archived under
`openspec/changes/archive/` once done).

## What lives where

| Path on the host | What | Lost without a backup means |
|---|---|---|
| `/var/lib/home-assistant` | Home Assistant config, `.storage`, database, `backups/` | Rebuilding every integration, dashboard, automation |
| `/var/lib/zigbee2mqtt` | Zigbee network key, `coordinator_backup.json`, `database.db` | Re-pairing every Zigbee device |
| `/var/lib/matter-server` | Matter fabric credentials and node data | Re-commissioning every Matter device |

## Backups

- **Home Assistant** makes an encrypted backup every night at 04:00 and keeps
  7 locally (Settings → System → Backups). The encryption key is in the
  password manager as the *emergency kit*. Without it, the backups can't be
  opened.
- **`home-assistant-backup.service`** runs at 04:30. It fails if Home
  Assistant's newest backup is older than 26 hours. It copies the backups to
  `s3://$HA_BACKUP_BUCKET/home-assistant/ha/`, briefly stops Zigbee2MQTT and the
  Matter server, and writes the two state directories as an age-encrypted tar
  to `home-assistant/state/`. It deletes copies older than 30 days.
- The state archive is encrypted to nh's two framework-13 SSH keys, so this
  host can't read it. A third identity is in the password manager next to the
  emergency kit.
- Failures go to Slack. A missed run trips the healthchecks.io check (period
  1 day, grace 2 h).

Run one by hand: `sudo systemctl start home-assistant-backup && journalctl -u home-assistant-backup -e`.

## Restore onto a fresh host

1. Install the host and deploy it (`just install-homelab-n100-04`, then
   `just deploy homelab-n100-04`). The containers start empty.
2. Stop the stack:
   `sudo systemctl stop docker-home-assistant docker-zigbee2mqtt docker-matter-server`
3. Fetch the newest copies. On framework-13, with the env file's values for the
   `dst:` remote:
   ```sh
   agenix -d homelab-n100-04/ha-backup-s3.env.age > /tmp/ha-s3.env   # in secrets/
   set -a; . /tmp/ha-s3.env; set +a
   rclone lsl "dst:$HA_BACKUP_BUCKET/home-assistant/"
   rclone copy "dst:$HA_BACKUP_BUCKET/home-assistant/ha/<newest>.tar" .
   rclone copy "dst:$HA_BACKUP_BUCKET/home-assistant/state/<newest>.tar.age" .
   rm /tmp/ha-s3.env
   ```
4. Restore the radio and fabric state. Decrypt on framework-13 (the host can't)
   and unpack on the host:
   ```sh
   age -d -i ~/.ssh/id_ed25519 state-<date>.tar.age > state.tar
   scp state.tar homelab-n100-04:/tmp/
   ssh homelab-n100-04 'sudo rm -rf /var/lib/zigbee2mqtt /var/lib/matter-server &&
     sudo tar -C / -xf /tmp/state.tar && sudo chown -R 1000:1000 /var/lib/matter-server &&
     rm /tmp/state.tar'
   ```
   Then `rm state.tar` locally. It holds the Zigbee network key in plain text.
5. Restore Home Assistant. Start only Home Assistant
   (`sudo systemctl start docker-home-assistant`), open
   `http://homelab-n100-04:8123`, choose **Restore from backup** on the
   onboarding screen, upload `<newest>.tar`, and enter the emergency kit key.
6. Start the rest: `sudo systemctl start docker-zigbee2mqtt docker-matter-server`.
   Check that Zigbee2MQTT logs the same PAN ID and devices, that a Matter
   device responds, and that `https://ha.hartj.es` works.
7. Turn the automatic backup back on if the restore didn't keep it
   (Settings → System → Backups).

## Updating images

Make a manual backup first (Settings → System → Backups → Back up now). Then
bump the `images` digests in `home-assistant.nix`. To find a digest:
`skopeo inspect --raw docker://<image>:<tag> | sha256sum`. Deploy.
