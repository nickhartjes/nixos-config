# The system inside the CI VM (default.nix), apart from its runners (runners.nix).
{pkgs, ...}: {
  networking.useNetworkd = true;
  networking.useDHCP = false;
  time.timeZone = "Europe/Amsterdam";

  # The runners' work directories are under /run; the default is a quarter of the RAM.
  boot.runSize = "50%";

  # Room for the moments when two large jobs peak together (28 GB was full twice in two
  # days): what is not in use goes to the guest's disk first, before the kernel kills a job.
  swapDevices = [
    {
      device = "/var/swapfile";
      size = 16 * 1024;
    }
  ];
  boot.kernel.sysctl."vm.swappiness" = 10;

  nix = {
    settings.experimental-features = ["nix-command" "flakes"];
    # Not with a store overlay (microvm.nix).
    optimise.automatic = false;
    settings.auto-optimise-store = false;
  };

  virtualisation.docker = {
    enable = true;
    # Containers log to Docker's own files, not journald: journald rate-limits
    # docker.service as one source and dropped the PostgreSQL "ready" line that
    # Testcontainers waits for (see hosts/wsl-t3/default.nix).
    logDriver = "local";
    daemon.settings = {
      ip = "127.0.0.1";
      dns = ["1.1.1.1" "9.9.9.9"];
    };
    # Only CI uses this daemon, so everything unused can go, at an hour with few jobs.
    autoPrune = {
      enable = true;
      dates = "Sun 04:30";
      flags = ["--all" "--volumes"];
    };
  };
  networking.firewall.trustedInterfaces = ["docker0"];
  networking.extraHosts = "127.0.0.1 host.docker.internal";

  # Generic Linux binaries (mise's tools), as in hosts/common.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      zlib
      zstd
      openssl
      curl
      libxml2
      libxslt
      libgcrypt
      icu
      ncurses
      readline
      bzip2
      xz
      sqlite
      libffi
    ];
  };

  # Reachable from the host only (default.nix). The host key stays on the guest's disk.
  services.openssh = {
    enable = true;
    hostKeys = [
      {
        path = "/var/lib/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
  users.users.nh = {
    isNormalUser = true;
    extraGroups = ["wheel"];
  };
  # nh is the only person here, and root on the host already owns the guest.
  security.sudo.wheelNeedsPassword = false;
  users.mutableUsers = false;

  environment.systemPackages = [pkgs.htop];
  system.stateVersion = "26.11";
}
