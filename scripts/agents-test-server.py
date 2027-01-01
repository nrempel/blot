#!/usr/bin/env python3
"""Local stand-in for the Agents API, for simulator checks only.

It is not OpenAI and proves nothing about live behavior. A Debug build talks to
it only when launched with `--computer-test-server <port>`, and labels every
task from it as a test server. Use any made-up key that starts with `sk-`.

    python3 scripts/agents-test-server.py 8765
"""

import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SESSION = "asess_testserver1"
state = {"created": False, "approved": None, "deleted": False, "cancelled": False}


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
        if not self.authorized() or self.gone():
            return
        state["deleted"] = True
        self.reply({"id": SESSION, "deleted": True})

    def log_message(self, *_):
        # Requests carry the Authorization header. Log nothing.
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    print("Agents API TEST server on 127.0.0.1:%d. Not OpenAI." % port)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
