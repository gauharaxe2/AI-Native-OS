/* Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org */
/* Connector network client. aios-auditd runs this only after an allow.
 * Credentials stay in the secrets file. They are never printed.
 * Connections go to the host in net.conf. Proxy variables are ignored.
 */
#define _GNU_SOURCE

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>

#include <openssl/err.h>
#include <openssl/ssl.h>

static char g_hide_a[160];
static char g_hide_b[160];
static int g_io_timeout;

struct conn {
	int fd;
	SSL *ssl;
	SSL_CTX *ctx;
	int timeout_ms;
};

struct cfg {
	int timeout_ms;
	char smtp_host[128];
	int smtp_port;
	char smtp_security[16];
	char imap_host[128];
	int imap_port;
	char imap_security[16];
	char email_ca[256];
	int email_verify;
	char web_url[300];
	char web_method[8];
	char web_param[32];
	char web_ca[256];
	int web_verify;
	char social_url[300];
	char social_method[8];
	char social_field[32];
	char social_ca[256];
	int social_verify;
};

struct url {
	int https;
	char host[128];
	int port;
	char path[512];
};

static void finish(int code, const char *msg)
{
	if (msg == NULL || msg[0] == '\0')
		msg = "error network";
	if ((g_hide_a[0] != '\0' && strlen(g_hide_a) >= 6 && strstr(msg, g_hide_a) != NULL) ||
	    (g_hide_b[0] != '\0' && strlen(g_hide_b) >= 6 && strstr(msg, g_hide_b) != NULL)) {
		printf("error redacted\n");
		exit(1);
	}
	printf("%s\n", msg);
	exit(code);
}

static void remember_secret(const char *value)
{
	if (value == NULL || value[0] == '\0')
		return;
	if (g_hide_a[0] == '\0')
		snprintf(g_hide_a, sizeof g_hide_a, "%s", value);
	else if (g_hide_b[0] == '\0')
		snprintf(g_hide_b, sizeof g_hide_b, "%s", value);
}

static int kv_get(const char *path, const char *key, char *dst, size_t dstlen)
{
	FILE *file;
	char line[512];
	size_t klen;

	if (dstlen == 0)
		return -1;
	file = fopen(path, "r");
	if (file == NULL)
		return -1;
	klen = strlen(key);
	while (fgets(line, sizeof line, file) != NULL) {
		char *eq;
		size_t n;

		if (line[0] == '#' || line[0] == '\n')
			continue;
		eq = strchr(line, '=');
		if (eq == NULL)
			continue;
		if ((size_t)(eq - line) != klen || strncmp(line, key, klen) != 0)
			continue;
		eq++;
		n = strlen(eq);
		while (n > 0 && (eq[n - 1] == '\n' || eq[n - 1] == '\r')) {
			eq[n - 1] = '\0';
			n--;
		}
		if (n >= dstlen) {
			fclose(file);
			return -1;
		}
		memcpy(dst, eq, n + 1);
		fclose(file);
		return 0;
	}
	fclose(file);
	return -1;
}

static void cfg_defaults(struct cfg *cfg)
{
	memset(cfg, 0, sizeof *cfg);
	cfg->timeout_ms = 8000;
	cfg->smtp_port = 587;
	snprintf(cfg->smtp_security, sizeof cfg->smtp_security, "starttls");
	cfg->imap_port = 993;
	snprintf(cfg->imap_security, sizeof cfg->imap_security, "tls");
	cfg->email_verify = 1;
	snprintf(cfg->web_method, sizeof cfg->web_method, "GET");
	snprintf(cfg->web_param, sizeof cfg->web_param, "q");
	cfg->web_verify = 1;
	snprintf(cfg->social_method, sizeof cfg->social_method, "POST");
	snprintf(cfg->social_field, sizeof cfg->social_field, "text");
	cfg->social_verify = 1;
}

static int parse_bool(const char *value, int fallback)
{
	if (value == NULL || value[0] == '\0')
		return fallback;
	if (strcmp(value, "0") == 0 || strcasecmp(value, "no") == 0)
		return 0;
	if (strcmp(value, "1") == 0 || strcasecmp(value, "yes") == 0)
		return 1;
	return fallback;
}

static void load_str(const char *path, const char *key, char *dst, size_t dstlen)
{
	char buf[300];

	buf[0] = '\0';
	if (kv_get(path, key, buf, sizeof buf) != 0)
		return;
	if (strlen(buf) >= dstlen)
		return;
	memcpy(dst, buf, strlen(buf) + 1);
}

