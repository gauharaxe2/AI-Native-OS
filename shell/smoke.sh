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

printf '%s\n' "--- agent skills ---"
aios skills || fail "skills list failed"
aios do --dry-run "create a note called preview" > /tmp/smoke-dry.out || fail "dry-run failed"
cat /tmp/smoke-dry.out
grep 'dry-run: not executed' /tmp/smoke-dry.out >/dev/null || fail "dry-run ran the skill"
grep 'path: fallback' /tmp/smoke-dry.out >/dev/null || fail "dry-run did not use the fallback"
if [ -e /var/lib/aios/notes/preview ]; then
    fail "dry-run created a note"
fi

printf '%s\n' "--- agent note ---"
aios do "create a note called test" > /tmp/smoke-note.out || fail "note command failed"
cat /tmp/smoke-note.out
grep 'path: fallback' /tmp/smoke-note.out >/dev/null || fail "note was not chosen by fallback"
grep '^allowed ' /tmp/smoke-note.out >/dev/null || fail "note was not allowed"
test -f /var/lib/aios/notes/test || fail "note file missing"
printf '%s\n' "SMOKE_NOTE_OK"

printf '%s\n' "--- agent sort (ask, approve, undo) ---"
mkdir -p /root/demo
printf '%s\n' hello > /root/demo/a.txt
printf '%s\n' img > /root/demo/b.jpg
aios do "sort /root/demo into folders" > /tmp/smoke-sort.out &
child=$!
i=0
while ! grep '^pending id=' /tmp/smoke-sort.out >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -gt 120 ]; then
        cat /tmp/smoke-sort.out
        fail "sort did not become pending"
    fi
    sleep 1
done
grep 'path: fallback' /tmp/smoke-sort.out >/dev/null || fail "sort was not chosen by fallback"
if [ -f /root/demo/docs/a.txt ]; then
    fail "sort ran before approval"
