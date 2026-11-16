# Memory and connectors

Personal memory is an append-only file at `/var/lib/aios/memory/memories.jsonl`. `memory.remember` and `memory.recall` are low risk. `memory.forget` waits for approval, and `aios undo` restores the line. Set `enabled=0` in `/etc/aios/memory.conf` to stop storing and recalling.

`aios ask` and `aios do` search that file and add matching lines to the model prompt as `Memory: ...`. The search words are the words in the request.

`search.files` looks at file names and contents under `/root`, `/tmp`, notes, todos, and drafts. `search.notes` and `search.memory` are the same kind of read. None of them look in `/var/lib/aios/secrets`.

Connectors are declared in `/usr/lib/aios/connectors/*.json`. `aios connectors` prints each one and whether `/var/lib/aios/secrets/<name>` exists. That directory is mode `0700`. Secret files are never copied into the audit log.

Email and social drafts are written under `/var/lib/aios/drafts`. `net.email.send`, `net.social.post`, and `net.web.query` always wait for `aios approve`. With no credentials they finish as `not configured`. A credential file still does not open a network connection.
