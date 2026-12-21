{
  config,
  pkgs,
  lib,
  ...
}: let
  # SSH is reachable on the tailnet only, once the host can join it by itself
  # (secrets.nix). Before that, SSH is also open on the LAN so the box can be
  # reached after the install.
  tailscaleReady = config.age.secrets ? "homelab-5900x-01/tailscale-authkey";
in {
  # ---- Bootloader: UEFI, Secure Boot off, plain systemd-boot on this SSD's
  # own ESP. It adds a firmware boot entry and leaves Windows' entry in place;
  # pick the OS from the firmware boot menu.
  boot.loader.systemd-boot.enable = true;
  # The boot-menu editor allows init=/bin/sh, i.e. root from the console.
  boot.loader.systemd-boot.editor = false;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 10;

  # `just deploy` copies closures signed with framework-13's key. The other Nix
  # settings come from hosts/common.
  nix.settings.extra-trusted-public-keys = ["framework-13-1:yGXpwLATK5IztqdI0ssqoKAgxsrxQ20E3s99X8TQf7w="];

  # ---- Identity
  networking.hostName = "homelab-5900x-01";
  time.timeZone = "Europe/Amsterdam";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = lib.genAttrs [
    "LC_ADDRESS"
    "LC_IDENTIFICATION"
    "LC_MEASUREMENT"
    "LC_MONETARY"
    "LC_NAME"
    "LC_NUMERIC"
    "LC_PAPER"
    "LC_TELEPHONE"
    "LC_TIME"
  ] (_: "nl_NL.UTF-8");

  # ---- Networking: NetworkManager, as on the other desktops (the shell's
  # network widget talks to it). The wired port gets DHCP by default.
  networking.networkmanager.enable = true;

  # ---- Desktop session plumbing, as framework-13 sets outside its components.
  # The Radeon RX 7900 needs nothing beyond the kernel's amdgpu and Mesa.
  hardware.graphics.enable = true;
  hardware.bluetooth.enable = true;
  security.polkit.enable = true;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };
  # Signal's DB key lives in kwallet6 (see signal.nix), unlocked at login via pam.
  security.pam.services.login.kwallet = {
    enable = true;
    package = pkgs.kdePackages.kwallet-pam;
  };
  programs.zsh.enable = true;

  # The runners must stay reachable: the desktop shell may not put the machine
  # to sleep when it is idle.
  systemd.targets = lib.genAttrs ["sleep" "suspend" "hibernate" "hybrid-sleep"] (_: {enable = false;});

  # ---- Secrets: the host key only (mkForce: users/nh/secrets.nix adds
  # /home/nh/.ssh paths). None of nh's own secrets are decrypted here, because
  # CI jobs on this host can become root through Docker.
  age.identityPaths = lib.mkForce ["/etc/ssh/ssh_host_ed25519_key"];
  nh.secrets.core.enable = false;
  nh.secrets.extras.enable = false;

  # ---- Tailscale. Joins by itself with the tagged auth key once it exists
  # (tag:ci); `just deploy homelab-5900x-01` reaches it by its tailnet name.
  services.tailscale = {
    enable = true;
    extraSetFlags = ["--ssh=false"];
    authKeyFile = lib.mkIf tailscaleReady config.age.secrets."homelab-5900x-01/tailscale-authkey".path;
  };

  # ---- SSH: keys only (nh's keys come from users/nh.nix).
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # sudo authenticates against the forwarded SSH agent, as on the servers.
  security.pam.sshAgentAuth.enable = true;

  # ---- Firewall: nothing on the LAN once the host is on the tailnet.
  # node-exporter (:9100) and beszel (:45876) add themselves on tailscale0
  # (hosts/node-exporter.nix, hosts/beszel-agent.nix).
  networking.firewall = {
    enable = true;
    allowedTCPPorts = lib.optionals (!tailscaleReady) [22];
    interfaces.tailscale0.allowedTCPPorts = [22];
  };

  environment.systemPackages = with pkgs; [
    kdePackages.kwallet
    git
    htop
    neovim
    wget
  ];

  system.stateVersion = "26.11";
}
