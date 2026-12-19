{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: let
  # SSH is reachable on the tailnet only, once the host can join it by itself
  # (secrets.nix). Before that, SSH is also open on the LAN so the box can be
  # reached after the install.
  tailscaleReady = config.age.secrets ? "homelab-n100-01/tailscale-authkey";
in {
  # ---- Bootloader: UEFI, Secure Boot off, plain systemd-boot.
  boot.loader.systemd-boot.enable = true;
  # The boot-menu editor allows init=/bin/sh, i.e. root from the console.
  boot.loader.systemd-boot.editor = false;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 5;

  # ---- Nix daemon (same shape as hetzner-specdeck)
  nix = let
    flakeInputs = lib.filterAttrs (_: lib.isType "flake") inputs;
  in {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      # `just deploy` copies closures signed with framework-13's key.
      trusted-users = ["root"];
      extra-trusted-public-keys = ["framework-13-1:yGXpwLATK5IztqdI0ssqoKAgxsrxQ20E3s99X8TQf7w="];
      auto-optimise-store = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 7d";
    };
    registry = lib.mapAttrs (_: flake: {inherit flake;}) flakeInputs;
    nixPath = lib.mapAttrsToList (flakeName: _: "${flakeName}=flake:${flakeName}") flakeInputs;
  };

  # ---- Identity
  networking.hostName = "homelab-n100-01";
  time.timeZone = "Europe/Amsterdam";
  i18n.defaultLocale = "en_US.UTF-8";

  # ---- Networking: DHCP on either wired port, with Wi-Fi (SSID IoT) as a
  # fallback. Wired routes win (lower metric) when a cable is in. The router
  # should give this network internet access only (staging-environment design).
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-wired" = {
    matchConfig.Name = "en*";
    networkConfig.DHCP = "yes";
    dhcpV4Config.RouteMetric = 100;
    ipv6AcceptRAConfig.RouteMetric = 100;
  };
  systemd.network.networks."20-wifi" = {
    matchConfig.Name = "wl*";
    networkConfig.DHCP = "yes";
    dhcpV4Config.RouteMetric = 600;
    ipv6AcceptRAConfig.RouteMetric = 600;
  };
  # Online as soon as either link is up, so boot doesn't wait on an empty port.
  systemd.network.wait-online.anyInterface = true;

  networking.wireless = {
    enable = true;
    interfaces = ["wlp2s0"];
    secretsFile = config.age.secrets."homelab-n100-01/wifi.env".path;
    networks.IoT.pskRaw = "ext:iot_psk";
  };

  # ---- Tailscale. Joins by itself with the tagged auth key once it exists
  # (tag:fietshub-staging); `just deploy homelab-n100-01` reaches it by its
  # tailnet name.
  services.tailscale = {
    enable = true;
    extraSetFlags = ["--ssh=false"];
    authKeyFile = lib.mkIf tailscaleReady config.age.secrets."homelab-n100-01/tailscale-authkey".path;
  };

  # ---- SSH
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # sudo authenticates against the forwarded SSH agent, as on the other servers.
  security.pam.sshAgentAuth.enable = true;

  users.users.nh = {
    isNormalUser = true;
    description = "nh";
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [
      # framework-13 user keys, kept in sync with secrets/secrets.nix
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPh1wLUOuMwH9tCGCRnEJ4lPqex1Ss2aaag6TKc/3hlD nick@hartj.es"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLBdQCyD8xsKKy5UIUfKS7l+Fl5RQ9yIMR3wGOfL90+ nick@hartj.es"
    ];
    shell = pkgs.bash;
  };

  # ---- Firewall: nothing on the WAN or LAN once the host is on the tailnet.
  # node-exporter (:9100) and beszel (:45876) add themselves on tailscale0
  # (hosts/node-exporter.nix, hosts/beszel-agent.nix).
  networking.firewall = {
    enable = true;
    allowedTCPPorts = lib.optionals (!tailscaleReady) [22];
    interfaces.tailscale0.allowedTCPPorts = [22];
  };

  environment.systemPackages = with pkgs; [
    git
    htop
    neovim
  ];

  system.stateVersion = "26.11";
}
