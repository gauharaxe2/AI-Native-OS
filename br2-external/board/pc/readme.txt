AI Native OS — x86-64 PC

This defconfig is aios_pc_x86_64_defconfig. CI checks the files. It does
not build the disk.

Userspace matches the QEMU and Raspberry Pi 5 configs. The kernel is
mainline Linux 6.18.7 with board/pc/linux.config.

Build the disks (the on-device GGUF is copied into the rootfs when
scripts/fetch-model.sh has already downloaded it):

  scripts/fetch-model.sh
  DEFCONFIG=aios_pc_x86_64_defconfig scripts/build.sh

output/images/disk-bios.img is the legacy GRUB disk. The root partition
is /dev/sda1 and the kernel is /boot/bzImage.

output/images/disk-efi.img is the EFI disk. GRUB lives on the FAT system
partition as EFI/BOOT/bootx64.efi and the kernel command line uses the
root filesystem UUID as the partition UUID.

Boot either disk with scripts/run-pc.sh. scripts/pack-vbox.sh turns
disk-efi.img into AI-Native-OS.vdi and AI-Native-OS.ova. The same build
writes AI-Native-OS.iso, a hybrid live disc. Boot it with
scripts/run-pc.sh --iso. The VirtualBox import steps are in
docs/VIRTUALBOX.md.

The kernel enables e1000, e1000e, virtio-net, AHCI/SATA, VESA, EFI, the
QEMU bochs display, and the VirtualBox VMSVGA driver.

Suggested lab machine: 2 CPUs, 4 GB RAM, EFI on, SATA disk, e1000 NIC.
