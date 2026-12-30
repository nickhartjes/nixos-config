# homelab-n100-04: CHUWI LarkBox X (Intel N100, 12 GB soldered LPDDR5, 500 GB
# Samsung 980 NVMe) at home. Support role (plan rev 5, phase 5): the shared
# services (Beszel hub, then observability, then zot) move here from
# homelab-um773-01.
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./configuration.nix
    ./support.nix
    ./home-assistant.nix
    ./hartzner-status.nix
    ./ci-host-alert.nix
    ./secrets.nix
  ];
}
