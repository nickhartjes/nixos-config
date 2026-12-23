# homelab-n100-03: CHUWI LarkBox X (Intel N100, 12 GB soldered LPDDR5, 1 TB Lexar
# NVMe) at home. Crawler role (plan rev 5, phase 6): velomo's Chrome pool.
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./crawler.nix
    ./secrets.nix
  ];
}
