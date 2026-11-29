{
  config,
  lib,
  ...
}: {
  options.components.application.ai.ollama = {
    enable = lib.mkEnableOption "Ollama local AI models";
  };

  config = lib.mkIf config.components.application.ai.ollama.enable {
    # The HM service runs `ollama serve` as a systemd user unit and also puts
    # the ollama CLI on PATH, so no separate home.packages entry is needed.
    services.ollama.enable = true;
  };
}
