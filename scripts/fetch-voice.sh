#!/usr/bin/env bash
# Download the on-device speech model and pack it next to the GGUF, when one exists.
# The weights are not committed. ggml-tiny.en.bin is the whisper.cpp tiny English model.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DEST="$ROOT/models"
FILE="ggml-tiny.en.bin"
URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/${FILE}"
STAGE="$DEST/image-root"
IMG="$DEST/model.img"

mkdir -p "$DEST" "$STAGE"
if [[ ! -f "$DEST/$FILE" ]]; then
    echo "fetch-voice: downloading ${FILE}"
    wget -O "$DEST/$FILE.partial" --user-agent="AI-Native-OS-fetch" "$URL"
    mv "$DEST/$FILE.partial" "$DEST/$FILE"
fi

cp -f "$DEST/$FILE" "$STAGE/$FILE"
if [[ -f "$DEST/SmolLM2-135M-Instruct-Q4_0.gguf" ]]; then
    cp -f "$DEST/SmolLM2-135M-Instruct-Q4_0.gguf" "$STAGE/SmolLM2-135M-Instruct-Q4_0.gguf"
fi
cat > "$STAGE/VOICE-MODEL.txt" <<'EOF'
ggml-tiny.en.bin
whisper.cpp tiny English model
https://huggingface.co/ggerganov/whisper.cpp
Used only by the on-device speech-to-text service. It is not a cloud model.
EOF

if command -v mkfs.ext4 >/dev/null 2>&1; then
    MKFS=$(command -v mkfs.ext4)
elif [[ -x "$ROOT/output/host/sbin/mkfs.ext4" ]]; then
    MKFS="$ROOT/output/host/sbin/mkfs.ext4"
else
    echo "fetch-voice: mkfs.ext4 not found; left $DEST/$FILE unpacked" >&2
    exit 1
fi

rm -f "$IMG"
"$MKFS" -F -L aios-models -d "$STAGE" "$IMG" 256M
echo "fetch-voice: wrote $IMG"
ls -lh "$IMG" "$DEST/$FILE"
