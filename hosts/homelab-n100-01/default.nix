# homelab-n100-01: N100 mini PC at home on its own VLAN. Role: fietshub-staging
# (cycling-hub's staging-environment change). The staging module itself is
# added once cycling-hub exports nixosModules.fietshub-staging.
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./secrets.nix
  ];
}
