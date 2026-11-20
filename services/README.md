# Services

Long-running system programs live here. Buildroot packages under `br2-external/package/` install them into the image. The packages stay thin so the sources can be read without opening a Buildroot tree.

## Present

`ai-os-init/` is PID 1. It mounts the early filesystems, starts `aios-auditd`, prints the banner, and respawns a shell.

`aios-auditd/` is the permission and audit daemon. It keeps the hash-chained log and applies `/etc/aios/policy.conf`. See [docs/audit-and-permissions.md](../docs/audit-and-permissions.md).

`aios-net` is the connector client (`services/aios-net/`). The audit daemon runs it after a network action is allowed. It is not a model and it does not call a cloud LLM.

`aios-voiced/` listens for push-to-talk and wake requests, runs `aios ask` or `aios do`, and speaks the result. See [docs/voice-and-gui.md](../docs/voice-and-gui.md).

`aios-gui/` draws the chat, approval, audit, and launcher frame.

## Planned

| Service | Role |
| --- | --- |
| Memory and context | On-device, permissioned personal memory |
| Agent runtime | Operates programs and the UI, with confirmation, and must call the audit daemon |
| Model scheduler | Local small model via llama.cpp; cloud only with consent, recorded in the audit log |

Do not add model code or weights yet.
