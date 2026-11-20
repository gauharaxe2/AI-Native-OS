/* Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org */
/* On-device voice service. Speech stays on the machine.
 * whisper.cpp turns a wav into text. espeak or piper speaks the reply.
 * aios ask and aios do are the only agent. Approval is spoken, not skipped.
 */
#define _GNU_SOURCE

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

static char g_sock[108] = "/run/aios/voice.sock";
static char g_model[256] = "/var/lib/aios/models/ggml-tiny.en.bin";
static char g_chat[256] = "/var/lib/aios/chat.log";
static char g_audit[256] = "/var/lib/aios/audit.log";
static char g_cli[256] = "/usr/bin/aios";
static char g_stt[256];
static char g_tts[256];
static char g_whisper[256] = "/usr/bin/whisper-cli";
static char g_piper[256] = "/usr/bin/piper";
static char g_piper_model[256];
static char g_wake[32] = "aios";
static int g_client = -1;

static void copy_env(char *dst, size_t n, const char *key, const char *fallback)
{
	const char *v = getenv(key);
	if (v == NULL || v[0] == '\0')
		v = fallback;
	snprintf(dst, n, "%s", v);
}

static int mkdir_p(const char *path)
{
	char tmp[512];
	size_t len;
	char *p;
	len = strlen(path);
	if (len == 0 || len >= sizeof tmp)
		return -1;
	memcpy(tmp, path, len + 1);
	for (p = tmp + 1; *p != '\0'; p++) {
		if (*p == '/') {
			*p = '\0';
			if (mkdir(tmp, 0755) != 0 && errno != EEXIST)
				return -1;
			*p = '/';
		}
	}
	if (mkdir(tmp, 0755) != 0 && errno != EEXIST)
		return -1;
	return 0;
}

static int parent_dir(const char *file)
{
	char tmp[512];
	char *slash;
	snprintf(tmp, sizeof tmp, "%s", file);
	slash = strrchr(tmp, '/');
	if (slash == NULL)
		return 0;
	*slash = '\0';
	return mkdir_p(tmp);
}

static void one_line(char *s, size_t cap)
{
	size_t r, w = 0;
	for (r = 0; s[r] != '\0' && w + 1 < cap; r++) {
		unsigned char c = (unsigned char)s[r];
		if (c < 32 || c == 127)
			c = ' ';
		s[w++] = (char)c;
	}
	s[w] = '\0';
}

static void tell(const char *text)
{
	char line[300];
	snprintf(line, sizeof line, "%s", text);
	one_line(line, sizeof line);
	if (g_client >= 0)
		dprintf(g_client, "%s\n", line);
}

static void chat_add(const char *text)
{
	FILE *file;
	if (parent_dir(g_chat) != 0)
		return;
	file = fopen(g_chat, "a");
	if (file == NULL)
		return;
	fprintf(file, "%s\n", text);
	fclose(file);
}

static int run_wait(pid_t pid)
{
	int status = 1;
	for (;;) {
		pid_t got = waitpid(pid, &status, 0);
		if (got < 0 && errno == EINTR)
			continue;
		break;
	}
	return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}

static void write_beep(const char *path)
{
	FILE *file;
	int rate = 16000;
	int samples = 3200;
	int i;
	unsigned data_bytes = (unsigned)samples * 2;
	unsigned chunk = 36 + data_bytes;
	file = fopen(path, "wb");
	if (file == NULL)
		return;
	fwrite("RIFF", 1, 4, file);
	fwrite(&chunk, 4, 1, file);
	fwrite("WAVEfmt ", 1, 8, file);
	{
		unsigned sz = 16, rate_u = (unsigned)rate, bytes = (unsigned)rate * 2;
		unsigned short fmt = 1, ch = 1, bits = 16, block = 2;
		fwrite(&sz, 4, 1, file);
		fwrite(&fmt, 2, 1, file);
		fwrite(&ch, 2, 1, file);
		fwrite(&rate_u, 4, 1, file);
		fwrite(&bytes, 4, 1, file);
		fwrite(&block, 2, 1, file);
		fwrite(&bits, 2, 1, file);
	}
	fwrite("data", 1, 4, file);
	fwrite(&data_bytes, 4, 1, file);
	for (i = 0; i < samples; i++) {
		short s = (short)((i % 36) < 18 ? 4000 : -4000);
		fwrite(&s, 2, 1, file);
	}
	fclose(file);
}

