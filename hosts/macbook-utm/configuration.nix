{
  lib,
  pkgs,
  ...
}: {
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking.hostName = "macbook-utm";
  networking.networkmanager.enable = true;

  # Guest integration: clipboard sharing and display auto-resize (SPICE agent),
  # plus graceful shutdown from UTM (QEMU guest agent).
  services.spice-vdagentd.enable = true;
  services.qemuGuest.enable = true;

  # Same session plumbing framework-13 sets outside its components.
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
  environment.systemPackages = with pkgs; [kdePackages.kwallet git vim wget];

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

  # SSH: needed for nixos-anywhere and later `nixos-rebuild --target-host`.
  # Keys only, as on the servers.
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # agenix decrypts at activation, before anything in /home is guaranteed; use
  # the host key only (mkForce: users/nh/secrets.nix adds /home/nh/.ssh paths).
  # The host key is a recipient in secrets/secrets.nix (`macbook-utm`) of the
  # core identity only: GitHub SSH key + GPG key. The other user secrets
  # (publish identity, video tooling) stay off this VM.
  age.identityPaths = lib.mkForce ["/etc/ssh/ssh_host_ed25519_key"];
  nh.secrets.extras.enable = false;

  # agenix `path =` targets under ~ make their parent dirs root-owned on a fresh
  # install; tmpfiles runs after activation and gives them back to nh.
  systemd.tmpfiles.rules = [
    "d /home/nh/.config 0755 nh users - -"
    "d /home/nh/.ssh 0700 nh users - -"
    "d /home/nh/.gnupg 0700 nh users - -"
  ];

  programs.zsh.enable = true;

  system.stateVersion = "26.05";
}
