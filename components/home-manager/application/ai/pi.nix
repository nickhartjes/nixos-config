{
  config,
  lib,
  ...
}: {
  options.components.application.ai.pi = {
    enable = lib.mkEnableOption "pi coding agent";
  };

  config = lib.mkIf config.components.application.ai.pi.enable {
    programs.pi-coding-agent.enable = true;
  };
}
