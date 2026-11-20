/* Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org */
/* Framebuffer shell for AI Native OS. One frame: chat, approval, audit, launcher. */
#define _GNU_SOURCE

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define W 640
#define H 480
#define BRAND "Built by Axe's Era Enterprises"

static const unsigned char font5x7[][7] = {
	{0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}, /* space */
	{0x0e, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11}, /* A */
	{0x1e, 0x11, 0x11, 0x1e, 0x11, 0x11, 0x1e}, /* B */
	{0x0f, 0x10, 0x10, 0x10, 0x10, 0x10, 0x0f}, /* C */
	{0x1e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1e}, /* D */
	{0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f}, /* E */
	{0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x10}, /* F */
	{0x0f, 0x10, 0x10, 0x17, 0x11, 0x11, 0x0f}, /* G */
	{0x11, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11}, /* H */
	{0x0e, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0e}, /* I */
	{0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0c}, /* J */
	{0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11}, /* K */
	{0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1f}, /* L */
	{0x11, 0x1b, 0x15, 0x15, 0x11, 0x11, 0x11}, /* M */
	{0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11}, /* N */
	{0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e}, /* O */
	{0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10}, /* P */
	{0x0e, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0d}, /* Q */
	{0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11}, /* R */
	{0x0f, 0x10, 0x10, 0x0e, 0x01, 0x01, 0x1e}, /* S */
	{0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04}, /* T */
	{0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e}, /* U */
	{0x11, 0x11, 0x11, 0x11, 0x11, 0x0a, 0x04}, /* V */
	{0x11, 0x11, 0x11, 0x15, 0x15, 0x15, 0x0a}, /* W */
	{0x11, 0x11, 0x0a, 0x04, 0x0a, 0x11, 0x11}, /* X */
	{0x11, 0x11, 0x0a, 0x04, 0x04, 0x04, 0x04}, /* Y */
	{0x1f, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1f}, /* Z */
	{0x0e, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0e}, /* 0 */
	{0x04, 0x0c, 0x04, 0x04, 0x04, 0x04, 0x0e}, /* 1 */
	{0x0e, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1f}, /* 2 */
	{0x1e, 0x01, 0x01, 0x0e, 0x01, 0x01, 0x1e}, /* 3 */
	{0x02, 0x06, 0x0a, 0x12, 0x1f, 0x02, 0x02}, /* 4 */
	{0x1f, 0x10, 0x10, 0x1e, 0x01, 0x01, 0x1e}, /* 5 */
	{0x0e, 0x10, 0x10, 0x1e, 0x11, 0x11, 0x0e}, /* 6 */
	{0x1f, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08}, /* 7 */
	{0x0e, 0x11, 0x11, 0x0e, 0x11, 0x11, 0x0e}, /* 8 */
	{0x0e, 0x11, 0x11, 0x0f, 0x01, 0x01, 0x0e}, /* 9 */
	{0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c}, /* . */
	{0x04, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00}, /* ' */
	{0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00}, /* - */
	{0x00, 0x0c, 0x0c, 0x00, 0x0c, 0x0c, 0x00}, /* : */
	{0x0e, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04}, /* ? */
	{0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04}, /* ! */
	{0x00, 0x00, 0x00, 0x00, 0x04, 0x04, 0x08}, /* , */
};

static const char font_index[] = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.'-:?!,";

static void put_px(unsigned char *fb, int x, int y, int r, int g, int b)
{
	int i;
	if (x < 0 || y < 0 || x >= W || y >= H)
		return;
	i = (y * W + x) * 3;
	fb[i] = (unsigned char)r;
	fb[i + 1] = (unsigned char)g;
	fb[i + 2] = (unsigned char)b;
}

static void fill(unsigned char *fb, int x, int y, int w, int h, int r, int g, int b)
{
	int yy, xx;
	for (yy = y; yy < y + h; yy++) {
		for (xx = x; xx < x + w; xx++)
			put_px(fb, xx, yy, r, g, b);
	}
}

static const unsigned char *glyph(char ch)
{
	char up = ch;
	const char *hit;
	if (up >= 'a' && up <= 'z')
		up = (char)(up - 32);
	hit = strchr(font_index, up);
	if (hit == NULL)
		return NULL;
	return font5x7[(size_t)(hit - font_index)];
}

static void draw_text(unsigned char *fb, int x, int y, const char *text, int scale,
	int r, int g, int b, int xmax)
{
	int cx = x;
	for (; text != NULL && *text != '\0'; text++) {
		const unsigned char *rows = glyph(*text);
		int row, col;
		if (cx + 5 * scale >= xmax)
			return;
		for (row = 0; row < 7; row++) {
			unsigned bits = rows != NULL ? rows[row] : (row == 0 || row == 6 ? 0x1f : 0x11);
			for (col = 0; col < 5; col++) {
				if (bits & (1u << (4 - col))) {
					int sx, sy;
					for (sy = 0; sy < scale; sy++) {
						for (sx = 0; sx < scale; sx++)
							put_px(fb, cx + col * scale + sx, y + row * scale + sy, r, g, b);
					}
				}
			}
		}
		cx += (5 + 1) * scale;
	}
}

