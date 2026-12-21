{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.components.system.kwallet;
  kwallet = pkgs.kdePackages.kwallet;
in {
  options.components.system.kwallet = {
    enable = mkEnableOption "KWallet 6, unlocked at login and serving the Secret Service API";
  };

  config = mkIf cfg.enable {
    # Unlocked at login through pam (greeters reuse login's rules).
    security.pam.services.login.kwallet = {
      enable = true;
      package = pkgs.kdePackages.kwallet-pam;
    };
    environment.systemPackages = [kwallet];

    # ksecretd serves org.freedesktop.secrets, but KWallet only registers it
    # for D-Bus activation as org.kde.secretservicecompat. Outside Plasma
    # nothing starts it first, so libsecret clients (e.g. Moonfin) get
    # "The name is not activatable". Make the standard name activatable too.
    services.dbus.packages = [
      (pkgs.writeTextDir "share/dbus-1/services/org.freedesktop.secrets.service" ''
        [D-BUS Service]
        Name=org.freedesktop.secrets
        Exec=${kwallet}/bin/ksecretd
      '')
    ];
  };
}
