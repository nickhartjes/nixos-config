{
  config,
  lib,
  pkgs,
  ...
}: {
  options.components.application.media.voicestudio = {
    enable = lib.mkEnableOption "VoiceStudio local voice cloning and TTS";
  };

  config = lib.mkIf config.components.application.media.voicestudio.enable {
    home.packages = [
      (pkgs.callPackage ../../../../pkgs/voicestudio {})
    ];
  };
}