static void load_cfg(const char *path, struct cfg *cfg)
{
	char buf[64];

	cfg_defaults(cfg);
	if (path == NULL || path[0] == '\0')
		return;
	buf[0] = '\0';
	if (kv_get(path, "timeout_ms", buf, sizeof buf) == 0) {
		int ms = atoi(buf);
		if (ms >= 200 && ms <= 60000)
			cfg->timeout_ms = ms;
	}
	load_str(path, "email.smtp_host", cfg->smtp_host, sizeof cfg->smtp_host);
	buf[0] = '\0';
	if (kv_get(path, "email.smtp_port", buf, sizeof buf) == 0 && buf[0] != '\0')
		cfg->smtp_port = atoi(buf);
	load_str(path, "email.smtp_security", cfg->smtp_security, sizeof cfg->smtp_security);
	load_str(path, "email.imap_host", cfg->imap_host, sizeof cfg->imap_host);
	buf[0] = '\0';
	if (kv_get(path, "email.imap_port", buf, sizeof buf) == 0 && buf[0] != '\0')
		cfg->imap_port = atoi(buf);
	load_str(path, "email.imap_security", cfg->imap_security, sizeof cfg->imap_security);
	load_str(path, "email.ca_file", cfg->email_ca, sizeof cfg->email_ca);
	buf[0] = '\0';
	if (kv_get(path, "email.tls_verify", buf, sizeof buf) == 0)
		cfg->email_verify = parse_bool(buf, cfg->email_verify);
	load_str(path, "web.url", cfg->web_url, sizeof cfg->web_url);
	load_str(path, "web.method", cfg->web_method, sizeof cfg->web_method);
	load_str(path, "web.query_param", cfg->web_param, sizeof cfg->web_param);
	load_str(path, "web.ca_file", cfg->web_ca, sizeof cfg->web_ca);
	buf[0] = '\0';
	if (kv_get(path, "web.tls_verify", buf, sizeof buf) == 0)
		cfg->web_verify = parse_bool(buf, cfg->web_verify);
	load_str(path, "social.url", cfg->social_url, sizeof cfg->social_url);
	load_str(path, "social.method", cfg->social_method, sizeof cfg->social_method);
	load_str(path, "social.text_field", cfg->social_field, sizeof cfg->social_field);
	load_str(path, "social.ca_file", cfg->social_ca, sizeof cfg->social_ca);
	buf[0] = '\0';
	if (kv_get(path, "social.tls_verify", buf, sizeof buf) == 0)
		cfg->social_verify = parse_bool(buf, cfg->social_verify);
	if (cfg->web_param[0] == '\0')
		snprintf(cfg->web_param, sizeof cfg->web_param, "q");
	if (cfg->social_field[0] == '\0')
		snprintf(cfg->social_field, sizeof cfg->social_field, "text");
}

static int conn_wait(struct conn *c, int writing)
{
	struct pollfd pfd;
	int rc;

	pfd.fd = c->fd;
	pfd.events = writing ? POLLOUT : POLLIN;
	for (;;) {
		rc = poll(&pfd, 1, c->timeout_ms);
		if (rc < 0 && errno == EINTR)
			continue;
		if (rc == 0) {
			g_io_timeout = 1;
			return -2;
		}
		if (rc < 0)
			return -1;
		/* POLLHUP can arrive together with the last buffered bytes. */
		if (pfd.revents & POLLIN)
			return 0;
		if (pfd.revents & POLLHUP)
			return 0;
		if (pfd.revents & (POLLERR | POLLNVAL))
			return -1;
		return 0;
	}
}

static int conn_read(struct conn *c, void *buf, int len)
{
	if (len <= 0)
		return -1;
	if (c->ssl == NULL) {
		int n;
		if (conn_wait(c, 0) != 0)
			return g_io_timeout ? -2 : -1;
		n = (int)recv(c->fd, buf, (size_t)len, 0);
		if (n == 0)
			return 0;
		if (n < 0)
			return -1;
		return n;
	}
	for (;;) {
		int n = SSL_read(c->ssl, buf, len);
		int err;
		if (n > 0)
			return n;
		err = SSL_get_error(c->ssl, n);
		if (err == SSL_ERROR_WANT_READ) {
			if (conn_wait(c, 0) != 0)
				return g_io_timeout ? -2 : -1;
			continue;
		}
		if (err == SSL_ERROR_WANT_WRITE) {
			if (conn_wait(c, 1) != 0)
				return g_io_timeout ? -2 : -1;
			continue;
		}
		if (err == SSL_ERROR_ZERO_RETURN)
			return 0;
		return -1;
	}
}

static int conn_write_all(struct conn *c, const void *buf, int len)
{
	const char *p = buf;
	int off = 0;

	while (off < len) {
		int n;
		if (c->ssl == NULL) {
			if (conn_wait(c, 1) != 0)
				return g_io_timeout ? -2 : -1;
			n = (int)send(c->fd, p + off, (size_t)(len - off), MSG_NOSIGNAL);
			if (n <= 0)
				return -1;
		} else {
			n = SSL_write(c->ssl, p + off, len - off);
			if (n > 0) {
				off += n;
				continue;
			}
			{
				int err = SSL_get_error(c->ssl, n);
				if (err == SSL_ERROR_WANT_READ) {
					if (conn_wait(c, 0) != 0)
						return g_io_timeout ? -2 : -1;
					continue;
				}
				if (err == SSL_ERROR_WANT_WRITE) {
					if (conn_wait(c, 1) != 0)
						return g_io_timeout ? -2 : -1;
					continue;
				}
			}
			return -1;
		}
		off += n;
	}
	return 0;
}

static int conn_printf(struct conn *c, const char *fmt, ...)
{
	char buf[1400];
	int n;
	va_list ap;

	va_start(ap, fmt);
	n = vsnprintf(buf, sizeof buf, fmt, ap);
	va_end(ap);
	if (n < 0 || (size_t)n >= sizeof buf)
		return -1;
	return conn_write_all(c, buf, n);
}

