// SPDX-License-Identifier: GPL-2.0
/*
 * kvm-hid: serve the KVM web page and pass keyboard and mouse reports from the
 * browser to the USB HID gadget (gadget/kvm-gadget.sh kvm).
 *
 *   kvm-hid [-H host] [-p port] [-d webdir] [-t tokenfile] [-k /dev/hidg0] [-m /dev/hidg1]
 *           [-s streamport]
 *
 * API (POST, body is the raw report as lowercase hex, no separators):
 *   /api/kbd    16 hex chars: boot keyboard report (modifiers, 0, six key codes)
 *   /api/mouse  12 hex chars: buttons, X lo, X hi, Y lo, Y hi, wheel (X/Y 0..32767)
 * Replies 204 when written, 503 when the host is not reading (cable out or
 * host asleep), 400 for a malformed body, 403 for a missing or wrong token.
 *
 * With -t, every API call needs the header "X-KVM-Token: <token>" (the first
 * line of tokenfile), or the cookie that POST /api/login (with that header)
 * sets. Listens on 127.0.0.1 unless -H is given.
 *
 * GET /stream relays uStreamer's MJPEG stream from 127.0.0.1:<streamport>
 * (default 8080), so uStreamer can stay on loopback and the video needs the
 * token too. A viewer that falls more than RELAY_BACKLOG behind is cut off;
 * the page reconnects.
 */
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include <event2/buffer.h>
#include <event2/bufferevent.h>
#include <event2/event.h>
#include <event2/http.h>
#include <event2/keyvalq_struct.h>

static const char *kbd_path = "/dev/hidg0";
static const char *mouse_path = "/dev/hidg1";
static const char *web_dir = "/usr/local/share/solsticekvm/web";
static char token[128];
static int kbd_fd = -1, mouse_fd = -1;
static int kbd_stalled, mouse_stalled;
static struct event_base *base;
static int stream_port = 8080;
#define RELAY_BACKLOG (4 * 1024 * 1024)

static int hexval(char c)
{
	if (c >= '0' && c <= '9')
		return c - '0';
	if (c >= 'a' && c <= 'f')
		return c - 'a' + 10;
	if (c >= 'A' && c <= 'F')
		return c - 'A' + 10;
	return -1;
}

/* Parse exactly len bytes of hex from the request body into out. */
static int read_report(struct evhttp_request *req, unsigned char *out, size_t len)
{
	struct evbuffer *in = evhttp_request_get_input_buffer(req);
	char hex[64];
	size_t n = evbuffer_get_length(in);

	/* Allow one trailing CR/LF pair; checked after the hex digits below. */
	if (n < len * 2 || n > len * 2 + 2 || n >= sizeof(hex))
		return -1;
	evbuffer_remove(in, hex, n);
	for (size_t i = 0; i < len; i++) {
		int hi = hexval(hex[2 * i]), lo = hexval(hex[2 * i + 1]);

		if (hi < 0 || lo < 0)
			return -1;
		out[i] = (unsigned char)(hi << 4 | lo);
	}
	for (size_t i = len * 2; i < n; i++)
		if (hex[i] != '\n' && hex[i] != '\r')
			return -1;
	return 0;
}

static int open_hid(int *fd, const char *path)
{
	if (*fd < 0)
		*fd = open(path, O_WRONLY | O_NONBLOCK | O_CLOEXEC);
	return *fd;
}

/* Write one report. Returns HTTP status. *stalled remembers a device the host is not polling. */
static int write_report(int *fd, int *stalled, const char *path, const unsigned char *r, size_t len)
{
	if (open_hid(fd, path) < 0)
		return 503;
	ssize_t w = write(*fd, r, len);

	/* The gadget holds one report at a time until the host polls it (about every 1 to 10 ms).
	 * Wait briefly for the previous one to go, so quick key combinations are not dropped. A
	 * device the host never polls (Linux polls only while something has it open, so a mouse in
	 * a text console is not polled) gets no wait once it has stalled, so it cannot hold up the
	 * keyboard: this server handles one request at a time. */
	if (w < 0 && errno == EAGAIN) {
		struct pollfd p = { .fd = *fd, .events = POLLOUT };

		if (poll(&p, 1, *stalled ? 0 : 50) == 1 && (p.revents & POLLOUT))
			w = write(*fd, r, len);
		else
			*stalled = 1;
	}
	if (w == (ssize_t)len) {
		*stalled = 0;
		return 204;
	}
	if (w < 0 && (errno == EAGAIN || errno == ESHUTDOWN || errno == EPIPE)) {
		if (errno != EAGAIN) {	/* host went away: reopen next time */
			close(*fd);
			*fd = -1;
		}
		return 503;
	}
	close(*fd);
	*fd = -1;
	return 503;
}

