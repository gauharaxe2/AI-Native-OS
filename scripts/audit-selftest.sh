#!/usr/bin/env bash
# Host-side check of the audit daemon. No QEMU and no root required.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
sort_dir="/tmp/aios-sort-$$"
trap 'if [[ -n "${pid:-}" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi; rm -rf "$work" "$sort_dir"; rm -f "$file" "$file2"' EXIT

gcc -std=c11 -Wall -Wextra -Werror -Wno-format-truncation -O2 \
    -o "$work/aios-auditd" \
    "$ROOT/services/aios-auditd/sha256.c" \
    "$ROOT/services/aios-auditd/aios-auditd.c"
ln -s aios-auditd "$work/aios-audit"

file="/tmp/aios-selftest-$$.txt"
file2="/tmp/aios-selftest-$$-b.txt"
rm -f "$file" "$file2"
mkdir -p "$work/backups"

export AIOS_AUDIT_LOG="$work/audit.log"
export AIOS_AUDIT_SOCK="$work/audit.sock"
export AIOS_AUDIT_POLICY="$ROOT/services/aios-auditd/policy.conf"
export AIOS_AUDIT_BACKUP="$work/backups"
export AIOS_MEMORY_FILE="$work/memories.jsonl"
export AIOS_MEMORY_CONF="$work/memory.conf"
export AIOS_SECRETS_DIR="$work/secrets"
export AIOS_DRAFTS_DIR="$work/drafts"
printf '%s\n' 'enabled=1' > "$work/memory.conf"

"$work/aios-auditd" &
pid=$!
for _ in $(seq 1 50); do
    if [[ -S "$work/audit.sock" ]]; then
        break
    fi
    sleep 0.05
done
if [[ ! -S "$work/audit.sock" ]]; then
    echo "audit-selftest: daemon did not listen" >&2
    exit 1
fi

"$work/aios-audit" status | grep -q '^running$'

create_out=$("$work/aios-audit" request file.create "$file")
printf '%s\n' "$create_out" | grep -q '^allowed '
test -f "$file"
grep -q 'created by aios-auditd' "$file"

deny_out=$("$work/aios-audit" request system.poweroff demo)
printf '%s\n' "$deny_out" | grep -q '^denied '
printf '%s\n' "$deny_out" | grep -q 'denied by policy'

"$work/aios-audit" request file.delete "$file" > "$work/del.out" &
child=$!
for _ in $(seq 1 50); do
    if grep -q '^pending id=' "$work/del.out"; then
        break
    fi
    sleep 0.05
done
grep -q '^pending id=' "$work/del.out"
pending_id=$(sed -n 's/^pending id=\([0-9][0-9]*\).*/\1/p' "$work/del.out" | head -n 1)
"$work/aios-audit" approve "$pending_id" | grep -q '^allowed '
wait "$child"
grep -q '^allowed ' "$work/del.out"
if [[ -e "$file" ]]; then
    echo "audit-selftest: file still exists after approved delete" >&2
    exit 1
fi
exec_id=$(sed -n 's/^allowed id=\([0-9][0-9]*\).*/\1/p' "$work/del.out" | head -n 1)
"$work/aios-audit" undo "$exec_id" | grep -q 'restored '
test -f "$file"

"$work/aios-audit" request file.create "$file2" >/dev/null
"$work/aios-audit" request file.delete "$file2" > "$work/del2.out" &
child=$!
for _ in $(seq 1 50); do
    if grep -q '^pending id=' "$work/del2.out"; then
        break
    fi
    sleep 0.05
done
pending_id=$(sed -n 's/^pending id=\([0-9][0-9]*\).*/\1/p' "$work/del2.out" | head -n 1)
"$work/aios-audit" deny "$pending_id" | grep -q 'denied by user'
wait "$child"
test -f "$file2"

local_out=$("$work/aios-audit" request model.local "What is AI Native OS?")
printf '%s\n' "$local_out" | grep -q '^allowed '
printf '%s\n' "$local_out" | grep -q 'permitted'
"$work/aios-audit" request model.cloud "cloud-stub" > "$work/cloud.out" &
cloud_child=$!
for _ in $(seq 1 50); do
    if grep -q '^pending id=' "$work/cloud.out"; then
        break
    fi
    sleep 0.05
done
grep -q 'model.cloud' "$work/cloud.out"
cloud_id=$(sed -n 's/^pending id=\([0-9][0-9]*\).*/\1/p' "$work/cloud.out" | head -n 1)
"$work/aios-audit" deny "$cloud_id" | grep -q 'denied by user'
wait "$cloud_child"

