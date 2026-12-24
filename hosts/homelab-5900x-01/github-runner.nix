{
  config,
  lib,
  pkgs,
  ...
}: let
  # Repo-scoped self-hosted GitHub Actions runners, moved here from WSL on this
  # same PC (hosts/wsl-t3/github-runner.nix), which is down while NixOS runs.
  #
  # A job runs as the module's dynamic user with ProtectHome, so it cannot read
  # /home. It reaches Docker for Testcontainers through the docker group, and
  # the docker group is root on this host: a job can take over the machine that
  # also holds nh's desktop session. That was chosen knowingly; the plan is to
  # move the runners into VMs.
  #
  # A registration token is consumed on first registration; the runner then
  # keeps its own credentials under /var/lib/github-runner/<name>/. A runner is
  # defined only once its token file exists, so the host deploys before that.
  # Make a token (valid for one hour) with
  #   gh api -X POST /repos/<repo>/actions/runners/registration-token --jq .token
  # and pipe it into `agenix -e homelab-5900x-01/<name>-runner-token.age`.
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
  tokenFile = name: ../../secrets/homelab-5900x-01 + "/${name}-runner-token.age";
  secretName = name: "homelab-5900x-01/${name}-runner-token";
  ready = lib.filterAttrs (name: _: builtins.pathExists (tokenFile name)) runners;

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
    tokenFile = config.age.secrets.${secretName name}.path;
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
      # Below the desktop session: CI waits, the person at the screen doesn't.
      CPUWeight = 20;
      IOWeight = 20;
      Nice = 10;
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
          # nix-ld (hosts/common), as in a login shell. A service does not read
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
in {
  # Containers log to Docker's own files, not journald: journald rate-limits
  # docker.service as one source and dropped the PostgreSQL "ready" line that
  # Testcontainers waits for (see hosts/wsl-t3/default.nix).
  virtualisation.docker.logDriver = "local";

  age.secrets =
    lib.mapAttrs' (name: _:
      lib.nameValuePair (secretName name) {
        file = tokenFile name;
        # The runner module copies tokenFile in a root ExecStartPre ("+"), so root may own it.
        mode = "400";
      })
    ready;

  services.github-runners = lib.mapAttrs mkRunner ready;

  # Playwright's Chromium drops its renderers' capabilities (capset) and, with its
  # namespace sandbox, chroots them; the module's deny list has both, so every new
  # page crashed ("Target crashed"). Entries after the deny list take these two off
  # it. Both only take power away from the calling process. As in cycling-hub-runner.nix.
  systemd.services.github-runner-cresendo-bladmuziek = lib.mkIf (ready ? cresendo-bladmuziek) {
    serviceConfig.SystemCallFilter = lib.mkAfter ["chroot" "capset"];
  };
}