/* Compare without an early exit, so timing does not reveal how much of a guess matched. */
static int secret_eq(const char *a, size_t alen)
{
	size_t tlen = strlen(token);
	unsigned char d = (unsigned char)(alen != tlen);

	for (size_t i = 0; i < tlen; i++)
		d |= (unsigned char)(token[i] ^ (i < alen ? a[i] : 0));
	return d == 0;
}

/* The token from the X-KVM-Token header, or from the kvm= cookie that /api/login sets. */
static int token_ok(struct evhttp_request *req)
{
	if (!token[0])
		return 1;
	struct evkeyvalq *in = evhttp_request_get_input_headers(req);
	const char *h = evhttp_find_header(in, "X-KVM-Token");

	if (h)
		return secret_eq(h, strlen(h));
	const char *c = evhttp_find_header(in, "Cookie");

	for (; c && *c; c++) {
		while (*c == ' ' || *c == ';')
			c++;
		if (!strncmp(c, "kvm=", 4)) {
			c += 4;
			return secret_eq(c, strcspn(c, "; "));
		}
		c = strchr(c, ';');
		if (!c)
			break;
	}
	return 0;
}

static void reply(struct evhttp_request *req, int code, const char *reason)
{
	evhttp_add_header(evhttp_request_get_output_headers(req), "Cache-Control", "no-store");
	evhttp_send_reply(req, code, reason, NULL);
}

static void api_cb(struct evhttp_request *req, void *arg)
{
	int is_kbd = arg != NULL;
	unsigned char r[8];
	size_t len = is_kbd ? 8 : 6;

	if (evhttp_request_get_command(req) != EVHTTP_REQ_POST)
		return reply(req, 405, "Method Not Allowed");
	if (!token_ok(req))
		return reply(req, 403, "Forbidden");
	if (read_report(req, r, len) < 0)
		return reply(req, 400, "Bad Request");
	int code = is_kbd ? write_report(&kbd_fd, &kbd_stalled, kbd_path, r, len)
			  : write_report(&mouse_fd, &mouse_stalled, mouse_path, r, len);

	reply(req, code, code == 204 ? "No Content" : "Host Not Reading");
}

/* POST /api/login with the X-KVM-Token header: set the cookie that lets <img src=/stream> in. */
static void login_cb(struct evhttp_request *req, void *arg)
{
	(void)arg;
	char cookie[192];

	if (evhttp_request_get_command(req) != EVHTTP_REQ_POST)
		return reply(req, 405, "Method Not Allowed");
	if (!token[0])
		return reply(req, 204, "No Content");
	const char *h = evhttp_find_header(evhttp_request_get_input_headers(req), "X-KVM-Token");

	if (!h || !secret_eq(h, strlen(h)))
		return reply(req, 403, "Forbidden");
	snprintf(cookie, sizeof(cookie), "kvm=%s; Path=/; HttpOnly; SameSite=Strict", token);
	evhttp_add_header(evhttp_request_get_output_headers(req), "Set-Cookie", cookie);
	reply(req, 204, "No Content");
}

/* One viewer of /stream: the browser's request and our request to uStreamer. */
struct relay {
	struct evhttp_request *client;
	struct evhttp_connection *client_conn, *up;
	int started, closing;
};

static void relay_free_cb(evutil_socket_t fd, short what, void *arg)
{
	(void)fd; (void)what;
	struct relay *r = arg;

	if (r->up)
		evhttp_connection_free(r->up);	/* drops our pending request, no callbacks */
	free(r);
}

/* End a relay from either side. Freeing happens on the next loop turn, outside libevent's
 * callbacks for the connections being freed. */
