{
  config,
  pkgs,
  inputs,
  lib,
  ...
}: {
  imports = [
    ./nh/secrets.nix
  ];

  users.users.nh = {
    # No password in the repo: it is public. On a fresh install set one with
    # `nixos-enter --root /mnt -c 'passwd nh'` before rebooting.
    isNormalUser = true;

    ignoreShellProgramCheck = true;
    shell = pkgs.zsh;

    home = "/home/nh";

    description = "nh";
    # docker, podman and libvirtd are root-equivalent, so only join them on
    # hosts that actually run the service.
    extraGroups =
      [
        "wheel"
        "networkmanager"
        "audio"
        "video"
        "plugdev"
        # Not input: raw /dev/input access is a keylogger for every process
        # running as nh, including sudo and lock-screen passwords.
      ]
      ++ lib.optionals config.virtualisation.libvirtd.enable ["libvirtd" "kvm"]
      ++ lib.optional config.virtualisation.docker.enable "docker"
      ++ lib.optional config.virtualisation.podman.enable "podman";
    openssh.authorizedKeys.keys = [
      # framework-13 user keys, kept in sync with secrets/secrets.nix
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPh1wLUOuMwH9tCGCRnEJ4lPqex1Ss2aaag6TKc/3hlD nick@hartj.es"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLBdQCyD8xsKKy5UIUfKS7l+Fl5RQ9yIMR3wGOfL90+ nick@hartj.es"
    ];
    packages = [
      inputs.home-manager.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };

  environment = {
    variables = {
      TERMINAL = "ghostty";
      EDITOR = "nvim";
      VISUAL = "nvim";
    };
  };

  home-manager.users.nh = {
    config,
    pkgs,
    lib,
    ...
  }: {
    imports = [
      ../components/home-manager
      inputs.plasma-manager.homeModules.plasma-manager
      inputs.artcraft.homeManagerModules.default
      inputs.oh-my-pi.homeManagerModules.default
      ./nh/applications.nix
      ./nh/development.nix
      ./nh/desktop.nix
      ./nh/repositories.nix
    ];
    home.stateVersion = "26.05";

    # bitwarden-desktop pins electron_39, which nixpkgs (both nixos-unstable
    # and master, checked 2026-06-03) marks as EOL. Lives here, not at the
    # host level, because home-manager.useGlobalPkgs is off — HM has its own
    # nixpkgs.config. Drop once bitwarden-desktop moves to electron_40+.
    #
    # Cypress 16.2.1 bundles Electron 41.7.0, EOL since 2026-08-24.
    # Installed by components/home-manager/development/languages/nodejs.nix.
    # Drop this exception once Cypress ships a supported Electron release.
    nixpkgs.config.permittedInsecurePackages = [
      "electron-39.8.10"
      "cypress-16.2.1"
    ];

    # Share Python build workarounds with the system package set.
    nixpkgs.overlays = [
      # TEMP (2026-08-07): hyprland 0.56.1 cannot configure against glaze 8,
      # which is what the nixpkgs rev we pin ships (NixOS/nixpkgs#549246).
      # Home Manager has its own package set; keep this override here until
      # the main nixpkgs package builds against its pinned dependencies.
      (_final: prev: let
        unstable = import inputs.nixpkgs-unstable {
          inherit (prev.stdenv.hostPlatform) system;
          config.allowUnfree = true;
        };
      in {
        inherit (unstable) hyprland xdg-desktop-portal-hyprland;
      })

      # TEMP (2026-12-26): newer cargo moved build script output, so the vendored
      # nvtop source is not found and the build tries to download it. Remove once
      # the pinned nixpkgs contains NixOS/nixpkgs#607267.
      (_final: prev: {
        mission-center = prev.mission-center.overrideAttrs (old: {
          postPatch =
            builtins.replaceStrings
            ["src/debug/build/native/nvtop-src"]
            ["src/debug/build/magpie-platform-linux/native/nvtop-src"]
            old.postPatch;
        });
      })

      (import ../overlays/python-workarounds.nix)
    ];

    nixpkgs.config.allowUnfreePredicate = pkg:
      builtins.elem (lib.getName pkg) [
        "android-studio"
        "android-studio-unwrapped"
        "anytype"
        "anytype-heart"
        "bambu-studio"
        "claude-code"
        "corefonts"
        "vscode-extension-anthropic-claude-code"
        "dbeaver-bin"
        "discord"
        # nixpkgs split discord into a wrapper + unwrapped derivation; the
        # predicate sees the inner name, so both have to be listed.
        "discord-unwrapped"
        # Grayjay uses FUTO's source-first license (sfl), which nixpkgs marks unfree.
        "grayjay"
        "grayjay-frontend"
        "grayjay-libcurlshim"
        # nixpkgs renamed jetbrains.idea -> intellij-idea (alias added
        # 2026-08-15); the predicate sees the new pname.
        "intellij-idea"
        "jetbrains-toolbox"
        "lmstudio"
        "lutris"
        "obsidian"
        "protonvpn-cli"
        "proton-vpn"
        "signal-desktop"
        "slack"
        "spotify"
        "steam-original"
        "steam-unwrapped"
        "steam"
        "telegram-desktop"
        "terraform"
        "vscode"
      ];

    home.packages =
      (with pkgs; [
        fd
        obsidian
        alejandra
        wl-clipboard
        catppuccin-kde
        just
        uv # Python tool/proj manager
      ])
      ++ [
        inputs.lazyjust.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];

    home.shellAliases = {
      repo-sync = "~/.local/bin/repo-manager";
      repo-log = "tail -f ~/.local/state/repo-manager.log";
    };

    home.sessionPath = [
      # uv installs tool executables here.
      "$HOME/.local/bin"
      # CLI shims from self-updating apps (LM Studio's `lms`, JetBrains Toolbox
      # launchers). Their installers append these to ~/.bashrc/.profile, which
      # zsh never reads.
      "$HOME/.lmstudio/bin"
      "$HOME/.local/share/JetBrains/Toolbox/scripts"
    ];

    # The MCP tokens (~/.config/velomo-grafana-sa.env, ~/.config/hevy-mcp.env,
    # decrypted by hosts/framework-13/secrets.nix) are deliberately not sourced
    # into the shell: every child process would inherit them. Each .mcp.json
    # sources its own file in the server command instead:
    #   "command": "sh", "args": ["-c", ". \"$HOME/.config/hevy-mcp.env\" && exec npx -y hevy-mcp"]
  };
}