fi
pending=$(grep '^pending id=' /tmp/smoke-sort.out | head -n 1)
pending=${pending#pending id=}
pending=${pending%% *}
aios approve "$pending" || fail "sort approve failed"
wait "$child" || fail "sort client failed"
cat /tmp/smoke-sort.out
test -f /root/demo/docs/a.txt || fail "sorted text file missing"
test -f /root/demo/images/b.jpg || fail "sorted image missing"
printf '%s\n' "SMOKE_SORT_OK"
exec_id=$(grep '^allowed id=' /tmp/smoke-sort.out | head -n 1)
exec_id=${exec_id#allowed id=}
exec_id=${exec_id%% *}
aios undo "$exec_id" || fail "sort undo failed"
test -f /root/demo/a.txt || fail "sort undo did not restore the text file"
test -f /root/demo/b.jpg || fail "sort undo did not restore the image"
printf '%s\n' "SMOKE_SORT_UNDO_OK"

printf '%s\n' "--- agent delete (ask, backup) ---"
printf '%s\n' demo > /root/demo.txt
aios do "delete demo.txt" > /tmp/smoke-agent-del.out &
child=$!
i=0
while ! grep '^pending id=' /tmp/smoke-agent-del.out >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -gt 120 ]; then
        cat /tmp/smoke-agent-del.out
        fail "delete demo.txt did not become pending"
    fi
    sleep 1
done
test -f /root/demo.txt || fail "demo.txt was deleted before approval"
pending=$(grep '^pending id=' /tmp/smoke-agent-del.out | head -n 1)
pending=${pending#pending id=}
pending=${pending%% *}
aios approve "$pending" || fail "delete approve failed"
wait "$child" || fail "delete client failed"
cat /tmp/smoke-agent-del.out
grep '^allowed ' /tmp/smoke-agent-del.out >/dev/null || fail "approved delete was not allowed"
grep 'restore:' /tmp/smoke-agent-del.out >/dev/null || fail "delete did not record a backup"
if [ -e /root/demo.txt ]; then
    fail "demo.txt still present after delete"
fi
printf '%s\n' "SMOKE_DELETE_ASK_OK"

printf '%s\n' "--- memory remember ---"
aios do "remember the capital of France is Paris" > /tmp/smoke-remember.out || fail "remember failed"
cat /tmp/smoke-remember.out
grep 'path: fallback' /tmp/smoke-remember.out >/dev/null || fail "remember was not a fallback"
grep 'remembered id=' /tmp/smoke-remember.out >/dev/null || fail "memory was not stored"
grep 'Paris' /var/lib/aios/memory/memories.jsonl >/dev/null || fail "memory file missing the fact"
printf '%s\n' "SMOKE_MEMORY_OK"

printf '%s\n' "--- memory recall ---"
aios do "recall capital of France" > /tmp/smoke-recall.out || fail "recall failed"
cat /tmp/smoke-recall.out
grep 'the capital of France is Paris' /tmp/smoke-recall.out >/dev/null || fail "recall missed the fact"
printf '%s\n' "SMOKE_RECALL_OK"

printf '%s\n' "--- ask uses memory ---"
aios ask "What is the capital of France?" > /tmp/smoke-ask-memory.out || fail "memory ask failed"
cat /tmp/smoke-ask-memory.out
grep 'Memory: the capital of France is Paris' /tmp/smoke-ask-memory.out >/dev/null || fail "ask did not receive the memory"
printf '%s\n' "SMOKE_ASK_MEMORY_OK"

printf '%s\n' "--- file search ---"
printf '%s\n' zephyrstone > /root/phase5-find.txt
aios do "search files for zephyrstone" > /tmp/smoke-search.out || fail "search failed"
cat /tmp/smoke-search.out
grep '/root/phase5-find.txt' /tmp/smoke-search.out >/dev/null || fail "search missed the file"
printf '%s\n' "SMOKE_SEARCH_OK"

printf '%s\n' "--- connectors ---"
aios connectors > /tmp/smoke-connectors.out || fail "connectors failed"
cat /tmp/smoke-connectors.out
grep 'email  auth=password  status=not configured' /tmp/smoke-connectors.out >/dev/null || fail "email connector missing"
printf '%s\n' "SMOKE_CONNECTORS_OK"

printf '%s\n' "--- email draft ---"
aios do "draft an email to ada about hello" > /tmp/smoke-draft.out || fail "draft failed"
cat /tmp/smoke-draft.out
grep 'drafted /var/lib/aios/drafts/' /tmp/smoke-draft.out >/dev/null || fail "draft was not saved"
grep 'hello' /var/lib/aios/drafts/*.txt >/dev/null || fail "draft body missing"
printf '%s\n' "SMOKE_DRAFT_OK"

printf '%s\n' "--- email send asks, then is not configured ---"
aios do "send an email to ada about hello" > /tmp/smoke-send.out &
child=$!
i=0
while ! grep '^pending id=' /tmp/smoke-send.out >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -gt 120 ]; then
        cat /tmp/smoke-send.out
        fail "send did not become pending"
    fi
    sleep 1
done
pending=$(grep '^pending id=' /tmp/smoke-send.out | head -n 1)
pending=${pending#pending id=}
pending=${pending%% *}
aios approve "$pending" || fail "send approve failed"
wait "$child" || fail "send client failed"
cat /tmp/smoke-send.out
grep 'not configured' /tmp/smoke-send.out >/dev/null || fail "send was not refused as not configured"
printf '%s\n' "SMOKE_SEND_NOT_CONFIGURED"

printf '%s\n' "--- audit list ---"
aios audit list || fail "audit list failed"
printf '%s\n' "--- audit verify ---"
aios audit verify || fail "audit verify failed"
printf '%s\n' "SMOKE_VERIFY_OK"

printf '%s\n' "--- voice status ---"
i=0
while ! aios voice status >/tmp/smoke-voice.out 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -gt 20 ]; then
        fail "voice service did not start"
    fi
    sleep 1
done
cat /tmp/smoke-voice.out
grep 'voice: stt=' /tmp/smoke-voice.out >/dev/null || fail "voice status missing"
printf '%s\n' "SMOKE_VOICE_OK"

printf '%s\n' "--- gui frame ---"
aios gui --once /tmp/smoke-gui.ppm >/tmp/smoke-gui.out || fail "gui failed"
cat /tmp/smoke-gui.out
grep "Built by Axe's Era Enterprises" /tmp/smoke-gui.out >/dev/null || fail "brand missing"
grep 'panel: approval' /tmp/smoke-gui.out >/dev/null || fail "approval panel missing"
grep 'panel: audit' /tmp/smoke-gui.out >/dev/null || fail "audit panel missing"
grep 'panel: launcher' /tmp/smoke-gui.out >/dev/null || fail "launcher missing"
test -s /tmp/smoke-gui.ppm || fail "gui frame missing"
printf '%s\n' "SMOKE_GUI_OK"

printf '%s\n' "SMOKE_OK"
poweroff -f
