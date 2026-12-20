# homelab-n100-01: N100 mini PC at home on its own VLAN. Role: fietshub-staging
# (cycling-hub's staging-environment change): staging.nix, with the module from the
# cycling-hub flake input (hosts/registry.nix).
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./secrets.nix
    ./staging.nix
  ];
}