static int speak(const char *text)
{
	char clean[200];
	char wav[] = "/tmp/aios-say.wav";
	pid_t pid;
	int rc = 0;

	snprintf(clean, sizeof clean, "%s", text == NULL ? "" : text);
	one_line(clean, sizeof clean);
	if (clean[0] == '\0')
		return 0;
	chat_add(clean);
	tell(clean);
	if (g_tts[0] != '\0') {
		pid = fork();
		if (pid == 0) {
			execl(g_tts, g_tts, clean, wav, (char *)NULL);
			_exit(127);
		}
		if (pid > 0)
			rc = run_wait(pid);
		return rc;
	}
	if (access(g_piper, X_OK) == 0 && g_piper_model[0] != '\0' &&
	    access(g_piper_model, R_OK) == 0) {
		int pipes[2];
		if (pipe(pipes) == 0) {
			pid = fork();
			if (pid == 0) {
				dup2(pipes[0], STDIN_FILENO);
				close(pipes[0]);
				close(pipes[1]);
				execl(g_piper, "piper", "--model", g_piper_model, "--output_file", wav, (char *)NULL);
				_exit(127);
			}
			close(pipes[0]);
			if (pid > 0) {
				size_t n = strlen(clean);
				if (write(pipes[1], clean, n) < 0 || write(pipes[1], "\n", 1) < 0)
					rc = -1;
				close(pipes[1]);
				rc = run_wait(pid);
			} else {
				close(pipes[1]);
			}
			if (rc == 0)
				return 0;
		}
	}
	if (access("/usr/bin/espeak-ng", X_OK) == 0 || access("/usr/bin/espeak", X_OK) == 0) {
		const char *bin = access("/usr/bin/espeak-ng", X_OK) == 0 ? "/usr/bin/espeak-ng" : "/usr/bin/espeak";
		pid = fork();
		if (pid == 0) {
			execl(bin, bin, "-w", wav, clean, (char *)NULL);
			_exit(127);
		}
		if (pid > 0 && run_wait(pid) == 0)
			return 0;
	}
	write_beep(wav);
	return 0;
}

static int transcribe(const char *wav, char *text, size_t textlen)
{
	char txt[] = "/tmp/aios-stt.txt";
	char base[] = "/tmp/aios-stt";
	FILE *file;
	pid_t pid;
	int rc;

	text[0] = '\0';
	unlink(txt);
	pid = fork();
	if (pid < 0)
		return -1;
	if (pid == 0) {
		if (g_stt[0] != '\0') {
			execl(g_stt, g_stt, wav, txt, (char *)NULL);
			_exit(127);
		}
		execl(g_whisper, "whisper-cli", "-m", g_model, "-f", wav, "-otxt", "-of", base,
			"-np", "-l", "en", (char *)NULL);
		_exit(127);
	}
	rc = run_wait(pid);
	file = fopen(txt, "r");
	if (file == NULL)
		return -1;
	if (fgets(text, (int)textlen, file) == NULL)
		text[0] = '\0';
	fclose(file);
	one_line(text, textlen);
	(void)rc;
	return text[0] == '\0' ? -1 : 0;
}

static int stt_ready(void)
{
	if (g_stt[0] != '\0')
		return access(g_stt, X_OK) == 0;
	return access(g_whisper, X_OK) == 0 && access(g_model, R_OK) == 0;
}

static const char *tts_name(void)
{
	if (g_tts[0] != '\0')
		return "custom";
	if (access(g_piper, X_OK) == 0 && g_piper_model[0] != '\0' && access(g_piper_model, R_OK) == 0)
		return "piper";
	if (access("/usr/bin/espeak-ng", X_OK) == 0)
		return "espeak-ng";
	if (access("/usr/bin/espeak", X_OK) == 0)
		return "espeak";
	return "builtin";
}

