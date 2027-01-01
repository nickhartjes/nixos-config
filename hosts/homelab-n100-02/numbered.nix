{config, ...}: let
  # numbered (github.com/nickhartjes/numbered, docs/deploy.md): numbers every Strava
  # activity in its title. One container; its SQLite event log is /var/lib/numbered.
  #
  # Public as https://numbered.hartj.es through the homelab-n100-02 tunnel (opentofu
  # cloudflare/tunnels.tf: numbered.hartj.es -> http://127.0.0.1:8410), so the port is
  # published on loopback only.
  #
  # The Strava API app (client 5521, "Numbered") is shared with the Strava MCP sidecar
  # in rakazo: never regenerate its client secret.
  #
  # Upgrade: push a vX.Y.Z tag in the numbered repo (CI pushes the image to zot), bump
  # `version` here and deploy. Rollback: set the previous version and deploy.
  version = "0.3.0";
  port = 8410;
  # The image runs as distroless "nonroot".
  uid = 65532;
in {
  age.secrets = {
    "numbered/app.env" = {
      file = ../../secrets/homelab-n100-02/numbered.env.age;
      owner = "root";
      mode = "400";
    };
    "numbered/zot-pull-password" = {
      file = ../../secrets/homelab-n100-02/zot-pull-password.age;
      owner = "root";
      mode = "400";
    };
  };

  systemd.tmpfiles.rules = ["d /var/lib/numbered 0750 ${toString uid} ${toString uid} - -"];

  virtualisation.oci-containers.backend = "docker";
  virtualisation.oci-containers.containers.numbered = {
    image = "registry.velomo.nl/numbered/numbered:${version}";
    login = {
      registry = "registry.velomo.nl";
      username = "ci-pusher";
      passwordFile = config.age.secrets."numbered/zot-pull-password".path;
    };
    ports = ["127.0.0.1:${toString port}:8080"];
    volumes = ["/var/lib/numbered:/data"];
    environmentFiles = [config.age.secrets."numbered/app.env".path];
    extraOptions = [
      "--read-only"
      "--cap-drop=all"
      "--security-opt=no-new-privileges"
    ];
  };

  # A changed env file restarts the container (systemd only watches the unit file).
  systemd.services.docker-numbered.restartTriggers = [
    (builtins.hashFile "sha256" config.age.secrets."numbered/app.env".file)
  ];
}
