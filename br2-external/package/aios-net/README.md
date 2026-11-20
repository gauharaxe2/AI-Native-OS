# aios-net

`aios-net` is the connector network client. `aios-auditd` executes it after a request is allowed. It speaks SMTP, IMAP, and HTTP with optional TLS. Endpoints come from `/etc/aios/net.conf`. User names, passwords, and tokens come from `/var/lib/aios/secrets` at runtime and are not written to the audit log.

The client connects to the configured host. It does not read proxy variables.
