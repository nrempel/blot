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

It also stands in for `/v1/agents/automations`, which no live probe has covered.
Nothing runs on a clock here: only **Run now** creates a run. Manual runs follow
a fixed script so a check can see each outcome: the first reports no change, the
second a change, the third fails to start, and later ones report no change.
"""

import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

BASE = "/v1/agents/sessions"
# Seconds an answered approval is still listed, a turn runs, and a cancel takes to land.
LAG = {"approval": 1.0, "work": 4.0, "cancel": 2.0, "stream": 120.0, "deliver": 0.3}
sessions = {}
lock = threading.Lock()


AUTOMATIONS = "/v1/agents/automations"
automations = {}
invocations = {}
runs = {}
counter = {"automation": 0, "run": 0}


def automation(body):
    counter["automation"] += 1
    found = {
        "id": "auto_test%d" % counter["automation"], "object": "agent.automation", "type": "periodic",
        "status": "active", "pause_reason": None, "created_at": int(time.time()),
        "created_by": {"type": "developer"}, "name": body.get("name", ""),
        "expression": body.get("expression", ""), "timezone": body.get("timezone", ""),
        "metadata": body.get("metadata") or {}, "target": body.get("target") or {},
    }
    automations[found["id"]] = found
    invocations[found["id"]] = []
    return found


def invoke(owner):
    counter["run"] += 1
    number = counter["run"]
    record = {
        "id": "ainv_test%d" % number, "object": "agent.automation.invocation", "automation_id": owner,
        "created_at": int(time.time()), "scheduled_at": None, "source": {"type": "manual"},
        "status": "queued", "session_id": None, "skip_reason": None, "error": None,
    }
    invocations[owner].insert(0, record)
    # The answer is a copy: the live service answered `queued` with no session.
    return dict(record)


def deliver(owner):
    """A later read finds a queued run delivered, as the live list did."""
    for record in invocations[owner]:
        if record["status"] != "queued" or time.time() - record["created_at"] < LAG["deliver"]:
            continue
        number = int(record["id"][len("ainv_test"):])
        if number == 3:
            record.update(status="failed", error={"code": "server_error", "message": "Test server: scripted"})
            continue
        record.update(status="completed", session_id="asess_testrun%d" % number)
        verdict = "yes" if number == 2 else "no"
        limit = (automations[owner]["target"].get("spend_control") or {}).get("limit")
        runs[record["session_id"]] = {
            "limit": limit, "started": int(time.time()),
            "text": "Test server run %d. No browser ran. https://example.com/\nChanged: %s" % (number, verdict),
        }


def page(rows, kind="list"):
    return {"object": kind, "data": rows, "first_id": rows[0]["id"] if rows else None,
            "last_id": rows[-1]["id"] if rows else None, "has_more": False}


def run_reply(handler, name, rest, method, body):
    """A scripted scheduled run: one completed turn with an answer."""
    run = runs[name]
    if method == "DELETE":
        del runs[name]
        return handler.reply({"id": name, "object": "agent.session.deleted", "deleted": True})
    if method == "POST" and rest == "":
        run["limit"] = (body.get("spend_control") or {}).get("limit")
    if rest == "":
        return handler.reply({"id": name, "object": "agent.session", "status": "idle", "required_actions": [],
                              "spend_control": {"limit": run["limit"], "consumed": None}})
    if rest == "/items":
        return handler.reply({"data": [{
            "id": "item_" + name, "type": "message", "role": "assistant", "phase": "final_answer",
            "status": "completed", "turn_id": "turn_" + name,
            "content": [{"type": "output_text", "text": run["text"]}]}], "has_more": False})
    if rest == "/turns":
        return handler.reply({"data": [{"id": "turn_" + name, "status": "completed",
                                        "created_at": run["started"], "completed_at": run["started"] + 1}]})
    if rest == "/artifacts":
        return handler.reply({"data": [], "has_more": False})
    if rest == "/events" and method == "GET":
        handler.send_response(200)
        handler.send_header("Content-Type", "text/event-stream")
        handler.end_headers()
        handler.wfile.write(b": test server\n\n")
        return None
    return handler.reply({}, 202 if method == "POST" else 404)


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
        path = url.path
        if path == AUTOMATIONS:
            return self.reply(page(list(automations.values())))
        if path.startswith(AUTOMATIONS + "/"):
            parts = path[len(AUTOMATIONS) + 1:].split("/")
            if parts[0] not in automations:
                return self.reply({"error": {"code": "not_found_error"}}, 404)
            if len(parts) == 1:
                return self.reply(automations[parts[0]])
            if parts[1:] == ["invocations"]:
                deliver(parts[0])
                return self.reply(page(invocations[parts[0]]))
            return self.reply({}, 404)
        name = path[len(BASE) + 1:].split("/")[0]
        if name in runs:
            return run_reply(self, name, path[len(BASE) + 1 + len(name):], "GET", {})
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
        if path == AUTOMATIONS:
            return self.reply(automation(body), 201)
        if path.startswith(AUTOMATIONS + "/"):
            parts = path[len(AUTOMATIONS) + 1:].split("/")
            if parts[0] not in automations:
                return self.reply({"error": {"code": "not_found_error"}}, 404)
            found = automations[parts[0]]
            if len(parts) == 1:
                found.update({k: body[k] for k in ("expression", "timezone", "target", "name") if k in body})
            elif parts[1:] == ["pause"]:
                found["status"] = "paused"
            elif parts[1:] == ["resume"]:
                found["status"] = "active"
            elif parts[1:] == ["invocations"]:
                return self.reply(invoke(parts[0]))
            else:
                return self.reply({}, 404)
            return self.reply(found)
        name = path[len(BASE) + 1:].split("/")[0]
        if name in runs:
            return run_reply(self, name, path[len(BASE) + 1 + len(name):], "POST", body)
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
        path = urlsplit(self.path).path
        if path.startswith(AUTOMATIONS + "/"):
            name = path[len(AUTOMATIONS) + 1:]
            if automations.pop(name, None) is None:
                return self.reply({"error": {"code": "not_found_error"}}, 404)
            return self.reply({"id": name, "object": "agent.automation.deleted", "deleted": True})
        if path[len(BASE) + 1:] in runs:
            return run_reply(self, path[len(BASE) + 1:], "", "DELETE", {})
        entry, rest = self.find(path)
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
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    # Port 0 picks a free port, so the line below is how a test learns it.
    print("Agents API TEST server on 127.0.0.1:%d. Not OpenAI." % server.server_address[1], flush=True)
    server.serve_forever()
