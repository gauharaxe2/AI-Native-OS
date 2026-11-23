#!/usr/bin/env bash
# Cheap consistency check for CI and local use. Does not build an image.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

required=(
    README.md
    CONTRIBUTING.md
    docs/architecture.md
    docs/audit-and-permissions.md
    docs/model-scheduler.md
    .gitignore
    services/README.md
    services/ai-os-init/ai-os-init
    services/aios-auditd/aios-auditd.c
    services/aios-auditd/sha256.c
    services/aios-auditd/sha256.h
    services/aios-auditd/policy.conf
    services/aios-net/aios-net.c
    services/aios-net/net.conf
    services/aios-modeld/aios-modeld.c
    services/aios-voiced/aios-voiced.c
    services/aios-gui/aios-gui.c
    services/aios-modeld/cloud.conf
    shell/README.md
    shell/aios
    shell/banner.txt
    shell/profile.d.sh
    shell/smoke.sh
    scripts/build.sh
    scripts/run-qemu.sh
    scripts/run-pc.sh
    scripts/pack-vbox.sh
    scripts/pack-iso.sh
    scripts/audit-selftest.sh
    scripts/net-selftest.sh
    scripts/mock-connectors.py
    scripts/fetch-model.sh
    scripts/fetch-voice.sh
    scripts/voice-gui-selftest.sh
    br2-external/external.desc
    br2-external/external.mk
    br2-external/Config.in
    br2-external/configs/aios_qemu_aarch64_defconfig
    br2-external/configs/aios_rpi5_defconfig
    br2-external/configs/aios_pc_x86_64_defconfig
    br2-external/board/rpi5/config.txt
    br2-external/board/rpi5/cmdline.txt
    br2-external/board/rpi5/linux.fragment
    br2-external/board/rpi5/readme.txt
    br2-external/board/rpi5/patches/linux/linux.hash
    br2-external/board/pc/linux.config
    br2-external/board/pc/readme.txt
    br2-external/board/pc/grub-bios.cfg
    br2-external/board/pc/grub-efi.cfg
    br2-external/board/pc/genimage-bios.cfg
    br2-external/board/pc/genimage-efi.cfg
    br2-external/board/pc/post-build.sh
    br2-external/board/pc/post-image.sh
    br2-external/board/pc/grub-iso.cfg
    br2-external/board/pc/patches/linux/linux.hash
    br2-external/board/qemu-aarch64/linux.config
    br2-external/board/qemu-aarch64/busybox.fragment
    br2-external/board/qemu-aarch64/cmdline.txt
    br2-external/board/qemu-aarch64/post-build.sh
    br2-external/board/qemu-aarch64/readme.txt
    br2-external/board/qemu-aarch64/patches/linux/linux.hash
    br2-external/package/ai-os-init/Config.in
    br2-external/package/ai-os-init/ai-os-init.mk
    br2-external/package/aios/Config.in
    br2-external/package/aios/aios.mk
    br2-external/package/aios-auditd/Config.in
    br2-external/package/aios-auditd/aios-auditd.mk
    br2-external/package/aios-net/Config.in
    br2-external/package/aios-net/aios-net.mk
    br2-external/package/aios-llama/aios-llama.mk
    br2-external/package/aios-llama/aios-llama.hash
    br2-external/package/aios-llama/0001-only-cli-and-server.patch
    br2-external/package/aios-modeld/aios-modeld.mk
    br2-external/package/aios-whisper/aios-whisper.mk
    br2-external/package/aios-whisper/aios-whisper.hash
    br2-external/package/aios-whisper/0001-cli-only.patch
    br2-external/package/aios-voiced/aios-voiced.mk
    br2-external/package/aios-gui/aios-gui.mk
    .github/workflows/ci.yml
)

missing=0
for path in "${required[@]}"; do
    if [[ ! -f "$path" ]]; then
        printf 'check-tree: missing %s\n' "$path" >&2
        missing=1
    fi
done
if [[ "$missing" -ne 0 ]]; then
    exit 1
fi

grep -q '^name: AIOS$' br2-external/external.desc
grep -q '^desc: ' br2-external/external.desc

defconfig=br2-external/configs/aios_qemu_aarch64_defconfig
for key in \
    'BR2_aarch64=y' \
    'BR2_TOOLCHAIN_EXTERNAL_ARM_AARCH64=y' \
    'BR2_INIT_NONE=y' \
    'BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="6.18.7"' \
    'BR2_LINUX_KERNEL_IMAGE=y' \
    'BR2_PACKAGE_AI_OS_INIT=y' \
    'BR2_PACKAGE_AIOS=y' \
    'BR2_PACKAGE_AIOS_AUDITD=y' \
    'BR2_PACKAGE_AIOS_NET=y' \
    'BR2_PACKAGE_LIBOPENSSL=y' \
    'BR2_PACKAGE_AIOS_LLAMA=y' \
    'BR2_PACKAGE_AIOS_MODELD=y' \
    'BR2_PACKAGE_AIOS_WHISPER=y' \
    'BR2_PACKAGE_AIOS_VOICED=y' \
    'BR2_PACKAGE_AIOS_GUI=y' \
    'BR2_PACKAGE_ESPEAK=y' \
    'BR2_TARGET_ROOTFS_EXT2_4=y'
do
    if ! grep -q -F "$key" "$defconfig"; then
        printf 'check-tree: defconfig missing %s\n' "$key" >&2
        exit 1
    fi
done

