{
  config,
  lib,
  pkgs,
  ...
}: {
  options.components.application.ai.pi-roam = {
    enable = lib.mkEnableOption "Pi Roam multiplayer web app for the pi agent";
  };

  config = lib.mkIf config.components.application.ai.pi-roam.enable {
    home.packages = [
      (pkgs.callPackage ../../../../pkgs/pi-roam {})
    ];
  };
}