static int wav_ok(const char *path)
{
	struct stat st;
	if (path == NULL || path[0] != '/' || strstr(path, "..") != NULL)
		return 0;
	if (strncmp(path, "/tmp/", 5) != 0 && strncmp(path, "/usr/share/aios/", 16) != 0 &&
	    strncmp(path, "/var/lib/aios/", 14) != 0 && strncmp(path, "/root/", 6) != 0)
		return 0;
	if (stat(path, &st) != 0 || !S_ISREG(st.st_mode))
		return 0;
	return 1;
}

static off_t file_end(const char *path)
{
	struct stat st;
	if (stat(path, &st) != 0)
		return 0;
	return st.st_size;
}

static int json_id(const char *line)
{
	const char *p = strstr(line, "\"id\":");
	if (p == NULL)
		return -1;
	return atoi(p + 5);
}

static void watch_new_pending(off_t start, int *spoken)
{
	FILE *file;
	char line[2048];
	if (*spoken)
		return;
	file = fopen(g_audit, "r");
	if (file == NULL)
		return;
	if (fseek(file, start, SEEK_SET) != 0) {
		fclose(file);
		return;
	}
	while (fgets(line, sizeof line, file) != NULL) {
		char msg[160];
		int id;
		if (strstr(line, "\"decision\":\"pending\"") == NULL)
			continue;
		id = json_id(line);
		if (id <= 0)
			continue;
		snprintf(msg, sizeof msg, "Approval needed. Say approve %d or deny %d.", id, id);
		speak(msg);
		*spoken = 1;
		break;
	}
	fclose(file);
}

static void speak_outcome(const char *buf)
{
	const char *p = buf;
	char best[240];
	best[0] = '\0';
	while (p != NULL && *p != '\0') {
		const char *nl = strchr(p, '\n');
		size_t n = nl == NULL ? strlen(p) : (size_t)(nl - p);
		char line[240];
		if (n >= sizeof line)
			n = sizeof line - 1;
		memcpy(line, p, n);
		line[n] = '\0';
		if (strstr(line, "not configured") != NULL || strncmp(line, "allowed ", 8) == 0 ||
		    strncmp(line, "denied ", 7) == 0 || strncmp(line, "pending id=", 11) == 0 ||
		    strstr(line, "not installed") != NULL || strstr(line, "remembered ") != NULL)
			snprintf(best, sizeof best, "%s", line);
		if (nl == NULL)
			break;
		p = nl + 1;
	}
	if (best[0] == '\0')
		snprintf(best, sizeof best, "%s", buf);
	one_line(best, sizeof best);
	if (best[0] != '\0')
		speak(best);
}

static int is_question(const char *text)
{
	if (text[0] == '\0')
		return 0;
	if (strchr(text, '?') != NULL)
		return 1;
	if (strncasecmp(text, "what ", 5) == 0 || strncasecmp(text, "who ", 4) == 0 ||
	    strncasecmp(text, "why ", 4) == 0 || strncasecmp(text, "when ", 5) == 0 ||
	    strncasecmp(text, "where ", 6) == 0 || strncasecmp(text, "how ", 4) == 0)
		return 1;
	return 0;
}

