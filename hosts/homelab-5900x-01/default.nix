# homelab-5900x-01: the Ryzen 9 5900X desktop PC at home, NixOS on its own SSD.
# Two roles: nh's desktop (same as framework-13: Mango + DMS + Stylix) and the
# GitHub Actions runners that ran in WSL on this PC. Runners that need Docker are in a
# VM (ci-vm/); cycling-hub's others run on the host in network namespaces
# (cycling-hub-runner.nix).
#
# CI jobs still share this machine with the desktop, so nh's GitHub SSH key and GPG
# key are not on this host (nh.secrets.core in configuration.nix).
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
    ./ci-vm
    ./cycling-hub-runner.nix
    ./timed-jobs.nix
    ./bladmuziek-worker.nix
  ];

  services.displayManager.defaultSession = lib.mkForce "mango";

  # The Odyssey G9 at 60 Hz, not the shared rule's 120 Hz: at 120 Hz the picture
  # flickers on this PC's Radeon RX 7900. Not the cable or link speed (it also
  # flickered at 120 Hz with DSC on the slower HBR2 link); cause not found yet.
  home-manager.users.nh.wayland.windowManager.mango.settings.monitor_rule = lib.mkForce [
    "name:DP-.*,width:5120,height:1440,refresh:60,x:0,y:0,scale:1"
  ];

  # Electron does not autodetect KWallet under Mango (see framework-13).
  home-manager.users.nh.components.application.ai.t3code.passwordStore = "kwallet6";

  # Docker's own log files, not journald, which rate-limits all containers as one source.
  virtualisation.docker.logDriver = "local";

  components = {
    desktop.mangowc.enable = true;
    display.dms-greeter.enable = true;
    # The system daemon, not rootless: the Bladmuziek worker uses it
    # (bladmuziek-worker.nix). CI has its own daemon in the VM.
    virtualization.docker.enable = true;
    system = {
      fonts.enable = true;
      yubikey.enable = true;
      stylix.enable = true;
    };
  };
}
