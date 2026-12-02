# UTM, QEMU backend, aarch64 "virt" machine. Disk, network and GPU are virtio.
{modulesPath, ...}: {
  imports = [(modulesPath + "/profiles/qemu-guest.nix")];

  boot.initrd.availableKernelModules = ["virtio_pci" "virtio_blk" "virtio_scsi" "xhci_pci" "usbhid" "usb_storage" "sr_mod"];
  # virtio-gpu (UTM display "virtio-gpu-gl-pci"); Mesa's virgl driver gives GL.
  boot.initrd.kernelModules = ["virtio_gpu"];

  nixpkgs.hostPlatform = "aarch64-linux";
}