mkdir -p "$sort_dir"
printf '%s\n' hello > "$sort_dir/a.txt"
printf '%s\n' img > "$sort_dir/b.jpg"
"$work/aios-audit" request file.sort "$sort_dir" > "$work/sort.out" &
sort_child=$!
for _ in $(seq 1 50); do
    if grep -q '^pending id=' "$work/sort.out"; then
        break
    fi
    sleep 0.05
done
grep -q 'file.sort' "$work/sort.out"
sort_id=$(sed -n 's/^pending id=\([0-9][0-9]*\).*/\1/p' "$work/sort.out" | head -n 1)
"$work/aios-audit" approve "$sort_id" | grep -q '^allowed '
wait "$sort_child"
test -f "$sort_dir/docs/a.txt"
test -f "$sort_dir/images/b.jpg"
sort_exec=$(sed -n 's/^allowed id=\([0-9][0-9]*\).*/\1/p' "$work/sort.out" | head -n 1)
"$work/aios-audit" undo "$sort_exec" | grep -q 'restored '
test -f "$sort_dir/a.txt"
test -f "$sort_dir/b.jpg"
test ! -f "$sort_dir/docs/a.txt"

mem_out=$("$work/aios-audit" request memory.remember "the capital of France is Paris")
printf '%s\n' "$mem_out" | grep -q '^allowed '
printf '%s\n' "$mem_out" | grep -q 'remembered id='
grep -q 'Paris' "$work/memories.jsonl"
"$work/aios-audit" request memory.forget "Paris" > "$work/forget.out" &
forget_child=$!
for _ in $(seq 1 50); do
    if grep -q '^pending id=' "$work/forget.out"; then
        break
    fi
    sleep 0.05
done
grep -q 'memory.forget' "$work/forget.out"
forget_id=$(sed -n 's/^pending id=\([0-9][0-9]*\).*/\1/p' "$work/forget.out" | head -n 1)
"$work/aios-audit" approve "$forget_id" | grep -q 'forgot id='
wait "$forget_child"
grep -q $'\t1$' "$work/memories.jsonl"
forget_exec=$(sed -n 's/^allowed id=\([0-9][0-9]*\).*/\1/p' "$work/forget.out" | head -n 1)
"$work/aios-audit" undo "$forget_exec" | grep -q 'remembered id='
grep -q $'\t0$' "$work/memories.jsonl"
printf '%s\n' 'enabled=0' > "$work/memory.conf"
"$work/aios-audit" request memory.remember "should not stick" | grep -q 'memory disabled'
if grep -q 'should not stick' "$work/memories.jsonl"; then
    echo "audit-selftest: memory stored while disabled" >&2
    exit 1
fi
printf '%s\n' 'enabled=1' > "$work/memory.conf"

draft_out=$("$work/aios-audit" request net.email.draft "hello ada")
printf '%s\n' "$draft_out" | grep -q 'drafted '
draft_path=$(printf '%s\n' "$draft_out" | sed -n 's/.*drafted //p' | awk '{print $1}')
test -f "$draft_path"
grep -q 'hello ada' "$draft_path"
"$work/aios-audit" request net.email.send hello > "$work/send.out" &
send_child=$!
for _ in $(seq 1 50); do
    if grep -q '^pending id=' "$work/send.out"; then
        break
    fi
    sleep 0.05
done
send_id=$(sed -n 's/^pending id=\([0-9][0-9]*\).*/\1/p' "$work/send.out" | head -n 1)
"$work/aios-audit" approve "$send_id" | grep -q 'not configured'
wait "$send_child"
grep -q 'not configured' "$work/send.out"
if [[ -e "$work/secrets-leak" ]]; then
    echo "audit-selftest: unexpected secret file" >&2
    exit 1
fi
mode=$(stat -c %a "$work/secrets")
if [[ "$mode" != 700 ]]; then
    echo "audit-selftest: secrets dir mode is $mode" >&2
    exit 1
fi

"$work/aios-audit" request search.files Paris | grep -q 'permitted'
"$work/aios-audit" request search.notes Paris | grep -q 'permitted'
"$work/aios-audit" request search.memory Paris | grep -q 'permitted'

"$work/aios-audit" list | grep -q 'file.create'
"$work/aios-audit" list | grep -q 'model.local'
"$work/aios-audit" show 1 | grep -q '^decision: allowed$'
"$work/aios-audit" verify | grep -q '^verify ok records='

kill "$pid"
wait "$pid" || true
pid=

python3 - "$work/audit.log" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
data = bytearray(path.read_bytes())
for index, byte in enumerate(data):
    if chr(byte) in "0123456789abcdef" and index > 80:
        data[index] = ord("b" if byte != ord("b") else "c")
        break
else:
    raise SystemExit("no hash digit to tamper")
path.write_bytes(data)
PY
if "$work/aios-audit" verify >/dev/null 2>&1; then
    echo "audit-selftest: tampered log verified" >&2
    exit 1
fi

echo "audit-selftest: ok"
