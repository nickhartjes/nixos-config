{
  config,
  lib,
  pkgs,
  ...
}: let
  # The staging deploy runner for nickhartjes/cycling-hub (Fietshub).
  #
  # The cycling-hub CI runners (cycling-hub-1 and cycling-hub-2, label fietshub) used to
  # run here too. They moved to homelab-5900x-01 (hosts/homelab-5900x-01/cycling-hub-runner.nix);
  # only the deploy runner stays, because the tailnet policy lets this host reach
  # tag:staging.
  #
  # Isolation. This box also runs Nod, n8n, Rakazo, Garage and PostgreSQL, much of it
  # on loopback, Docker's bridges and the tailnet. The runner lives in a network
  # namespace of its own (ci-fietshub-9), out to the internet only through a
  # masqueraded veth pair. mangle PREROUTING drops everything from the namespace to a
  # private, tailnet, link-local or multicast address before routing or Docker's DNAT
  # see it, with one exception: TCP 22 on homelab-n100-01's tailnet address. No IPv6 in
  # the namespace. The runner runs as the system user fietshub-deploy with ProtectHome,
  # not in the docker group: Docker here is root on this box.
  #
  # The deploy runner (cycling-hub-deploy, label fietshub-staging-deploy) runs only
  # cycling-hub's staging-deploy workflow: SSH to the staging server's forced deploy
  # command. A job-started hook fails every job but staging-deploy.yml on main (a
  # workflow_run, so always the default branch's file), so a pull request that names the
  # label runs nothing here, and the GitHub environment `staging` gives its secrets only
  # to main. The job-completed hook removes the key.
  #
  # The registration token is consumed on first registration; the runner then keeps its
  # own credentials under /var/lib/github-runner/cycling-hub-deploy/. To re-register
  # (after the state directory is wiped), make a fresh token with
  #   gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/registration-token --jq .token
  # and re-encrypt secrets/homelab-n100-02/cycling-hub-deploy-runner-token.age.
  name = "cycling-hub-deploy";
  stagingServer = {
    name = "homelab-n100-01";
    fqdn = "homelab-n100-01.barking-morpho.ts.net";
    address = "100.83.59.52";
  };
  # The namespace, on 10.214.9.0/30 (9 because the CI runners had 1 and 2).
  ns = {
    name = "ci-fietshub-9";
    hostIf = "ci-fh9-host";
    nsIf = "ci-fh9-ns";
    hostAddress = "10.214.9.1";
    nsAddress = "10.214.9.2";
    link = "10.214.9.0/30";
  };

  # Everything the namespace may not reach: the host's addresses, the LAN, Docker's
  # bridges, link-local, multicast and broadcast. The tailnet (100.64/10) is handled in
  # tailnetRules.
  denied = [
    "0.0.0.0/8"
    "10.0.0.0/8"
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

  # The deploy runner resolves the staging server's tailnet name without MagicDNS.
  deployHosts = pkgs.writeText "ci-fietshub-deploy-hosts" ''
    127.0.0.1 localhost
    ${stagingServer.address} ${stagingServer.name} ${stagingServer.fqdn}
  '';

  # The runner only runs a hook whose path ends in .sh, .ps1 or .js.
  # Fails the job, before any step runs, unless it is staging-deploy.yml on main.
  deployJobStarted = pkgs.writeShellScript "staging-deploy-job-started.sh" ''
    want=nickhartjes/cycling-hub/.github/workflows/staging-deploy.yml@refs/heads/main
    if [ "''${GITHUB_REPOSITORY:-}" = nickhartjes/cycling-hub ] &&
      [ "''${GITHUB_EVENT_NAME:-}" = workflow_run ] &&
      [ "''${GITHUB_REF:-}" = refs/heads/main ] &&
      [ "''${GITHUB_WORKFLOW_REF:-}" = "$want" ]; then
      exit 0
    fi
    echo "This runner only runs staging-deploy.yml for workflow_run on main." \
      "Got event=''${GITHUB_EVENT_NAME:-} ref=''${GITHUB_REF:-} workflow_ref=''${GITHUB_WORKFLOW_REF:-}" >&2
    exit 1
  '';
  deployJobCompleted = pkgs.writeShellScript "staging-deploy-job-completed.sh" ''
    rm -rf "$HOME/.ssh"
  '';

  iptables = "${pkgs.iptables}/bin/iptables";
  # The namespace may reach the tailnet only at the staging server's port 22.
  # Three drops instead of one accept, so the rules work in any order.
  tailnetRules = [
    "PREROUTING -t mangle -i ${ns.hostIf} -d 100.64.0.0/10 ! -p tcp -j DROP"
    "PREROUTING -t mangle -i ${ns.hostIf} -d 100.64.0.0/10 -p tcp ! --dport 22 -j DROP"
    "PREROUTING -t mangle -i ${ns.hostIf} -d 100.64.0.0/10 -m iprange ! --dst-range ${stagingServer.address}-${stagingServer.address} -j DROP"
  ];
  rules =
    map (d: "PREROUTING -t mangle -i ${ns.hostIf} -d ${d} -j DROP") denied
    ++ tailnetRules
    ++ [
      "POSTROUTING -t nat -s ${ns.link} ! -d ${ns.link} -j MASQUERADE"
      # components/nixos/virtualization/docker.nix drops new forwarded connections in
      # DOCKER-USER from anything but containers, loopback and the tailnet. The
      # namespace may forward: by this point mangle has already dropped every
      # destination that is not the public internet or the staging server's SSH.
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

  cache = "/var/cache/github-runner-${name}";
  user = "fietshub-deploy";
in {
  users.users.${user} = {
    isSystemUser = true;
    group = user;
    description = "cycling-hub staging deploy runner";
  };
  users.groups.${user} = {};

  age.secrets."homelab-n100-02/cycling-hub-deploy-runner-token" = {
    file = ../../secrets/homelab-n100-02/cycling-hub-deploy-runner-token.age;
    # The runner module copies tokenFile in a root ExecStartPre ("+"), so root may own it.
    mode = "400";
  };

  systemd.services."netns-${ns.name}" = {
    description = "Network namespace for cycling-hub runner ${name}: internet only";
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
  systemd.services."github-runner-${name}" = {
    after = ["netns-${ns.name}.service"];
    requires = ["netns-${ns.name}.service"];
    bindsTo = ["netns-${ns.name}.service"];
  };

  # Also on every firewall (re)load, after docker.nix rebuilds DOCKER-USER (mkAfter).
  # The rules match the interface by name, so they need not wait for it to exist.
  networking.firewall.extraCommands = lib.mkAfter (lib.concatMapStringsSep "\n" addRule rules);

  services.github-runners.${name} = {
    enable = true;
    url = "https://github.com/nickhartjes/cycling-hub";
    tokenFile = config.age.secrets."homelab-n100-02/cycling-hub-deploy-runner-token".path;
    # staging-deploy targets `runs-on: [fietshub-staging-deploy]`. No default labels, so a
    # job asking only for `self-hosted` never lands here.
    extraLabels = ["fietshub-staging-deploy"];
    noDefaultLabels = true;
    replace = true;
    # A fixed system user (above), not the module's DynamicUser: on this host the dynamic
    # user's directories came out owned by nobody and the runner could not set itself up.
    inherit user;
    group = user;
    # On disk, not the module's default under /run (RAM).
    workDir = "${cache}/work";

    # What the workflow steps need: checkout, install-nix-action (finds nix and skips
    # installing) and ssh to the staging server.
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
      openssh
    ];

    extraEnvironment = {
      ACTIONS_RUNNER_HOOK_JOB_STARTED = "${deployJobStarted}";
      ACTIONS_RUNNER_HOOK_JOB_COMPLETED = "${deployJobCompleted}";
    };

    serviceOverrides = {
      CacheDirectory = ["github-runner-${name}" "github-runner-${name}/work"];
      # The jobs run programs from the cache directory (the work tree).
      ExecPaths = [cache];
      RestrictNamespaces = "user pid net ipc uts mnt";
      NetworkNamespacePath = "/run/netns/${ns.name}";
      BindReadOnlyPaths = [
        "${resolvConf}:/etc/resolv.conf"
        "${deployHosts}:/etc/hosts"
      ];
      # Below Nod, n8n and Rakazo: deploys wait, the services don't.
      CPUWeight = 20;
      IOWeight = 20;
      Nice = 10;
      MemoryHigh = "512M";
      MemoryMax = "1G";
      Environment = [
        # Run JS actions on Node 24; the runner's node20 externals are missing (as on velomo-alpha).
        "FORCE_JAVASCRIPT_ACTIONS_TO_NODE24=true"
        "XDG_CACHE_HOME=${cache}/xdg"
      ];
    };
  };
}
