#!/usr/bin/env python3
"""Local stand-in for the Agents API, for simulator checks only.

It is not OpenAI and proves nothing about live behavior. A Debug build talks to
it only when launched with `--computer-test-server <port>`, and labels every
task from it as a test server. Use any made-up key that starts with `sk-`.

    python3 scripts/agents-test-server.py 8765

Shapes and timing follow one live probe of the Agents API (see docs/providers.md):
every create makes a new session even with a repeated Idempotency-Key, the list
filters on metadata, approval and cancel answer an empty 202 before they take
effect, the event stream stays open with no events, and `consumed` is null.
"""

import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

BASE = "/v1/agents/sessions"
# Seconds an answered approval is still listed, a turn runs, and a cancel takes to land.
LAG = {"approval": 1.0, "work": 4.0, "cancel": 2.0, "stream": 120.0}
sessions = {}
lock = threading.Lock()


def status(entry, now=None):
    now = time.time() if now is None else now
    if entry["cancelled"] is not None:
        return "in_progress" if now - entry["cancelled"] < LAG["cancel"] else "idle"
    if entry["approved"] is None or now - entry["approved"] < LAG["approval"]:
        return "requires_action"
    return "in_progress" if now - entry["approved"] < LAG["approval"] + LAG["work"] else "idle"


def turn(entry):
    if entry["cancelled"] is not None:
        return "in_progress" if status(entry) == "in_progress" else "cancelled"
    return "completed" if done(entry) else "in_progress"


def done(entry):
    return entry["cancelled"] is None and entry["approved"] is not None and status(entry) == "idle"


def session(entry):
    actions = []
    if status(entry) == "requires_action":
        actions.append({
            "type": "computer_use_approval_request", "request_id": "req_test1", "turn_id": "turn_test1",
            "request": {"type": "browser_origin_access", "origin": "https://example.com",
                        "reason": "Test server: pretend to read the page"},
        })
    return {"id": entry["id"], "object": "agent.session", "status": status(entry),
            "required_actions": actions, "metadata": entry["metadata"],
            "spend_control": {"limit": 500, "consumed": None}}


def items(entry):
    if not done(entry):
        return []
    return [
        {"id": "item_test0", "type": "computer_use_call", "status": "completed", "turn_id": "turn_test1",
         "title": "Test server: no page was opened"},
        {"id": "item_test1", "type": "message", "role": "assistant", "phase": "final_answer",
         "status": "completed", "turn_id": "turn_test1",
         "content": [{"type": "output_text",
                      "text": "Test server answer. No browser ran. https://example.com/"}]},
    ]


class Handler(BaseHTTPRequestHandler):
    def reply(self, body, code=200, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("openai-organization", "org-test-server")
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        if self.headers.get("Authorization", "").startswith("Bearer sk-") and \
                self.headers.get("OpenAI-Beta") == "agents=v1":
            return True
        self.reply({"error": {"code": "invalid_api_key"}}, 401)
        return False

    def find(self, path):
        """The session a path names and what follows its ID, or a 404."""
        parts = path[len(BASE) + 1:].split("/", 1) if path.startswith(BASE + "/") else [""]
        with lock:
            entry = sessions.get(parts[0])
        if entry is None:
            self.reply({"error": {"type": "not_found_error", "code": "not_found_error"}}, 404)
            return None, ""
        return entry, "/" + parts[1] if len(parts) > 1 else ""

    def do_GET(self):
        if not self.authorized():
            return
        url = urlsplit(self.path)
        if url.path == BASE:
            wanted = {name[len("metadata["):-1]: values[0] for name, values in parse_qs(url.query).items()
                      if name.startswith("metadata[") and name.endswith("]")}
            with lock:
                found = [session(entry) for entry in sessions.values()
                         if all(entry["metadata"].get(name) == value for name, value in wanted.items())]
            return self.reply({"data": found, "has_more": False})
        entry, rest = self.find(url.path)
        if entry is None:
            return None
        if rest == "":
            return self.reply(session(entry))
        if rest == "/items":
            return self.reply({"data": items(entry), "has_more": False})
        if rest == "/turns":
            return self.reply({"data": [{"id": "turn_test1", "status": turn(entry)}]})
        if rest == "/artifacts":
            files = [{"id": "art_test1", "path": "/workspace/outputs/test-server.txt", "size_bytes": 12,
                      "turn_id": "turn_test1"}] if done(entry) else []
            return self.reply({"data": files, "has_more": False})
        if rest == "/artifacts/art_test1/content":
            return self.reply(b"test server\n", kind="application/octet-stream")
        if rest == "/events":
            # Held open with heartbeats and no events, as the live stream was.
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            end = time.time() + LAG["stream"]
            try:
                while time.time() < end and entry["id"] in sessions:
                    self.wfile.write(b": heartbeat\n\n")
                    self.wfile.flush()
                    time.sleep(min(2, LAG["stream"]))
            except OSError:
                pass
            return None
        return self.reply({}, 404)

    def do_POST(self):
        if not self.authorized():
            return
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        path = urlsplit(self.path).path
        if path == BASE:
            # A repeated Idempotency-Key still makes a second session.
            with lock:
                entry = {"id": "asess_testserver%d" % (len(sessions) + 1), "approved": None,
                         "cancelled": None, "metadata": body.get("metadata") or {}}
                sessions[entry["id"]] = entry
            return self.reply(session(entry))
        entry, rest = self.find(path)
        if entry is None:
            return None
        if rest != "/events":
            return self.reply({}, 404)
        for event in body.get("events", []):
            decision = event.get("response", {}).get("decision")
            if event.get("type") == "agent.session.input.cancel" or decision == "deny":
                if entry["cancelled"] is None:
                    entry["cancelled"] = time.time()
            elif decision == "approve" and entry["approved"] is None:
                entry["approved"] = time.time()
        return self.reply(b"", 202)

    def do_DELETE(self):
        if not self.authorized():
            return
        entry, rest = self.find(urlsplit(self.path).path)
        if entry is None:
            return
        if rest != "":
            return self.reply({}, 404)
        if status(entry) == "in_progress":
            return self.reply({"error": {"code": "conflict"}}, 409)
        with lock:
            sessions.pop(entry["id"], None)
        self.reply({"id": entry["id"], "object": "agent.session.deleted", "deleted": True})

    def log_message(self, *_):
        # Requests carry the Authorization header. Log nothing.
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    print("Agents API TEST server on 127.0.0.1:%d. Not OpenAI." % port)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