# Pi 5 and the x86-64 PC reuse the QEMU userspace. No image is built here.
userspace=(
    'BR2_INIT_NONE=y'
    'BR2_PACKAGE_AI_OS_INIT=y'
    'BR2_PACKAGE_AIOS=y'
    'BR2_PACKAGE_AIOS_AUDITD=y'
    'BR2_PACKAGE_AIOS_NET=y'
    'BR2_PACKAGE_AIOS_LLAMA=y'
    'BR2_PACKAGE_AIOS_MODELD=y'
    'BR2_PACKAGE_AIOS_WHISPER=y'
    'BR2_PACKAGE_AIOS_VOICED=y'
    'BR2_PACKAGE_AIOS_GUI=y'
    'BR2_PACKAGE_ESPEAK=y'
)
for board in \
    br2-external/configs/aios_rpi5_defconfig \
    br2-external/configs/aios_pc_x86_64_defconfig
do
    for key in "${userspace[@]}"; do
        if ! grep -q -F "$key" "$board"; then
            printf 'check-tree: %s missing %s\n' "$board" "$key" >&2
            exit 1
        fi
    done
done
rpi=br2-external/configs/aios_rpi5_defconfig
for key in \
    'BR2_cortex_a76=y' \
    'BR2_LINUX_KERNEL_DEFCONFIG="bcm2712"' \
    'BR2_LINUX_KERNEL_INTREE_DTS_NAME="broadcom/bcm2712-rpi-5-b broadcom/bcm2712d0-rpi-5-b"' \
    'BR2_PACKAGE_RPI_FIRMWARE=y' \
    'board/rpi5/config.txt' \
    'board/rpi5/cmdline.txt' \
    'board/rpi5/linux.fragment'
do
    if ! grep -q -F "$key" "$rpi"; then
        printf 'check-tree: rpi5 defconfig missing %s\n' "$key" >&2
        exit 1
    fi
done
pc=br2-external/configs/aios_pc_x86_64_defconfig
for key in \
    'BR2_x86_64=y' \
    'BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="6.18.7"' \
    'board/pc/linux.config' \
    'BR2_TARGET_GRUB2_I386_PC=y' \
    'BR2_TARGET_GRUB2_X86_64_EFI=y' \
    'board/pc/post-image.sh' \
    'BR2_LINUX_KERNEL_INSTALL_TARGET=y' \
    'BR2_TARGET_ROOTFS_CPIO_GZIP=y'
do
    if ! grep -q -F "$key" "$pc"; then
        printf 'check-tree: pc defconfig missing %s\n' "$key" >&2
        exit 1
    fi
done
for key in CONFIG_E1000=y CONFIG_VIRTIO_NET=y CONFIG_SATA_AHCI=y CONFIG_FB_EFI=y CONFIG_FB_VESA=y CONFIG_BLK_DEV_INITRD=y; do
    if ! grep -q -F "$key" br2-external/board/pc/linux.config; then
        printf 'check-tree: pc kernel config missing %s\n' "$key" >&2
        exit 1
    fi
done
if ! grep -q 'bcm2712-rpi-5-b' br2-external/board/rpi5/readme.txt; then
    printf 'check-tree: rpi5 readme does not name the device tree\n' >&2
    exit 1
fi

if [[ -e LICENSE || -e LICENSE.md || -e COPYING || -e COPYING.md ]]; then
    printf 'check-tree: a license file is present, but the license is still a TODO\n' >&2
    exit 1
fi

if ! grep -q 'TODO' README.md || ! grep -q -i 'license' README.md; then
    printf 'check-tree: README must keep the license TODO\n' >&2
    exit 1
fi

if grep -n '\[\[' services/ai-os-init/ai-os-init shell/aios shell/profile.d.sh shell/smoke.sh; then
    printf 'check-tree: device shell scripts must stay POSIX\n' >&2
    exit 1
fi

if ! grep -q '```mermaid' docs/architecture.md; then
    printf 'check-tree: architecture doc needs a mermaid diagram\n' >&2
    exit 1
fi

if ! grep -q 'linux-6.18.7.tar.xz' br2-external/board/qemu-aarch64/patches/linux/linux.hash; then
    printf 'check-tree: kernel hash does not match the pinned version\n' >&2
    exit 1
fi

while IFS= read -r -d '' file; do
    line=$(head -n 1 "$file")
    case "$line" in
        '#!'*bash|'#!'*'/sh'|'#!/bin/sh'|'#!/usr/bin/sh')
            bash -n "$file"
            ;;
    esac
done < <(find scripts shell services br2-external -type f -print0)

# The status CLI should run on the host as well as in the image.
status_out=$(sh shell/aios status)
printf '%s\n' "$status_out" | grep -q 'AI Native OS'
printf '%s\n' "$status_out" | grep -q 'not installed'
sh shell/aios version | grep -q '0.7.0-phase7'
# CI does not download the GGUF. The local QEMU smoke runs the real ask.
grep -q 'SMOKE_ASK_OK' shell/smoke.sh
grep -q 'SMOKE_NOTE_OK' shell/smoke.sh
grep -q 'SMOKE_SORT_UNDO_OK' shell/smoke.sh
grep -q 'SMOKE_DELETE_ASK_OK' shell/smoke.sh
test -f skills/note.add.json
test -f skills/file.sort.json
test -f skills/file.delete.json
grep -q 'api_key is unset' shell/aios
scripts/audit-selftest.sh
if sh shell/aios definitely-not-a-command >/dev/null 2>&1; then
    printf 'check-tree: aios accepted an unknown command\n' >&2
    exit 1
fi

printf 'check-tree: ok\n'
