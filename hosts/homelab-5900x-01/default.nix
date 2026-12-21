# homelab-5900x-01: the Ryzen 9 5900X desktop PC at home, NixOS on its own SSD.
# Two roles: nh's desktop (same as framework-13: Mango + DMS + Stylix) and the
# GitHub Actions runners that ran in WSL on this PC (github-runner.nix).
#
# The runners share this host with the desktop, and they reach Docker, which is
# root here. nh's GitHub SSH key and GPG key are therefore not on this host
# (nh.secrets.core in configuration.nix).
#
# Windows stays on the PC's other disk. NixOS never mounts it, and its ESP is
# left alone: NixOS boots from the ESP on its own SSD (disko-config.nix).
# While this PC runs NixOS, wsl-t3 (WSL on the same PC) is down.
#
# Install:
#   1. Boot the PC from a NixOS installer USB and give root nh's SSH keys.
#   2. Check on the installer that disko-config.nix still names the right SSD
#      (`lsblk -o NAME,SIZE,MODEL,SERIAL`).
#   3. `just install-homelab-5900x-01 <installer IP>`.
#   4. Set nh's login password: `sudo passwd nh`.
{lib, ...}: {
  imports = [
    ../common
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./secrets.nix
    ./github-runner.nix
  ];

  services.displayManager.defaultSession = lib.mkForce "mango";

  # Electron does not autodetect KWallet under Mango (see framework-13).
  home-manager.users.nh.components.application.ai.t3code.passwordStore = "kwallet6";

  components = {
    desktop.mangowc.enable = true;
    display.dms-greeter.enable = true;
    # The system daemon, not rootless: the runners reach it through the docker
    # group (github-runner.nix).
    virtualization.docker.enable = true;
    system = {
      fonts.enable = true;
      yubikey.enable = true;
      stylix.enable = true;
    };
  };
}
