#!/usr/bin/env bash
# Host check for the voice service and the framebuffer shell.
# Speech-to-text and speech synthesis are stand-ins. No model download.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
pid=""

cleanup() {
    if [[ -n "${pid}" ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    if [[ -n "${vpid:-}" ]]; then
        kill "$vpid" 2>/dev/null || true
        wait "$vpid" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

gcc -std=c11 -Wall -Wextra -Werror -O2 -o "$work/aios-gui" "$ROOT/services/aios-gui/aios-gui.c"
gcc -std=c11 -Wall -Wextra -Werror -O2 -o "$work/aios-voiced" "$ROOT/services/aios-voiced/aios-voiced.c"
ln -s aios-voiced "$work/aios-voice"
gcc -std=c11 -Wall -Wextra -Werror -Wno-format-truncation -O2 \
    -o "$work/aios-auditd" \
    "$ROOT/services/aios-auditd/sha256.c" \
    "$ROOT/services/aios-auditd/aios-auditd.c"
ln -s aios-auditd "$work/aios-audit"

cat > "$work/stt" <<'EOF'
#!/bin/sh
case $(basename "$1") in
    wake*) printf '%s\n' "aios remember the lab code is blue" > "$2" ;;
    ask*) printf '%s\n' "what is the capital" > "$2" ;;
    *) printf '%s\n' "send an email to ada about hello" > "$2" ;;
esac
EOF
cat > "$work/tts" <<'EOF'
#!/bin/sh
printf '%s\n' "$1" >> "$AIOS_TTS_LOG"
printf 'RIFF' > "$2"
EOF
chmod 755 "$work/stt" "$work/tts"

export AIOS_AUDIT_LOG="$work/audit.log"
export AIOS_AUDIT_SOCK="$work/audit.sock"
export AIOS_AUDIT_POLICY="$ROOT/services/aios-auditd/policy.conf"
export AIOS_AUDIT_BACKUP="$work/backups"
export AIOS_MEMORY_FILE="$work/memories.jsonl"
export AIOS_MEMORY_CONF="$work/memory.conf"
export AIOS_SECRETS_DIR="$work/secrets"
export AIOS_DRAFTS_DIR="$work/drafts"
export AIOS_VOICE_SOCK="$work/voice.sock"
export AIOS_CHAT_LOG="$work/chat.log"
export AIOS_CLI="$ROOT/shell/aios"
export AIOS_STT_BIN="$work/stt"
export AIOS_TTS_BIN="$work/tts"
export AIOS_TTS_LOG="$work/tts.log"
export AIOS_DO_SKIP_MODEL=1
export PATH="$work:$ROOT/shell:$PATH"
printf '%s\n' 'enabled=1' > "$work/memory.conf"
mkdir -p "$work/backups"
: > "$work/tts.log"

"$work/aios-auditd" &
pid=$!
for _ in $(seq 1 50); do
    [[ -S "$work/audit.sock" ]] && break
    sleep 0.05
done
[[ -S "$work/audit.sock" ]]

"$work/aios-voiced" &
vpid=$!
for _ in $(seq 1 50); do
    [[ -S "$work/voice.sock" ]] && break
    sleep 0.05
done
[[ -S "$work/voice.sock" ]]

"$work/aios-voice" status | grep -q 'stt=ready'
"$work/aios-voice" status | grep -q 'tts=custom'

cp "$ROOT/shell/smoke.wav" "$work/send.wav"
cp "$ROOT/shell/smoke.wav" "$work/wake.wav"
cp "$ROOT/shell/smoke.wav" "$work/ask.wav"
# Names select the mock transcript. Keep them under /tmp so the service accepts them.
send=/tmp/send-aios-$$.wav
wake=/tmp/wake-aios-$$.wav
ask=/tmp/ask-aios-$$.wav
cp "$work/send.wav" "$send"
cp "$work/wake.wav" "$wake"
cp "$work/ask.wav" "$ask"
trap 'rm -f "$send" "$wake" "$ask"; cleanup' EXIT

"$work/aios-voice" talk "$send" > "$work/talk.out" &
talk_pid=$!
for _ in $(seq 1 80); do
    if grep -q 'Approval needed' "$work/tts.log"; then
        break
    fi
    sleep 0.05
done
grep -q 'Approval needed' "$work/tts.log"
pending=$(sed -n 's/.*approve \([0-9][0-9]*\).*/\1/p' "$work/tts.log" | head -n 1)
[[ -n "$pending" ]]
# The GUI must show the same pending approval before it is resolved.
AIOS_AUDIT_LOG="$work/audit.log" AIOS_CHAT_LOG="$work/chat.log" \
    "$work/aios-gui" --once "$work/gui.ppm" > "$work/gui.out"
grep -q 'Built by Axe'"'"'s Era Enterprises' "$work/gui.out"
grep -q 'panel: chat' "$work/gui.out"
grep -q 'panel: approval' "$work/gui.out"
grep -q 'panel: audit' "$work/gui.out"
grep -q 'panel: launcher' "$work/gui.out"
grep -q "pending: ${pending} net.email.send" "$work/gui.out"
python3 - "$work/gui.ppm" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
prefix = b"P6\n640 480\n255\n"
if not data.startswith(prefix):
    raise SystemExit("ppm header mismatch")
pix = data[len(prefix):]
def px(x, y):
    i = (y * 640 + x) * 3
    return pix[i:i + 3]
if px(10, 10) != bytes((30, 74, 52)):
    raise SystemExit("header pixel %r" % (px(10, 10),))
if px(20, 440) == px(10, 10):
    raise SystemExit("launcher did not change the frame")
if len(pix) != 640 * 480 * 3:
    raise SystemExit("ppm size")
PY

"$work/aios-audit" approve "$pending" >/dev/null
wait "$talk_pid"
grep -q 'not configured' "$work/tts.log"
if grep -q 'password=' "$work/audit.log"; then
    echo "voice-gui-selftest: unexpected secret in the audit log" >&2
    exit 1
fi

"$work/aios-voice" wake "$wake" > "$work/wake.out"
grep -q 'remembered id=' "$work/tts.log"
grep -q 'you: remember the lab code is blue' "$work/wake.out"

"$work/aios-voice" talk "$ask" > "$work/ask.out"
grep -q 'not installed' "$work/tts.log"

# A wake phrase that is not the wake word is ignored and does not call the agent.
printf '%s\n' '#!/bin/sh' 'printf "%s\n" "hello there" > "$2"' > "$work/stt-ignore"
chmod 755 "$work/stt-ignore"
# The running daemon already captured AIOS_STT_BIN. Use a fresh daemon for this case.
kill "$vpid"
wait "$vpid" || true
vpid=
export AIOS_STT_BIN="$work/stt-ignore"
"$work/aios-voiced" &
vpid=$!
for _ in $(seq 1 50); do
    [[ -S "$work/voice.sock" ]] && break
    sleep 0.05
done
"$work/aios-voice" wake "$wake" > "$work/ignore.out"
grep -qx 'ignored' "$work/ignore.out"

echo "voice-gui-selftest: ok"
