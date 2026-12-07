{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  imports = [
    inputs.dms.homeModules.dank-material-shell
  ];

  options.components.features.desktop.dms = {
    enable = lib.mkEnableOption "Dank Material Shell configuration";
  };

  config = lib.mkIf config.components.features.desktop.dms.enable {
    programs.dank-material-shell = {
      enable = true;
      # The compositor module turns this on and picks the target (mangowc.nix).
      systemd.enable = lib.mkDefault false;
      enableSystemMonitoring = true;

      # Pinned here, not through the DMS plugin browser, so a fresh host gets
      # them. Names must match the plugin ids in ~/.config/dms/plugin_settings.json,
      # which DMS still manages (enabled flags and settings are set in the GUI).
      plugins = let
        dmsPlugins = pkgs.fetchFromGitHub {
          owner = "AvengeMedia";
          repo = "dms-plugins";
          rev = "f1a7714d97cca1da09d08ab488499a8d8a23794c";
          hash = "sha256-xdrjkkaByuyUFypgMLKdKs+9y0RdzqI1JTeUnx1lqp4=";
        };
      in {
        dankBatteryAlerts.src = "${dmsPlugins}/DankBatteryAlerts";
        dankPomodoroTimer.src = "${dmsPlugins}/DankPomodoroTimer";
        amdGpuMonitor.src = pkgs.fetchFromGitHub {
          owner = "navidagz";
          repo = "dms-amd-gpu-monitor";
          rev = "04692ce1b93dc5ddaa5b7d1e5db2fddef64ae14a";
          hash = "sha256-jVxu4+8L4A/7mPh6DQ/0cReVuiAlejtrS70RAVyCC3g=";
        };
      };
    };

    # DMS looks for these on PATH and the module installs neither: `dgop` for
    # the system-monitor widgets and process list, `amdgpu_top` for the GPU
    # widget (otherwise it fails to spawn it every 4 s and floods the log).
    home.packages = [
      inputs.dgop.packages.${pkgs.stdenv.hostPlatform.system}.default
      pkgs.amdgpu_top
    ];
  };
}