static void relay_close(struct relay *r, int client_gone)
{
	if (r->closing)
		return;
	r->closing = 1;
	evhttp_connection_set_closecb(r->client_conn, NULL, NULL);
	if (!client_gone) {
		if (r->started)
			evhttp_send_reply_end(r->client);
		else
			reply(r->client, 502, "Stream Not Running");
	}
	r->client = NULL;
	struct timeval now = { 0, 0 };

	event_base_once(base, -1, EV_TIMEOUT, relay_free_cb, r, &now);
}

static void relay_client_closed(struct evhttp_connection *c, void *arg)
{
	(void)c;
	relay_close(arg, 1);
}

static int relay_header_cb(struct evhttp_request *ur, void *arg)
{
	struct relay *r = arg;

	if (r->closing)
		return -1;
	if (evhttp_request_get_response_code(ur) != 200) {
		relay_close(r, 0);
		return -1;
	}
	const char *ct = evhttp_find_header(evhttp_request_get_input_headers(ur), "Content-Type");
	struct evkeyvalq *h = evhttp_request_get_output_headers(r->client);

	if (ct)
		evhttp_add_header(h, "Content-Type", ct);
	evhttp_add_header(h, "Cache-Control", "no-store");
	evhttp_send_reply_start(r->client, 200, "OK");
	r->started = 1;
	return 0;
}

static void relay_chunk_cb(struct evhttp_request *ur, void *arg)
{
	struct relay *r = arg;
	struct evbuffer *in = evhttp_request_get_input_buffer(ur);

	if (r->closing || !r->started) {
		evbuffer_drain(in, evbuffer_get_length(in));
		return;
	}
	struct bufferevent *bev = evhttp_connection_get_bufferevent(r->client_conn);

	if (evbuffer_get_length(bufferevent_get_output(bev)) > RELAY_BACKLOG) {
		/* Viewer too slow: cut it off rather than queue minutes of video. */
		evbuffer_drain(in, evbuffer_get_length(in));
		struct evhttp_connection *cc = r->client_conn;

		relay_close(r, 1);
		evhttp_connection_free(cc);
		return;
	}
	evhttp_send_reply_chunk(r->client, in);
}

static void relay_done_cb(struct evhttp_request *ur, void *arg)
{
	(void)ur;
	struct relay *r = arg;

	if (!r->closing)
		relay_close(r, 0);
}

static void stream_cb(struct evhttp_request *req, void *arg)
{
	(void)arg;
	if (evhttp_request_get_command(req) != EVHTTP_REQ_GET)
		return reply(req, 405, "Method Not Allowed");
	if (!token_ok(req))
		return reply(req, 403, "Forbidden");
	struct relay *r = calloc(1, sizeof(*r));
	struct evhttp_request *ur = r ? evhttp_request_new(relay_done_cb, r) : NULL;

	if (r)
		r->up = evhttp_connection_base_new(base, NULL, "127.0.0.1", (ev_uint16_t)stream_port);
	if (!ur || !r->up) {
		if (ur)
			evhttp_request_free(ur);
		if (r && r->up)
			evhttp_connection_free(r->up);
		free(r);
		return reply(req, 503, "Out Of Memory");
	}
	r->client = req;
	r->client_conn = evhttp_request_get_connection(req);
	evhttp_connection_set_closecb(r->client_conn, relay_client_closed, r);
	evhttp_connection_set_timeout(r->up, 10);
	evhttp_request_set_header_cb(ur, relay_header_cb);
	evhttp_request_set_chunked_cb(ur, relay_chunk_cb);
	evhttp_add_header(evhttp_request_get_output_headers(ur), "Host", "127.0.0.1");
	if (evhttp_make_request(r->up, ur, EVHTTP_REQ_GET, "/stream") < 0)
		relay_close(r, 0);	/* libevent has freed ur */
}

static const char *mime(const char *p)
{
	const char *e = strrchr(p, '.');

	if (!e)
		return "application/octet-stream";
	if (!strcmp(e, ".html"))
		return "text/html; charset=utf-8";
	if (!strcmp(e, ".js"))
		return "text/javascript; charset=utf-8";
	if (!strcmp(e, ".css"))
		return "text/css; charset=utf-8";
	if (!strcmp(e, ".svg"))
		return "image/svg+xml";
	return "application/octet-stream";
}

