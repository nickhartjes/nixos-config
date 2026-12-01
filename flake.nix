#  __   __   __    __
# |  \ |  | |  |  |  |
# |   \|  | |  |__|  |  Nick Hartjes
# |    `  | |   __   |  https://nickhartjes.nl
# |  |\   | |  |  |  |  https://github.com/nickhartjes/
# |__| \__| |__|  |__|
#
{
  description = "NH System Flake Configuration";

  inputs = {
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Home Manager for managing user-specific configurations
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # https://status.nixos.org/
    # Main Nixpkgs (unstable channel)
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    t3code-flake = {
      url = "github:omarcresp/t3code-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Private repository; builders need SSH access. Use --override-input traders
    # git+file:///path/to/traders for local development.
    traders.url = "git+ssh://git@github.com/nickhartjes/traders?ref=main";

    # JA! Instituut website: the NixOS module from the repo's deploy/ flake
    # (hetzner-specdeck). `nix flake update ja-instituut` picks up module changes;
    # site releases don't need it.
    ja-instituut = {
      url = "git+ssh://git@github.com/nickhartjes/ja-instituut?dir=deploy";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Bladmuziek: package and NixOS modules from the repo's deploy/ flake. Server on
    # n100-nanoclaw, OMR worker on wsl-t3. No `follows`: the flake pins its own nixpkgs
    # (PostgreSQL 19, Garage 2). `nix flake update bladmuziek` picks up a new release.
    bladmuziek.url = "git+ssh://git@github.com/nickhartjes/cresendo-bladmuziek?dir=deploy";

    # SpecDeck app (HM). Tracks main on GitHub; `nix flake update specdeck`
    # after a release. hetzner-specdeck runs the release image instead.
    specdeck = {
      url = "github:nickhartjes/specdeck";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Unstable Nixpkgs (rolling release, for bleeding-edge packages)
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    # Stylix: one color scheme for all themed surfaces (framework-13 only)
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Agenix for managing secrets
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # NixOS profiles to optimize settings for different hardware.
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    # Disko for declarative disk partitioning
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Claude Code skill sources, consumed by
    # components/home-manager/application/ai/claude-code.nix. Pinned here
    # rather than installed as plugins so updates go through flake.lock.
    juspay-skills = {
      url = "github:juspay/skills";
      flake = false;
    };
    nixos-management-skill = {
      url = "github:michalzubkowicz/nixos-management-skill";
      flake = false;
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Noctalia shell for Wayland compositors
    noctalia = {
      url = "github:noctalia-dev/noctalia-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Niri scrollable tiling Wayland compositor
    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # MangoWC tiling Wayland compositor
    mango = {
      url = "github:DreamMaoMao/mango";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Dank Material Shell - desktop shell built with Quickshell
    dms = {
      url = "github:duxlabs-dev/dux-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # dgop: system-monitor backend for DMS's CPU/RAM/process widgets. Not in
    # nixpkgs, and the dms flake doesn't ship it.
    dgop = {
      url = "github:AvengeMedia/dgop";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # DMS greeter (greetd login screen matching the shell); split out of dms.
    dank-greeter = {
      url = "github:duxlabs-dev/dux-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Caelestia shell - Quickshell desktop shell. Written for Hyprland; on
    # MangoWC the Hyprland-backed widgets (workspaces, active window) stay empty.
    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # ArtCraft creative suite (PhotoCraft, VectorCraft, ...). Unofficial community
    # packaging of upstream's prebuilt Linux tarballs; pinned via flake.lock, so
    # review its diff before `nix flake update artcraft`.
    artcraft = {
      url = "github:devitek/artcraft-nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # oh-my-pi (omp) - terminal coding agent; upstream flake builds from source
    # (Rust + Bun), so a follows on nixpkgs means no binary cache hits.
    oh-my-pi = {
      url = "github:can1357/oh-my-pi";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # lazyjust - terminal UI for the just command runner
    lazyjust = {
      url = "github:nickhartjes/lazyjust";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  # --- Outputs ---
  # Defines what this flake provides (packages, NixOS configurations, etc.)
  outputs = {
    self, # A reference to this flake's own outputs
    agenix, # Agenix input
    home-manager, # Home Manager input
    nixpkgs, # Nixpkgs input
    nixos-hardware,
    plasma-manager,
    lanzaboote,
    noctalia, # Noctalia shell input
    niri, # Niri compositor input
    mango, # MangoWC compositor input
    dms, # Dank Material Shell input
    ... # Catches any other inputs
  } @ inputs: let
    # `@ inputs` makes all inputs available under the `inputs` attribute set
    # Inherit `outputs` from `self` to allow recursive references if needed
    inherit (self) outputs;

    # Define the list of systems this flake supports
    systems = [
      "x86_64-linux" # Common 64-bit Linux
      # "aarch64-linux"  # ARM 64-bit Linux
      # "i686-linux"     # 32-bit Linux
      # "aarch64-darwin" # ARM 64-bit macOS
      # "x86_64-darwin"  # Intel 64-bit macOS
    ];

    # Helper function to generate an attribute set for each system
    # This is useful for defining packages or other outputs per system
    forAllSystems = nixpkgs.lib.genAttrs systems;
  in {
    # Packages provided by this flake
    # It iterates over `forAllSystems` and imports packages for each system
    packages =
      forAllSystems (system: import ./pkgs nixpkgs.legacyPackages.${system});

    formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.alejandra);
    devShells = forAllSystems (system: {
      default = nixpkgs.legacyPackages.${system}.mkShell {
        packages = with nixpkgs.legacyPackages.${system}; [just alejandra deadnix statix];
      };
    });

    # Overlays are modifications or additions to Nixpkgs
    overlays = import ./overlays {inherit inputs;}; # Passes inputs to the overlays

    # Home Manager modules provided by this flake
    # These can be imported by Home Manager configurations
    # homeManagerModules = import ./modules/home-manager;

    # NixOS configurations provided by this flake
    # Each attribute in this set is a complete NixOS system configuration
    nixosConfigurations = {
      wsl-t3 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          inputs.nixos-wsl.nixosModules.default
          home-manager.nixosModules.home-manager
          agenix.nixosModules.default
          {home-manager.extraSpecialArgs = {inherit inputs;};}
          ./hosts/wsl-t3
          inputs.bladmuziek.nixosModules.worker
        ];
      };

      # Example structure for a NixOS configuration
      # <hostname> = nixpkgs.lib.nixosSystem {
      #   specialArgs = {inherit inputs outputs;};
      #   modules = [
      #     ./hosts/<hostname>
      #     inputs.disko.nixosModules.disko
      #     agenix.nixosModules.default
      #   ];
      # };

      # NixOS configuration for 'vm-blackhawk'
      vm-blackhawk = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux"; # Specify the system architecture
        specialArgs = {inherit inputs outputs;}; # Pass inputs and flake outputs to the modules
        modules = [
          ./hosts/vm-blackhawk # Host-specific configuration
          inputs.disko.nixosModules.disko # Disko module
          agenix.nixosModules.default # Agenix module
        ];
      };

      vm-desktop = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux"; # Specify the system architecture
        specialArgs = {inherit inputs outputs;}; # Pass inputs and flake outputs to the modules
        modules = [
          ./hosts/vm-desktop # Host-specific configuration
          inputs.disko.nixosModules.disko # Disko module
          agenix.nixosModules.default # Agenix module
        ];
      };

      framework-13 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux"; # Specify the system architecture
        specialArgs = {inherit inputs outputs;}; # Pass inputs and flake outputs to the modules
        modules = [
          ./hosts/framework-13 # Host-specific configuration
          inputs.disko.nixosModules.disko # Disko module
          agenix.nixosModules.default # Agenix module
          nixos-hardware.nixosModules.framework-amd-ai-300-series # NixOS hardware module for framework-13
          inputs.lanzaboote.nixosModules.lanzaboote
          # inputs.niri.nixosModules.niri # Niri compositor module (niri disabled; its flake package no longer evaluates, see components/nixos/desktop-manager/niri.nix)
          inputs.mango.nixosModules.mango # MangoWC compositor module
          # nixpkgs now ships its own programs.mango module, which collides with the
          # flake module above; keep the flake one so the compositor package stays in
          # sync with the mango HM module.
          {disabledModules = ["programs/wayland/mango.nix"];}
          inputs.dms.nixosModules.dank-material-shell # Dank Material Shell module
          inputs.dank-greeter.nixosModules.default # DMS greeter (programs.dms-greeter)
          inputs.stylix.nixosModules.stylix # Stylix theming module
        ];
      };

      # Minimal homelab server: NixOS + Docker + doco-cd (GitOps).
      velomo-alpha = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/velomo-alpha
          inputs.disko.nixosModules.disko
          agenix.nixosModules.default
        ];
      };

      # Hetzner Cloud VM: SpecDeck sharing service (podman) and TURN relay (coturn).
      hetzner-specdeck = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/hetzner-specdeck
          inputs.disko.nixosModules.disko
          agenix.nixosModules.default
          inputs.ja-instituut.nixosModules.default
        ];
      };

      # Headless N100: NixOS + Docker + nanoclaw (Telegram-fronted agent host).
      n100-nanoclaw = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/n100-nanoclaw
          inputs.disko.nixosModules.disko
          agenix.nixosModules.default
          inputs.traders.nixosModules.traders
          inputs.bladmuziek.nixosModules.server
        ];
      };
    };
  };
}