static int json_int(const char *line, const char *key)
{
	char pat[40];
	const char *p;
	snprintf(pat, sizeof pat, "\"%s\":", key);
	p = strstr(line, pat);
	if (p == NULL)
		return -1;
	return atoi(p + strlen(pat));
}

static int json_str(const char *line, const char *key, char *dst, size_t n)
{
	char pat[48];
	const char *p;
	size_t i = 0;
	snprintf(pat, sizeof pat, "\"%s\":\"", key);
	p = strstr(line, pat);
	if (p == NULL) {
		if (n > 0)
			dst[0] = '\0';
		return -1;
	}
	p += strlen(pat);
	while (*p != '\0' && *p != '"' && i + 1 < n)
		dst[i++] = *p++;
	dst[i] = '\0';
	return 0;
}

static void load_tail(const char *path, char lines[][80], int maxn, int *count)
{
	FILE *file;
	char buf[256];
	char keep[12][80];
	int n = 0;
	int i;
	*count = 0;
	file = fopen(path, "r");
	if (file == NULL)
		return;
	while (fgets(buf, sizeof buf, file) != NULL) {
		size_t len = strlen(buf);
		while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
			buf[--len] = '\0';
		if (len == 0)
			continue;
		if (len > 78)
			buf[78] = '\0';
		if (n < 12) {
			snprintf(keep[n], 80, "%s", buf);
			n++;
		} else {
			memmove(keep[0], keep[1], (size_t)(11) * 80);
			snprintf(keep[11], 80, "%s", buf);
		}
	}
	fclose(file);
	if (n > maxn) {
		i = n - maxn;
	} else {
		i = 0;
	}
	for (; i < n && *count < maxn; i++) {
		snprintf(lines[*count], 80, "%s", keep[i]);
		(*count)++;
	}
}

static int pending_lines(const char *path, char out[][80], int maxn)
{
	FILE *file;
	char line[2048];
	int ids[32];
	char actions[32][40];
	int n = 0;
	int resolved[64];
	int nres = 0;
	int i, j, shown = 0;

	file = fopen(path, "r");
	if (file == NULL)
		return 0;
	while (fgets(line, sizeof line, file) != NULL && n < 32) {
		int id = json_int(line, "id");
		int ref = json_int(line, "ref");
		if (ref > 0 && nres < 64)
			resolved[nres++] = ref;
		if (strstr(line, "\"decision\":\"pending\"") == NULL || id <= 0)
			continue;
		ids[n] = id;
		json_str(line, "action", actions[n], sizeof actions[n]);
		n++;
	}
	fclose(file);
	for (i = 0; i < n && shown < maxn; i++) {
		int skip = 0;
		for (j = 0; j < nres; j++) {
			if (resolved[j] == ids[i])
				skip = 1;
		}
		if (skip)
			continue;
		snprintf(out[shown], 80, "%d %.40s", ids[i], actions[i][0] ? actions[i] : "action");
		shown++;
	}
	return shown;
}

static int write_fb32(const char *path, const unsigned char *fb)
{
	FILE *file = fopen(path, "wb");
	int y, x;
	if (file == NULL)
		return -1;
	for (y = 0; y < H; y++) {
		for (x = 0; x < W; x++) {
			unsigned char r = fb[((y * W) + x) * 3];
			unsigned char g = fb[((y * W) + x) * 3 + 1];
			unsigned char b = fb[((y * W) + x) * 3 + 2];
			unsigned char px[4];
			px[0] = b;
			px[1] = g;
			px[2] = r;
			px[3] = 0;
			if (fwrite(px, 1, 4, file) != 4) {
				fclose(file);
				return -1;
			}
		}
	}
	if (fclose(file) != 0)
		return -1;
	return 0;
}

static int write_ppm(const char *path, const unsigned char *fb)
{
	FILE *file = fopen(path, "wb");
	if (file == NULL)
		return -1;
	if (fprintf(file, "P6\n%d %d\n255\n", W, H) < 0) {
		fclose(file);
		return -1;
	}
	if (fwrite(fb, 1, (size_t)W * H * 3, file) != (size_t)W * H * 3) {
		fclose(file);
		return -1;
	}
	if (fclose(file) != 0)
		return -1;
	return 0;
}

