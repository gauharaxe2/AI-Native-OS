# Memory and connectors

Personal memory is an append-only file at `/var/lib/aios/memory/memories.jsonl`. `memory.remember` and `memory.recall` are low risk. `memory.forget` waits for approval, and `aios undo` restores the line. Set `enabled=0` in `/etc/aios/memory.conf` to stop storing and recalling.

`aios ask` and `aios do` search that file and add matching lines to the model prompt as `Memory: ...`. The search words are the words in the request.

`search.files` looks at file names and contents under `/root`, `/tmp`, notes, todos, and drafts. `search.notes` and `search.memory` are the same kind of read. None of them look in `/var/lib/aios/secrets`.

Connectors are declared in `/usr/lib/aios/connectors/*.json`. `aios connectors` prints each one and whether `/var/lib/aios/secrets/<name>` exists. That directory is mode `0700`. Secret files are never copied into the audit log.

Email and social drafts are written under `/var/lib/aios/drafts`. `net.email.send`, `net.social.post`, and `net.web.query` always wait for `aios approve`. List and read are logged and allowed. With no credentials they finish as `not configured`, and `aios-net` is not started.

`aios-net` is the network client. `aios-auditd` runs it only after the policy decision is allow. Endpoints live in `/etc/aios/net.conf` (`AIOS_NET_CONF` in tests). Credentials are read from the secrets file at runtime. The audit result is a short status such as `sent to ada@example.test` or `query ok`. It does not include the secret path or the secret values.

The client opens a TCP connection to the configured host. It does not read `http_proxy`, `https_proxy`, or `ALL_PROXY`. `email.smtp_security` and `email.imap_security` are `plain`, `starttls`, or `tls`. Email send is SMTP. Email list and read are IMAP. Web search is HTTP GET or POST to `web.url`, with the query in `web.query_param`. A social post is the same kind of HTTP call to `social.url`, with the text in `social.text_field` and a bearer token when `token` is set. `https://` and `security=tls` use TLS. `tls_verify=1` checks the server certificate. `ca_file` adds one trust anchor. `timeout_ms` bounds the connect and the read.

An empty host or URL is `not configured` even when the secret file exists. A send target is `to=addr subject=text body=text`, or any text that contains one address. Undo of a send, post, or query is `irreversible`.

This client is not a cloud model. `model.cloud` stays an audit stub and does not open a connection.
