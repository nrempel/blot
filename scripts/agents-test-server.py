#!/usr/bin/env python3
"""Local stand-in for the Agents API, for simulator checks only.

It is not OpenAI and proves nothing about live behavior. A Debug build talks to
it only when launched with `--computer-test-server <port>`, and labels every
task from it as a test server. Use any made-up key that starts with `sk-`.

    python3 scripts/agents-test-server.py 8765

It also stands in for `/v1/agents/automations`. Nothing runs on a clock here:
only **Run now** creates a run. Manual runs follow a fixed script so a check can
see each outcome: the first reports no change, the second a change, the third
fails to start, and later ones report no change.
"""

import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SESSION = "asess_testserver1"
state = {"created": False, "approved": None, "deleted": False, "cancelled": False}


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
        "status": "completed", "session_id": None, "skip_reason": None, "error": None,
    }
    if number == 3:
        record.update(status="failed", error={"code": "server_error", "message": "Test server: scripted"})
    else:
        record["session_id"] = "asess_testrun%d" % number
        verdict = "yes" if number == 2 else "no"
        runs[record["session_id"]] = {
            "limit": None, "started": int(time.time()),
            "text": "Test server run %d. No browser ran. https://example.com/\nChanged: %s" % (number, verdict),
        }
    invocations[owner].insert(0, record)
    return record


def run_reply(handler, name, rest, method, body):
    """A scripted scheduled run: one completed turn with an answer."""
    run = runs[name]
    if method == "DELETE":
        del runs[name]
        return handler.reply({"id": name, "deleted": True})
    if method == "POST" and rest == "":
        run["limit"] = (body.get("spend_control") or {}).get("limit")
    if rest == "":
        return handler.reply({"id": name, "object": "agent.session", "status": "idle", "required_actions": [],
                              "spend_control": {"limit": run["limit"], "consumed": 3}})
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


def status():
    if state["cancelled"]:
        return "idle"
    if state["approved"] is None:
        return "requires_action"
    return "in_progress" if time.time() - state["approved"] < 4 else "idle"


def session():
    actions = []
    if status() == "requires_action":
        actions.append({
            "type": "computer_use_approval_request", "request_id": "req_test1", "turn_id": "turn_test1",
            "request": {"type": "browser_origin_access", "origin": "https://example.com",
                        "reason": "Test server: pretend to read the page"},
        })
    return {"id": SESSION, "object": "agent.session", "status": status(), "required_actions": actions,
            "spend_control": {"limit": 500, "consumed": 0}}


def items():
    if state["approved"] is None or status() != "idle" or state["cancelled"]:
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

    def gone(self):
        if state["created"] and not state["deleted"]:
            return False
        self.reply({"error": {"code": "not_found_error"}}, 404)
        return True

    def do_GET(self):
        if not self.authorized():
            return
        path = self.path.split("?")[0]
        base = "/v1/agents/sessions"
        if path == AUTOMATIONS:
            return self.reply({"data": list(automations.values()), "has_more": False})
        if path.startswith(AUTOMATIONS + "/"):
            parts = path[len(AUTOMATIONS) + 1:].split("/")
            if parts[0] not in automations:
                return self.reply({"error": {"code": "not_found_error"}}, 404)
            if len(parts) == 1:
                return self.reply(automations[parts[0]])
            if parts[1:] == ["invocations"]:
                return self.reply({"data": invocations[parts[0]], "has_more": False})
            return self.reply({}, 404)
        name = path[len(base) + 1:].split("/")[0]
        if name in runs:
            return run_reply(self, name, path[len(base) + 1 + len(name):], "GET", {})
        if path == base:
            live = state["created"] and not state["deleted"]
            return self.reply({"data": [session()] if live else [], "has_more": False})
        if not path.startswith(base + "/" + SESSION) or self.gone():
            return None if path.startswith(base + "/" + SESSION) else self.reply({}, 404)
        rest = path[len(base + "/" + SESSION):]
        done = status() == "idle" and state["approved"] is not None and not state["cancelled"]
        if rest == "":
            return self.reply(session())
        if rest == "/items":
            return self.reply({"data": items(), "has_more": False})
        if rest == "/turns":
            turn = "cancelled" if state["cancelled"] else "completed" if done else "in_progress"
            return self.reply({"data": [{"id": "turn_test1", "status": turn}]})
        if rest == "/artifacts":
            files = [{"id": "art_test1", "path": "/workspace/outputs/test-server.txt", "size_bytes": 12,
                      "turn_id": "turn_test1"}] if done else []
            return self.reply({"data": files, "has_more": False})
        if rest == "/artifacts/art_test1/content":
            return self.reply(b"test server\n", kind="application/octet-stream")
        if rest == "/events":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            self.wfile.write(b": test server\n\n")
            self.wfile.flush()
            time.sleep(2)
            return None
        return self.reply({}, 404)

    def do_POST(self):
        if not self.authorized():
            return
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if self.path == AUTOMATIONS:
            return self.reply(automation(body))
        if self.path.startswith(AUTOMATIONS + "/"):
            parts = self.path[len(AUTOMATIONS) + 1:].split("/")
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
        name = self.path[len("/v1/agents/sessions/"):].split("/")[0]
        if name in runs:
            return run_reply(self, name, self.path[len("/v1/agents/sessions/") + len(name):], "POST", body)
        if self.path == "/v1/agents/sessions":
            state.update(created=True, approved=None, deleted=False, cancelled=False)
            return self.reply(session())
        if self.path == "/v1/agents/sessions/" + SESSION + "/events":
            if self.gone():
                return None
            for event in body.get("events", []):
                if event.get("type") == "agent.session.input.cancel":
                    state["cancelled"] = True
                elif event.get("response", {}).get("decision") == "approve":
                    state["approved"] = time.time()
                elif event.get("response", {}).get("decision") == "deny":
                    state["cancelled"] = True
            return self.reply({}, 202)
        return self.reply({}, 404)

    def do_DELETE(self):
        if not self.authorized():
            return
        if self.path.startswith(AUTOMATIONS + "/"):
            name = self.path[len(AUTOMATIONS) + 1:]
            if automations.pop(name, None) is None:
                return self.reply({"error": {"code": "not_found_error"}}, 404)
            return self.reply({"id": name, "object": "agent.automation.deleted", "deleted": True})
        name = self.path[len("/v1/agents/sessions/"):]
        if name in runs:
            return run_reply(self, name, "", "DELETE", {})
        if self.gone():
            return
        state["deleted"] = True
        self.reply({"id": SESSION, "deleted": True})

    def log_message(self, *_):
        # Requests carry the Authorization header. Log nothing.
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    # Port 0 picks a free port, so the line below is how a test learns it.
    print("Agents API TEST server on 127.0.0.1:%d. Not OpenAI." % server.server_address[1], flush=True)
    server.serve_forever()