static int conn_readline(struct conn *c, char *buf, size_t len)
{
	size_t n = 0;

	if (len < 2)
		return -1;
	while (n + 1 < len) {
		char ch;
		int r = conn_read(c, &ch, 1);
		if (r == 0)
			return -1;
		if (r < 0)
			return r;
		if (ch == '\n') {
			if (n > 0 && buf[n - 1] == '\r')
				n--;
			buf[n] = '\0';
			return 0;
		}
		buf[n++] = ch;
	}
	return -1;
}

static int conn_read_full(struct conn *c, char *buf, int len)
{
	int got = 0;

	while (got < len) {
		int r = conn_read(c, buf + got, len - got);
		if (r <= 0)
			return -1;
		got += r;
	}
	return 0;
}

static void conn_close(struct conn *c)
{
	if (c->ssl != NULL) {
		SSL_free(c->ssl);
		c->ssl = NULL;
	}
	if (c->ctx != NULL) {
		SSL_CTX_free(c->ctx);
		c->ctx = NULL;
	}
	if (c->fd >= 0) {
		close(c->fd);
		c->fd = -1;
	}
}

static int tcp_connect(const char *host, int port, int timeout_ms)
{
	struct addrinfo hints;
	struct addrinfo *res = NULL;
	struct addrinfo *rp;
	char portstr[16];
	int fd = -1;
	int rc;

	if (host == NULL || host[0] == '\0' || port <= 0 || port > 65535)
		return -1;
	snprintf(portstr, sizeof portstr, "%d", port);
	memset(&hints, 0, sizeof hints);
	hints.ai_family = AF_UNSPEC;
	hints.ai_socktype = SOCK_STREAM;
	rc = getaddrinfo(host, portstr, &hints, &res);
	if (rc != 0)
		return -1;
	for (rp = res; rp != NULL; rp = rp->ai_next) {
		int flags;
		int err = 0;
		socklen_t errlen = sizeof err;

		fd = socket(rp->ai_family, rp->ai_socktype, rp->ai_protocol);
		if (fd < 0)
			continue;
		flags = fcntl(fd, F_GETFL, 0);
		if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) != 0) {
			close(fd);
			fd = -1;
			continue;
		}
		rc = connect(fd, rp->ai_addr, rp->ai_addrlen);
		if (rc != 0 && errno != EINPROGRESS) {
			close(fd);
			fd = -1;
			continue;
		}
		if (rc != 0) {
			struct pollfd pfd;
			pfd.fd = fd;
			pfd.events = POLLOUT;
			rc = poll(&pfd, 1, timeout_ms);
			if (rc <= 0) {
				if (rc == 0)
					g_io_timeout = 1;
				close(fd);
				fd = -1;
				continue;
			}
			if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &errlen) != 0 || err != 0) {
				close(fd);
				fd = -1;
				continue;
			}
		}
		if (fcntl(fd, F_SETFL, flags) != 0) {
			close(fd);
			fd = -1;
			continue;
		}
		break;
	}
	freeaddrinfo(res);
	return fd;
}

static int tls_wrap(struct conn *c, const char *host, int verify, const char *ca_file)
{
	int rc;
	int err;

	c->ctx = SSL_CTX_new(TLS_client_method());
	if (c->ctx == NULL)
		return -1;
	SSL_CTX_set_min_proto_version(c->ctx, TLS1_2_VERSION);
	if (verify)
		SSL_CTX_set_verify(c->ctx, SSL_VERIFY_PEER, NULL);
	else
		SSL_CTX_set_verify(c->ctx, SSL_VERIFY_NONE, NULL);
	SSL_CTX_set_default_verify_paths(c->ctx);
	if (ca_file != NULL && ca_file[0] != '\0') {
		if (SSL_CTX_load_verify_locations(c->ctx, ca_file, NULL) != 1)
			return -1;
	}
	c->ssl = SSL_new(c->ctx);
	if (c->ssl == NULL)
		return -1;
	if (SSL_set_fd(c->ssl, c->fd) != 1)
		return -1;
	SSL_set_tlsext_host_name(c->ssl, host);
	if (verify)
		SSL_set1_host(c->ssl, host);
	{
		int flags = fcntl(c->fd, F_GETFL, 0);
		if (flags >= 0)
			fcntl(c->fd, F_SETFL, flags | O_NONBLOCK);
	}
	for (;;) {
		rc = SSL_connect(c->ssl);
		if (rc == 1)
			return 0;
		err = SSL_get_error(c->ssl, rc);
		if (err == SSL_ERROR_WANT_READ) {
			if (conn_wait(c, 0) != 0)
				return -1;
			continue;
		}
		if (err == SSL_ERROR_WANT_WRITE) {
			if (conn_wait(c, 1) != 0)
				return -1;
			continue;
		}
		return -1;
	}
}

static int open_conn(struct conn *c, const char *host, int port, const char *security,
	int verify, const char *ca, int timeout_ms)
{
	memset(c, 0, sizeof *c);
	c->fd = -1;
	c->timeout_ms = timeout_ms;
	g_io_timeout = 0;
	c->fd = tcp_connect(host, port, timeout_ms);
	if (c->fd < 0)
		return g_io_timeout ? -2 : -1;
	/* A failed earlier address must not turn a later success into a timeout. */
	g_io_timeout = 0;
	if (strcmp(security, "tls") == 0) {
		if (tls_wrap(c, host, verify, ca) != 0) {
			conn_close(c);
			return g_io_timeout ? -2 : -3;
		}
	} else if (strcmp(security, "plain") != 0 && strcmp(security, "starttls") != 0) {
		conn_close(c);
		return -1;
	}
	return 0;
}

