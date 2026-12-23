# homelab-n100-03: CHUWI LarkBox X (Intel N100, 12 GB soldered LPDDR5, 1 TB Lexar
# NVMe) at home. Base system only for now; plan rev 5 gives it the crawler role
# (velomo's Chrome pool) in a later change.
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./secrets.nix
  ];
}
