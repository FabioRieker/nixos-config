# forge is a QEMU/KVM guest: q35 + OVMF, virtio-scsi disks, GPU passed through via VFIO.
{ lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  boot.initrd.availableKernelModules = [
    "ahci"
    "xhci_pci"
    "virtio_pci"
    "virtio_scsi"
    "sd_mod"
    "sr_mod"
  ];
  boot.kernelModules = [ "kvm-amd" ]; # nested virtualisation for the Android emulator
  hardware.cpu.amd.updateMicrocode = false; # microcode is loaded by the hypervisor

  services.qemuGuest.enable = true;
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
