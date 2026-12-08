{
  config,
  lib,
  pkgs,
  ...
}: let
  # Shared builder for repo-scoped self-hosted runners on wsl-t3.
  #
  # Why: CI on GitHub's hosted runners took 37 to 53 minutes per run and stops whenever the organisation's Actions
  # billing does. This machine has 24 cores, keeps Gradle's and Docker's caches between runs, and builds in about a
  # fifth of the time.
  #
  # The job runs as the module's dynamic user with ProtectHome, so it cannot read /home (and the private holdout kept
  # there); it reaches Docker for Testcontainers through the docker group.
  mkRunner = {
    name,
    repo,
    tokenFile,
    extraEnv ? [],
  }: let
    # On disk, kept between jobs and restarts: Gradle's caches and the tools mise installs. The work directory itself
    # stays the module's default under /run, cleaned on every start.
    cache = "/var/cache/github-runner-${name}";
  in {
    enable = true;
    url = "https://github.com/${repo}";
    inherit tokenFile;
    # Workflows target this runner with `runs-on: [self-hosted, wsl-t3]`.
    extraLabels = ["wsl-t3" name];
    replace = true;

    # The build brings its own tools through mise (Java, hk and the linters); these are what the workflow and mise
    # need around them.
    extraPackages = with pkgs; [
      bash
      docker
      git
      # ldd: mise-action uses it to tell glibc from musl.
      glibc.bin
      unzip
      gnutar
      gzip
      xz
      curl
      coreutils
      gnused
      gnugrep
      findutils
      which
    ];

    serviceOverrides = {
      SupplementaryGroups = ["docker"];
      CacheDirectory = ["github-runner-${name}"];
      # systemd mounts a dynamic user's cache directory noexec; mise's tools and Gradle's native libraries run from it.
      ExecPaths = ["/var/cache/private/github-runner-${name}"];
      Environment =
        [
          # Run JS actions on Node 24; the runner's node20 externals are missing (as on velomo-alpha).
          "FORCE_JAVASCRIPT_ACTIONS_TO_NODE24=true"
          # mise's downloaded tools are generic Linux binaries: run them through nix-ld, as in a login shell. A
          # service does not read /etc/set-environment, so the variables are set here.
          "NIX_LD=${config.environment.variables.NIX_LD}"
          "NIX_LD_LIBRARY_PATH=${config.environment.variables.NIX_LD_LIBRARY_PATH}"
          "GRADLE_USER_HOME=${cache}/gradle"
          # Tools that cache under ~/.cache (pkl for hk's config) would reach for /.cache, read-only here.
          "XDG_CACHE_HOME=${cache}/xdg"
          "MISE_DATA_DIR=${cache}/mise"
          "MISE_CACHE_DIR=${cache}/mise-cache"
          # Precompiled Node and Python through nix-ld, as nh's mise config has it, rather than compiling from source.
          "MISE_NODE_COMPILE=false"
          "MISE_PYTHON_COMPILE=false"
        ]
        ++ extraEnv;
    };
  };

  # A second Docker daemon for the second velomo-rebuild runner. The cutover rehearsal names its miniatures, images and
  # networks mini1- to mini3- on whichever Docker it reaches, so two velomo-rebuild builds on one daemon would remove each
  # other's containers mid-run. Each runner therefore gets a Docker of its own: names cannot clash, however the tests
  # name things.
  #
  # It leaves the host's firewall alone (--iptables=false): two daemons that both manage the DOCKER chains would rewrite
  # each other's rules and could drop the published ports of the host Docker's stacks. Published ports go through the
  # userland proxy instead, and the service adds the masquerade for its address ranges itself. Its ranges
  # (10.211/16 for the default bridge, 10.212/16 for compose networks) stay clear of the host Docker's 172.17-31 and
  # 192.168 pools and of WSL's 172.28.64/20.
  ci2 = {
    name = "docker-ci2";
    bridge = "docker-ci2";
    bridgeAddress = "10.211.0.1/16";
    bridgeRange = "10.211.0.0/16";
    pool = "10.212.0.0/16";
    socketDir = "/run/docker-ci2";
    dataRoot = "/var/lib/docker-ci2";
  };
  dockerPackage = config.virtualisation.docker.package;
