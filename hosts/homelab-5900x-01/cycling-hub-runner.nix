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
  # The runner with Docker (cycling-hub-docker, for holdout-image) is in the CI VM
  # (ci-vm/runners.nix), because the docker group would be root on this host.
  #
  # The registration token is consumed on first registration; each runner then keeps
  # its own credentials under /var/lib/github-runner/<name>/. The runners are defined
  # only once the token file exists. Make a token (valid for one hour) with
  #   gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/registration-token --jq .token
  # and pipe it into `agenix -e homelab-5900x-01/cycling-hub-runner-token.age`.
  tokenFile = ../../secrets/homelab-5900x-01/cycling-hub-runner-token.age;
  secretName = "homelab-5900x-01/cycling-hub-runner-token";
  ready = builtins.pathExists tokenFile;

  runners = [1 2 3];

  # Three cores (six threads) of its own per runner, so that one runner's tests do not
  # slow down another's performance check. A thread and its sibling (n and n + 12) are one
  # core of the 5900X; no runner spans both halves of the L3 cache (cores 0-5 and 6-11).
  # Cores 9-11 are never used by these runners. Measured on 2026-12-28: a runner uses one
  # or two threads for most of a job, about five at its peak. The CI VM keeps off the first
  # runner's cores while that has a job (timed-jobs.nix); the desktop may use every core.
  #
  # The first runner takes the jobs that measure time, the other two the long ones. The
  # workflow picks them by label: `fietshub-timed` on cycling-hub-1, `fietshub-long` on
  # cycling-hub-2 and -3. Those two labels are set on GitHub, not here, because a change of
  # extraLabels registers a runner anew, which needs a new token. After a new registration:
  #   gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/<id>/labels -f 'labels[]=fietshub-timed'
  cpusFor = i: let
    first = (i - 1) * 3;
    range = from: "${toString from}-${toString (from + 2)}";
  in "${range first},${range (first + 12)}";

  # One namespace per runner, on 10.214.<i>.0/30.
  nsFor = i: {
    name = "ci-fietshub-${toString i}";
    hostIf = "ci-fh${toString i}-host";
    nsIf = "ci-fh${toString i}-ns";
    hostAddress = "10.214.${toString i}.1";
    nsAddress = "10.214.${toString i}.2";
    link = "10.214.${toString i}.0/30";
  };

  # The host's resolver is out of reach; public ones.
  resolvConf = pkgs.writeText "ci-fietshub-resolv.conf" ''
    nameserver 1.1.1.1
    nameserver 9.9.9.9
  '';

  net = import ./internet-only.nix {inherit lib pkgs;};
  inherit (net) addRule delRule;
  rulesFor = ns: net.rulesFor {inherit (ns) hostIf link;};

  # The unit and state directory name; the name on GitHub carries the host as well,
  # because homelab-n100-02's runners are still registered as cycling-hub-<n>.
  runnerName = i: "cycling-hub-${toString i}";

  mkRunner = i:
    lib.recursiveUpdate (import ./cycling-hub-runner-common.nix {
      inherit lib pkgs;
      name = runnerName i;
      tokenFile = config.age.secrets.${secretName}.path;
    }) {
      serviceOverrides = {
        NetworkNamespacePath = "/run/netns/${(nsFor i).name}";
        BindReadOnlyPaths = ["${resolvConf}:/etc/resolv.conf"];
        # Below the desktop session: CI waits, the person at the screen doesn't.
        CPUWeight = 20;
        IOWeight = 20;
        Nice = 10;
        AllowedCPUs = cpusFor i;
      };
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
