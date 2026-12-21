{
  config,
  lib,
  pkgs,
  ...
}: let
  # Self-hosted GitHub Actions runners for nickhartjes/cycling-hub (Fietshub), moving
  # here from homelab-n100-02 (hosts/homelab-n100-02/github-runner.nix). The workflows
  # choose runners by label: `fietshub` for every job, plus `docker` for holdout-image.
  # The staging deploy runner (label fietshub-staging-deploy) stays on homelab-n100-02:
  # its tailnet exception belongs to that host.
  #
  # Isolation, as on homelab-n100-02. CI runs whatever is pushed to the repository, so
  # each runner lives in a network namespace of its own (ci-fietshub-N): its own loopback
  # (the tests start PostgreSQL, Mailpit and a web server there, some on fixed ports, so
  # two runners must not share one), and out to the internet only through a masqueraded
  # veth pair. mangle PREROUTING drops everything from the namespaces to a private,
  # tailnet, link-local or multicast address before routing or Docker's DNAT see it, so
  # the host's services, the LAN, Docker's containers and the tailnet are out of reach.
  # No IPv6 in the namespace. The runners run as the system user fietshub-ci with
  # ProtectHome.
  #
  # The exception is the Docker runner (cycling-hub-docker). holdout-image needs a
  # Docker daemon, and the docker group is root on this host, so a job on that runner
  # can take over the machine, namespace or not. GitHub matches labels as a subset, so
  # any `fietshub` job may land on it, not only holdout-image. Chosen knowingly, like
  # the velomo runners (github-runner.nix); the plan is to move the runners into VMs.
  #
  # The registration token is consumed on first registration; each runner then keeps
  # its own credentials under /var/lib/github-runner/<name>/. The runners are defined
  # only once the token file exists. Make a token (valid for one hour) with
  #   gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/registration-token --jq .token
  # and pipe it into `agenix -e homelab-5900x-01/cycling-hub-runner-token.age`.
  tokenFile = ../../secrets/homelab-5900x-01/cycling-hub-runner-token.age;
  secretName = "homelab-5900x-01/cycling-hub-runner-token";
  ready = builtins.pathExists tokenFile;

  dockerIndex = 4;
  runners = [1 2 3 dockerIndex];

  # One namespace per runner, on 10.214.<i>.0/30.
  nsFor = i: {
    name = "ci-fietshub-${toString i}";
    hostIf = "ci-fh${toString i}-host";
    nsIf = "ci-fh${toString i}-ns";
    hostAddress = "10.214.${toString i}.1";
    nsAddress = "10.214.${toString i}.2";
    link = "10.214.${toString i}.0/30";
  };

  # Everything the namespace may not reach: the host's addresses, the LAN, Docker's
  # bridges, the tailnet (100.64/10), link-local, multicast and broadcast.
  denied = [
    "0.0.0.0/8"
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.168.0.0/16"
    "224.0.0.0/4"
    "255.255.255.255/32"
  ];

  # The host's resolver is out of reach; public ones.
  resolvConf = pkgs.writeText "ci-fietshub-resolv.conf" ''
    nameserver 1.1.1.1
    nameserver 9.9.9.9
  '';

  iptables = "${pkgs.iptables}/bin/iptables";
  rulesFor = ns:
    map (d: "PREROUTING -t mangle -i ${ns.hostIf} -d ${d} -j DROP") denied
    ++ [
      "POSTROUTING -t nat -s ${ns.link} ! -d ${ns.link} -j MASQUERADE"
      # components/nixos/virtualization/docker.nix drops new forwarded connections in
      # DOCKER-USER from anything but containers, loopback and the tailnet. The
      # namespace may forward: by this point mangle has already dropped every
      # destination that is not the public internet.
      "DOCKER-USER -i ${ns.hostIf} -j RETURN"
      # Docker sets FORWARD's policy to DROP when it is the one that turns forwarding on.
      "FORWARD -i ${ns.hostIf} -j ACCEPT"
      "FORWARD -o ${ns.hostIf} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"
    ];
  addRule = r: let
    parts = lib.splitString " " r;
    chain = builtins.head parts;
    rest = lib.concatStringsSep " " (builtins.tail parts);
  in "${iptables} ${rest} -C ${chain} 2>/dev/null || ${iptables} ${rest} -I ${chain}";
  delRule = r: let
    parts = lib.splitString " " r;
    chain = builtins.head parts;
    rest = lib.concatStringsSep " " (builtins.tail parts);
  in "${iptables} ${rest} -D ${chain} 2>/dev/null || true";

  # The unit and state directory name; the name on GitHub carries the host as well,
  # because homelab-n100-02's runners are still registered as cycling-hub-<n>.
  runnerName = i:
    if i == dockerIndex
    then "cycling-hub-docker"
    else "cycling-hub-${toString i}";

  mkRunner = i: let
    name = runnerName i;
    ns = nsFor i;
    hasDocker = i == dockerIndex;
    cache = "/var/cache/github-runner-${name}";
  in {
    enable = true;
    name = "homelab-5900x-01-${name}";
    url = "https://github.com/nickhartjes/cycling-hub";
    tokenFile = config.age.secrets.${secretName}.path;
    extraLabels = ["homelab-5900x-01" "fietshub"] ++ lib.optional hasDocker "docker";
    replace = true;
    # A fixed system user, not the module's DynamicUser: on homelab-n100-02 the dynamic
    # user's directories came out owned by nobody and the runner could not set itself up.
    user = "fietshub-ci";
    group = "fietshub-ci";
    # On disk, not the module's default under /run (RAM): checkouts, node_modules and
    # the pnpm store.
    workDir = "${cache}/work";

    # What the workflow steps need around `nix develop`: checkout, the cache action
    # (tar with zstd) and install-nix-action, which finds nix and skips installing.
    extraPackages = with pkgs;
      [
        bash
        nix
        git
        gnutar
        gzip
        xz
        zstd
        curl
        coreutils
        gnused
        gnugrep
        findutils
        which
      ]
      ++ lib.optional hasDocker docker;

    serviceOverrides =
      {
        CacheDirectory = ["github-runner-${name}" "github-runner-${name}/work"];
        # The jobs run programs from the cache directory (node_modules, the work tree).
        ExecPaths = [cache];
        # Chrome's sandbox (Lighthouse) creates user, PID and network namespaces; the
        # module's RestrictNamespaces=yes made Chrome exit before Lighthouse could connect.
        RestrictNamespaces = "user pid net ipc uts mnt";
        NetworkNamespacePath = "/run/netns/${ns.name}";
        BindReadOnlyPaths = ["${resolvConf}:/etc/resolv.conf"];
        # Below the desktop session: CI waits, the person at the screen doesn't.
        CPUWeight = 20;
        IOWeight = 20;
        Nice = 10;
        MemoryHigh = "10G";
        MemoryMax = "12G";
        Environment = [
          # Run JS actions on Node 24; the runner's node20 externals are missing.
          "FORCE_JAVASCRIPT_ACTIONS_TO_NODE24=true"
          "XDG_CACHE_HOME=${cache}/xdg"
        ];
      }
      // lib.optionalAttrs hasDocker {SupplementaryGroups = ["docker"];};
  };

  mkNetns = i: let
    ns = nsFor i;
    rules = rulesFor ns;
  in {
    "netns-${ns.name}" = {
      description = "Network namespace for cycling-hub runner ${runnerName i}: internet only";
      wantedBy = ["multi-user.target"];
      after = ["network.target" "firewall.service" "docker.service"];
      path = [pkgs.iproute2 pkgs.procps];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "netns-${ns.name}-up" ''
          set -eu
          ip netns list | grep -qw ${ns.name} || ip netns add ${ns.name}
          if ! ip link show ${ns.hostIf} >/dev/null 2>&1; then
            ip link add ${ns.hostIf} type veth peer name ${ns.nsIf}
            ip link set ${ns.nsIf} netns ${ns.name}
          fi
          ip addr replace ${ns.hostAddress}/30 dev ${ns.hostIf}
          ip link set ${ns.hostIf} up
          ip netns exec ${ns.name} sysctl -q -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1
          ip -n ${ns.name} link set lo up
          ip -n ${ns.name} addr replace ${ns.nsAddress}/30 dev ${ns.nsIf}
          ip -n ${ns.name} link set ${ns.nsIf} up
          ip -n ${ns.name} route replace default via ${ns.hostAddress}
          ${lib.concatMapStringsSep "\n" addRule rules}
        '';
        ExecStop = pkgs.writeShellScript "netns-${ns.name}-down" ''
          ${lib.concatMapStringsSep "\n" delRule rules}
          ip link del ${ns.hostIf} 2>/dev/null || true
          ip netns del ${ns.name} 2>/dev/null || true
        '';
      };
    };
    "github-runner-${runnerName i}" = {
      after = ["netns-${ns.name}.service"];
      requires = ["netns-${ns.name}.service"];
      bindsTo = ["netns-${ns.name}.service"];
      # Chrome's namespace sandbox (Playwright, Lighthouse) chroots its renderers into an
      # empty directory and drops their capabilities; the module's deny list has chroot
      # and capset, so every new page crashed. Entries after the deny list take these two
      # off it. Both only take power away from the calling process.
      serviceConfig.SystemCallFilter = lib.mkAfter ["chroot" "capset"];
    };
  };
in
  lib.mkIf ready {
    users.users.fietshub-ci = {
      isSystemUser = true;
      group = "fietshub-ci";
      description = "cycling-hub CI runners";
    };
    users.groups.fietshub-ci = {};

    age.secrets.${secretName} = {
      file = tokenFile;
      # The runner module copies tokenFile in a root ExecStartPre ("+"), so root may own it.
      mode = "400";
    };

    systemd.services = lib.mkMerge (map mkNetns runners);

    # Also on every firewall (re)load, after docker.nix rebuilds DOCKER-USER (mkAfter).
    # The rules match the interface by name, so they need not wait for it to exist.
    networking.firewall.extraCommands = lib.mkAfter (lib.concatMapStringsSep "\n" addRule (lib.concatMap (i: rulesFor (nsFor i)) runners));

    services.github-runners = lib.listToAttrs (map (i: lib.nameValuePair (runnerName i) (mkRunner i)) runners);
  }
