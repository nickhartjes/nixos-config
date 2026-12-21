{
  disko.devices = {
    disk = {
      nixos = {
        type = "disk";
        # Confirmed on the target's live ISO 2026-12-21: the new, empty Samsung
        # 990 EVO Plus 2 TB. Named by id, never by /dev/nvmeXn1: the PC's other
        # NVMe (Samsung 970 EVO Plus, serial S4J4NX0RA07219P) holds Windows
        # under BitLocker, and the kernel's numbering can change between boots.
        device = "/dev/disk/by-id/nvme-Samsung_SSD_990_EVO_Plus_2TB_S7U7NU0Y402729J";
        content = {
          type = "gpt";
          partitions = {
            # Its own ESP: the Windows disk's ESP is not touched.
            ESP = {
              size = "1G";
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
