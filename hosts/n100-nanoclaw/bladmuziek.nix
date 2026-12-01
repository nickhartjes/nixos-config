{config, ...}: {
  # Bladmuziek server (github.com/nickhartjes/cresendo-bladmuziek, deploy/README.md):
  # API + website, PostgreSQL 19, Garage S3, nightly backup. The OMR worker runs on
  # wsl-t3 and reaches Postgres and S3 over Tailscale only.
  #
  # Public access goes through the existing site tunnel (static-site.nix): add the
  # public hostname below in the Cloudflare dashboard -> http://127.0.0.1:3000.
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
    # Read by the db-setup unit, which runs as postgres.
    "bladmuziek/db-password" = {
      file = ../../secrets/bladmuziek/db-password.age;
      owner = "postgres";
      mode = "400";
    };
  };

  services.bladmuziek.server = {
    enable = true;
    # ASSUMPTION: domain not confirmed yet. Change both lines together.
    publicUrl = "https://bladmuziek.hartj.es";
    mailFrom = "Bladmuziek <bladmuziek@hartj.es>";
    environmentFile = config.age.secrets."bladmuziek/api.env".path;
    s3.garageEnvironmentFile = config.age.secrets."bladmuziek/garage.env".path;
    database = {
      # onecli's Postgres container already binds 172.17.0.1:5432.
      port = 5433;
      workerPasswordFile = config.age.secrets."bladmuziek/db-password".path;
    };
    # The site tunnel carries this hostname too; no second tunnel.
    tunnel.tokenFile = null;
    # Same disk as Garage (this host has one NVMe): protects against mistakes, not
    # against losing the disk. Copy it off the machine (see deploy/README.md).
    backup.dir = "/var/backup/bladmuziek";
  };
}