int main(int argc, char **argv)
{
	const char *ppm = "/tmp/aios-gui.ppm";
	const char *fb_path = NULL;
	const char *chat_path;
	const char *audit_path;
	unsigned char *fb;
	char chat[6][80];
	char audit[4][80];
	char pend[3][80];
	int nchat = 0, naudit = 0, npend = 0, i;
	char audit_show[4][80];

	if (argc >= 3 && strcmp(argv[1], "--once") == 0)
		ppm = argv[2];
	else if (argc >= 3 && strcmp(argv[1], "--fb") == 0)
		fb_path = argv[2];
	else if (argc >= 2) {
		fprintf(stderr, "usage: aios-gui --once file.ppm | aios-gui --fb /dev/fb0\n");
		return 2;
	}

	chat_path = getenv("AIOS_CHAT_LOG");
	if (chat_path == NULL || chat_path[0] == '\0')
		chat_path = "/var/lib/aios/chat.log";
	audit_path = getenv("AIOS_AUDIT_LOG");
	if (audit_path == NULL || audit_path[0] == '\0')
		audit_path = "/var/lib/aios/audit.log";

	fb = calloc((size_t)W * H * 3, 1);
	if (fb == NULL)
		return 1;
	fill(fb, 0, 0, W, H, 16, 24, 20);
	fill(fb, 0, 0, W, 36, 30, 74, 52);
	draw_text(fb, 8, 8, "AI NATIVE OS", 2, 236, 224, 190, W - 8);
	draw_text(fb, 220, 10, BRAND, 1, 232, 210, 140, W - 8);

	fill(fb, 8, 48, W - 16, 150, 24, 36, 30);
	draw_text(fb, 16, 54, "CHAT", 1, 212, 168, 74, W - 16);
	load_tail(chat_path, chat, 6, &nchat);
	if (nchat == 0)
		draw_text(fb, 16, 74, "NO MESSAGES YET", 1, 180, 190, 170, W - 20);
	for (i = 0; i < nchat; i++)
		draw_text(fb, 16, 74 + i * 16, chat[i], 1, 220, 220, 210, W - 20);

	fill(fb, 8, 206, W - 16, 88, 24, 36, 30);
	draw_text(fb, 16, 212, "APPROVAL", 1, 212, 168, 74, W - 16);
	npend = pending_lines(audit_path, pend, 3);
	if (npend == 0)
		draw_text(fb, 16, 232, "NONE", 1, 180, 190, 170, W - 20);
	for (i = 0; i < npend; i++)
		draw_text(fb, 16, 232 + i * 16, pend[i], 1, 236, 210, 150, W - 20);

	fill(fb, 8, 302, W - 16, 110, 24, 36, 30);
	draw_text(fb, 16, 308, "AUDIT", 1, 212, 168, 74, W - 16);
	load_tail(audit_path, audit, 4, &naudit);
	for (i = 0; i < naudit; i++) {
		int id = json_int(audit[i], "id");
		char action[40];
		json_str(audit[i], "action", action, sizeof action);
		if (id > 0 && action[0] != '\0')
			snprintf(audit_show[i], 80, "%d %.40s", id, action);
		else
			snprintf(audit_show[i], 80, "%s", audit[i]);
		draw_text(fb, 16, 328 + i * 16, audit_show[i], 1, 200, 210, 190, W - 20);
	}
	if (naudit == 0)
		draw_text(fb, 16, 328, "EMPTY", 1, 180, 190, 170, W - 20);

	fill(fb, 8, 424, 148, 44, 40, 72, 54);
	fill(fb, 164, 424, 148, 44, 40, 72, 54);
	fill(fb, 320, 424, 148, 44, 40, 72, 54);
	fill(fb, 476, 424, 156, 44, 40, 72, 54);
	draw_text(fb, 48, 438, "ASK", 2, 236, 224, 190, 150);
	draw_text(fb, 204, 438, "DO", 2, 236, 224, 190, 306);
	draw_text(fb, 340, 438, "TALK", 2, 236, 224, 190, 462);
	draw_text(fb, 496, 438, "AUDIT", 2, 236, 224, 190, 630);

	if (write_ppm(ppm, fb) != 0) {
		fprintf(stderr, "aios-gui: cannot write %s\n", ppm);
		free(fb);
		return 1;
	}
	if (fb_path != NULL && write_fb32(fb_path, fb) != 0) {
		fprintf(stderr, "aios-gui: cannot write %s\n", fb_path);
		free(fb);
		return 1;
	}
	free(fb);

	printf("brand: %s\n", BRAND);
	printf("panel: chat\n");
	printf("panel: approval\n");
	printf("panel: audit\n");
	printf("panel: launcher\n");
	printf("frame: %s\n", ppm);
	if (npend == 0) {
		printf("pending: none\n");
	} else {
		for (i = 0; i < npend; i++)
			printf("pending: %s\n", pend[i]);
	}
	return 0;
}
