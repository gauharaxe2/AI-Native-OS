#!/bin/sh
# Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org
# In-guest smoke test for the permission and audit layer.
# POSIX sh for BusyBox ash. Prints SMOKE_* markers and then powers off.

fail() {
    printf '%s\n' "SMOKE_FAIL: $1"
    poweroff -f
    exit 1
}

i=0
while [ ! -S /run/aios/audit.sock ]; do
    i=$((i + 1))
    if [ "$i" -gt 5 ]; then
        fail "audit socket missing"
    fi
    sleep 1
done

printf '%s\n' "--- status ---"
aios status
aios status | grep 'audit      running' >/dev/null || fail "audit not running"
printf '%s\n' "SMOKE_STATUS_OK"

demo=/tmp/aios-demo.txt
rm -f "$demo"

printf '%s\n' "--- low risk: file.create (allow) ---"
aios request file.create "$demo" > /tmp/smoke-create.out || fail "create command failed"
cat /tmp/smoke-create.out
grep '^allowed ' /tmp/smoke-create.out >/dev/null || fail "create was not allowed"
test -f "$demo" || fail "created file missing"
printf '%s\n' "SMOKE_ALLOW_OK"

printf '%s\n' "--- high risk override: system.poweroff (deny) ---"
aios request system.poweroff demo > /tmp/smoke-deny.out || fail "deny command failed"
cat /tmp/smoke-deny.out
grep '^denied ' /tmp/smoke-deny.out >/dev/null || fail "poweroff was not denied"
grep 'denied by policy' /tmp/smoke-deny.out >/dev/null || fail "missing policy denial"
printf '%s\n' "SMOKE_DENY_OK"

printf '%s\n' "--- high risk: file.delete (ask, then approve) ---"
aios request file.delete "$demo" > /tmp/smoke-delete.out &
child=$!
i=0
while ! grep '^pending id=' /tmp/smoke-delete.out >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -gt 5 ]; then
        fail "delete request did not become pending"
    fi
    sleep 1
done
cat /tmp/smoke-delete.out
pending=$(grep '^pending id=' /tmp/smoke-delete.out | head -n 1)
pending=${pending#pending id=}
pending=${pending%% *}
aios approve "$pending" || fail "approve failed"
wait "$child" || fail "delete client failed"
printf '%s\n' "--- delete result ---"
cat /tmp/smoke-delete.out
grep '^allowed ' /tmp/smoke-delete.out >/dev/null || fail "approved delete was not allowed"
if [ -e "$demo" ]; then
    fail "file still present after delete"
fi
printf '%s\n' "SMOKE_APPROVE_OK"

exec_id=$(grep '^allowed id=' /tmp/smoke-delete.out | head -n 1)
exec_id=${exec_id#allowed id=}
exec_id=${exec_id%% *}
printf '%s\n' "--- undo delete ${exec_id} ---"
aios undo "$exec_id" || fail "undo failed"
test -f "$demo" || fail "undo did not restore the file"
grep 'created by aios-auditd' "$demo" >/dev/null || fail "restored contents mismatch"
printf '%s\n' "SMOKE_UNDO_OK"

printf '%s\n' "--- model status ---"
i=0
while true; do
    aios model status > /tmp/smoke-model.out || true
    cat /tmp/smoke-model.out
    if grep 'state: ready' /tmp/smoke-model.out >/dev/null; then
        break
    fi
    if grep 'state: failed' /tmp/smoke-model.out >/dev/null; then
        fail "model failed to load"
    fi
    if grep 'state: missing' /tmp/smoke-model.out >/dev/null; then
        fail "model disk is missing"
    fi
    i=$((i + 1))
    if [ "$i" -gt 240 ]; then
        fail "model was not ready"
    fi
    sleep 1
done
printf '%s\n' "SMOKE_MODEL_OK"

printf '%s\n' "--- local ask ---"
ask_start=$(date +%s)
aios ask "What is AI Native OS?" > /tmp/smoke-ask.out || fail "local ask failed"
ask_end=$(date +%s)
cat /tmp/smoke-ask.out
if [ ! -s /tmp/smoke-ask.out ]; then
    fail "model answer was empty"
fi
printf '%s\n' "SMOKE_ASK_SECONDS=$((ask_end - ask_start))"
printf '%s\n' "SMOKE_ASK_OK"

printf '%s\n' "--- cloud status ---"
aios cloud status > /tmp/smoke-cloud-status.out || true
cat /tmp/smoke-cloud-status.out
grep 'api_key is unset' /tmp/smoke-cloud-status.out >/dev/null || fail "cloud key error missing"
printf '%s\n' "SMOKE_CLOUD_DISABLED_OK"

printf '%s\n' "--- model.cloud pending ---"
aios request model.cloud demo > /tmp/smoke-cloud.out &
i=0
while ! grep '^pending id=' /tmp/smoke-cloud.out >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -gt 10 ]; then
        fail "model.cloud did not become pending"
    fi
    sleep 1
done
cat /tmp/smoke-cloud.out
printf '%s\n' "SMOKE_CLOUD_OK"

printf '%s\n' "--- audit list ---"
aios audit list || fail "audit list failed"
printf '%s\n' "--- audit verify ---"
aios audit verify || fail "audit verify failed"
printf '%s\n' "SMOKE_VERIFY_OK"
printf '%s\n' "SMOKE_OK"
poweroff -f
