{
  disko.devices = {
    disk = {
      nixos = {
        type = "disk";
        # Confirmed on the target 2026-12-23: the only internal disk, a 1 TB Lexar
        # NM620 (empty XFS before the install). Named by serial so the Ventoy USB
        # stick can never be picked.
        device = "/dev/disk/by-id/nvme-Lexar_SSD_NM620_1TB_PCR290R013050P110W";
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
