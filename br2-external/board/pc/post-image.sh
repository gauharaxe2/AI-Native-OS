#!/bin/sh
# Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org
# Pack disk-bios.img (legacy GRUB) and disk-efi.img (EFI GRUB) from the
# rootfs Buildroot already produced. Run from the Buildroot source tree.
set -eu

BOARD=$(dirname "$0")

if [ -z "${BINARIES_DIR:-}" ] || [ -z "${BUILD_DIR:-}" ]; then
    echo "pc post-image: BINARIES_DIR and BUILD_DIR must be set" >&2
    exit 1
fi

boot=$(find "$BUILD_DIR" -path '*/build-i386-pc/grub-core/boot.img' | head -n 1)
if [ -z "$boot" ]; then
    echo "pc post-image: grub boot.img not found" >&2
    exit 1
fi
cp "$boot" "$BINARIES_DIR/boot.img"

if [ ! -f "$BINARIES_DIR/grub.img" ]; then
    echo "pc post-image: grub.img missing" >&2
    exit 1
fi
if [ ! -f "$BINARIES_DIR/bzImage" ]; then
    echo "pc post-image: bzImage missing" >&2
    exit 1
fi

cp "$BOARD/genimage-bios.cfg" "$BINARIES_DIR/genimage-bios.cfg"
support/scripts/genimage.sh -c "$BINARIES_DIR/genimage-bios.cfg"
mv "$BINARIES_DIR/disk.img" "$BINARIES_DIR/disk-bios.img"

uuid=$(dumpe2fs "$BINARIES_DIR/rootfs.ext2" 2>/dev/null | sed -n 's/^Filesystem UUID: *\(.*\)/\1/p')
if [ -z "$uuid" ]; then
    echo "pc post-image: rootfs UUID missing" >&2
    exit 1
fi

mkdir -p "$BINARIES_DIR/efi-part/EFI/BOOT"
if [ ! -f "$BINARIES_DIR/efi-part/EFI/BOOT/bootx64.efi" ]; then
    echo "pc post-image: bootx64.efi missing" >&2
    exit 1
fi
sed "s/UUID_TMP/$uuid/g" "$BOARD/grub-efi.cfg" > "$BINARIES_DIR/efi-part/EFI/BOOT/grub.cfg"
sed "s/UUID_TMP/$uuid/g" "$BOARD/genimage-efi.cfg" > "$BINARIES_DIR/genimage-efi.cfg"
support/scripts/genimage.sh -c "$BINARIES_DIR/genimage-efi.cfg"
mv "$BINARIES_DIR/disk.img" "$BINARIES_DIR/disk-efi.img"

echo "pc post-image: disk-bios.img and disk-efi.img are in $BINARIES_DIR"
repo=$(cd "$BOARD/../../.." && pwd)
"$repo/scripts/pack-iso.sh"
