#!/usr/bin/env bash
# Boot the x86-64 PC disk on QEMU.
#   scripts/run-pc.sh --bios --smoke
#   scripts/run-pc.sh --efi --smoke
#   scripts/run-pc.sh --iso --bios --smoke
#   scripts/run-pc.sh --iso --efi --smoke
#   scripts/run-pc.sh --efi --fb
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
IMAGES=${IMAGES:-"$ROOT/output/images"}
QEMU=${QEMU:-qemu-system-x86_64}
MEMORY=${MEMORY:-4096}
SMP=${SMP:-2}
SMOKE_TIMEOUT=${SMOKE_TIMEOUT:-1200}
MODE=bios
MEDIA=disk
ACTION=smoke
SMOKE_LOG=""

usage() {
    cat <<'EOF'
Usage: scripts/run-pc.sh [--bios|--efi] [--iso] [--smoke|--fb]

--bios boots output/images/disk-bios.img with legacy SeaBIOS.
--efi  boots output/images/disk-efi.img with OVMF.
--iso  boots output/images/AI-Native-OS.iso from the CD drive, with no disk.
--smoke runs /usr/share/aios/smoke.sh and expects SMOKE_OK.
--fb    checks that /dev/fb0 exists and aios-gui wrote its brand line.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --bios) MODE=bios; shift ;;
        --efi) MODE=efi; shift ;;
        --iso) MEDIA=iso; shift ;;
        --smoke) ACTION=smoke; shift ;;
        --fb) ACTION=fb; shift ;;
        -h|--help) usage; exit 0 ;;
        *)
            printf 'run-pc.sh: unknown argument %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if ! command -v "$QEMU" >/dev/null 2>&1; then
    printf 'run-pc.sh: %s not found\n' "$QEMU" >&2
    exit 1
fi

if [[ "$MEDIA" == "iso" ]]; then
    DISK="$IMAGES/AI-Native-OS.iso"
    SMOKE_LOG=${SMOKE_LOG:-"$ROOT/output/boot-iso-${MODE}-${ACTION}.log"}
elif [[ "$MODE" == "bios" ]]; then
    DISK="$IMAGES/disk-bios.img"
    SMOKE_LOG=${SMOKE_LOG:-"$ROOT/output/boot-bios-${ACTION}.log"}
else
    DISK="$IMAGES/disk-efi.img"
    SMOKE_LOG=${SMOKE_LOG:-"$ROOT/output/boot-efi-${ACTION}.log"}
fi

if [[ ! -f "$DISK" ]]; then
    printf 'run-pc.sh: disk missing: %s\n' "$DISK" >&2
    exit 1
fi

QEMU_ARGS=(
    -machine pc,accel=kvm:tcg
    -cpu qemu64
    -m "$MEMORY"
    -smp "$SMP"
    -display none
    -vga std
    -serial mon:stdio
    -netdev user,id=net0
    -device e1000,netdev=net0
)
if [[ "$MEDIA" == "iso" ]]; then
    QEMU_ARGS+=(
        -boot d
        -cdrom "$DISK"
    )
else
    QEMU_ARGS+=(
        -device ich9-ahci,id=ahci
        -drive "file=${DISK},if=none,format=raw,id=hd"
        -device ide-hd,drive=hd,bus=ahci.0
    )
fi

if [[ "$MODE" == "efi" ]]; then
    code=""
    vars=""
    for candidate in \
        /usr/share/OVMF/OVMF_CODE_4M.fd \
        /usr/share/OVMF/OVMF_CODE.fd \
        /usr/share/ovmf/OVMF.fd
    do
        if [[ -f "$candidate" ]]; then
            code=$candidate
            break
        fi
    done
    for candidate in \
        /usr/share/OVMF/OVMF_VARS_4M.fd \
        /usr/share/OVMF/OVMF_VARS.fd \
        /usr/share/ovmf/OVMF_VARS.fd
    do
        if [[ -f "$candidate" ]]; then
            vars=$candidate
            break
        fi
    done
    if [[ -z "$code" || -z "$vars" ]]; then
        printf 'run-pc.sh: OVMF firmware not found\n' >&2
        exit 1
    fi
    vars_copy="$ROOT/output/ovmf-vars.fd"
    cp "$vars" "$vars_copy"
    QEMU_ARGS+=(
        -drive "if=pflash,format=raw,readonly=on,file=${code}"
        -drive "if=pflash,format=raw,file=${vars_copy}"
    )
