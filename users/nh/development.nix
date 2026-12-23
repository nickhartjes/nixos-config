# Development tools configuration for user nh
{
  config,
  osConfig,
  pkgs,
  ...
}: let
  androidSdk = "${config.home.homeDirectory}/.local/share/mise/installs/android-sdk/23.0";
in {
  components.development = {
    mise = {
      enable = true;
      # Runtimes are owned by mise, not nix. Java is multi-version so IntelliJ
      # can switch SDKs from ~/.local/share/mise/installs/java/; the first
      # entry (temurin-21) becomes the default `java`.
      globalTools = {
        node = "lts";
        bun = "latest";
        java = ["temurin-21" "temurin-17" "temurin-11" "temurin-25"];
        python = "3.12";
      };
    };
    editor = {
      vscode.enable = true;
      zed.enable = true;
      intellij.enable = true;
    };
    infrastructure = {
      opentofu.enable = true;
      terraform.enable = true;
      kubernetes.enable = true;
      aws.enable = true;
      k9s.enable = true;
      # Only where a Docker daemon runs, system-wide or rootless (per-user).
      lazydocker.enable =
        osConfig.virtualisation.docker.enable
        || osConfig.virtualisation.docker.rootless.enable;
    };
    languages = {
      nodejs = {
        enable = true;
        playwright.enable = true;
      };
      java.enable = true;
      go.enable = true;
      rust.enable = true;
      nix.enable = true;
    };
    git = {
      enable = true;
      userName = "Nick Hartjes";
      userEmail = "nick@hartj.es";
      gpgSigning = {
        enable = true;
        key = "18D6E129BCC96ED3";
      };
    };
  };

  # oh-my-pi coding agent (flake input `oh-my-pi`), installs the `omp` CLI.
  programs.omp.enable = false;

  home.packages = [
    # Local Android emulator support (including T3 Code Device panel video stream)
    pkgs.ffmpeg
    # A python3 on PATH outside mise-activated shells (git hooks, agent shells),
    # with the modules cycling-hub's `just validate-goals` needs.
    (pkgs.python3.withPackages (p: [p.pyyaml p.jsonschema]))
  ];

  home.sessionVariables = {
    ANDROID_HOME = androidSdk;
    ANDROID_SDK_ROOT = androidSdk;
    SERVE_EMU_FFMPEG = "${pkgs.ffmpeg}/bin/ffmpeg";
  };

  home.file = {
    "Android/Sdk".source = config.lib.file.mkOutOfStoreSymlink androidSdk;
    ".local/share/mise/installs/android-sdk/23.0/cmdline-tools/latest".source =
      config.lib.file.mkOutOfStoreSymlink "${androidSdk}/cmdline-tools/23.0";
  };
}
