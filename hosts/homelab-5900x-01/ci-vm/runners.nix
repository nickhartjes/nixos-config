{
  config,
  lib,
  pkgs,
  ...
}: let
  # Repo-scoped self-hosted GitHub Actions runners that need Docker, inside the CI VM.
  # default.nix holds the registration tokens and says how to make one.
  #
  # A job runs as the module's dynamic user. It reaches Docker for Testcontainers through
  # the docker group, so it can become root in this VM, and in no more than that.
  runners = {
    velomo-rebuild = "Dealdodo/velomo-rebuild";
    velomo-scraper-rebuild = "Dealdodo/velomo-scraper-rebuild";
    cresendo-bladmuziek = "nickhartjes/cresendo-bladmuziek";
    # Builds, smoke-tests and publishes the Docker image as well.
    vexelwall = "nickhartjes/vexelwall";
  };
  # What Playwright's downloaded Chromium links to, for nix-ld. On Ubuntu
  # `playwright install --with-deps` gets these from apt.
  chromiumLibs = with pkgs; [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    glib
    libdrm
    libgbm
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    pango
    systemd # libudev
  ];
  # default.nix passes the tokens in as system credentials, which a runner's unit does not
  # see; ci-runner-tokens copies them to files that it does. Only root reads them.
  tokenDir = "/run/ci-runner-tokens";
  tokenFile = name: "${tokenDir}/${name}";
  ready = lib.filterAttrs (name: _: builtins.elem name config.ci.runners) runners;

  mkRunner = name: repo: let
    # On disk, kept between jobs and restarts: Gradle's caches and the tools
    # mise installs. The work directory stays the module's default under /run,
    # cleaned on every start.
    cache = "/var/cache/github-runner-${name}";
  in {
    enable = true;
    # Not the WSL runner's name: with replace = true two runners sharing a name
    # take each other's registration, and WSL's must survive a boot into Windows.
    name = "homelab-5900x-01-${name}";
    url = "https://github.com/${repo}";
    tokenFile = tokenFile name;
    # The workflows target `runs-on: [self-hosted, wsl-t3]`; keeping that label
    # means they need no change.
    extraLabels = ["wsl-t3" "homelab-5900x-01" name];
    replace = true;

    # The build brings its own tools through mise (Java, hk and the linters);
    # these are what the workflow and mise need around them.
    extraPackages = with pkgs;
      [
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
      ]
      # The C compiler, linker and ar for Rust; rustup brings the rest.
      ++ lib.optionals (name == "vexelwall") [gcc binutils];

    serviceOverrides = {
      SupplementaryGroups = ["docker"];
      CacheDirectory = ["github-runner-${name}"];
      # systemd mounts a dynamic user's cache directory noexec; mise's tools
      # and Gradle's native libraries run from it.
      ExecPaths = ["/var/cache/private/github-runner-${name}"];
      # The module's 0066 would carry over into images built from the checkout, whose
      # server runs as another user and could not read its files.
      UMask =
        if name == "vexelwall"
        then "0022"
        else "0066";
      Environment =
        [
          # Run JS actions on Node 24; the runner's node20 externals are missing.
          "FORCE_JAVASCRIPT_ACTIONS_TO_NODE24=true"
          # mise's downloaded tools are generic Linux binaries: run them through
          # nix-ld (guest.nix), as in a login shell. A service does not read
          # /etc/set-environment, so the variables are set here.
          "NIX_LD=${config.environment.variables.NIX_LD}"
          "NIX_LD_LIBRARY_PATH=${config.environment.variables.NIX_LD_LIBRARY_PATH}${lib.optionalString (name == "cresendo-bladmuziek") ":${lib.makeLibraryPath chromiumLibs}"}"
          "GRADLE_USER_HOME=${cache}/gradle"
          # Tools that cache under ~/.cache would reach for /.cache, read-only here.
          "XDG_CACHE_HOME=${cache}/xdg"
          "MISE_DATA_DIR=${cache}/mise"
          "MISE_CACHE_DIR=${cache}/mise-cache"
          # Precompiled Node and Python through nix-ld, not compiled from source.
          "MISE_NODE_COMPILE=false"
          "MISE_PYTHON_COMPILE=false"
        ]
        # Persist the frontend's npm cache between jobs and restarts.
        ++ lib.optional (name == "velomo-scraper-rebuild") "npm_config_cache=${cache}/npm"
        # Rust's toolchain, crates and build output, kept on disk: the work directory is in
        # RAM and is cleaned on every start.
        ++ lib.optionals (name == "vexelwall") [
          "RUSTUP_HOME=${cache}/rustup"
          "CARGO_HOME=${cache}/cargo"
          "CARGO_TARGET_DIR=${cache}/target"
        ]
        # Playwright checks for its libraries with ldd, which does not know nix-ld.
        ++ lib.optional (name == "cresendo-bladmuziek") "PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS=1";
    };
  };

  # The cycling-hub runner for holdout-image, which needs Docker; the others are on the host
  # (../cycling-hub-runner.nix). GitHub matches labels as a subset, so any `fietshub` job
  # may land here as well.
  hub = "cycling-hub-docker";
  hubReady = builtins.elem hub config.ci.runners;
in {
  options.ci.runners = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [];
    description = "The runners that have a registration token.";
  };

  config = lib.mkMerge [
    {
      systemd.services.ci-runner-tokens = {
        description = "Registration tokens for the CI runners";
        requiredBy = map (name: "github-runner-${name}.service") config.ci.runners;
        before = map (name: "github-runner-${name}.service") config.ci.runners;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          LoadCredential = config.ci.runners;
        };
        script = ''
          install -d -m 700 ${tokenDir}
          for name in ${lib.escapeShellArgs config.ci.runners}; do
            install -m 400 "$CREDENTIALS_DIRECTORY/$name" "${tokenDir}/$name"
          done
        '';
      };

      services.github-runners = lib.mapAttrs mkRunner ready;

      # Playwright's Chromium drops its renderers' capabilities (capset) and, with its
      # namespace sandbox, chroots them; the module's deny list has both, so every new
      # page crashed ("Target crashed"). Entries after the deny list take these two off
      # it. Both only take power away from the calling process. As in cycling-hub-runner.nix.
      systemd.services.github-runner-cresendo-bladmuziek = lib.mkIf (ready ? cresendo-bladmuziek) {
        serviceConfig.SystemCallFilter = lib.mkAfter ["chroot" "capset"];
      };
    }

    {
      # When the VM runs out of memory the kernel kills the largest process, usually in
      # somebody's job. systemd's default (OOMPolicy=stop) then ends the whole runner, and
      # with Restart=no it stays away until someone starts it: velomo-rebuild on 2026-12-31,
      # cycling-hub-docker on 2027-01-01. Now only that job fails; a runner that is killed
      # itself comes back after half a minute.
      systemd.services = lib.genAttrs (map (name: "github-runner-${name}") config.ci.runners) (_: {
        serviceConfig = {
          OOMPolicy = "continue";
          Restart = lib.mkForce "on-failure";
          RestartSec = "30s";
        };
      });
    }

    (lib.mkIf hubReady {
      users.users.fietshub-ci = {
        isSystemUser = true;
        group = "fietshub-ci";
        description = "cycling-hub CI runner";
      };
      users.groups.fietshub-ci = {};

      services.github-runners.${hub} = import ../cycling-hub-runner-common.nix {
        inherit lib pkgs;
        name = hub;
        tokenFile = tokenFile hub;
        docker = true;
      };
      systemd.services."github-runner-${hub}".serviceConfig.SystemCallFilter = lib.mkAfter ["chroot" "capset"];
    })
  ];
}
