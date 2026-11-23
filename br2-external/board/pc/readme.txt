AI Native OS — x86-64 PC

This defconfig is aios_pc_x86_64_defconfig. CI checks the files. It does
not build an image, a disk, or a virtual-machine appliance.

Userspace matches the QEMU and Raspberry Pi 5 configs. The kernel is
mainline Linux 6.18.7 with board/pc/linux.config.

Boot firmware selected in the defconfig:

  BR2_TARGET_GRUB2_X86_64_EFI   EFI, the one to turn on
  BR2_TARGET_GRUB2_I386_PC      legacy BIOS, also selected

The kernel enables e1000, e1000e, virtio-net, AHCI/SATA, and an EFI or
VESA framebuffer. A later image build still has to install GRUB onto a
disk. This tree does not do that step.

Suggested lab machine: 2 CPUs, 4 GB RAM, EFI on.