static int io_fail(int rc, const char *what)
{
	if (rc == -2 || g_io_timeout)
		finish(1, "error timeout");
	if (rc == -3)
		finish(1, "error tls");
	finish(1, what);
	return -1;
}

static int b64_encode(const unsigned char *in, size_t inlen, char *out, size_t outlen)
{
	static const char tbl[] =
		"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	size_t need = 4 * ((inlen + 2) / 3) + 1;
	size_t i = 0;
	size_t o = 0;

	if (outlen < need)
		return -1;
	while (i + 3 <= inlen) {
		unsigned v = ((unsigned)in[i] << 16) | ((unsigned)in[i + 1] << 8) | in[i + 2];
		out[o++] = tbl[(v >> 18) & 63];
		out[o++] = tbl[(v >> 12) & 63];
		out[o++] = tbl[(v >> 6) & 63];
		out[o++] = tbl[v & 63];
		i += 3;
	}
	if (i < inlen) {
		unsigned v = (unsigned)in[i] << 16;
		out[o++] = tbl[(v >> 18) & 63];
		if (i + 1 < inlen) {
			v |= (unsigned)in[i + 1] << 8;
			out[o++] = tbl[(v >> 12) & 63];
			out[o++] = tbl[(v >> 6) & 63];
		} else {
			out[o++] = tbl[(v >> 12) & 63];
			out[o++] = '=';
		}
		out[o++] = '=';
	}
	out[o] = '\0';
	return 0;
}

static int url_encode(const char *in, char *out, size_t outlen)
{
	static const char hex[] = "0123456789ABCDEF";
	size_t o = 0;

	for (; *in != '\0'; in++) {
		unsigned char c = (unsigned char)*in;
		int safe = isalnum(c) || c == '-' || c == '_' || c == '.' || c == '~';
		if (safe) {
			if (o + 2 > outlen)
				return -1;
			out[o++] = (char)c;
		} else {
			if (o + 4 > outlen)
				return -1;
			out[o++] = '%';
			out[o++] = hex[c >> 4];
			out[o++] = hex[c & 15];
		}
	}
	if (o >= outlen)
		return -1;
	out[o] = '\0';
	return 0;
}

static int name_token(const char *s)
{
	if (s == NULL || s[0] == '\0')
		return 0;
	while (*s) {
		unsigned char c = (unsigned char)*s;
		if (!(isalnum(c) || c == '.' || c == '_' || c == '-'))
			return 0;
		s++;
	}
	return 1;
}

static int good_addr(const char *s)
{
	const char *at;
	if (s == NULL || strchr(s, ' ') != NULL || strchr(s, '\r') != NULL || strchr(s, '\n') != NULL)
		return 0;
	at = strchr(s, '@');
	if (at == NULL || at == s || at[1] == '\0' || strchr(at + 1, '@') != NULL)
		return 0;
	if (strchr(s, '<') || strchr(s, '>') || strchr(s, '"'))
		return 0;
	return 1;
}

static void scrub_text(char *s)
{
	char *r;
	for (r = s; *r != '\0'; r++) {
		if (*r == '\r' || *r == '\n' || *r == '"')
			*r = ' ';
	}
}

static int smtp_code(struct conn *c, int *code)
{
	char line[512];

	*code = 0;
	for (;;) {
		int rc = conn_readline(c, line, sizeof line);
		if (rc != 0)
			return rc;
		if (strlen(line) < 4 || !isdigit((unsigned char)line[0]) ||
		    !isdigit((unsigned char)line[1]) || !isdigit((unsigned char)line[2]))
			return -1;
		*code = (line[0] - '0') * 100 + (line[1] - '0') * 10 + (line[2] - '0');
		if (line[3] == ' ')
			return 0;
		if (line[3] != '-')
			return -1;
	}
}

static int smtp_expect(struct conn *c, int want)
{
	int code = 0;
	int rc = smtp_code(c, &code);
	if (rc != 0)
		return rc;
	if (code != want)
		return -1;
	return 0;
}

static void smtp_starttls(struct conn *c, const char *host, int verify, const char *ca)
{
	int rc;
	if (conn_printf(c, "STARTTLS\r\n") != 0)
		io_fail(-1, "error smtp");
	rc = smtp_expect(c, 220);
	if (rc != 0)
		io_fail(rc, "error smtp");
	if (tls_wrap(c, host, verify, ca) != 0)
		finish(1, g_io_timeout ? "error timeout" : "error tls");
}

static void smtp_ehlo(struct conn *c)
{
	int rc;
	if (conn_printf(c, "EHLO aios\r\n") != 0)
		io_fail(-1, "error smtp");
	rc = smtp_expect(c, 250);
	if (rc != 0)
		io_fail(rc, "error smtp");
}

