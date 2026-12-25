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
  tailscaleReady = config.age.secrets ? "homelab-n100-04/tailscale-authkey";
in {
  # ---- Bootloader: UEFI, Secure Boot off, plain systemd-boot.
  boot.loader.systemd-boot.enable = true;
  # The boot-menu editor allows init=/bin/sh, i.e. root from the console.
  boot.loader.systemd-boot.editor = false;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 5;

  # ---- Nix daemon (same shape as hz-cloud-01)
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
  networking.hostName = "homelab-n100-04";
  time.timeZone = "Europe/Amsterdam";
  i18n.defaultLocale = "en_US.UTF-8";

  # ---- Networking: DHCP on either wired port (enp1s0, enp2s0). Wired only, no
  # Wi-Fi: the infra VLAN comes later (plan rev 5, phase 5).
  networking.useDHCP = false;
  networking.useNetworkd = true;
  # enp1s0 is the cabled port. Untagged, it's the LAN as before; it also
  # carries VLAN 30 (IoT) tagged, for Home Assistant (home-assistant.nix). The
  # UniFi port profile must be native = LAN, tagged = 30. Files are matched in
  # lexical order, so 05-uplink wins over 10-wired for enp1s0.
  systemd.network.networks."05-uplink" = {
    matchConfig.Name = "enp1s0";
    networkConfig.DHCP = "yes";
    vlan = ["vlan30"];
  };
  systemd.network.networks."10-wired" = {
    matchConfig.Name = "en*";
    networkConfig.DHCP = "yes";
  };
  # Online as soon as either port is up, so boot doesn't wait on an empty port.
  systemd.network.wait-online.anyInterface = true;

  # ---- VLAN 30 (IoT): Home Assistant's leg on the device network, for
  # discovery, Matter and Thread. Never the host's way out: no default route
  # and no DNS from it, v4 or v6, so the host's own traffic keeps leaving
  # through the LAN. RA is still accepted, for the Route Information Options
  # the Thread border routers (tado-bridge-x, Google, later our OTBR) send:
  # they're the routes to the Thread networks (UseRoutePrefix, on by default).
  # resolved doesn't answer mDNS/LLMNR here: Home Assistant does its own mDNS,
  # and the host has nothing to announce to IoT devices.
  systemd.network.netdevs."30-vlan30" = {
    netdevConfig = {
      Kind = "vlan";
      Name = "vlan30";
    };
    vlanConfig.Id = 30;
  };
  systemd.network.networks."30-vlan30" = {
    matchConfig.Name = "vlan30";
    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = true;
      LinkLocalAddressing = "ipv6";
      MulticastDNS = false;
      LLMNR = false;
    };
    dhcpV4Config = {
      UseGateway = false;
      UseRoutes = false;
      UseDNS = false;
      UseDomains = false;
      UseNTP = false;
      UseHostname = false;
    };
    ipv6AcceptRAConfig = {
      UseGateway = false;
      UseDNS = false;
      UseDomains = false;
    };
    # Not needed for the host to be online.
    linkConfig.RequiredForOnline = "no";
  };

  # ---- Tailscale. Joins by itself with the tagged auth key once it exists
  # (tag:infra); `just deploy homelab-n100-04` reaches it by its
  # tailnet name.
  services.tailscale = {
    enable = true;
    extraSetFlags = ["--ssh=false"];
    authKeyFile = lib.mkIf tailscaleReady config.age.secrets."homelab-n100-04/tailscale-authkey".path;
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
