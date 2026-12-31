"""Local integration transport. Each short-lived grant covers exactly one public read."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import secrets
import time
import subprocess
from threading import Thread
from uuid import UUID

from jobs import PAGES, read_source, reconcile, submit


@contextmanager
def session(root, identifier, url, *, private=None):
    if url not in PAGES or identifier != str(UUID(identifier)):
        raise ValueError("Expected a reviewed page and job")
    token = secrets.token_urlsafe(32)
    expires = int(time.time()) + 600
    can_start = not (root / identifier).exists()
    path = "/v1/snapshots/" + identifier

    attempts = 5
    if private:
        host, address, context, code = private

    class Listener(HTTPServer):
        # Handshake timeout applies to the accepted socket, never the listener.
        def get_request(self):
            sock, peer = super().get_request()
            if private:
                sock.settimeout(5)
                try:
                    sock = context.wrap_socket(sock, server_side=True)
                except OSError:
                    sock.close()
                    raise
            return sock, peer

    class Handler(BaseHTTPRequestHandler):
        timeout = 5

        def log_message(self, *args):
            pass

        def reply(self, status, result=None):
            # The app may have closed. Never turn a lost acknowledgement
            # into another response or a second submission.
            try:
                self.write_result(status, result)
            except (ConnectionError, TimeoutError):
                self.close_connection = True

        def write_result(self, status, result):
            data = json.dumps(result or {}, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def direct(self):
            expected = host if private else "127.0.0.1"
            return (self.headers.get_all("Host") == [f"{expected}:{self.server.server_port}"]
                    and self.headers.get("Origin") is None
                    and self.headers.get("Transfer-Encoding") is None)

        def do_POST(self):
            nonlocal attempts
            if (not private or not self.direct() or self.path != "/v1/pair"
                    or self.headers.get_all("Content-Length") != ["8"]
                    or time.time() >= expires or attempts <= 0):
                return self.reply(403)
            attempts -= 1
            if not secrets.compare_digest(self.rfile.read(8), code.encode()) or time.time() >= expires:
                return self.reply(403)
            attempts = 0
            self.reply(200, grant)

        def request_job(self):
            if (not self.direct() or len(self.headers.get_all("Authorization", [])) != 1
                    or not secrets.compare_digest(self.headers["Authorization"].encode(),
                                                  ("Bearer " + token).encode())):
                return self.reply(403)
            if time.time() >= expires or (self.command == "PUT" and not can_start):
                return self.reply(403)
            if self.path != path:
                return self.reply(404)
            try:
                if self.command == "PUT":
                    expected = url.encode()
                    if (self.headers.get_all("Content-Length") != [str(len(expected))]
                            or self.rfile.read(len(expected)) != expected):
                        return self.reply(400)
                    if time.time() >= expires:
                        return self.reply(403)
                    submit(root, identifier, url)
                    return self.reply(202, {"id": identifier, "url": url, "status": "accepted"})
                if not (root / identifier).is_dir():
                    return self.reply(404)
                if self.command == "DELETE":
                    try:
                        source = read_source(root / identifier)
                    except FileNotFoundError:
                        # Failed fetches have only a terminal receipt. Never stop
                        # a container without a matching source reservation.
                        source = json.loads((root / identifier / "evidence.json").read_text())
                        if source["url"] != url or source["id"] != identifier:
                            return self.reply(409)
                        return self.reply(200, source)
                    if source["url"] != url or source["id"] != identifier:
                        return self.reply(409)
                result = reconcile(root, identifier, "stop" if self.command == "DELETE" else "status")
                if result["id"] != identifier or result["url"] != url:
                    return self.reply(409)
                return self.reply(200, result)
            except (OSError, ValueError, KeyError, subprocess.SubprocessError):
                return self.reply(503)

        do_GET = do_PUT = do_DELETE = request_job

    with Listener((address, 8443) if private else ("127.0.0.1", 0), Handler) as listener:
        grant = {"id": identifier, "url": url, "port": listener.server_port, "secret": token,
                 "expires": expires, "canStart": can_start}
        if private:
            grant["host"] = host
        thread = Thread(target=listener.serve_forever, daemon=True)
        thread.start()
        try:
            yield grant
        finally:
            listener.shutdown()
            thread.join()
