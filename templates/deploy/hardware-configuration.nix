# Generic placeholder for an x86_64 VM/VPS (KVM/QEMU).
# Replaced automatically when deploying with:
#   nixos-anywhere --generate-hardware-config nixos-generate-config ./hardware-configuration.nix ...
{ modulesPath, ... }:

{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  boot.initrd.availableKernelModules = [
    "ahci"
    "xhci_pci"
    "virtio_pci"
    "virtio_scsi"
    "virtio_blk"
    "sd_mod"
    "sr_mod"
  ];

  nixpkgs.hostPlatform = "x86_64-linux";
}
