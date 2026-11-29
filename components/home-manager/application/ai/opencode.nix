{
  config,
  lib,
  pkgs,
  ...
}: {
  options.components.application.ai.opencode = {
    enable = lib.mkEnableOption "OpenCode local AI models";
  };

  config = lib.mkIf config.components.application.ai.opencode.enable {
    home.packages = with pkgs; [
      opencode
    ];

    xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      providers.lmstudio.settings.baseURL = "http://127.0.0.1:1234/v1";
    };
  };
}
