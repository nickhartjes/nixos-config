{
  config,
  pkgs,
  lib,
  inputs,
  outputs,
  ...
}: {
  # ---- Bootloader ----
  boot.loader.systemd-boot.enable = true;
  # The boot-menu editor allows init=/bin/sh, i.e. root from the console.
  boot.loader.systemd-boot.editor = false;
  boot.loader.efi.canTouchEfiVariables = true;

  # ---- Nixpkgs (from common, minus what we don't need) ----
  nixpkgs = {
    overlays = [
      outputs.overlays.additions
      outputs.overlays.modifications
      outputs.overlays.unstable-packages
    ];
    config.allowUnfree = true;
  };

  # ---- Nix daemon (from common) ----
  nix = let
    flakeInputs = lib.filterAttrs (_: lib.isType "flake") inputs;
  in {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      # Not @wheel: a trusted user can set any nix.conf option per call, which
      # is root. `just deploy` copies closures signed with framework-13's key
      # (/etc/nix/signing-key there), so nh doesn't need to be trusted.
      trusted-users = ["root"];
      extra-trusted-public-keys = ["framework-13-1:yGXpwLATK5IztqdI0ssqoKAgxsrxQ20E3s99X8TQf7w="];
      auto-optimise-store = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 7d";
    };
    optimise.automatic = true;
    registry = lib.mapAttrs (_: flake: {inherit flake;}) flakeInputs;
    nixPath = lib.mapAttrsToList (flakeName: _: "${flakeName}=flake:${flakeName}") flakeInputs;
  };

  # ---- Identity ----
  networking.hostName = "homelab-um773-01";
  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "en_US.UTF-8";

  # ---- Networking ----
  networking.networkmanager.enable = true;

  # Host DNS must NOT depend on Tailscale. With MagicDNS taking over
  # /etc/resolv.conf and no global nameservers pushed by the tailnet, tailscaled
  # has no upstream ("dns: resolver: forward: no upstream resolvers set,
  # returning SERVFAIL") and every non-tailnet lookup fails. That silently
  # stopped all scraper crawls from 2026-09-09 (name resolution errors).
  # So systemd-resolved owns /etc/resolv.conf: with it, tailscaled only adds
  # a split route for the tailnet domain on tailscale0, and every other lookup
  # goes to the static public resolvers below, even when Tailscale is down.
  services.resolved.enable = true;
  networking.nameservers = ["1.1.1.1" "9.9.9.9"];

  # ---- Tailscale ----
  services.tailscale = {
    enable = true;
    # --accept-dns=true: MagicDNS as a split route via resolved (see above).
    # --ssh=false: Tailscale SSH bypasses sshd (PermitRootLogin, keys, sudo).
    # RunSSH is persisted in tailscaled's prefs, so it has to be cleared with
    # `tailscale set` on every start, not just left out of `tailscale up`.
    extraSetFlags = ["--accept-dns=true" "--ssh=false" "--operator=nh"];
  };

  systemd.services.tailscale-autoconnect = {
    description = "Authenticate Tailscale on first boot";
    after = ["network-pre.target" "tailscaled.service"];
    wants = ["network-pre.target" "tailscaled.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig.Type = "oneshot";
    script = ''
      sleep 2
      status=$(${pkgs.tailscale}/bin/tailscale status --json | ${pkgs.jq}/bin/jq -r .BackendState)
      if [ "$status" = "Running" ]; then
        exit 0
      fi
      ${pkgs.tailscale}/bin/tailscale up \
        --authkey "file:${config.age.secrets."velomo-alpha/tailscale-authkey".path}" \
        --accept-dns=true
    '';
  };

  # ---- SSH ----
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      # With UsePAM, keyboard-interactive still accepts the account password.
      KbdInteractiveAuthentication = false;
    };
  };

  # sudo authenticates against the forwarded SSH agent, checked against the
  # root-owned /etc/ssh/authorized_keys.d/nh. No password needed for deploys.
  # While a deploy runs, anything running as nh here can use the forwarded
  # agent too; framework-13 adds the keys with confirm-on-use (ssh-add -c), so
  # each signature needs an approval there.
  security.pam.sshAgentAuth.enable = true;

  # ---- User: inline nh definition (see spec: Server-vs-Workstation User Split) ----
  # NOTE: do NOT import users/nh.nix here. The workstation tree assumes
  # framework-13 keys and a full home-manager profile.
  users.users.nh = {
    isNormalUser = true;
    description = "nh";
    home = "/home/nh";
    # No password in the repo: it is public. Set the console fallback with
    # `passwd` on the host (or `nixos-enter` at install time).
    extraGroups = [
      "wheel"
      "networkmanager"
      # Not docker: the docker group is root without sudo. doco-cd, the
      # runners and pg-backup talk to the daemon as root or via their own
      # group membership; nh uses `sudo docker`.
    ];
    openssh.authorizedKeys.keys = [
      # framework-13 keys — kept in sync with secrets/secrets.nix
      # (framework-13 and framework-13-2). The "info@nickhartjes.nl" key that
      # used to live here was a stale entry copied from users/nh.nix and did
      # not match any private key actually held on the framework-13.
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPh1wLUOuMwH9tCGCRnEJ4lPqex1Ss2aaag6TKc/3hlD nick@hartj.es"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLBdQCyD8xsKKy5UIUfKS7l+Fl5RQ9yIMR3wGOfL90+ nick@hartj.es"
    ];
    shell = pkgs.bash;
  };

  # ---- Minimal system packages ----
  environment.systemPackages = with pkgs; [
    git
    neovim
    htop
    jq
    tailscale
  ];

  # ---- Firewall ----
  networking.firewall = {
    enable = true;
    # tailscale0 is not trusted: every tailnet node (homelab-n100-02 included)
    # gets only the ports listed here. 22 is open on all interfaces.
    allowedTCPPorts = [22];
    # Docker-published ports bypass this firewall (DNAT runs first). The
    # docker component binds them to 127.0.0.1 unless a mapping names an IP.

    # node_exporter (hosts/node-exporter.nix) for the obs-alloy container and
    # beszel-agent (hosts/beszel-agent.nix) for the beszel-hub container: they
    # sit on compose bridges (br-*), which are deliberately not trusted, so
    # open just :9100 and :45876 from those bridges. -I so they land before
    # nixos-fw's final refuse rule.
    #
    # 5433: the catalog database for Grafana on homelab-n100-04, through the
    # obs-db-proxy container (Dealdodo/scraper infra/compose/
    # observability.compose.yaml), published on the tailnet IP. Docker's DNAT
    # and tailscaled's ts-forward ACCEPT both skip nixos-fw and DOCKER-USER,
    # so mangle PREROUTING (which runs first and which the NixOS firewall
    # doesn't flush) admits homelab-n100-04 only. The rules are removed and
    # re-added so a reload doesn't stack duplicates.
    extraCommands = let
      dbProxy = [
        "-i tailscale0 -p tcp --dport 5433 ! -s 100.87.171.44 -j DROP"
        "! -i tailscale0 -p tcp --dport 5433 -j DROP"
      ];
      apply = cmd: rules:
        lib.concatMapStrings (r: ''
          while ${cmd} -t mangle -D PREROUTING ${r} 2>/dev/null; do :; done
          ${cmd} -t mangle -A PREROUTING ${r}
        '')
        rules;
    in ''
      ip46tables -I nixos-fw -i br+ -p tcp --dport 9100 -j nixos-fw-accept
      ip46tables -I nixos-fw -i br+ -p tcp --dport 45876 -j nixos-fw-accept
      ${apply "iptables" dbProxy}
      ${apply "ip6tables" ["-p tcp --dport 5433 -j DROP"]}
    '';
  };

  # ---- stateVersion: pin to the release the host was first installed against ----
  system.stateVersion = "26.05";
}
