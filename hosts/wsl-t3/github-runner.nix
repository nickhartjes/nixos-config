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
          # Run JS actions on Node 24; the runner's node20 externals are missing (as on homelab-um773-01).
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
  # That Docker and the runner live in a network namespace of their own (ci2), joined to the host by a veth pair and
  # masqueraded out. Sharing the host's network did not work: two daemons pick host ports for published containers
  # independently from the same range and collided ("address already in use"), each managed the same iptables chains,
  # and a daemon with its own --bridge deleted the host Docker's docker0. In the namespace this Docker has its own ports,
  # firewall and docker0, and the runner reaches its containers on localhost as the first runner does.
  ci2 = {
    # Off at boot: two builds at once overloaded this machine (20 WSL CPUs, 48 GB; load ~70 and both builds' timeouts
    # failed on 8 Dec), so velomo-rebuild builds one at a time on the first runner. Everything stays defined; set this
    # to true (or `systemctl start github-runner-velomo-rebuild-2`) to run two again.
    autostart = false;
    name = "docker-ci2";
    netns = "ci2";
    # The veth pair: hostAddress on the host's end, nsAddress inside the namespace.
    hostIf = "ci2-host";
    nsIf = "ci2-ns";
    hostAddress = "10.213.0.1";
    nsAddress = "10.213.0.2";
    link = "10.213.0.0/30";
    socketDir = "/run/docker-ci2";
    dataRoot = "/var/lib/docker-ci2";
  };
  dockerPackage = config.virtualisation.docker.package;
  # In the namespace the host's resolver (systemd-resolved on 127.0.0.53) is out of reach; both services see this file
  # as /etc/resolv.conf instead: WSL's DNS proxy, on the host's loopback and so reachable over the veth, then public
  # resolvers. `ip netns exec ci2` uses the same file.
  nsResolvConf = "/etc/netns/${ci2.netns}/resolv.conf";
  inNetns = {
    NetworkNamespacePath = "/run/netns/${ci2.netns}";
    BindReadOnlyPaths = ["${nsResolvConf}:/etc/resolv.conf"];
  };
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

  environment.etc."netns/${ci2.netns}/resolv.conf".text = ''
    nameserver 10.255.255.254
    nameserver 1.1.1.1
    nameserver 9.9.9.9
  '';

  systemd.services."netns-${ci2.netns}" = {
    description = "Network namespace for the second velomo-rebuild runner and its Docker";
    wantedBy = lib.optional ci2.autostart "multi-user.target";
    after = ["network.target"];
    path = [pkgs.iproute2 pkgs.iptables];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "netns-${ci2.netns}-up" ''
        set -eu
        ip netns list | grep -qw ${ci2.netns} || ip netns add ${ci2.netns}
        if ! ip link show ${ci2.hostIf} >/dev/null 2>&1; then
          ip link add ${ci2.hostIf} type veth peer name ${ci2.nsIf}
          ip link set ${ci2.nsIf} netns ${ci2.netns}
        fi
        ip addr replace ${ci2.hostAddress}/30 dev ${ci2.hostIf}
        ip link set ${ci2.hostIf} up
        ip -n ${ci2.netns} link set lo up
        ip -n ${ci2.netns} addr replace ${ci2.nsAddress}/30 dev ${ci2.nsIf}
        ip -n ${ci2.netns} link set ${ci2.nsIf} up
        ip -n ${ci2.netns} route replace default via ${ci2.hostAddress}
        # Out to the world as the host. Not networking.nat: that adds its rules through firewall.service, which is
        # masked on this WSL host.
        iptables -t nat -C POSTROUTING -s ${ci2.link} ! -d ${ci2.link} -j MASQUERADE 2>/dev/null \
          || iptables -t nat -A POSTROUTING -s ${ci2.link} ! -d ${ci2.link} -j MASQUERADE
      '';
      ExecStop = pkgs.writeShellScript "netns-${ci2.netns}-down" ''
        iptables -t nat -D POSTROUTING -s ${ci2.link} ! -d ${ci2.link} -j MASQUERADE 2>/dev/null || true
        ip link del ${ci2.hostIf} 2>/dev/null || true
        ip netns del ${ci2.netns} 2>/dev/null || true
      '';
    };
  };

  systemd.services.${ci2.name} = {
    description = "Second Docker daemon, for the second velomo-rebuild runner";
    wantedBy = lib.optional ci2.autostart "multi-user.target";
    after = ["netns-${ci2.netns}.service"];
    bindsTo = ["netns-${ci2.netns}.service"];
    serviceConfig =
      inNetns
      // {
        Type = "notify";
        ExecStart = lib.concatStringsSep " " [
          "${dockerPackage}/bin/dockerd"
          "--host=unix://${ci2.socketDir}/docker.sock"
          "--group=docker"
          "--data-root=${ci2.dataRoot}"
          "--exec-root=${ci2.socketDir}/exec"
          "--pidfile=${ci2.socketDir}/docker.pid"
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

  # The runner in the same namespace, so the containers it publishes are on its localhost.
  systemd.services.github-runner-velomo-rebuild-2 = {
    wantedBy = lib.mkForce (lib.optional ci2.autostart "multi-user.target");
    after = ["${ci2.name}.service"];
    requires = ["${ci2.name}.service"];
    bindsTo = ["netns-${ci2.netns}.service"];
    serviceConfig = inNetns;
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
