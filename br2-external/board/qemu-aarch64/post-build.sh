#!/bin/sh
# Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org
# Buildroot post-build hook. $1 is the target rootfs.
# Publishes os-release and makes sure ai-os-init is PID 1.
set -eu

TARGET_DIR=$1

mkdir -p "${TARGET_DIR}/usr/lib" "${TARGET_DIR}/etc"
cat > "${TARGET_DIR}/usr/lib/os-release" <<'EOF'
NAME="AI Native OS"
ID=aios
VERSION="0.5.1-phase5"
VERSION_ID=0.5.1-phase5
PRETTY_NAME="AI Native OS, by Axe's Era Enterprises"
HOME_URL="https://www.gauharaxe.org"
VENDOR_NAME="Axe's Era Enterprises"
VENDOR_URL="https://www.gauharaxe.org"
EOF
ln -sfn ../usr/lib/os-release "${TARGET_DIR}/etc/os-release"

cat > "${TARGET_DIR}/etc/issue" <<'EOF'
AI Native OS, by Axe's Era Enterprises
https://www.gauharaxe.org

EOF

cat > "${TARGET_DIR}/etc/motd" <<'EOF'
AI Native OS, by Axe's Era Enterprises
https://www.gauharaxe.org
EOF

if [ ! -f "${TARGET_DIR}/sbin/ai-os-init" ]; then
    echo "post-build: /sbin/ai-os-init is missing" >&2
    exit 1
fi

chmod 755 "${TARGET_DIR}/sbin/ai-os-init"
ln -sfn ai-os-init "${TARGET_DIR}/sbin/init"

if [ -f "${TARGET_DIR}/usr/bin/aios" ]; then
    chmod 755 "${TARGET_DIR}/usr/bin/aios"
fi
