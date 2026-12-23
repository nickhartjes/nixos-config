# homelab-n100-04: CHUWI LarkBox X (Intel N100, 12 GB soldered LPDDR5, 500 GB
# Samsung 980 NVMe) at home. Base system only for now; plan rev 5 gives it the
# support role (zot, observability, Beszel hub) in a later change.
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./secrets.nix
  ];
}
