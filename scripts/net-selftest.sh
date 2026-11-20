#!/usr/bin/env bash
# Host-side check of aios-net. Mock servers only. No QEMU and no secrets in git.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
pids=()

cleanup() {
    local p
    for p in "${pids[@]:-}"; do
        kill "$p" 2>/dev/null || true
        wait "$p" 2>/dev/null || true
    done
    rm -rf "$work"
}
trap cleanup EXIT

gcc -std=c11 -Wall -Wextra -Werror -O2 \
    -o "$work/aios-net" \
    "$ROOT/services/aios-net/aios-net.c" \
    -lssl -lcrypto

cat > "$work/san.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = 127.0.0.1
[v3]
subjectAltName = IP:127.0.0.1,DNS:localhost
basicConstraints = CA:TRUE
EOF
openssl req -x509 -newkey rsa:2048 \
    -keyout "$work/key.pem" -out "$work/cert.pem" \
    -days 1 -nodes -config "$work/san.cnf" -extensions v3 >/dev/null 2>&1

mail_pass='s3cret-mail'
web_token='s3cret-web'
printf 'user=ada\npassword=%s\nfrom=ada@example.test\n' "$mail_pass" > "$work/email"
printf 'token=%s\n' "$web_token" > "$work/web"
chmod 600 "$work/email" "$work/web"

start_mock() {
    local mode=$1
    local ready=$2
    shift 2
    python3 "$ROOT/scripts/mock-connectors.py" "$mode" --ready "$ready" "$@" &
    pids+=("$!")
    local _
    for _ in $(seq 1 50); do
        if [[ -s "$ready" ]]; then
            return 0
        fi
        sleep 0.05
    done
    echo "net-selftest: mock $mode did not listen" >&2
    exit 1
}

run_net() {
    AIOS_NET_CONF="$1" "$work/aios-net" "$2" "$3" "$4"
}

printf 'timeout_ms=2000\nemail.smtp_host=\n' > "$work/empty.conf"
empty_out=$(run_net "$work/empty.conf" email-send "$work/email" "to=ada@example.test subject=hi body=hello" || true)
printf '%s\n' "$empty_out" | grep -qx 'not configured'

start_mock smtp "$work/ready-smtp" --out "$work/smtp.out" --user ada --password "$mail_pass"
smtp_port=$(cat "$work/ready-smtp")
cat > "$work/smtp.conf" <<EOF
timeout_ms=3000
email.smtp_host=127.0.0.1
email.smtp_port=${smtp_port}
email.smtp_security=plain
email.tls_verify=0
EOF
smtp_out=$(
    HTTP_PROXY=http://127.0.0.1:1 \
    HTTPS_PROXY=http://127.0.0.1:1 \
    ALL_PROXY=http://127.0.0.1:1 \
    run_net "$work/smtp.conf" email-send "$work/email" "to=ada@example.test subject=hi body=hello ada"
)
printf '%s\n' "$smtp_out" | grep -qx 'sent to ada@example.test'
grep -q 'auth=ok' "$work/smtp.out"
grep -q 'hello ada' "$work/smtp.out"
if grep -q "$mail_pass" "$work/smtp.out" || printf '%s\n' "$smtp_out" | grep -q "$mail_pass"; then
    echo "net-selftest: mail secret leaked" >&2
    exit 1
fi

start_mock smtp-tls "$work/ready-smtps" --out "$work/smtps.out" \
    --user ada --password "$mail_pass" --cert "$work/cert.pem" --key "$work/key.pem"
smtps_port=$(cat "$work/ready-smtps")
cat > "$work/smtps.conf" <<EOF
timeout_ms=3000
email.smtp_host=127.0.0.1
email.smtp_port=${smtps_port}
email.smtp_security=tls
email.tls_verify=1
email.ca_file=$work/cert.pem
EOF
smtps_out=$(run_net "$work/smtps.conf" email-send "$work/email" "to=ada@example.test subject=hi body=tls hello")
printf '%s\n' "$smtps_out" | grep -qx 'sent to ada@example.test'
grep -q 'tls hello' "$work/smtps.out"

