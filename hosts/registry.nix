# Single source of truth for every NixOS host in this flake.
#
# Naming convention for servers: <site>-<platform>-<nn>
#   site      where it runs: homelab | hz (Hetzner)
#   platform  what it runs on: n100 | um773 | 5900x | wsl | cloud
#   nn        two digits, never reused (a replacement box gets the next number)
# Roles (what a host runs) stay out of the hostname; they live in `roles` below
# and move between hosts without a rename. Personal machines (laptop, desktop
# VMs) are outside the scheme.
#
# Fields:
#   system   nixpkgs system string
#   kind     server | personal
#   site     homelab | hz | mobile
#   platform hardware / hypervisor the host runs on
#   ramGB    installed RAM (null = unknown); use it to decide where heavy roles go
#   roles    what the host currently runs (documentation; not read by modules)
#   modules  NixOS modules for the host, besides the ones every host gets
#
# The flake turns each entry into nixosConfigurations.<name>, adding agenix and
# passing `hostMeta` (this entry minus `modules`) as a specialArg.
{inputs}: let
  inherit (inputs) nixos-hardware disko lanzaboote mango dms dank-greeter stylix nixos-wsl;
in {
  framework-13 = {
    system = "x86_64-linux";
    kind = "personal";
    site = "mobile";
    platform = "framework-13";
    ramGB = null;
    roles = ["laptop"];
    modules = [
      ./framework-13
      disko.nixosModules.disko
      nixos-hardware.nixosModules.framework-amd-ai-300-series
      lanzaboote.nixosModules.lanzaboote
      # inputs.niri.nixosModules.niri # niri disabled; its flake package no longer evaluates, see components/nixos/desktop-manager/niri.nix
      mango.nixosModules.mango
      # nixpkgs now ships its own programs.mango module, which collides with the
      # flake module above; keep the flake one so the compositor package stays in
      # sync with the mango HM module.
      {disabledModules = ["programs/wayland/mango.nix"];}
      dms.nixosModules.dank-material-shell
      dank-greeter.nixosModules.default # DMS greeter (programs.dms-greeter)
      stylix.nixosModules.stylix
    ];
  };

  # Desktop VM in UTM (QEMU backend) on the MacBook. Same desktop as framework-13.
  macbook-utm = {
    system = "aarch64-linux";
    kind = "personal";
    site = "mobile";
    platform = "utm-qemu";
    ramGB = null;
    roles = ["desktop"];
    modules = [
      ./macbook-utm
      disko.nixosModules.disko
      mango.nixosModules.mango
      {disabledModules = ["programs/wayland/mango.nix"];} # see framework-13
      dms.nixosModules.dank-material-shell
      dank-greeter.nixosModules.default
      stylix.nixosModules.stylix
    ];
  };

  # Minisforum UM773. Minimal homelab server: NixOS + Docker + doco-cd (GitOps).
  homelab-um773-01 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "um773";
    ramGB = null;
    roles = ["doco-cd" "zot-registry" "beszel" "scraper-app" "github-runner" "observability"];
    modules = [
      ./homelab-um773-01
      disko.nixosModules.disko
    ];
  };

  # Headless N100: Rakazo (agents), Bladmuziek, the static site and the
  # Fietshub staging deploy runner.
  homelab-n100-02 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "n100";
    ramGB = 16;
    roles = ["rakazo" "bladmuziek" "static-site" "numbered"];
    modules = [
      ./homelab-n100-02
      disko.nixosModules.disko
      inputs.bladmuziek.nixosModules.server
    ];
  };

  # Ryzen 9 5900X desktop PC at home, NixOS on its own SSD (Windows stays on the
  # other disk). Same desktop as framework-13, plus the CI runners that used to
  # run in WSL on this PC. kind = "server" so it is monitored like the servers.
  # The same PC as wsl-t3: only one of the two is up at a time.
  homelab-5900x-01 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "5900x";
    ramGB = 64;
    roles = ["desktop" "github-runner" "bladmuziek-worker"];
    modules = [
      ./homelab-5900x-01
      disko.nixosModules.disko
      inputs.bladmuziek.nixosModules.worker
      mango.nixosModules.mango
      {disabledModules = ["programs/wayland/mango.nix"];} # see framework-13
      dms.nixosModules.dank-material-shell
      dank-greeter.nixosModules.default
      stylix.nixosModules.stylix
    ];
  };

  # NixOS-WSL on a Windows PC. Only up while Windows is up: keep restart-tolerant
  # work here only.
  wsl-t3 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "wsl";
    ramGB = null;
    roles = ["github-runner" "bladmuziek-worker"];
    modules = [
      nixos-wsl.nixosModules.default
      inputs.home-manager.nixosModules.home-manager
      {home-manager.extraSpecialArgs = {inherit inputs;};}
      ./wsl-t3
      inputs.bladmuziek.nixosModules.worker
    ];
  };

  # Hetzner Cloud VM: SpecDeck sharing service (podman) and TURN relay (coturn).
  hz-cloud-01 = {
    system = "x86_64-linux";
    kind = "server";
    site = "hz";
    platform = "cloud";
    ramGB = null;
    roles = ["specdeck" "coturn" "ja-instituut"];
    modules = [
      ./hz-cloud-01
      disko.nixosModules.disko
      inputs.ja-instituut.nixosModules.default
    ];
  };

  # N100 at home on its own VLAN: Fietshub staging (cycling-hub, change
  # staging-environment). First host named by the <site>-<platform>-<nn> scheme.
  homelab-n100-01 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "n100";
    ramGB = 16;
    roles = ["fietshub-staging"];
    modules = [
      ./homelab-n100-01
      disko.nixosModules.disko
      inputs.cycling-hub.nixosModules.fietshub-staging
    ];
  };

  # CHUWI LarkBox X (N100, 12 GB soldered LPDDR5, 1 TB NVMe). The crawler:
  # velomo's Chrome pool (hosts/homelab-n100-03/crawler.nix).
  homelab-n100-03 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "n100";
    ramGB = 12;
    roles = ["chrome-pool"];
    modules = [
      ./homelab-n100-03
      disko.nixosModules.disko
    ];
  };

  # CHUWI LarkBox X (N100, 12 GB soldered LPDDR5, 500 GB Samsung 980). The
  # support host: Beszel hub, then observability and zot (hosts/homelab-n100-04/support.nix).
  homelab-n100-04 = {
    system = "x86_64-linux";
    kind = "server";
    site = "homelab";
    platform = "n100";
    ramGB = 12;
    roles = ["support" "home-assistant"];
    modules = [
      ./homelab-n100-04
      disko.nixosModules.disko
    ];
  };
}
