# Actions and skills

`aios do` turns a sentence into one registered skill. Skills live in `/usr/lib/aios/skills/*.json`. Each file names the skill, its arguments, the audit action it maps to, and its risk.

Every call goes through `aios-auditd` before anything changes:

| Policy | What happens |
| --- | --- |
| allow | The action runs and is appended to the hash chain. |
| ask | The client stays pending until `aios approve` or `aios deny`. |
| deny | The action is refused and the refusal is logged. |

`file.create` and `notes.add` are low risk and run immediately. `file.delete`, `file.move`, and `file.sort` are high risk, so they wait. `system.poweroff` stays denied. A delete copies the file into `/var/lib/aios/backups` first. `aios undo <id>` puts a delete back, or moves a sorted folder back.

Notes and todos are files under `/var/lib/aios/notes`. `notes.done` moves a file into `notes/done`.

## Choosing a skill

`aios do` asks `aios-modeld` for one JSON object:

```text
{"skill":"note.add","arguments":{"name":"test"}}
```

The name must exist in the registry. The reply is never passed to a shell. SmolLM2-135M often misses that format, so keyword rules cover the core skills. The output says which path decided:

```text
path: fallback
model: none
skill: note.add
action: notes.add
target: test
risk: low
```

`path: model` means the registry accepted the model's skill because no keyword rule matched. `aios do --dry-run` prints the plan and does not call the audit daemon. `aios skills` lists the registry.

Reads (`file.list`, `sys.info`, `notes.list`, `text.words`) are logged, then the agent prints the data. `text.fix` is logged and then sends the file to the local model, which writes its own `model.local` record.
