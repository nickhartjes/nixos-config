{
  config,
  lib,
  pkgs,
  ...
}: {
  options.components.application.ai.rakazo = {
    enable = lib.mkEnableOption "Rakazo desktop client";
  };

  config = lib.mkIf config.components.application.ai.rakazo.enable {
    home.packages = [
      (pkgs.callPackage ../../../../pkgs/rakazo {})
    ];
  };
}
