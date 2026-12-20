{
  config,
  lib,
  pkgs,
  ...
}: let
  # Self-hosted GitHub Actions runners for nickhartjes/cycling-hub (Fietshub).
  #
  # Why: cycling-hub is private, and its CI (about 23 billed minutes per run, on every
  # pull request push and again on main) used up the account's Actions minutes. Every
  # job runs through `nix develop -c just …`, so a NixOS host runs them as they are.
  #
  # Isolation. This box also runs Nod, n8n, Rakazo, Garage and PostgreSQL, much of it
  # on loopback, Docker's bridges and the tailnet. CI runs whatever is pushed to the
  # repository, so each runner lives in a network namespace of its own (ci-fietshub-N):
  # its own loopback (the tests start PostgreSQL, Mailpit and a web server there, some
  # on fixed ports, so two runners must not share one), and out to the internet only
  # through a masqueraded veth pair. mangle PREROUTING
  # drops everything from the namespaces to a private, tailnet, link-local or multicast
  # address before routing or Docker's DNAT see it, so the host's services, the LAN,
  # Docker's containers and the tailnet are all out of reach. No IPv6 in the namespace.
  # The runners run as the system user fietshub-ci with ProtectHome, not in the docker
  # group: Docker here is root on this box. CI jobs that need Docker (holdout-image)
  # stay on GitHub's runners.
  #
  # The registration token is consumed on first registration; each runner then keeps
  # its own credentials under /var/lib/github-runner/<name>/. To re-register (after
  # the state directory is wiped), make a fresh token with
  #   gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/registration-token --jq .token
  # and re-encrypt secrets/homelab-n100-02/cycling-hub-runner-token.age.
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

  # The host's resolver (systemd-resolved on 127.0.0.53) is out of reach; public ones.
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

  mkRunner = i: let
    name = "cycling-hub-${toString i}";
    ns = nsFor i;
    cache = "/var/cache/github-runner-${name}";
  in {
    enable = true;
    url = "https://github.com/nickhartjes/cycling-hub";
    tokenFile = config.age.secrets."homelab-n100-02/cycling-hub-runner-token".path;
    # Workflows target these with `runs-on: [self-hosted, homelab-n100-02]`.
    extraLabels = ["homelab-n100-02" "fietshub"];
    replace = true;
    # A fixed system user (below), not the module's DynamicUser: on this host the dynamic
    # user's directories came out owned by nobody and the runner could not set itself up.
    user = "fietshub-ci";
    group = "fietshub-ci";
    # On disk, not the module's default under /run (RAM): checkouts, node_modules and
    # the pnpm store.
    workDir = "${cache}/work";

    # What the workflow steps need around `nix develop`: checkout, the cache action
    # (tar with zstd) and install-nix-action, which finds nix and skips installing.
    extraPackages = with pkgs; [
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
    ];

    serviceOverrides = {
      CacheDirectory = ["github-runner-${name}" "github-runner-${name}/work"];
      # The jobs run programs from the cache directory (node_modules, the work tree).
      ExecPaths = [cache];
      # Chrome's sandbox (Lighthouse) creates user, PID and network namespaces; the
      # module's RestrictNamespaces=yes made Chrome exit before Lighthouse could connect.
      # Namespaces made in here only narrow what a process sees; a new network
      # namespace starts with no network at all.
      RestrictNamespaces = "user pid net ipc uts mnt";
      NetworkNamespacePath = "/run/netns/${ns.name}";
      BindReadOnlyPaths = ["${resolvConf}:/etc/resolv.conf"];
      # Below Nod, n8n and Rakazo: CI waits, the services don't.
      CPUWeight = 20;
      IOWeight = 20;
      Nice = 10;
      MemoryHigh = "4G";
      MemoryMax = "5G";
      Environment = [
        # Run JS actions on Node 24; the runner's node20 externals are missing (as on velomo-alpha).
        "FORCE_JAVASCRIPT_ACTIONS_TO_NODE24=true"
        "XDG_CACHE_HOME=${cache}/xdg"
      ];
    };
  };

  runners = [1 2];

  mkNetns = i: let
    ns = nsFor i;
    rules = rulesFor ns;
  in {
    "netns-${ns.name}" = {
      description = "Network namespace for cycling-hub CI runner ${toString i}: internet only";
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
    "github-runner-cycling-hub-${toString i}" = {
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
in {
  users.users.fietshub-ci = {
    isSystemUser = true;
    group = "fietshub-ci";
    description = "cycling-hub CI runners";
  };
  users.groups.fietshub-ci = {};

  age.secrets."homelab-n100-02/cycling-hub-runner-token" = {
    file = ../../secrets/homelab-n100-02/cycling-hub-runner-token.age;
    # The runner module copies tokenFile in a root ExecStartPre ("+"), so root may own it.
    mode = "400";
  };

  systemd.services = lib.mkMerge (map mkNetns runners);

  # Also on every firewall (re)load, after docker.nix rebuilds DOCKER-USER (mkAfter).
  # The rules match the interface by name, so they need not wait for it to exist.
  networking.firewall.extraCommands = lib.mkAfter (lib.concatMapStringsSep "\n" addRule (lib.concatMap (i: rulesFor (nsFor i)) runners));

  services.github-runners = lib.listToAttrs (map (i: lib.nameValuePair "cycling-hub-${toString i}" (mkRunner i)) runners);
}
