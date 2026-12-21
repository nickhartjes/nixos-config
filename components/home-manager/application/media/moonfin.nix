{
  config,
  lib,
  pkgs,
  ...
}: let
  moonfin = pkgs.callPackage ../../../../pkgs/moonfin {};
in {
  options.components.application.media.moonfin = {
    enable = lib.mkEnableOption "Moonfin Jellyfin client";
  };

  config = lib.mkIf config.components.application.media.moonfin.enable {
    home.packages = lib.optional (lib.meta.availableOn pkgs.stdenv.hostPlatform moonfin) moonfin;
  };
}