in {
  # The registration token in tokenFile is consumed once on first registration; after that each runner persists its
  # own credentials under /var/lib/github-runner/<name>/ and the token can expire. To re-register from scratch
  # (e.g. after the state directory is wiped), generate a fresh token via:
  #   gh api -X POST /repos/Dealdodo/<repo>/actions/runners/registration-token --jq .token
  # then re-encrypt secrets/wsl-t3/<name>-runner-token.age.
  age.secrets."wsl-t3/velomo-rebuild-runner-token" = {
    file = ../../secrets/wsl-t3/velomo-rebuild-runner-token.age;
    # The runner module copies tokenFile in a root ExecStartPre ("+"), so root may own it.
    mode = "400";
  };

  age.secrets."wsl-t3/velomo-scraper-rebuild-runner-token" = {
    file = ../../secrets/wsl-t3/velomo-scraper-rebuild-runner-token.age;
    mode = "400";
  };

  age.secrets."wsl-t3/velomo-rebuild-2-runner-token" = {
    file = ../../secrets/wsl-t3/velomo-rebuild-2-runner-token.age;
    mode = "400";
  };

  systemd.services.${ci2.name} = {
    description = "Second Docker daemon, for the second velomo-rebuild runner";
    wantedBy = ["multi-user.target"];
    # dockerd started with a --bridge of its own deletes any interface named docker0 (seen on Docker 29.9.3), which is
    # the host Docker's default bridge. So at boot this daemon starts first and the host Docker then creates docker0;
    # when only this one restarts (a deploy), ExecStartPost puts docker0 back. Host-Docker containers on the default
    # bridge at that moment lose their network until restarted; the host's stacks use compose networks, not docker0.
    after = ["network.target"];
    before = ["docker.service"];
    path = [pkgs.iproute2 pkgs.iptables dockerPackage pkgs.systemd];
    serviceConfig = {
      Type = "notify";
      # The default bridge must exist before dockerd starts with --bridge; it keeps the host Docker's docker0 for itself.
      # Then the egress for its containers (image builds, the miniature's downloads): the masquerade --iptables=false
      # leaves out. Not networking.nat: that adds its rules through firewall.service, which is masked on this WSL host.
      ExecStartPre = pkgs.writeShellScript "${ci2.name}-bridge" ''
        ip link show ${ci2.bridge} >/dev/null 2>&1 || ip link add ${ci2.bridge} type bridge
        ip addr replace ${ci2.bridgeAddress} dev ${ci2.bridge}
        ip link set ${ci2.bridge} up
        for range in ${ci2.bridgeRange} ${ci2.pool}; do
          iptables -t nat -C POSTROUTING -s "$range" ! -d "$range" -j MASQUERADE 2>/dev/null \
            || iptables -t nat -A POSTROUTING -s "$range" ! -d "$range" -j MASQUERADE
        done
      '';
      ExecStartPost = pkgs.writeShellScript "${ci2.name}-restore-docker0" ''
        ip link show docker0 >/dev/null 2>&1 && exit 0
        # Nothing to restore while the host Docker is not running (at boot it starts after this one and creates docker0
        # itself). Asking its socket then would start it through docker.socket, and docker.service waits for this unit:
        # a deadlock that left the host Docker down after a reboot.
        systemctl is-active --quiet docker.service || exit 0
        # The host Docker's default network, from the host Docker itself.
        cidr=$(docker -H unix:///run/docker.sock network inspect bridge \
          -f '{{(index .IPAM.Config 0).Gateway}}/{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null) || exit 0
        address=''${cidr%%/*}/''${cidr##*/}
        ip link add docker0 type bridge
        ip addr add "$address" dev docker0
        ip link set docker0 up
      '';
      ExecStopPost = pkgs.writeShellScript "${ci2.name}-unmasquerade" ''
        for range in ${ci2.bridgeRange} ${ci2.pool}; do
          iptables -t nat -D POSTROUTING -s "$range" ! -d "$range" -j MASQUERADE 2>/dev/null || true
        done
      '';
      ExecStart = lib.concatStringsSep " " [
        "${dockerPackage}/bin/dockerd"
        "--host=unix://${ci2.socketDir}/docker.sock"
        "--group=docker"
        "--data-root=${ci2.dataRoot}"
        "--exec-root=${ci2.socketDir}/exec"
        "--pidfile=${ci2.socketDir}/docker.pid"
        "--bridge=${ci2.bridge}"
        "--iptables=false"
        "--ip6tables=false"
        "--ip-masq=false"
        "--default-address-pool=base=${ci2.pool},size=24"
        # As the host Docker (default.nix): Docker's own log files, not journald.
        "--log-driver=local"
      ];
      ExecReload = "${pkgs.procps}/bin/kill -s HUP $MAINPID";
      RuntimeDirectory = ci2.name;
      RuntimeDirectoryPreserve = "yes";
      Delegate = "yes";
      KillMode = "process";
      LimitNOFILE = 1048576;
      LimitNPROC = "infinity";
      LimitCORE = "infinity";
      TasksMax = "infinity";
      Restart = "on-failure";
    };
  };

  systemd.services.github-runner-velomo-rebuild-2 = {
    after = ["${ci2.name}.service"];
    requires = ["${ci2.name}.service"];
  };

  services.github-runners = {
    velomo-rebuild = mkRunner {
      name = "velomo-rebuild";
      repo = "Dealdodo/velomo-rebuild";
      tokenFile = config.age.secrets."wsl-t3/velomo-rebuild-runner-token".path;
    };

    # The second runner for velomo-rebuild: same labels, so builds and releases take whichever runner is free, with a
    # Docker of its own (see ci2 above). Its Gradle and mise caches are its own too, so its first builds run cold.
    velomo-rebuild-2 = mkRunner {
      name = "velomo-rebuild-2";
      repo = "Dealdodo/velomo-rebuild";
      tokenFile = config.age.secrets."wsl-t3/velomo-rebuild-2-runner-token".path;
      extraEnv = [
        "DOCKER_HOST=unix://${ci2.socketDir}/docker.sock"
        # Ryuk mounts the daemon's socket; Testcontainers would otherwise mount /var/run/docker.sock, the host Docker's.
        "TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE=${ci2.socketDir}/docker.sock"
      ];
    };

    velomo-scraper-rebuild = mkRunner {
      name = "velomo-scraper-rebuild";
      repo = "Dealdodo/velomo-scraper-rebuild";
      tokenFile = config.age.secrets."wsl-t3/velomo-scraper-rebuild-runner-token".path;
      extraEnv = [
        # Persist frontend npm ci cache on disk between jobs and restarts.
        "npm_config_cache=/var/cache/github-runner-velomo-scraper-rebuild/npm"
      ];
    };
  };
}
