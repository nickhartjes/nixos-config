# The CI VM: a NixOS guest (microvm.nix, QEMU/KVM) for the GitHub runners that need Docker.
#
# Docker access is root on the machine the daemon runs on. In here that machine is the
# guest: a job that takes it over holds the VM, not the desktop. It still reaches the other
# runners in the VM, so the jobs in here are not isolated from each other.
#
# What the guest gets from the host:
#   - its own Nix store on a read-only disk image, not the host's /nix/store;
#   - the runners' registration tokens, as systemd credentials;
#   - the public internet through a tap interface, and nothing else (internet-only.nix):
#     not the host, the LAN, the tailnet or the host's Docker containers.
#
# The guest's disk is /var/lib/microvms/ci-docker/var.img (sparse): the runners'
# registrations and caches, and Docker's data. Losing it means new registration tokens.
#
# A deploy that changes the guest restarts the VM and kills the jobs running in it.
#
# From this host: `ssh nh@10.215.0.2`. Console: `journalctl -u microvm@ci-docker`.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  vm = "ci-docker";
  hostIf = "ci-vm";
  hostAddress = "10.215.0.1";
  guestAddress = "10.215.0.2";
  link = "10.215.0.0/30";
  mac = "02:00:00:c1:00:02";

  net = import ../internet-only.nix {inherit lib pkgs;};
  rules =
    net.rulesFor {inherit hostIf link;}
    ++ [
      "PREROUTING -t mangle -i ${hostIf} ! -s ${guestAddress} -j DROP"
      # Replies to connections the host opened (SSH into the guest). Last, so tried first.
      "PREROUTING -t mangle -i ${hostIf} -s ${guestAddress} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"
    ];
  # The guest has no IPv6 address, but root in it could use a link-local one.
  ip6tables = "${pkgs.iptables}/bin/ip6tables";
  dropIPv6 = "PREROUTING -i ${hostIf} -j DROP";
  addRules = ''
    ${lib.concatMapStringsSep "\n" net.addRule rules}
    ${ip6tables} -t mangle -C ${dropIPv6} 2>/dev/null || ${ip6tables} -t mangle -I ${dropIPv6}
  '';

  # Runner name -> the file with its registration token. A runner is defined only once its
  # token file exists, so the host deploys before that. A token is valid for one hour and is
  # consumed on first registration; the runner then keeps its own credentials on the
  # guest's disk. Make one with
  #   gh api -X POST /repos/<repo>/actions/runners/registration-token --jq .token
  # and pipe it into `agenix -e homelab-5900x-01/<name>-runner-token.age`.
  tokenNames =
    builtins.filter
    (name: builtins.pathExists (../../../secrets/homelab-5900x-01 + "/${name}-runner-token.age"))
    ["velomo-rebuild" "velomo-scraper-rebuild" "cresendo-bladmuziek" "vexelwall" "cycling-hub-docker"];
  secretName = name: "homelab-5900x-01/${name}-runner-token";
in {
  imports = [inputs.microvm.nixosModules.host];

  age.secrets = lib.listToAttrs (map (name:
      lib.nameValuePair (secretName name) {
        file = ../../../secrets/homelab-5900x-01 + "/${name}-runner-token.age";
        # QEMU runs as this user and passes the file on.
        owner = "microvm";
        mode = "400";
      })
    tokenNames);

  microvm = {
    host.installCommand = false;
    vms.${vm}.config = {
      imports = [./guest.nix ./runners.nix];
      ci.runners = tokenNames;
      users.users.nh.openssh.authorizedKeys = {inherit (config.users.users.nh.openssh.authorizedKeys) keys;};

      microvm = {
        hypervisor = "qemu";
        # One per thread it may use (AllowedCPUs below). velomo-rebuild runs one test JVM per
        # six, and 16 (two JVMs) made its build three times as long; this leaves it three.
        vcpu = 18;
        # Shared with the desktop: the guest hands back what it does not use (balloon).
        mem = 28 * 1024;
        balloon = true;
        interfaces = [
          {
            type = "tap";
            id = hostIf;
            inherit mac;
          }
        ];
        volumes = [
          {
            image = "var.img";
            label = "ci-var";
            mountPoint = "/var";
            size = 250 * 1024;
          }
          # What jobs build or fetch with Nix. Made anew on every start (preStart).
          {
            image = "nix-overlay.img";
            label = "ci-nix";
            mountPoint = "/nix/.rw-store";
            size = 80 * 1024;
          }
        ];
        writableStoreOverlay = "/nix/.rw-store";
        # The Nix database is on the guest's tmpfs root and would not know the paths an
        # earlier run left in the overlay.
        preStart = "${pkgs.coreutils}/bin/rm -f nix-overlay.img";
        # QEMU allows 28 characters for the name, so the bare runner name.
        credentialFiles = lib.listToAttrs (map (name:
            lib.nameValuePair name config.age.secrets.${secretName name}.path)
          tokenNames);
      };

      systemd.network.networks."10-ci" = {
        matchConfig.MACAddress = mac;
        address = ["${guestAddress}/30"];
        gateway = [hostAddress];
        # The host's resolver is out of reach; public ones.
        dns = ["1.1.1.1" "9.9.9.9"];
        networkConfig.LinkLocalAddressing = "no";
        networkConfig.IPv6AcceptRA = false;
      };
    };
  };

  # Merging identical memory pages between the guest and the host lets one measure what
  # the other holds.
  hardware.ksm.enable = false;

  networking.networkmanager.unmanaged = ["interface-name:${hostIf}"];
  boot.kernel.sysctl."net.ipv4.ip_forward" = lib.mkDefault 1;

  # The VM requires this unit, so it does not start without its rules.
  systemd.services."microvm-tap-interfaces@${vm}" = {
    after = ["firewall.service" "docker.service"];
    serviceConfig.ExecStartPost = pkgs.writeShellScript "ci-vm-net-up" ''
      set -eu
      ${addRules}
      ${pkgs.iproute2}/bin/ip addr replace ${hostAddress}/30 dev ${hostIf}
    '';
  };
  # Also on every firewall (re)load, after docker.nix rebuilds DOCKER-USER (mkAfter).
  networking.firewall.extraCommands = lib.mkAfter addRules;

  systemd.services."microvm@${vm}" = {
    # microvm.nix restarts the VM when the guest's system changes, but not when only its
    # CPUs, memory or disks do.
    restartTriggers = [config.microvm.vms.${vm}.config.config.microvm.declaredRunner];
    serviceConfig = {
      # Below the desktop session: CI waits, the person at the screen doesn't.
      CPUWeight = 20;
      IOWeight = 20;
      Nice = 10;
      # Every core but 0-2, which are cycling-hub-1's (cycling-hub-runner.nix): that runner
      # measures response times. On 2026-12-29 a velomo build in here used 15 threads and
      # took the check over its limit (100.6 ms of 100; 40 to 60 ms without such a build).
      AllowedCPUs = "3-11,15-23";
    };
  };
}
