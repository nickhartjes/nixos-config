{
  config,
  lib,
  pkgs,
  ...
}: let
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
  version = "0.7.0";
  port = 8410;
  # The image runs as distroless "nonroot".
  uid = 65532;
  # Metrics (numbered/deploy/observability/README.md): the container publishes them on
  # loopback only; a socat unit passes them to tailnet peers. Not published on the tailnet
  # address directly: Docker's DNAT bypasses the INPUT firewall, and binding the tailnet
  # IP would make the service wait for tailscaled.
  metricsPort = 9464;
  metricsLoopbackPort = 19464;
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
    ports = [
      "127.0.0.1:${toString port}:8080"
      "127.0.0.1:${toString metricsLoopbackPort}:9464"
    ];
    volumes = ["/var/lib/numbered:/data"];
    environmentFiles = [config.age.secrets."numbered/app.env".path];
    extraOptions = [
      "--read-only"
      "--cap-drop=all"
      "--security-opt=no-new-privileges"
      # It uses about 6 MiB and 3 pids; PoolTasks may start carrier threads under
      # blocking load, up to about 256, so these leave room and still stop a runaway.
      "--memory=256m"
      "--pids-limit=512"
    ];
    # Not secrets: here, not in numbered/app.env. The collector is Alloy on
    # homelab-n100-04 (Dealdodo/infra), plain HTTP over the tailnet.
    environment = {
      METRICS_PORT = "9464";
      OTEL_EXPORTER_OTLP_ENDPOINT = "http://100.87.171.44:4318";
      OTEL_SERVICE_NAME = "numbered";
      OTEL_RESOURCE_ATTRIBUTES = "deployment.environment=prod,host.name=homelab-n100-02";
    };
  };

  systemd.services.numbered-metrics-tailnet = {
    description = "numbered metrics on the tailnet";
    after = ["network-online.target" "docker-numbered.service"];
    wants = ["network-online.target"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.socat} -T 60 TCP4-LISTEN:${toString metricsPort},fork,reuseaddr,max-children=8,range=100.64.0.0/10 TCP4:127.0.0.1:${toString metricsLoopbackPort}";
      # Tailnet peers and the hop to the container (Docker's userland proxy on
      # localhost, or DNAT to the bridge).
      IPAddressDeny = "any";
      IPAddressAllow = ["localhost" "100.64.0.0/10" "172.17.0.0/16"];
      DynamicUser = true;
      Restart = "always";
      RestartSec = 5;
      CapabilityBoundingSet = "";
      NoNewPrivileges = true;
      PrivateDevices = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6"];
    };
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [metricsPort];

  # A changed env file restarts the container (systemd only watches the unit file).
  systemd.services.docker-numbered.restartTriggers = [
    (builtins.hashFile "sha256" config.age.secrets."numbered/app.env".file)
  ];
}