/* Static files from web_dir: only plain names, no directories or dot files. */
static void file_cb(struct evhttp_request *req, void *arg)
{
	(void)arg;
	const char *uri = evhttp_request_get_uri(req);
	struct evhttp_uri *u = evhttp_uri_parse(uri);
	const char *path = u ? evhttp_uri_get_path(u) : NULL;
	char name[64], full[PATH_MAX];

	if (evhttp_request_get_command(req) != EVHTTP_REQ_GET || !path) {
		if (u)
			evhttp_uri_free(u);
		return reply(req, 404, "Not Found");
	}
	if (!strcmp(path, "/"))
		path = "/index.html";
	size_t n = strlen(path);

	if (n < 2 || n >= sizeof(name) + 1 || strchr(path + 1, '/') || path[1] == '.' ||
	    strspn(path + 1, "abcdefghijklmnopqrstuvwxyz0123456789-_.") != n - 1) {
		evhttp_uri_free(u);
		return reply(req, 404, "Not Found");
	}
	snprintf(name, sizeof(name), "%s", path + 1);
	evhttp_uri_free(u);
	snprintf(full, sizeof(full), "%s/%s", web_dir, name);

	int fd = open(full, O_RDONLY | O_CLOEXEC);
	struct stat st;

	if (fd < 0 || fstat(fd, &st) < 0 || !S_ISREG(st.st_mode)) {
		if (fd >= 0)
			close(fd);
		return reply(req, 404, "Not Found");
	}
	struct evbuffer *out = evbuffer_new();

	evbuffer_add_file(out, fd, 0, st.st_size);	/* takes the fd */
	struct evkeyvalq *h = evhttp_request_get_output_headers(req);

	evhttp_add_header(h, "Content-Type", mime(name));
	evhttp_add_header(h, "Cache-Control", "no-store");
	evhttp_add_header(h, "X-Content-Type-Options", "nosniff");
	evhttp_send_reply(req, 200, "OK", out);
	evbuffer_free(out);
}

static void load_token(const char *f)
{
	FILE *fp = fopen(f, "r");

	if (!fp || !fgets(token, sizeof(token), fp)) {
		fprintf(stderr, "kvm-hid: cannot read token file %s\n", f);
		exit(1);
	}
	fclose(fp);
	token[strcspn(token, "\r\n")] = 0;
	if (strlen(token) < 16) {
		fprintf(stderr, "kvm-hid: token must be at least 16 characters\n");
		exit(1);
	}
}

int main(int argc, char **argv)
{
	const char *host = "127.0.0.1";
	int port = 8081, c;

	while ((c = getopt(argc, argv, "H:p:d:t:k:m:s:")) != -1) {
		switch (c) {
		case 'H': host = optarg; break;
		case 'p': port = atoi(optarg); break;
		case 'd': web_dir = optarg; break;
		case 't': load_token(optarg); break;
		case 'k': kbd_path = optarg; break;
		case 'm': mouse_path = optarg; break;
		case 's': stream_port = atoi(optarg); break;
		default:
			fprintf(stderr, "usage: %s [-H host] [-p port] [-d webdir] [-t tokenfile] "
				"[-k kbd] [-m mouse] [-s streamport]\n", argv[0]);
			return 2;
		}
	}
	signal(SIGPIPE, SIG_IGN);

	base = event_base_new();
	struct evhttp *http = base ? evhttp_new(base) : NULL;

	if (!http)
		return 1;
	evhttp_set_max_body_size(http, 64);
	evhttp_set_allowed_methods(http, EVHTTP_REQ_GET | EVHTTP_REQ_POST);
	evhttp_set_cb(http, "/api/kbd", api_cb, (void *)1);
	evhttp_set_cb(http, "/api/mouse", api_cb, NULL);
	evhttp_set_cb(http, "/api/login", login_cb, NULL);
	evhttp_set_cb(http, "/stream", stream_cb, NULL);
	evhttp_set_gencb(http, file_cb, NULL);
	if (evhttp_bind_socket(http, host, (ev_uint16_t)port) < 0) {
		fprintf(stderr, "kvm-hid: cannot listen on %s:%d\n", host, port);
		return 1;
	}
	fprintf(stderr, "kvm-hid: listening on %s:%d, web %s, kbd %s, mouse %s%s\n", host, port,
		web_dir, kbd_path, mouse_path, token[0] ? ", token required" : "");
	event_base_dispatch(base);
	return 0;
}