static void cmd_email_send(struct cfg *cfg, const char *secret, const char *target)
{
	char user[128], password[128], from[128], to[128], subject[80], body[180];
	char b64[400];
	struct conn c;
	int rc;
	const char *sec;

	user[0] = password[0] = from[0] = '\0';
	kv_get(secret, "user", user, sizeof user);
	kv_get(secret, "password", password, sizeof password);
	kv_get(secret, "from", from, sizeof from);
	remember_secret(password);
	if (cfg->smtp_host[0] == '\0' || user[0] == '\0' || password[0] == '\0')
		finish(2, "not configured");
	if (from[0] == '\0')
		snprintf(from, sizeof from, "%s", user);
	if (!good_addr(from))
		finish(1, "error smtp from");
	to[0] = subject[0] = body[0] = '\0';
	if (strncmp(target, "to=", 3) == 0) {
		const char *sub = strstr(target, " subject=");
		const char *bod = strstr(target, " body=");
		size_t n;
		if (sub == NULL || bod == NULL || bod < sub)
			finish(1, "error bad target");
		n = (size_t)(sub - (target + 3));
		if (n == 0 || n >= sizeof to)
			finish(1, "error bad target");
		memcpy(to, target + 3, n);
		to[n] = '\0';
		n = (size_t)(bod - (sub + 9));
		if (n >= sizeof subject)
			finish(1, "error bad target");
		memcpy(subject, sub + 9, n);
		subject[n] = '\0';
		snprintf(body, sizeof body, "%s", bod + 6);
	} else {
		const char *p = target;
		int found = 0;
		while (*p != '\0') {
			const char *start;
			size_t n;
			size_t i;
			while (*p == ' ')
				p++;
			start = p;
			while (*p != '\0' && *p != ' ')
				p++;
			n = (size_t)(p - start);
			for (i = 0; i < n; i++) {
				if (start[i] == '@' && n < sizeof to) {
					memcpy(to, start, n);
					to[n] = '\0';
					found = 1;
					break;
				}
			}
			if (found)
				break;
		}
		if (!found) {
			kv_get(secret, "to", to, sizeof to);
		}
		snprintf(body, sizeof body, "%s", target);
		snprintf(subject, sizeof subject, "%s", body);
	}
	scrub_text(subject);
	scrub_text(body);
	if (!good_addr(to))
		finish(1, "error bad target");
	if (strlen(subject) > 60)
		subject[60] = '\0';
	sec = cfg->smtp_security;
	rc = open_conn(&c, cfg->smtp_host, cfg->smtp_port, sec, cfg->email_verify,
		cfg->email_ca, cfg->timeout_ms);
	if (rc != 0)
		io_fail(rc, "error smtp");
	rc = smtp_expect(&c, 220);
	if (rc != 0) {
		conn_close(&c);
		io_fail(rc, "error smtp");
	}
	smtp_ehlo(&c);
	if (strcmp(sec, "starttls") == 0) {
		smtp_starttls(&c, cfg->smtp_host, cfg->email_verify, cfg->email_ca);
		smtp_ehlo(&c);
	}
	{
		unsigned char plain[300];
		size_t ulen = strlen(user);
		size_t plen = strlen(password);
		if (ulen + plen + 2 >= sizeof plain)
			finish(1, "error smtp");
		plain[0] = 0;
		memcpy(plain + 1, user, ulen);
		plain[1 + ulen] = 0;
		memcpy(plain + 2 + ulen, password, plen);
		if (b64_encode(plain, ulen + plen + 2, b64, sizeof b64) != 0)
			finish(1, "error smtp");
		memset(plain, 0, ulen + plen + 2);
	}
	if (conn_printf(&c, "AUTH PLAIN %s\r\n", b64) != 0) {
		conn_close(&c);
		finish(1, "error smtp");
	}
	rc = smtp_expect(&c, 235);
	if (rc != 0) {
		conn_close(&c);
		finish(1, g_io_timeout ? "error timeout" : "error smtp auth");
	}
	if (conn_printf(&c, "MAIL FROM:<%s>\r\n", from) != 0 || smtp_expect(&c, 250) != 0 ||
	    conn_printf(&c, "RCPT TO:<%s>\r\n", to) != 0 || smtp_expect(&c, 250) != 0 ||
	    conn_printf(&c, "DATA\r\n") != 0 || smtp_expect(&c, 354) != 0) {
		conn_close(&c);
		finish(1, g_io_timeout ? "error timeout" : "error smtp");
	}
	if (conn_printf(&c, "From: <%s>\r\nTo: <%s>\r\nSubject: %s\r\n\r\n%s\r\n.\r\n",
		from, to, subject, body) != 0 || smtp_expect(&c, 250) != 0) {
		conn_close(&c);
		finish(1, g_io_timeout ? "error timeout" : "error smtp");
	}
	conn_printf(&c, "QUIT\r\n");
	conn_close(&c);
	{
		char msg[180];
		snprintf(msg, sizeof msg, "sent to %s", to);
		finish(0, msg);
	}
}

