{
  config,
  pkgs,
  ...
}: let
  dockerBin = "${config.virtualisation.docker.package}/bin/docker";
  rcloneImage = "rclone/rclone:1.76.1@sha256:62dae32d3bf7a5d665b6bdb184ae8a154f94a4ef3481de0172d9f25768166134";

  # Nightly off-box copies of what pgBackRest doesn't cover, into the same S3
  # bucket as the pgBackRest repositories (prefixes fider-backups/ and
  # product-images/):
  #   - Fider's database (frontend stack, fider-db): pg_dump -Fc, 30 days kept.
  #   - RustFS's product-images bucket: rclone copy, which adds and updates but
  #     never deletes, so a bucket wiped by mistake doesn't wipe the backup.
  # Not copied: RustFS's raw-pages bucket (crawl cache, re-crawlable, 50+ GB) and
  # Meilisearch (rebuilt from the database).
  #
  # Credentials come from the running containers, as in scraper's
  # infra/backup/backup.sh: BACKUP_S3_* from scraper-db, RUSTFS_* from
  # scraper-app. They go to rclone in a 0600 env file, never in argv.
  script = pkgs.writeShellScript "velomo-data-backup.sh" ''
    set -euo pipefail
    umask 077
    for c in scraper-db scraper-app scraper-rustfs fider-db; do
      if [ "$(${dockerBin} inspect -f '{{.State.Running}}' "$c")" != "true" ]; then
        echo "$c not running; data backup failed" >&2
        exit 1
      fi
    done

    env_file=$(mktemp)
    trap 'rm -f "$env_file"' EXIT
    get() { ${dockerBin} exec "$1" printenv "$2"; }
    bucket=$(get scraper-db BACKUP_S3_BUCKET)
    {
      echo "RCLONE_CONFIG_DST_TYPE=s3"
      echo "RCLONE_CONFIG_DST_PROVIDER=AWS"
      # The key may write objects but not create buckets.
      echo "RCLONE_CONFIG_DST_NO_CHECK_BUCKET=true"
      echo "RCLONE_CONFIG_DST_REGION=$(get scraper-db BACKUP_S3_REGION)"
      echo "RCLONE_CONFIG_DST_ENDPOINT=$(get scraper-db BACKUP_S3_ENDPOINT)"
      echo "RCLONE_CONFIG_DST_ACCESS_KEY_ID=$(get scraper-db BACKUP_S3_KEY)"
      echo "RCLONE_CONFIG_DST_SECRET_ACCESS_KEY=$(get scraper-db BACKUP_S3_KEY_SECRET)"
      echo "RCLONE_CONFIG_SRC_TYPE=s3"
      echo "RCLONE_CONFIG_SRC_PROVIDER=Other"
      echo "RCLONE_CONFIG_SRC_ENDPOINT=http://rustfs:9000"
      echo "RCLONE_CONFIG_SRC_FORCE_PATH_STYLE=true"
      echo "RCLONE_CONFIG_SRC_ACCESS_KEY_ID=$(get scraper-app RUSTFS_ACCESS_KEY)"
      echo "RCLONE_CONFIG_SRC_SECRET_ACCESS_KEY=$(get scraper-app RUSTFS_SECRET_KEY)"
    } > "$env_file"

    rclone() {
      ${dockerBin} run --rm -i --network scraper_default --env-file "$env_file" \
        --user 65534:65534 --read-only --tmpfs /tmp --cap-drop ALL \
        -e HOME=/tmp ${rcloneImage} "$@"
    }

    echo "--- Fider database"
    ${dockerBin} exec fider-db sh -c 'pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB"' |
      rclone rcat "dst:$bucket/fider-backups/fider-$(date -u +%Y-%m-%d).dump"
    rclone delete --min-age 30d "dst:$bucket/fider-backups/"
    rclone lsl "dst:$bucket/fider-backups/"

    echo "--- product-images"
    rclone copy --stats-one-line --stats 0 "src:product-images" "dst:$bucket/product-images/"
    rclone size "dst:$bucket/product-images/"
  '';
in {
  systemd.services.velomo-data-backup = {
    description = "Off-box copy of Fider's database and the product images (→ S3)";
    after = ["docker.service"];
    wants = ["docker.service"];
    # The pg-backup failure hook (services/pg-backup.nix): a Slack message.
    onFailure = ["pgbackrest-notify@%n.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = script;
      TimeoutStartSec = "2h";
    };
  };
  systemd.timers.velomo-data-backup = {
    description = "Nightly off-box copy of Fider's database and the product images";
    wantedBy = ["timers.target"];
    timerConfig = {
      # After the pgBackRest incrementals (02:00 and 02:30).
      OnCalendar = "03:15";
      Persistent = true;
      RandomizedDelaySec = "15m";
    };
  };
}
