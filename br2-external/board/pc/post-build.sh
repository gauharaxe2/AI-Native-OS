#!/bin/sh
# Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org
# PC post-build. Runs the shared os-release hook, then installs the BIOS
# GRUB menu and, when the build exported it, the on-device GGUF.
set -eu

TARGET_DIR=$1
BOARD=$(dirname "$0")

"$BOARD/../qemu-aarch64/post-build.sh" "$TARGET_DIR"

# The live ISO boots an initrd. The kernel runs /init from that archive.
ln -sfn /sbin/ai-os-init "${TARGET_DIR}/init"

sed -i 's/0.4.0-phase4/0.7.0-phase7/g' "${TARGET_DIR}/usr/lib/os-release"

mkdir -p "${TARGET_DIR}/boot/grub"
cp "$BOARD/grub-bios.cfg" "${TARGET_DIR}/boot/grub/grub.cfg"

if [ -n "${AIOS_MODEL_GGUF:-}" ] && [ -f "$AIOS_MODEL_GGUF" ]; then
    mkdir -p "${TARGET_DIR}/var/lib/aios/models"
    cp "$AIOS_MODEL_GGUF" "${TARGET_DIR}/var/lib/aios/models/model.gguf"
    chmod 644 "${TARGET_DIR}/var/lib/aios/models/model.gguf"
fi