static void run_agent(const char *text)
{
	const char *mode = is_question(text) ? "ask" : "do";
	int pipes[2];
	pid_t pid;
	char cap[4096];
	size_t used = 0;
	off_t mark;
	int spoken = 0;
	int i;

	if (text[0] == '\0') {
		speak("I did not hear anything.");
		return;
	}
	if (pipe(pipes) != 0) {
		speak("voice pipe failed");
		return;
	}
	mark = file_end(g_audit);
	pid = fork();
	if (pid < 0) {
		close(pipes[0]);
		close(pipes[1]);
		speak("voice fork failed");
		return;
	}
	if (pid == 0) {
		dup2(pipes[1], STDOUT_FILENO);
		dup2(pipes[1], STDERR_FILENO);
		close(pipes[0]);
		if (pipes[1] != STDOUT_FILENO)
			close(pipes[1]);
		execl(g_cli, "aios", mode, text, (char *)NULL);
		_exit(127);
	}
	close(pipes[1]);
	{
		int flags = fcntl(pipes[0], F_GETFL, 0);
		if (flags >= 0)
			fcntl(pipes[0], F_SETFL, flags | O_NONBLOCK);
	}
	cap[0] = '\0';
	for (i = 0; i < 1200; i++) {
		struct pollfd pfd;
		pid_t got;
		int status = 0;
		pfd.fd = pipes[0];
		pfd.events = POLLIN;
		poll(&pfd, 1, 100);
		for (;;) {
			char tmp[256];
			ssize_t n;
			if (used + 1 >= sizeof cap)
				break;
			n = read(pipes[0], tmp, sizeof tmp);
			if (n > 0) {
				size_t take = (size_t)n;
				if (used + take >= sizeof cap)
					take = sizeof cap - 1 - used;
				memcpy(cap + used, tmp, take);
				used += take;
				cap[used] = '\0';
				continue;
			}
			break;
		}
		watch_new_pending(mark, &spoken);
		got = waitpid(pid, &status, WNOHANG);
		if (got == pid)
			break;
		if (got < 0 && errno != EINTR) {
			kill(pid, SIGKILL);
			waitpid(pid, &status, 0);
			break;
		}
	}
	if (waitpid(pid, NULL, WNOHANG) == 0) {
		kill(pid, SIGKILL);
		waitpid(pid, NULL, 0);
		speak("the agent took too long");
	}
	close(pipes[0]);
	speak_outcome(cap);
}

static int wake_rest(const char *text, const char **rest)
{
	size_t n = strlen(g_wake);
	if (n == 0 || strncasecmp(text, g_wake, n) != 0)
		return 0;
	if (text[n] != '\0' && text[n] != ' ')
		return 0;
	*rest = text + n;
	while (**rest == ' ')
		(*rest)++;
	return 1;
}

static void handle_audio(const char *wav, int wake)
{
	char text[200];
	char you[240];
	const char *rest = text;

	if (!wav_ok(wav)) {
		tell("error bad path");
		return;
	}
	if (!stt_ready()) {
		speak("speech to text is not installed");
		return;
	}
	if (transcribe(wav, text, sizeof text) != 0) {
		speak("I did not hear anything.");
		return;
	}
	if (wake) {
		if (!wake_rest(text, &rest)) {
			tell("ignored");
			return;
		}
		if (rest[0] == '\0') {
			speak("listening");
			return;
		}
	}
	snprintf(you, sizeof you, "you: %s", rest);
	chat_add(you);
	tell(you);
	run_agent(rest);
}

static int record_utt(char *path, size_t n)
{
	pid_t pid;
	snprintf(path, n, "/tmp/aios-utt.wav");
	if (access("/usr/bin/arecord", X_OK) != 0)
		return -1;
	pid = fork();
	if (pid < 0)
		return -1;
	if (pid == 0) {
		execl("/usr/bin/arecord", "arecord", "-d", "4", "-f", "S16_LE", "-r", "16000",
			"-c", "1", path, (char *)NULL);
		_exit(127);
	}
	if (run_wait(pid) != 0)
		return -1;
	return wav_ok(path) ? 0 : -1;
}

static void cmd_status(void)
{
	char line[160];
	snprintf(line, sizeof line, "voice: stt=%s tts=%s wake=%s",
		stt_ready() ? "ready" : "missing", tts_name(), g_wake);
	tell(line);
}

