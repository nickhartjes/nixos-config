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

    # JA! Instituut website: the NixOS module from the repo's deploy/ flake
    # (hz-cloud-01). `nix flake update ja-instituut` picks up module changes;
    # site releases don't need it.
    ja-instituut = {
      url = "git+ssh://git@github.com/nickhartjes/ja-instituut?dir=deploy";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Fietshub staging: the NixOS module from cycling-hub (private; builders need SSH
    # access), on homelab-n100-01. No flake inputs of its own: it uses this nixpkgs.
    # `nix flake update cycling-hub` picks up module changes; the app deploys by itself.
    cycling-hub.url = "git+ssh://git@github.com/nickhartjes/cycling-hub?ref=main";

    # Bladmuziek: package and NixOS modules from the repo's deploy/ flake. Server on
    # homelab-n100-02, OMR worker on wsl-t3. No `follows`: the flake pins its own nixpkgs
    # (PostgreSQL 19, Garage 2). `nix flake update bladmuziek` picks up a new release.
    bladmuziek.url = "git+ssh://git@github.com/nickhartjes/cresendo-bladmuziek?dir=deploy";

    # SpecDeck app (HM). Tracks main on GitHub; `nix flake update specdeck`
    # after a release. hz-cloud-01 runs the release image instead.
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

    # NixOS guests in lightweight VMs: the CI VM on homelab-5900x-01.
    microvm = {
      url = "github:microvm-nix/microvm.nix";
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

    # Hartzner status pipeline and the homelab-n100-02 sites (VM test included).
    checks.x86_64-linux = import ./hosts/hartzner-status/checks.nix {
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    };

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

    # NixOS configurations, generated from hosts/registry.nix (one entry per
    # host: system, site, platform, RAM, roles and modules).
    nixosConfigurations = let
      registry = import ./hosts/registry.nix {inherit inputs;};
    in
      nixpkgs.lib.mapAttrs (_name: host:
        nixpkgs.lib.nixosSystem {
          inherit (host) system;
          specialArgs = {
            inherit inputs outputs;
            hostMeta = builtins.removeAttrs host ["modules"];
          };
          modules =
            host.modules
            ++ [agenix.nixosModules.default]
            # Servers only: the observability stack has no use for desktops.
            ++ nixpkgs.lib.optionals (host.kind == "server") [./hosts/node-exporter.nix ./hosts/beszel-agent.nix];
        })
      registry;
  };
}