fi

mkdir -p "$(dirname "$SMOKE_LOG")"

python3 - "$QEMU" "$SMOKE_LOG" "$SMOKE_TIMEOUT" "$ACTION" "${QEMU_ARGS[@]}" <<'PY'
import os
import pty
import select
import subprocess
import sys
import time

qemu = sys.argv[1]
log_path = sys.argv[2]
timeout = int(sys.argv[3])
action = sys.argv[4]
cmd = sys.argv[5:]

master, slave = pty.openpty()
proc = subprocess.Popen(
    [qemu, *cmd],
    stdin=slave,
    stdout=slave,
    stderr=slave,
    close_fds=True,
)
os.close(slave)

buf = b""
sent = False
deadline = time.time() + timeout

def smoke_ok(data: bytes) -> bool:
    needed = (
        b"SMOKE_STATUS_OK",
        b"SMOKE_ALLOW_OK",
        b"SMOKE_DENY_OK",
        b"SMOKE_APPROVE_OK",
        b"SMOKE_UNDO_OK",
        b"SMOKE_MODEL_OK",
        b"SMOKE_ASK_OK",
        b"SMOKE_CLOUD_DISABLED_OK",
        b"SMOKE_CLOUD_OK",
        b"SMOKE_NOTE_OK",
        b"SMOKE_SORT_OK",
        b"SMOKE_SORT_UNDO_OK",
        b"SMOKE_DELETE_ASK_OK",
        b"SMOKE_VERIFY_OK",
        b"SMOKE_VOICE_OK",
        b"SMOKE_GUI_OK",
        b"SMOKE_OK",
    )
    return all(item in data for item in needed)

def fb_ok(data: bytes) -> bool:
    return b"FB_PRESENT" in data and b"/dev/fb0" in data and b"Built by Axe's Era Enterprises" in data

while time.time() < deadline:
    if proc.poll() is not None:
        ready, _, _ = select.select([master], [], [], 0)
        if not ready:
            break
    ready, _, _ = select.select([master], [], [], 0.5)
    if not ready:
        continue
    try:
        chunk = os.read(master, 4096)
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
    sys.stdout.buffer.write(chunk)
    sys.stdout.buffer.flush()
    if not sent and b"console shell ready" in buf:
        time.sleep(0.8)
        if action == "smoke":
            os.write(master, b"/usr/share/aios/smoke.sh\n")
        else:
            os.write(master, b"ls -l /dev/fb0; echo FB_PRESENT; cat /tmp/aios-gui.txt; aios status; poweroff -f\n")
        sent = True
    done = smoke_ok(buf) if action == "smoke" else fb_ok(buf)
    if sent and done:
        deadline = min(deadline, time.time() + 25)

end = time.time() + 2
while time.time() < end:
    ready, _, _ = select.select([master], [], [], 0.2)
    if not ready:
        if proc.poll() is not None:
            break
        continue
    try:
        chunk = os.read(master, 4096)
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
    sys.stdout.buffer.write(chunk)
    sys.stdout.buffer.flush()

if proc.poll() is None:
    proc.terminate()
    time.sleep(1)
    if proc.poll() is None:
        proc.kill()
        proc.wait(timeout=5)

os.close(master)
with open(log_path, "wb") as handle:
    handle.write(buf)

ok = smoke_ok(buf) if action == "smoke" else fb_ok(buf)
if ok:
    print(f"\nrun-pc.sh: {action} ok, log written to {log_path}", file=sys.stderr)
    sys.exit(0)
print(f"\nrun-pc.sh: {action} failed, log written to {log_path}", file=sys.stderr)
sys.exit(1)
PY