static int daemon_main(void)
{
	int listen_fd;
	struct sockaddr_un addr;

	signal(SIGPIPE, SIG_IGN);
	if (parent_dir(g_sock) != 0)
		return 1;
	listen_fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (listen_fd < 0)
		return 1;
	memset(&addr, 0, sizeof addr);
	addr.sun_family = AF_UNIX;
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", g_sock);
	unlink(g_sock);
	if (bind(listen_fd, (struct sockaddr *)&addr, sizeof addr) != 0)
		return 1;
	chmod(g_sock, 0660);
	if (listen(listen_fd, 4) != 0)
		return 1;
	for (;;) {
		int fd = accept(listen_fd, NULL, NULL);
		char buf[320];
		size_t n = 0;
		if (fd < 0)
			continue;
		g_client = fd;
		while (n + 1 < sizeof buf) {
			char ch;
			ssize_t r = read(fd, &ch, 1);
			if (r <= 0)
				break;
			if (ch == '\n')
				break;
			buf[n++] = ch;
		}
		buf[n] = '\0';
		if (strcmp(buf, "status") == 0)
			cmd_status();
		else if (strncmp(buf, "talk ", 5) == 0)
			handle_audio(buf + 5, 0);
		else if (strncmp(buf, "wake ", 5) == 0)
			handle_audio(buf + 5, 1);
		else if (strcmp(buf, "talk") == 0) {
			char path[64];
			if (record_utt(path, sizeof path) != 0)
				tell("push-to-talk needs a microphone or a wav file");
			else
				handle_audio(path, 0);
		} else
			tell("error bad request");
		dprintf(fd, "done\n");
		close(fd);
		g_client = -1;
	}
}

static int rpc(const char *line)
{
	int fd;
	struct sockaddr_un addr;
	char buf[512];
	size_t n = 0;
	fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0)
		return 1;
	memset(&addr, 0, sizeof addr);
	addr.sun_family = AF_UNIX;
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", g_sock);
	if (connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) {
		fprintf(stderr, "aios-voice: voice service is not running\n");
		close(fd);
		return 1;
	}
	if (write(fd, line, strlen(line)) < 0 || write(fd, "\n", 1) < 0) {
		close(fd);
		return 1;
	}
	while (n + 1 < sizeof buf) {
		char ch;
		ssize_t r = read(fd, &ch, 1);
		if (r <= 0)
			break;
		if (ch == '\n') {
			buf[n] = '\0';
			if (strcmp(buf, "done") == 0)
				break;
			printf("%s\n", buf);
			n = 0;
			continue;
		}
		buf[n++] = ch;
	}
	close(fd);
	return 0;
}

static const char *base_name(const char *path)
{
	const char *slash = strrchr(path, '/');
	return slash == NULL ? path : slash + 1;
}

int main(int argc, char **argv)
{
	copy_env(g_sock, sizeof g_sock, "AIOS_VOICE_SOCK", "/run/aios/voice.sock");
	copy_env(g_model, sizeof g_model, "AIOS_WHISPER_MODEL", "/var/lib/aios/models/ggml-tiny.en.bin");
	copy_env(g_chat, sizeof g_chat, "AIOS_CHAT_LOG", "/var/lib/aios/chat.log");
	copy_env(g_audit, sizeof g_audit, "AIOS_AUDIT_LOG", "/var/lib/aios/audit.log");
	copy_env(g_cli, sizeof g_cli, "AIOS_CLI", "/usr/bin/aios");
	copy_env(g_stt, sizeof g_stt, "AIOS_STT_BIN", "");
	copy_env(g_tts, sizeof g_tts, "AIOS_TTS_BIN", "");
	copy_env(g_whisper, sizeof g_whisper, "AIOS_WHISPER_BIN", "/usr/bin/whisper-cli");
	copy_env(g_piper, sizeof g_piper, "AIOS_PIPER_BIN", "/usr/bin/piper");
	copy_env(g_piper_model, sizeof g_piper_model, "AIOS_PIPER_MODEL", "");
	copy_env(g_wake, sizeof g_wake, "AIOS_WAKE_WORD", "aios");

	if (strcmp(base_name(argv[0]), "aios-voiced") == 0 && argc == 1)
		return daemon_main();
	if (argc >= 2 && strcmp(argv[1], "status") == 0)
		return rpc("status");
	if (argc >= 2 && strcmp(argv[1], "talk") == 0) {
		char line[300];
		if (argc >= 3)
			snprintf(line, sizeof line, "talk %s", argv[2]);
		else
			snprintf(line, sizeof line, "talk");
		return rpc(line);
	}
	if (argc >= 3 && strcmp(argv[1], "wake") == 0) {
		char line[300];
		snprintf(line, sizeof line, "wake %s", argv[2]);
		return rpc(line);
	}
	fprintf(stderr, "usage: aios-voice status | aios-voice talk [file.wav] | aios-voice wake file.wav\n");
	return 2;
}