static int imap_transact(struct conn *c, const char *tag, const char *command,
	char *extra, size_t extra_len, int *literal_bytes)
{
	char line[1024];
	size_t used = 0;
	size_t taglen = strlen(tag);

	if (extra != NULL && extra_len > 0)
		extra[0] = '\0';
	if (literal_bytes != NULL)
		*literal_bytes = 0;
	if (conn_printf(c, "%s %s\r\n", tag, command) != 0)
		return g_io_timeout ? -2 : -1;
	for (;;) {
		char *brace;
		int rc = conn_readline(c, line, sizeof line);
		if (rc != 0)
			return rc;
		brace = strrchr(line, '{');
		if (brace != NULL && brace[1] != '\0') {
			char *end = NULL;
			long n = strtol(brace + 1, &end, 10);
			if (end != NULL && *end == '}' && end[1] == '\0' && n >= 0 && n <= 8192) {
				char lit[8192];
				if (n > 0 && conn_read_full(c, lit, (int)n) != 0)
					return g_io_timeout ? -2 : -1;
				if (literal_bytes != NULL)
					*literal_bytes += (int)n;
				if (extra != NULL && used + (size_t)n + 1 < extra_len) {
					if (n > 0)
						memcpy(extra + used, lit, (size_t)n);
					used += (size_t)n;
					extra[used] = '\0';
				}
				continue;
			}
		}
		if (strncmp(line, tag, taglen) == 0 && line[taglen] == ' ') {
			if (strncmp(line + taglen + 1, "OK", 2) == 0)
				return 0;
			return -1;
		}
		if (extra != NULL && used + strlen(line) + 2 < extra_len) {
			size_t n = strlen(line);
			memcpy(extra + used, line, n);
			used += n;
			extra[used++] = '\n';
			extra[used] = '\0';
		}
	}
}

static void imap_login(struct conn *c, const char *security, const char *host,
	int verify, const char *ca, const char *user, const char *password)
{
	char line[512];
	char cmd[400];
	int rc;

	rc = conn_readline(c, line, sizeof line);
	if (rc != 0)
		io_fail(rc, "error imap");
	if (strncmp(line, "* OK", 4) != 0 && strncmp(line, "* PREAUTH", 9) != 0)
		finish(1, "error imap");
	if (strcmp(security, "starttls") == 0) {
		rc = imap_transact(c, "a000", "STARTTLS", NULL, 0, NULL);
		if (rc != 0)
			io_fail(rc, "error imap");
		if (tls_wrap(c, host, verify, ca) != 0)
			finish(1, g_io_timeout ? "error timeout" : "error tls");
	}
	if (strchr(user, '"') != NULL || strchr(password, '"') != NULL ||
	    strchr(user, '\\') != NULL || strchr(password, '\\') != NULL)
		finish(1, "error imap");
	snprintf(cmd, sizeof cmd, "LOGIN \"%s\" \"%s\"", user, password);
	rc = imap_transact(c, "a001", cmd, NULL, 0, NULL);
	if (rc != 0)
		finish(1, g_io_timeout ? "error timeout" : "error imap auth");
}

static void cmd_email_list(struct cfg *cfg, const char *secret, const char *target)
{
	char user[128], password[128], extra[2048], cmd[128];
	struct conn c;
	int rc;
	int count;
	const char *box = target;

	kv_get(secret, "user", user, sizeof user);
	kv_get(secret, "password", password, sizeof password);
	remember_secret(password);
	if (cfg->imap_host[0] == '\0' || user[0] == '\0' || password[0] == '\0')
		finish(2, "not configured");
	if (!name_token(box))
		box = "INBOX";
	rc = open_conn(&c, cfg->imap_host, cfg->imap_port, cfg->imap_security,
		cfg->email_verify, cfg->email_ca, cfg->timeout_ms);
	if (rc != 0)
		io_fail(rc, "error imap");
	imap_login(&c, cfg->imap_security, cfg->imap_host, cfg->email_verify,
		cfg->email_ca, user, password);
	snprintf(cmd, sizeof cmd, "SELECT %s", box);
	rc = imap_transact(&c, "a002", cmd, extra, sizeof extra, NULL);
	if (rc != 0) {
		conn_close(&c);
		io_fail(rc, "error imap");
	}
	rc = imap_transact(&c, "a003", "SEARCH ALL", extra, sizeof extra, NULL);
	if (rc != 0) {
		conn_close(&c);
		io_fail(rc, "error imap");
	}
	count = 0;
	{
		const char *p = strstr(extra, "SEARCH");
		if (p != NULL) {
			p += 6;
			while (*p != '\0') {
				if (isdigit((unsigned char)*p)) {
					count++;
					while (isdigit((unsigned char)*p))
						p++;
				} else {
					p++;
				}
			}
		}
	}
	conn_printf(&c, "a009 LOGOUT\r\n");
	conn_close(&c);
	{
		char msg[64];
		snprintf(msg, sizeof msg, "listed n=%d", count);
		finish(0, msg);
	}
}

static int all_digits(const char *s)
{
	if (s == NULL || s[0] == '\0')
		return 0;
	while (*s) {
		if (!isdigit((unsigned char)*s))
			return 0;
		s++;
	}
	return 1;
}

