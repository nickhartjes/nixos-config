{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.components.development.editor.android-studio;
in {
  # x86_64-linux only, so enable it per host rather than in users/nh/development.nix.
  # The SDK comes from mise (ANDROID_HOME in users/nh/development.nix).
  options.components.development.editor.android-studio.enable = mkEnableOption "enable Android Studio";

  config = mkIf cfg.enable {
    home.packages = [pkgs.android-studio];
  };
}
