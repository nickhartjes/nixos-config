{
  config,
  pkgs,
  lib,
  ...
}: let
  # doco-cd hardcodes /data internally (cmd/doco-cd/main.go: dataPath = "/data").
  # The path must exist on the host with the SAME name so that relative volume
  # paths in deployed compose files (e.g. ./beszel_data) resolve consistently
  # between doco-cd's container view and the docker daemon's host view.
  dataDir = "/data";
in {
  systemd.tmpfiles.rules = [
    "d ${dataDir} 0750 root root - -"
  ];

  # The /run/agenix bind mount below pins the generation dir the symlink
  # pointed to when the container started (/run/agenix.d/<N>). Each
  # activation makes a new generation and deletes the old one, so without a
  # restart doco-cd sees an empty dir and every deploy fails with "couldn't
  # find env file". Restart it after agenix has installed the new generation.
  # try-restart: no-op at boot (unit not running yet) and if it's stopped;
  # --no-block: don't wait on the container from inside activation.
  system.activationScripts.doco-cd-remount-agenix = {
    deps = ["agenix" "agenixChown"];
    text = ''
      if [ -d /run/systemd/system ]; then
        ${config.systemd.package}/bin/systemctl --no-block try-restart docker-doco-cd.service || true
      fi
    '';
  };

  virtualisation.oci-containers.backend = "docker";

  virtualisation.oci-containers.containers.doco-cd = {
    # Upgrading across v0.120 moves each repo to per-commit artifact dirs (/data/<host>/<repo>/artifacts/<sha>):
    # a compose file must not bind-mount writable data by relative path (see the scraper repo's beszel stack).
    image = "ghcr.io/kimdre/doco-cd:0.141.0";
    autoStart = true;
    extraOptions = ["--init"];

    # No host port exposure — running polling-only (GitHub can't reach a LAN
    # host for webhooks anyway). Healthcheck still runs inside the container.
    environment = {
      TZ = "Europe/Amsterdam";
      LOG_LEVEL = "info";
      GIT_ACCESS_TOKEN_FILE = "/run/doco/git-token";
      # Since v0.130 doco-cd sends the global token only to the hosts listed here, and refuses to start while a global
      # token is set without it. All https:// polls are on github.com.
      GIT_AUTH_DOMAINS = ''
        - domains: [github.com]
      '';
      # For git@github.com: polls. The token (a Dealdodo-scoped PAT) still serves the https:// ones. doco-cd picks the
      # method by URL and trusts the host key on first use (its own known_hosts in the container's tmp dir).
      SSH_PRIVATE_KEY_FILE = "/run/doco/ssh-key";
      # Point the docker SDK at the agenix-decrypted registry-auth config
      # so doco-cd can authenticate to zot (registry.velomo.nl + the
      # 127.0.0.1:5000 loopback) when pulling images. The docker SDK
      # reads `$DOCKER_CONFIG/config.json`.
      DOCKER_CONFIG = "/run/doco/docker";
      POLL_CONFIG = ''
        - url: https://github.com/Dealdodo/scraper.git
          reference: main
          interval: 180
        - url: https://github.com/Dealdodo/frontend.git
          reference: main
          interval: 180
        # The new catalog (catalog-rebuild change 11b): its .doco-cd.yaml deploys deploy/compose.yaml with the
        # release pinned in deploy/prod.env. Its migrations are the release workflow's, not doco-cd's.
        - url: https://github.com/Dealdodo/velomo-rebuild.git
          reference: main
          interval: 180
        # Vexelwall: its .doco-cd.yaml deploys two stacks, vexelwall-prod and vexelwall-dev, each with the image pinned
        # in deploy/prod.env / deploy/dev.env by the repo's deploy workflow. Cloned over SSH with the read-only deploy key
        # (velomo-alpha/doco-ssh-key): the git token is scoped to Dealdodo and can't read this personal repo.
        - url: git@github.com:nickhartjes/vexelwall.git
          reference: main
          interval: 180
      '';
    };

    volumes = [
      "/var/run/docker.sock:/var/run/docker.sock"
      "${dataDir}:${dataDir}"
      # Read-only mount of the agenix-decrypted PAT into a stable in-container path
      "${config.age.secrets."velomo-alpha/doco-git-token".path}:/run/doco/git-token:ro"
      # Read-only mount of the deploy key used for git@github.com: polls (nickhartjes/vexelwall)
      "${config.age.secrets."velomo-alpha/doco-ssh-key".path}:/run/doco/ssh-key:ro"
      # Docker registry auth (used by the docker SDK in doco-cd when
      # pulling private images from registry.velomo.nl / 127.0.0.1:5000).
      "${config.age.secrets."velomo-alpha/doco-docker-config.json".path}:/run/doco/docker/config.json:ro"
      # Expose all agenix-decrypted secrets to doco-cd so deployed compose
      # stacks can reference them via env_file: /run/agenix/<host>/<name>
      # without doco-cd needing to know about each one individually.
      # doco-cd runs as root in the container, so the 0400 root files are
      # readable here; deployed stacks only see what they mount explicitly.
      "/run/agenix:/run/agenix:ro"
      # The catalog cutover's override files (cutover.nix): each stack's
      # .doco-cd.yaml names /var/lib/velomo-cutover/override/<stack>.env as its
      # last env file, so the path must be the same inside the container.
      "/var/lib/velomo-cutover/override:/var/lib/velomo-cutover/override:ro"
    ];
  };
}
