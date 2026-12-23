{
  config,
  lib,
  pkgs,
  ...
}: {
  options.components.application."3d".bimcraft = {
    enable = lib.mkEnableOption "BIMCraft building information modeling";
  };

  config = lib.mkIf config.components.application."3d".bimcraft.enable {
    home.packages = [
      (pkgs.callPackage ../../../../pkgs/bimcraft {})
    ];
  };
}
