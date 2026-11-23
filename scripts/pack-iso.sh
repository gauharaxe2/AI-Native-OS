#!/usr/bin/env bash
# Build a hybrid BIOS and EFI live ISO from the PC images.
# The root filesystem, including the on-device GGUF, is an initrd, so
# the disc boots with no hard disk. The unpacked rootfs is about 131 MB,
# which fits in the 4 GB suggested for VirtualBox.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
IMAGES=${IMAGES:-"$ROOT/output/images"}
HOST=${HOST:-"$ROOT/output/host"}
BUILD=${BUILD:-"$ROOT/output/build"}
NAME="AI-Native-OS"
OUT="$IMAGES/$NAME.iso"

if ! command -v xorriso >/dev/null 2>&1; then
    printf 'pack-iso.sh: xorriso not found\n' >&2
    exit 1
fi
if [[ ! -f "$IMAGES/bzImage" ]]; then
    printf 'pack-iso.sh: bzImage missing\n' >&2
    exit 1
fi
if [[ -f "$IMAGES/rootfs.cpio.gz" ]]; then
    INITRD="$IMAGES/rootfs.cpio.gz"
elif [[ -f "$IMAGES/rootfs.cpio" ]]; then
    INITRD="$IMAGES/rootfs.cpio"
else
    printf 'pack-iso.sh: rootfs.cpio.gz missing\n' >&2
    exit 1
fi

pc=$(find "$BUILD" -type d -path '*/build-i386-pc/grub-core' | head -n 1)
efi=$(find "$BUILD" -type d -path '*/build-x86_64-efi/grub-core' | head -n 1)
if [[ -z "$pc" || -z "$efi" ]]; then
    printf 'pack-iso.sh: GRUB build directories not found\n' >&2
    exit 1
fi
if [[ ! -x "$HOST/bin/grub-mkimage" ]]; then
    printf 'pack-iso.sh: grub-mkimage missing\n' >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/iso/boot/grub" "$work/iso/EFI/BOOT" "$work/efi-src/EFI/BOOT"

cp "$IMAGES/bzImage" "$work/iso/boot/bzImage"
cp "$INITRD" "$work/iso/boot/initrd"
cp "$ROOT/br2-external/board/pc/grub-iso.cfg" "$work/iso/boot/grub/grub.cfg"

# Prefix /boot/grub is on the ISO, for both firmware. The disk images keep
# their own GRUB prefix, so this core image is only for the disc.
"$HOST/bin/grub-mkimage" \
    -d "$pc" \
    -O i386-pc \
    -p /boot/grub \
    -o "$work/iso/boot/grub/core.img" \
    biosdisk iso9660 linux normal boot part_msdos part_gpt fat
cat "$pc/cdboot.img" "$work/iso/boot/grub/core.img" > "$work/iso/boot/grub/eltorito.img"

"$HOST/bin/grub-mkimage" \
    -d "$efi" \
    -O x86_64-efi \
    -p /boot/grub \
    -o "$work/iso/EFI/BOOT/BOOTX64.EFI" \
    iso9660 linux normal boot part_msdos part_gpt fat efi_gop
cp "$work/iso/EFI/BOOT/BOOTX64.EFI" "$work/efi-src/EFI/BOOT/BOOTX64.EFI"
cp "$work/iso/boot/grub/grub.cfg" "$work/efi-src/EFI/BOOT/grub.cfg"

efi_img="$work/iso/boot/efi.img"
dd if=/dev/zero of="$efi_img" bs=1M count=8 status=none
mkfs_vfat="$HOST/sbin/mkfs.vfat"
mcopy="$HOST/bin/mcopy"
if [[ ! -x "$mkfs_vfat" ]]; then
    mkfs_vfat=$(command -v mkfs.vfat)
fi
if [[ ! -x "$mcopy" ]]; then
    mcopy=$(command -v mcopy)
fi
"$mkfs_vfat" "$efi_img" >/dev/null
"$mcopy" -s -i "$efi_img" "$work/efi-src/EFI" ::/

xorriso -as mkisofs \
    -J -R \
    -o "$OUT" \
    -b boot/grub/eltorito.img \
    -no-emul-boot \
    -boot-load-size 4 \
    -boot-info-table \
    -eltorito-alt-boot \
    --efi-boot boot/efi.img \
    -no-emul-boot \
    -isohybrid-gpt-basdat \
    "$work/iso"

printf 'pack-iso.sh: wrote %s\n' "$OUT"
ls -lh "$OUT"
