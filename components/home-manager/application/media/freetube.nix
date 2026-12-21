{
  config,
  lib,
  pkgs,
  ...
}: {
  # Ad-free YouTube client with SponsorBlock and DeArrow built in; the desktop
  # counterpart to SmartTube on Android TV.
  options.components.application.media.freetube = {
    enable = lib.mkEnableOption "FreeTube YouTube client";
  };

  config = lib.mkIf config.components.application.media.freetube.enable {
    home.packages = [pkgs.freetube];
  };
}