static void cmd_email_read(struct cfg *cfg, const char *secret, const char *target)
{
	char user[128], password[128], extra[2048], cmd[128];
	struct conn c;
	int rc;
	int nbytes = 0;

	kv_get(secret, "user", user, sizeof user);
	kv_get(secret, "password", password, sizeof password);
	remember_secret(password);
	if (cfg->imap_host[0] == '\0' || user[0] == '\0' || password[0] == '\0')
		finish(2, "not configured");
	if (!all_digits(target))
		finish(1, "error bad target");
	rc = open_conn(&c, cfg->imap_host, cfg->imap_port, cfg->imap_security,
		cfg->email_verify, cfg->email_ca, cfg->timeout_ms);
	if (rc != 0)
		io_fail(rc, "error imap");
	imap_login(&c, cfg->imap_security, cfg->imap_host, cfg->email_verify,
		cfg->email_ca, user, password);
	rc = imap_transact(&c, "a002", "SELECT INBOX", extra, sizeof extra, NULL);
	if (rc != 0) {
		conn_close(&c);
		io_fail(rc, "error imap");
	}
	snprintf(cmd, sizeof cmd, "FETCH %s BODY.PEEK[TEXT]", target);
	rc = imap_transact(&c, "a003", cmd, extra, sizeof extra, &nbytes);
	if (rc != 0) {
		conn_close(&c);
		io_fail(rc, "error imap");
	}
	conn_printf(&c, "a009 LOGOUT\r\n");
	conn_close(&c);
	{
		char msg[64];
		snprintf(msg, sizeof msg, "read id=%s bytes=%d", target, nbytes);
		finish(0, msg);
	}
}

static int parse_url(const char *s, struct url *u)
{
	const char *p = s;
	const char *slash;
	const char *hostend;
	char hostport[160];
	size_t n;
	char *colon;

	memset(u, 0, sizeof *u);
	if (strncmp(p, "https://", 8) == 0) {
		u->https = 1;
		u->port = 443;
		p += 8;
	} else if (strncmp(p, "http://", 7) == 0) {
		u->https = 0;
		u->port = 80;
		p += 7;
	} else {
		return -1;
	}
	if (strchr(p, '@') != NULL)
		return -1;
	slash = strchr(p, '/');
	hostend = slash != NULL ? slash : p + strlen(p);
	n = (size_t)(hostend - p);
	if (n == 0 || n >= sizeof hostport)
		return -1;
	memcpy(hostport, p, n);
	hostport[n] = '\0';
	colon = strrchr(hostport, ':');
	if (colon != NULL) {
		*colon = '\0';
		u->port = atoi(colon + 1);
		if (u->port <= 0 || u->port > 65535)
			return -1;
	}
	if (hostport[0] == '\0' || strlen(hostport) >= sizeof u->host)
		return -1;
	snprintf(u->host, sizeof u->host, "%s", hostport);
	if (slash == NULL)
		snprintf(u->path, sizeof u->path, "/");
	else if (strlen(slash) >= sizeof u->path)
		return -1;
	else
		snprintf(u->path, sizeof u->path, "%s", slash);
	return 0;
}

