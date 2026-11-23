AI Native OS — Raspberry Pi 5

This defconfig is aios_rpi5_defconfig. CI checks the files. It does not
build the image.

Userspace is the same as the QEMU image: ai-os-init, aios, aios-auditd,
aios-modeld, aios-net, aios-voiced, and aios-gui.

The kernel is the Raspberry Pi tree pinned by Buildroot 2026.08.1
(commit 21b410140c47ffab5668399f6f143c7d7b935c8b), defconfig bcm2712,
plus board/rpi5/linux.fragment. The device trees built from that tree are:

  broadcom/bcm2712-rpi-5-b
  broadcom/bcm2712d0-rpi-5-b

Boot firmware reads board/rpi5/config.txt and board/rpi5/cmdline.txt.
The root filesystem is the second partition, /dev/mmcblk0p2.
A later image build can pack the firmware, kernel, and device tree with
genimage. That step is not part of this tree check.

Suggested lab board: Raspberry Pi 5, 4 GB RAM or more, a serial console
on ttyAMA10, and an HDMI display if you want aios-gui.