# The first TLS mock already accepted one connection. Start another for the failure.
start_mock smtp-tls "$work/ready-bad" --out "$work/bad.out" \
    --user ada --password "$mail_pass" --cert "$work/cert.pem" --key "$work/key.pem"
bad_port=$(cat "$work/ready-bad")
cat > "$work/smtps-bad.conf" <<EOF
timeout_ms=3000
email.smtp_host=127.0.0.1
email.smtp_port=${bad_port}
email.smtp_security=tls
email.tls_verify=1
EOF
bad_out=$(run_net "$work/smtps-bad.conf" email-send "$work/email" "to=ada@example.test subject=hi body=nope" || true)
printf '%s\n' "$bad_out" | grep -qx 'error tls'

start_mock imap "$work/ready-list" --out "$work/list.out" --user ada --password "$mail_pass"
list_port=$(cat "$work/ready-list")
cat > "$work/imap.conf" <<EOF
timeout_ms=3000
email.imap_host=127.0.0.1
email.imap_port=${list_port}
email.imap_security=plain
email.tls_verify=0
EOF
list_out=$(run_net "$work/imap.conf" email-list "$work/email" INBOX)
printf '%s\n' "$list_out" | grep -qx 'listed n=1'

start_mock imap "$work/ready-read" --out "$work/read.out" --user ada --password "$mail_pass"
read_port=$(cat "$work/ready-read")
cat > "$work/imap-read.conf" <<EOF
timeout_ms=3000
email.imap_host=127.0.0.1
email.imap_port=${read_port}
email.imap_security=plain
email.tls_verify=0
EOF
read_out=$(run_net "$work/imap-read.conf" email-read "$work/email" 1)
printf '%s\n' "$read_out" | grep -qx 'read id=1 bytes=10'
grep -q 'fetch=1' "$work/read.out"

start_mock https "$work/ready-web" --out "$work/web.out" --token "$web_token" --kind web \
    --cert "$work/cert.pem" --key "$work/key.pem"
web_port=$(cat "$work/ready-web")
cat > "$work/web.conf" <<EOF
timeout_ms=3000
web.url=https://127.0.0.1:${web_port}/search
web.method=GET
web.query_param=q
web.tls_verify=1
web.ca_file=$work/cert.pem
EOF
web_out=$(
    HTTP_PROXY=http://127.0.0.1:1 \
    run_net "$work/web.conf" web-query "$work/web" "hello web"
)
printf '%s\n' "$web_out" | grep -qx 'query ok title=AI-Native-OS'
grep -q 'auth=ok' "$work/web.out"
grep -q 'q=hello web' "$work/web.out"
if grep -q "$web_token" "$work/web.out" || printf '%s\n' "$web_out" | grep -q "$web_token"; then
    echo "net-selftest: web token leaked" >&2
    exit 1
fi

start_mock https "$work/ready-social" --out "$work/social.out" --token "$web_token" --kind social \
    --cert "$work/cert.pem" --key "$work/key.pem"
social_port=$(cat "$work/ready-social")
cat > "$work/social.conf" <<EOF
timeout_ms=3000
social.url=https://127.0.0.1:${social_port}/post
social.method=POST
social.text_field=text
social.tls_verify=1
social.ca_file=$work/cert.pem
EOF
social_out=$(run_net "$work/social.conf" social-post "$work/web" "hello post")
printf '%s\n' "$social_out" | grep -qx 'posted ok'
grep -q 'text=hello post' "$work/social.out"
grep -q 'auth=ok' "$work/social.out"

start_mock stall "$work/ready-stall" --out "$work/stall.out"
stall_port=$(cat "$work/ready-stall")
cat > "$work/stall.conf" <<EOF
timeout_ms=400
email.smtp_host=127.0.0.1
email.smtp_port=${stall_port}
email.smtp_security=plain
EOF
stall_out=$(run_net "$work/stall.conf" email-send "$work/email" "to=ada@example.test subject=hi body=slow" || true)
printf '%s\n' "$stall_out" | grep -qx 'error timeout'

echo "net-selftest: ok"