static void http_call(struct cfg *cfg, const char *url_text, const char *method,
	const char *ca, int verify, const char *token, const char *query_or_body,
	const char *field, int search)
{
	struct url u;
	struct conn c;
	char encoded[600];
	char req[1800];
	char line[512];
	char body[800];
	char snippet[96];
	int rc;
	int status = 0;
	int content_length = -1;
	int got = 0;
	int post;
	const char *security;
	const char *http_method;
	size_t i;
	size_t o;

	if (url_text == NULL || url_text[0] == '\0')
		finish(2, "not configured");
	if (parse_url(url_text, &u) != 0)
		finish(1, "error bad endpoint");
	if (url_encode(query_or_body, encoded, sizeof encoded) != 0)
		finish(1, "error bad target");
	if (!name_token(field))
		finish(1, "error bad endpoint");
	post = (strcasecmp(method, "POST") == 0);
	http_method = post ? "POST" : "GET";
	security = u.https ? "tls" : "plain";
	rc = open_conn(&c, u.host, u.port, security, verify, ca, cfg->timeout_ms);
	if (rc != 0)
		io_fail(rc, "error http");
	if (!post) {
		char path[700];
		const char *join = strchr(u.path, '?') != NULL ? "&" : "?";
		if (snprintf(path, sizeof path, "%s%s%s=%s", u.path, join, field, encoded) >= (int)sizeof path) {
			conn_close(&c);
			finish(1, "error bad target");
		}
		if (token != NULL && token[0] != '\0') {
			rc = snprintf(req, sizeof req,
				"%s %s HTTP/1.0\r\nHost: %s:%d\r\nUser-Agent: aios-net\r\n"
				"Authorization: Bearer %s\r\nConnection: close\r\n\r\n",
				http_method, path, u.host, u.port, token);
		} else {
			rc = snprintf(req, sizeof req,
				"%s %s HTTP/1.0\r\nHost: %s:%d\r\nUser-Agent: aios-net\r\n"
				"Connection: close\r\n\r\n",
				http_method, path, u.host, u.port);
		}
	} else {
		char form[700];
		if (snprintf(form, sizeof form, "%s=%s", field, encoded) >= (int)sizeof form) {
			conn_close(&c);
			finish(1, "error bad target");
		}
		if (token != NULL && token[0] != '\0') {
			rc = snprintf(req, sizeof req,
				"%s %s HTTP/1.0\r\nHost: %s:%d\r\nUser-Agent: aios-net\r\n"
				"Authorization: Bearer %s\r\nContent-Type: application/x-www-form-urlencoded\r\n"
				"Content-Length: %d\r\nConnection: close\r\n\r\n%s",
				http_method, u.path, u.host, u.port, token, (int)strlen(form), form);
		} else {
			rc = snprintf(req, sizeof req,
				"%s %s HTTP/1.0\r\nHost: %s:%d\r\nUser-Agent: aios-net\r\n"
				"Content-Type: application/x-www-form-urlencoded\r\n"
				"Content-Length: %d\r\nConnection: close\r\n\r\n%s",
				http_method, u.path, u.host, u.port, (int)strlen(form), form);
		}
	}
	if (rc < 0 || (size_t)rc >= sizeof req || conn_write_all(&c, req, rc) != 0) {
		conn_close(&c);
		finish(1, g_io_timeout ? "error timeout" : "error http");
	}
	rc = conn_readline(&c, line, sizeof line);
	if (rc != 0) {
		conn_close(&c);
		io_fail(rc, "error http");
	}
	if (strncmp(line, "HTTP/1.", 7) != 0 || line[8] != ' ') {
		conn_close(&c);
		finish(1, "error http");
	}
	status = atoi(line + 9);
	for (;;) {
		rc = conn_readline(&c, line, sizeof line);
		if (rc != 0) {
			conn_close(&c);
			io_fail(rc, "error http");
		}
		if (line[0] == '\0')
			break;
		if (strncasecmp(line, "Content-Length:", 15) == 0)
			content_length = atoi(line + 15);
	}
	body[0] = '\0';
	if (content_length > 0) {
		int want = content_length;
		if (want > (int)sizeof body - 1)
			want = (int)sizeof body - 1;
		if (conn_read_full(&c, body, want) != 0) {
			conn_close(&c);
			finish(1, g_io_timeout ? "error timeout" : "error http");
		}
		body[want] = '\0';
		got = want;
	} else if (content_length < 0) {
		while (got + 1 < (int)sizeof body) {
			int n = conn_read(&c, body + got, (int)sizeof body - 1 - got);
			if (n == 0)
				break;
			if (n < 0) {
				conn_close(&c);
				finish(1, g_io_timeout ? "error timeout" : "error http");
			}
			got += n;
		}
		body[got] = '\0';
	}
	conn_close(&c);
	if (status < 200 || status > 299) {
		char msg[64];
		snprintf(msg, sizeof msg, "error http %d", status);
		finish(1, msg);
	}
	o = 0;
	for (i = 0; body[i] != '\0' && o + 1 < sizeof snippet; i++) {
		unsigned char ch = (unsigned char)body[i];
		if (ch < 32 || ch == 127 || ch == '"' || ch == '\\')
			ch = ' ';
		if (ch == ' ' && (o == 0 || snippet[o - 1] == ' '))
			continue;
		snippet[o++] = (char)ch;
	}
	while (o > 0 && snippet[o - 1] == ' ')
		o--;
	snippet[o] = '\0';
	if (search) {
		char msg[180];
		if (snippet[0] == '\0')
			snprintf(msg, sizeof msg, "query ok");
		else
			snprintf(msg, sizeof msg, "query ok %s", snippet);
		finish(0, msg);
	}
	finish(0, "posted ok");
}

static void cmd_web(struct cfg *cfg, const char *secret, const char *target)
{
	char token[160];
	token[0] = '\0';
	kv_get(secret, "token", token, sizeof token);
	remember_secret(token);
	if (cfg->web_url[0] == '\0')
		finish(2, "not configured");
	http_call(cfg, cfg->web_url, cfg->web_method, cfg->web_ca, cfg->web_verify,
		token, target, cfg->web_param, 1);
}

static void cmd_social(struct cfg *cfg, const char *secret, const char *target)
{
	char token[160];
	token[0] = '\0';
	kv_get(secret, "token", token, sizeof token);
	remember_secret(token);
	if (cfg->social_url[0] == '\0')
		finish(2, "not configured");
	http_call(cfg, cfg->social_url, cfg->social_method, cfg->social_ca,
		cfg->social_verify, token, target, cfg->social_field, 0);
}

int main(int argc, char **argv)
{
	struct cfg cfg;
	const char *conf;
	const char *verb;
	const char *secret;
	const char *target;

	if (argc != 4) {
		fprintf(stderr, "usage: aios-net <verb> <secret> <target>\n");
		return 2;
	}
	verb = argv[1];
	secret = argv[2];
	target = argv[3];
	if (strchr(target, '\n') != NULL || strlen(target) > 180)
		finish(1, "error bad target");
	conf = getenv("AIOS_NET_CONF");
	if (conf == NULL || conf[0] == '\0')
		conf = "/etc/aios/net.conf";
	OPENSSL_init_ssl(0, NULL);
	load_cfg(conf, &cfg);
	/* http_proxy, https_proxy, and ALL_PROXY are intentionally unread. */
	if (strcmp(verb, "email-send") == 0)
		cmd_email_send(&cfg, secret, target);
	else if (strcmp(verb, "email-list") == 0)
		cmd_email_list(&cfg, secret, target);
	else if (strcmp(verb, "email-read") == 0)
		cmd_email_read(&cfg, secret, target);
	else if (strcmp(verb, "web-query") == 0)
		cmd_web(&cfg, secret, target);
	else if (strcmp(verb, "social-post") == 0)
		cmd_social(&cfg, secret, target);
	else
		finish(2, "not configured");
	return 2;
}
