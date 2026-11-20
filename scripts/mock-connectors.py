#!/usr/bin/env python3
"""Local SMTP, IMAP, and HTTP stand-ins for aios-net tests.

The process writes a ready file with the chosen port, accepts one
connection, and records a result that does not include the password
or token.
"""

import argparse
import base64
import socket
import ssl
import time
from urllib.parse import parse_qs, unquote, urlparse


class Reader:
    def __init__(self, conn):
        self.conn = conn
        self.buf = b""

    def line(self):
        while b"\n" not in self.buf:
            chunk = self.conn.recv(4096)
            if not chunk:
                raise EOFError("closed")
            self.buf += chunk
        raw, self.buf = self.buf.split(b"\n", 1)
        return raw.decode("utf-8", "replace").rstrip("\r")

    def send(self, text):
        self.conn.sendall(text.encode("utf-8"))


def write_out(path, text):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def serve_smtp(reader, user, password, out_path):
    reader.send("220 aios-mock ESMTP\r\n")
    while True:
        line = reader.line()
        upper = line.upper()
        if upper.startswith("EHLO") or upper.startswith("HELO"):
            reader.send("250-aios-mock\r\n250 AUTH PLAIN\r\n")
        elif upper.startswith("AUTH PLAIN"):
            parts = line.split(" ", 2)
            blob = parts[2] if len(parts) > 2 else ""
            try:
                raw = base64.b64decode(blob)
                fields = raw.split(b"\x00")
                got_user = fields[1].decode() if len(fields) > 1 else ""
                got_pass = fields[2].decode() if len(fields) > 2 else ""
            except Exception:
                got_user = ""
                got_pass = ""
            if got_user == user and got_pass == password:
                reader.send("235 ok\r\n")
                write_out(out_path, "auth=ok\n")
            else:
                reader.send("535 no\r\n")
                write_out(out_path, "auth=bad\n")
                return
        elif upper.startswith("MAIL FROM"):
            reader.send("250 ok\r\n")
        elif upper.startswith("RCPT TO"):
            reader.send("250 ok\r\n")
        elif upper == "DATA":
            reader.send("354 go\r\n")
            body = []
            while True:
                data_line = reader.line()
                if data_line == ".":
                    break
                body.append(data_line)
            text = "\n".join(body)
            write_out(out_path, "auth=ok\n" + text + "\n")
            reader.send("250 queued\r\n")
        elif upper == "QUIT":
            reader.send("221 bye\r\n")
            return
        else:
            reader.send("502 no\r\n")


def serve_imap(reader, user, password, out_path):
    reader.send("* OK aios-mock ready\r\n")
    authed = False
    while True:
        line = reader.line()
        parts = line.split(" ", 2)
        if len(parts) < 2:
            continue
        tag = parts[0]
        cmd = parts[1].upper()
        arg = parts[2] if len(parts) > 2 else ""
        if cmd == "LOGIN":
            if f'"{user}"' in arg and f'"{password}"' in arg:
                authed = True
                reader.send(f"{tag} OK login\r\n")
                write_out(out_path, "auth=ok\n")
            else:
                reader.send(f"{tag} NO login\r\n")
                write_out(out_path, "auth=bad\n")
                return
        elif cmd == "SELECT":
            if not authed:
                reader.send(f"{tag} NO\r\n")
                return
            reader.send(f"* 1 EXISTS\r\n{tag} OK selected\r\n")
        elif cmd == "SEARCH":
            reader.send(f"* SEARCH 1\r\n{tag} OK search\r\n")
        elif cmd == "FETCH":
            payload = "hello imap"
            if "HEADER" in arg.upper():
                payload = "Subject: Hello Ada\r\n\r\n"
            reader.send(f"* 1 FETCH (BODY[] {{{len(payload.encode())}}}\r\n")
            reader.conn.sendall(payload.encode())
            reader.send(f")\r\n{tag} OK fetch\r\n")
            write_out(out_path, "auth=ok\nfetch=1\n")
        elif cmd == "LOGOUT":
            reader.send(f"* BYE\r\n{tag} OK bye\r\n")
            return
        else:
            reader.send(f"{tag} BAD\r\n")


def header_value(head, name):
    prefix = name.lower() + ":"
    for line in head.split("\r\n"):
        if line.lower().startswith(prefix):
            return line.split(":", 1)[1].strip()
    return ""


def serve_http(conn, kind, token, out_path):
    data = b""
    while b"\r\n\r\n" not in data:
        chunk = conn.recv(4096)
        if not chunk:
            break
        data += chunk
        if len(data) > 65536:
            break
    head, _, rest = data.partition(b"\r\n\r\n")
    text = head.decode("utf-8", "replace")
    first = text.split("\r\n", 1)[0]
    bits = first.split(" ")
    target = bits[1] if len(bits) > 1 else "/"
    length = int(header_value(text, "Content-Length") or "0")
    body = rest
    while len(body) < length:
        chunk = conn.recv(4096)
        if not chunk:
            break
        body += chunk
    auth = header_value(text, "Authorization")
    if token:
        auth_state = "auth=ok" if auth == f"Bearer {token}" else "auth=bad"
    else:
        auth_state = "auth=none"
    parsed = urlparse(target)
    query = parse_qs(parsed.query)
    q = unquote(query.get("q", [""])[0])
    form = parse_qs(body.decode("utf-8", "replace"))
    posted = unquote(form.get("text", [""])[0])
    lines = [auth_state, f"kind={kind}", f"q={q}", f"text={posted}"]
    write_out(out_path, "\n".join(lines) + "\n")
    if kind == "web":
        payload = b"title=AI-Native-OS\n"
    else:
        payload = b"ok"
    response = (
        b"HTTP/1.0 200 OK\r\nContent-Length: "
        + str(len(payload)).encode()
        + b"\r\nConnection: close\r\n\r\n"
        + payload
    )
    conn.sendall(response)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["smtp", "smtp-tls", "imap", "http", "https", "stall"])
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--ready", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--user", default="")
    parser.add_argument("--password", default="")
    parser.add_argument("--token", default="")
    parser.add_argument("--cert", default="")
    parser.add_argument("--key", default="")
    parser.add_argument("--kind", default="web", choices=["web", "social"])
    args = parser.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind((args.host, 0))
    sock.listen(1)
    port = sock.getsockname()[1]
    with open(args.ready, "w", encoding="utf-8") as handle:
        handle.write(str(port))
    raw, _addr = sock.accept()
    raw.settimeout(10)
    try:
        if args.mode == "stall":
            time.sleep(30)
            return
        conn = raw
        if args.mode in ("smtp-tls", "https"):
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.minimum_version = ssl.TLSVersion.TLSv1_2
            context.load_cert_chain(args.cert, args.key)
            try:
                conn = context.wrap_socket(raw, server_side=True)
            except ssl.SSLError:
                return
        if args.mode in ("smtp", "smtp-tls"):
            serve_smtp(Reader(conn), args.user, args.password, args.out)
        elif args.mode == "imap":
            serve_imap(Reader(conn), args.user, args.password, args.out)
        elif args.mode in ("http", "https"):
            serve_http(conn, args.kind, args.token, args.out)
        conn.close()
    finally:
        sock.close()


if __name__ == "__main__":
    main()
