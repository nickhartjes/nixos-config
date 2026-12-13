{
  config,
  lib,
  pkgs,
  ...
}: let
  voicestudio = pkgs.callPackage ../../../../pkgs/voicestudio {};
in {
  options.components.application.media.voicestudio = {
    enable = lib.mkEnableOption "VoiceStudio local voice cloning and TTS";
  };

  # Upstream only ships an x86_64 AppImage; skip it on other platforms
  # (e.g. aarch64 macbook-utm) instead of failing evaluation.
  config = lib.mkIf config.components.application.media.voicestudio.enable {
    home.packages = lib.optional (lib.meta.availableOn pkgs.stdenv.hostPlatform voicestudio) voicestudio;
  };
}
