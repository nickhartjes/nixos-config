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
    # DMS writes its settings from its own settings window, so the file cannot
    # be a read-only copy in the Nix store. This links ~/.config/dms/settings.json
    # to a file in a checkout of this repo instead: the window keeps working, and
    # a change shows up as a git diff there. Commit and push it on one machine,
    # pull on the other; no rebuild is needed, the link already points at the file.
    # DMS saves through Qt's QSaveFile, which writes to a symlink's target.
    settingsFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/home/nh/.config/nixos-config/users/nh/dms/settings.json";
      description = "Absolute path of the shared settings.json in a checkout of this repo. null leaves the file to DMS.";
    };
    # The same for ~/.config/dms/plugin_settings.json: which plugins are switched
    # on, and their options. Without it a fresh host has the plugins installed
    # but off, so their bar widgets are missing.
    pluginSettingsFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/home/nh/.config/nixos-config/users/nh/dms/plugin_settings.json";
      description = "Absolute path of the shared plugin_settings.json in a checkout of this repo. null leaves the file to DMS.";
    };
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

    # force: on a machine that already has DMS settings, the plain file makes
    # way for the link. Copy it into the repo first if it differs.
    xdg.configFile."dms/settings.json" = let
      cfg = config.components.features.desktop.dms;
    in
      lib.mkIf (cfg.settingsFile != null) {
        source = config.lib.file.mkOutOfStoreSymlink cfg.settingsFile;
        force = true;
      };

    xdg.configFile."dms/plugin_settings.json" = let
      cfg = config.components.features.desktop.dms;
    in
      lib.mkIf (cfg.pluginSettingsFile != null) {
        source = config.lib.file.mkOutOfStoreSymlink cfg.pluginSettingsFile;
        force = true;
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
