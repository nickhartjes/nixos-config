# NixOS desktop VM in UTM on the MacBook (Apple Silicon, aarch64-linux).
# UTM backend: QEMU (not Apple Virtualization) — QEMU's virtio-gpu-gl gives the
# Wayland compositor GPU acceleration; Apple Virtualization has no 3D for Linux
# guests. Same desktop as framework-13 (Mango + DMS + Stylix).
{lib, ...}: {
  imports = [
    ../common
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
  ];

  services.displayManager.defaultSession = lib.mkForce "mango";

  # No aarch64-linux build exists for these. Each has a native macOS app, so use
  # that on the Mac host instead.
  home-manager.users.nh.components.application = {
    ai.t3code.enable = lib.mkForce false; # t3code-flake ships x86_64-linux only
    ai.orca.enable = lib.mkForce false;
    ai.pi-roam.enable = lib.mkForce false; # packaged for x86_64-linux only
    ai.rakazo.enable = lib.mkForce false; # packaged for x86_64-linux only
    music.spotify.enable = lib.mkForce false;
    communication.slack.enable = lib.mkForce false;
    communication.discord.enable = lib.mkForce false;
    "3d".bambu-studio.enable = lib.mkForce false;
    "3d".solidcraft.enable = lib.mkForce false;
    "3d".bimcraft.enable = lib.mkForce false;
    gaming.steam.enable = lib.mkForce false; # x86 game library; pointless in a VM
  };

  components = {
    desktop.mangowc.enable = true;
    display.dms-greeter.enable = true;
    virtualization.docker = {
      enable = true;
      rootless = true;
    };
    system = {
      fonts.enable = true;
      yubikey.enable = true;
      tailscale.enable = true;
      stylix.enable = true;
    };
  };
}
