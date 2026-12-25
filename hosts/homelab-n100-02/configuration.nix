{
  config,
  pkgs,
  lib,
  inputs,
  outputs,
  ...
}: {
  # ---- Bootloader: UEFI with Secure Boot disabled, so plain systemd-boot.
  # Deliberately NOT lanzaboote (framework-13 needs it; this host does not).
  boot.loader.systemd-boot.enable = true;
  # The boot-menu editor allows init=/bin/sh, i.e. root from the console.
  boot.loader.systemd-boot.editor = false;
  boot.loader.efi.canTouchEfiVariables = true;
  # /boot is 512 MiB and each generation costs ~56 MiB (43 MiB of that initrd),
  # so cap retained entries well under what would fill the ESP.
  boot.loader.systemd-boot.configurationLimit = 5;

  # ---- Nixpkgs. allowUnfree is required for claude-code.
  nixpkgs = {
    overlays = [
      outputs.overlays.additions
      outputs.overlays.modifications
      outputs.overlays.unstable-packages
    ];
    config.allowUnfree = true;
  };

  # ---- Nix daemon (same shape as homelab-um773-01)
  nix = let
    flakeInputs = lib.filterAttrs (_: lib.isType "flake") inputs;
  in {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      # Not @wheel, matching homelab-um773-01: `just deploy` copies closures
      # signed with framework-13's key (/etc/nix/signing-key there). nh is
      # still root-equivalent here via docker (see extraGroups), so this is
      # fleet parity rather than a hard boundary on this host.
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

  # ---- Identity
  networking.hostName = "homelab-n100-02";
  time.timeZone = "Europe/Amsterdam";
  i18n.defaultLocale = "en_US.UTF-8";

  # ---- Networking
  networking.networkmanager.enable = true;

  # ---- Tailscale.
  # Inlined on purpose: components.system.tailscale drags in trayscale (a GTK4
  # tray GUI) and a graphical-session user unit, which is wrong for a headless
  # host. homelab-um773-01 inlines it for the same reason.
  services.tailscale = {
    enable = true;
    # Tailscale SSH bypasses sshd (PermitRootLogin, keys, sudo). RunSSH is
    # persisted from the manual `tailscale up --ssh`, so clear it on every start.
    extraSetFlags = ["--ssh=false"];
    # Logs in as tag:dev when logged out (a reinstall or a re-tag).
    authKeyFile = config.age.secrets."homelab-n100-02/tailscale-authkey".path;
  };

  # Containers copy their DNS upstreams from /etc/resolv.conf when they start.
  # At boot, dockerd used to start its containers before tailscaled had written
  # 100.100.100.100 there, so they fell back to 127.0.0.1, where nothing listens.
  # Every name lookup in Rakazo failed until the containers were restarted.
  # Wait (at most 60 s) for Tailscale's resolver first.
  #
  # Not daemon.settings.dns: with an explicit dns, Docker sends queries from the
  # container's own network instead of from the host, and Rakazo's bot computers
  # drop 100.64.0.0/10 (rakazo.nix), so they would lose DNS.
  systemd.services.docker = {
    after = ["tailscaled.service"];
    wants = ["tailscaled.service"];
    preStart = ''
      for _ in $(seq 60); do
        grep -q '^nameserver 100\.100\.100\.100' /etc/resolv.conf && exit 0
        sleep 1
      done
      echo "tailscale DNS not in /etc/resolv.conf after 60 s; starting docker anyway" >&2
    '';
  };

  # ---- SSH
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
  # This is not a boundary against nh's own processes: nh is in docker (root
  # without sudo), and during a deploy anything running as nh can use the
  # forwarded agent. framework-13 adds the keys with confirm-on-use (ssh-add -c), so
  # each signature needs an approval there.
  security.pam.sshAgentAuth.enable = true;

  # ---- User nh, defined inline.
  # Do NOT import users/nh.nix: it assumes framework-13's keys and a full
  # home-manager profile. Same reasoning as homelab-um773-01.
  users.users.nh = {
    isNormalUser = true;
    description = "nh";
    home = "/home/nh";
    # No password in the repo: it is public. Set the console fallback with
    # `passwd` on the host (or `nixos-enter` at install time).
    extraGroups = [
      "wheel"
      "networkmanager"
      # EXCEPTION: docker is root-equivalent, but Rakazo is run by hand as
      # nh with Docker Compose in ~/rakazo (rakazo.nix).
      "docker"
    ];
    openssh.authorizedKeys.keys = [
      # framework-13 user keys, kept in sync with secrets/secrets.nix
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPh1wLUOuMwH9tCGCRnEJ4lPqex1Ss2aaag6TKc/3hlD nick@hartj.es"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLBdQCyD8xsKKy5UIUfKS7l+Fl5RQ9yIMR3wGOfL90+ nick@hartj.es"
    ];
    shell = pkgs.bash;
  };

  # agenix creates the parent directories for its `path =` overrides (see
  # secrets.nix) with mkdir -p as root during activation, which leaves
  # /home/nh/.config and /home/nh/.ssh owned root:root and unwritable by nh.
  # framework-13 never hits this because both dirs already exist there. Without
  # these rules nh cannot create ~/.ssh/known_hosts, so git over SSH as nh fails
  # non-interactively. tmpfiles runs after activation
  # scripts, so it corrects the ownership agenix leaves behind.
  systemd.tmpfiles.rules = [
    "d /home/nh/.config 0755 nh users - -"
    "d /home/nh/.ssh 0700 nh users - -"
  ];

  # ---- Packages: basic operator tools.
  environment.systemPackages = with pkgs; [
    claude-code
    git
    jq
    htop
    neovim
    tailscale
  ];
  # GitHub's ed25519 host key, from https://api.github.com/meta (2026-10-24).
  programs.ssh.knownHosts."github.com".publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";

  # ---- Tailnet HTTPS for the web apps (tailnet only, not Funnel).
  # tailscaled terminates TLS with the node's ts.net cert and proxies to the
  # localhost-bound apps, so the firewall stays SSH-only. Serve config lives in
  # tailscaled's state; this re-applies it so a reinstall or reset restores it.
  # Rakazo's WEB_ORIGIN/BETTER_AUTH_URL/API_URL (~/rakazo/.env) must match :9443.
  systemd.services.tailscale-serve = {
    description = "Publish Rakazo on the tailnet via tailscale serve";
    after = ["tailscaled.service" "network-online.target"];
    wants = ["tailscaled.service" "network-online.target"];
    wantedBy = ["multi-user.target"];
    unitConfig.StartLimitIntervalSec = 0;
    path = [pkgs.tailscale];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = "30s";
      TimeoutStartSec = "90s";
    };
    script = ''
      # tailscaled must be logged in before serve config is accepted.
      for _ in $(seq 30); do
        tailscale status >/dev/null 2>&1 && break
        sleep 2
      done
      tailscale serve --bg --https=9443 http://127.0.0.1:5173  # Rakazo (rakazo.nix)
      # Were Nod (:443) and n8n (:8443), removed; tailscaled keeps old serve
      # config until told otherwise.
      tailscale serve --https=443 off || true
      tailscale serve --https=8443 off || true
    '';
  };

  # ---- Firewall. Nothing here needs inbound ports beyond SSH: Rakazo and the
  # sites come in through tailscale serve and Cloudflare Tunnel.
  networking.firewall = {
    enable = true;
    # tailscale0 is not trusted: tailnet nodes get only SSH, like the LAN.
    allowedTCPPorts = [22];
  };

  # ---- stateVersion: the release this host was first installed against.
  system.stateVersion = "26.11";
}
