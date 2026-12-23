{
  disko.devices = {
    disk = {
      nixos = {
        type = "disk";
        # Confirmed on the target 2026-12-23: the only internal disk, a 500 GB
        # Samsung 980 (Home Assistant OS before, wiped on request). Named by serial
        # so the Ventoy USB stick can never be picked.
        device = "/dev/disk/by-id/nvme-Samsung_SSD_980_500GB_S64DNL0T802076L";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "512M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = ["umask=0077"];
              };
            };
            root = {
              size = "100%";
              content = {
                type = "filesystem";
                format = "ext4";
                mountpoint = "/";
              };
            };
          };
        };
      };
    };
  };
}
