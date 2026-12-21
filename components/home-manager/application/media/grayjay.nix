{
  config,
  lib,
  pkgs,
  ...
}: {
  # Multi-source video client (YouTube, PeerTube, Odysee, Twitch, ...) via plugins.
  options.components.application.media.grayjay = {
    enable = lib.mkEnableOption "Grayjay multi-platform video client";
  };

  config = lib.mkIf config.components.application.media.grayjay.enable {
    home.packages = lib.optional (lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.grayjay) pkgs.grayjay;
  };
}
