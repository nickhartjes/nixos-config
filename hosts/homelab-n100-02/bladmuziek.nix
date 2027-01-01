{config, ...}: {
  # Bladmuziek server (github.com/nickhartjes/cresendo-bladmuziek, deploy/README.md):
  # API + website, PostgreSQL 19, Garage S3, nightly backup. The OMR worker runs on
  # wsl-t3 and reaches Postgres and S3 over Tailscale only.
  #
  # Public access goes through its own Cloudflare Tunnel (bladmuziek-n100, in the
  # hartj.es Cloudflare account; the site tunnel lives in another account). The
  # public hostname -> http://localhost:3000 is set in that dashboard.
  # The same tunnel also serves rakazo.hartj.es -> http://localhost:5173 (see
  # rakazo.nix), so stopping or rotating it takes Rakazo's public address down too.
  age.secrets = {
    "bladmuziek/api.env" = {
      file = ../../secrets/bladmuziek/api.env.age;
      owner = "root";
      mode = "400";
    };
    "bladmuziek/garage.env" = {
      file = ../../secrets/bladmuziek/garage.env.age;
      owner = "root";
      mode = "400";
    };
    "bladmuziek/tunnel.env" = {
      file = ../../secrets/bladmuziek/tunnel.env.age;
      owner = "root";
      mode = "400";
    };
    # Read by the db-setup unit, which runs as postgres.
    "bladmuziek/db-password" = {
      file = ../../secrets/bladmuziek/db-password.age;
      owner = "postgres";
      mode = "400";
    };
  };

  # systemd does not restart a unit when only its EnvironmentFile's contents
  # change, so tie the units to the encrypted files: a changed secret restarts them.
  systemd.services.bladmuziek-api.restartTriggers = [
    (builtins.hashFile "sha256" config.age.secrets."bladmuziek/api.env".file)
  ];
  systemd.services.bladmuziek-tunnel.restartTriggers = [
    (builtins.hashFile "sha256" config.age.secrets."bladmuziek/tunnel.env".file)
  ];

  services.bladmuziek.server = {
    enable = true;
    # Change both lines together.
    publicUrl = "https://bladmuziek.hartj.es";
    mailFrom = "Bladmuziek <bladmuziek@hartj.es>";
    environmentFile = config.age.secrets."bladmuziek/api.env".path;
    s3.garageEnvironmentFile = config.age.secrets."bladmuziek/garage.env".path;
    database = {
      # Not 5432: onecli's Postgres container bound 172.17.0.1:5432 when this was
      # set up (onecli is gone since 2026-12-25; the port stays so nothing moves).
      port = 5433;
      workerPasswordFile = config.age.secrets."bladmuziek/db-password".path;
    };
    tunnel.tokenFile = config.age.secrets."bladmuziek/tunnel.env".path;
    # Same disk as Garage (this host has one NVMe): protects against mistakes, not
    # against losing the disk. Copy it off the machine (see deploy/README.md).
    backup.dir = "/var/backup/bladmuziek";
    # Members get only the copy with the vereniging's name (KNMO/FEMU licence).
    # Switched on 2026-12-31 after stamp-backfill reported no pages without room.
    # Back: false.
    femuStamp.memberCopies = true;
  };
}
