#!/usr/bin/env python3
"""Local HTTP fixtures only; not Anthropic and never runs tools.

    python3 scripts/claude-test-server.py 8766

Use the synthetic key sk-ant-blot-fixture-key. Message text selects a fixture:
text (default), tool, auth, billing, rate-limit, overload, or stream-error.
"""

import json
import sys
import threading
from email import policy
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from itertools import count
from urllib.parse import parse_qs, urlsplit

KEY = "sk-ant-blot-fixture-key"
VERSION = "2023-06-01"
BETA = "managed-agents-2026-04-01"
FILES_BETA = "files-api-2025-04-14"
MODELS = [
    {"type": "model", "id": "claude-sonnet-4-6", "display_name": "Claude Sonnet 4.6"},
    {"type": "model", "id": "claude-opus-4-6", "display_name": "Claude Opus 4.6"},
]
ERRORS = {
    "auth": (401, "authentication_error"),
    "billing": (402, "billing_error"),
    "rate-limit": (429, "rate_limit_error"),
    "overload": (529, "overloaded_error"),
}


def blocks(text):
    return [{"type": "text", "text": text}]


def text_events(*fragments):
    yield {"type": "content_block_start", "index": 0, "content_block": blocks("")[0]}
    for fragment in fragments:
        yield {"type": "content_block_delta", "index": 0, "delta": blocks(fragment)[0] | {"type": "text_delta"}}
    yield {"type": "content_block_stop", "index": 0}


def message_events(model, content, reason="end_turn"):
    yield {"type": "message_start", "message": {"id": "msg_fixture", "type": "message", "role": "assistant",
           "model": model, "content": [], "stop_reason": None, "usage": {"input_tokens": 12, "output_tokens": 0}}}
    yield from content
    if reason:
        yield {"type": "message_delta", "delta": {"stop_reason": reason}, "usage": {"output_tokens": 4}}
        yield {"type": "message_stop"}


def error(kind):
    return {"type": "error", "error": {"type": kind, "message": "Claude TEST server: scripted " + kind}}


class FixtureState:
    def __init__(self):
        self.lock = threading.Lock()
        self.ids = count(1)
        self.agents = {}
        self.environments = {}
        self.sessions = {}
        self.files = {"file_fixture_output": ("output.txt", "text/plain", b"Claude TEST output.\n", True)}
        self.file_scopes = {}

    def identify(self, prefix):
        return "%s_fixture%d" % (prefix, next(self.ids))

    def append(self, session, kind, **fields):
        event = {"id": self.identify("evt"), "type": kind, **fields}
        session["events"].append(event)
        return event

    def input(self, session, event):
        kind = event["type"]
        self.append(session, kind, **{k: v for k, v in event.items() if k not in ("type", "id")})
        if kind == "user.message":
            session.pop("pending", None)
            session["status"] = "running"
            self.append(session, "session.status_running")
            text = event["content"][0]["text"]
            if text == "tools":
                call = self.append(session, "agent.tool_use", name="web_search", input={"query": "fixture"},
                                   evaluated_permission="ask")
                session["pending"] = ("user.tool_confirmation", call["id"])
                self.idle(session, "requires_action", event_ids=[call["id"]])
            else:
                self.append(session, "agent.message", content=blocks("Claude TEST server: " + text))
        elif kind == "user.interrupt":
            session.pop("pending", None)
            self.idle(session, "interrupted")
        elif kind == "user.tool_confirmation":
            call = self.append(session, "agent.custom_tool_use", name="fixture_lookup", input={},
                               evaluated_permission="allow")
            session["pending"] = ("user.custom_tool_result", call["id"])
            self.idle(session, "requires_action", event_ids=[call["id"]])
        elif kind == "user.custom_tool_result":
            session.pop("pending")
            self.append(session, "agent.message", content=blocks("Claude TEST server: received tool result."))
            if session["id"] not in self.file_scopes:
                identity = self.identify("file")
                self.files[identity] = self.files["file_fixture_output"]
                self.file_scopes[session["id"]] = identity
            self.idle(session, "end_turn")

    def idle(self, session, reason, **fields):
        session["status"] = "idle"
        self.append(session, "session.status_idle", stop_reason={"type": reason, **fields})


class Handler(BaseHTTPRequestHandler):
    def output(self, body, status, mime, headers=None):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("request-id", "req_fixture")
        for key, value in (headers or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def reply(self, body, status=200, headers=None):
        self.output(json.dumps(body).encode() if body is not None else b"", status, "application/json", headers)

    def fail(self, status=400, kind="invalid_request_error", headers=None):
        self.reply(error(kind), status, headers)

    def sse(self, events):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("request-id", "req_fixture")
        self.end_headers()
        try:
            self.wfile.write(b": Claude TEST server\n\n")
            for event in events:
                self.wfile.write(("event: %s\ndata: %s\n\n" % (event["type"], json.dumps(event))).encode())
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_GET(self):
        self.route("GET")

    def do_POST(self):
        self.route("POST")

    def do_DELETE(self):
        self.route("DELETE")

    def route(self, method):
        parts = urlsplit(self.path)
        path = parts.path.split("/")[1:]
        query = parse_qs(parts.query)
        if self.headers.get("x-api-key") != KEY:
            return self.fail(401, "authentication_error")
        if self.headers.get("anthropic-version") != VERSION:
            return self.fail()
        if len(path) < 2 or path[0] != "v1":
            return self.fail(404, "not_found_error")
        resource, *rest = path[1:]
        if resource not in ("models", "messages"):
            betas = {value.strip() for value in self.headers.get("anthropic-beta", "").split(",")}
            file_transfer = resource == "files" and (method == "POST" or rest)
            if BETA not in betas or (file_transfer and FILES_BETA not in betas):
                return self.fail()
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 <= size <= 4 * 1024 * 1024:
                return self.fail(413, "request_too_large")
            data = self.rfile.read(size) if method == "POST" else b""
            if resource == "files":
                body = data
            else:
                body = json.loads(data) if data else {}
                if not isinstance(body, dict):
                    return self.fail()
        except ValueError:
            return self.fail()
        if resource == "models" and method == "GET" and not rest:
            return self.models(query)
        if resource == "messages" and method == "POST" and not rest:
            return self.messages(body)
        with self.server.fixtures.lock:
            return self.managed(self.server.fixtures, method, resource, rest, query, body)

    def models(self, query):
        try:
            limit = int(query.get("limit", ["20"])[0])
            after = query.get("after_id")
            start = [model["id"] for model in MODELS].index(after[0]) + 1 if after else 0
            if not 1 <= limit <= 1000:
                return self.fail()
        except ValueError:
            return self.fail()
        page = MODELS[start:start + limit]
        self.reply({"data": page, "first_id": page[0]["id"] if page else None,
                    "last_id": page[-1]["id"] if page else None, "has_more": start + len(page) < len(MODELS)})

    def messages(self, body):
        try:
            messages, model = body["messages"], body["model"]
            prompt = messages[0]["content"]
            if body["stream"] is not True or not isinstance(model, str) or not isinstance(prompt, str):
                return self.fail()
            if prompt in ERRORS:
                status, kind = ERRORS[prompt]
                return self.fail(status, kind, {"Retry-After": "3"} if status == 429 else None)
            if prompt == "stream-error":
                content = [*text_events("Claude TEST partial"), error("overloaded_error")]
                return self.sse(message_events(model, content, reason=None))
            if prompt == "tool":
                if len(messages) == 1:
                    if not any(tool["name"] == "fixture_lookup" for tool in body.get("tools", [])):
                        return self.fail()
                    tool = {"type": "tool_use", "id": "toolu_fixture", "name": "fixture_lookup", "input": {}}
                    content = [
                        {"type": "content_block_start", "index": 0, "content_block": tool},
                        {"type": "content_block_delta", "index": 0,
                         "delta": {"type": "input_json_delta", "partial_json": '{"topic":"fixture"}'}},
                        {"type": "content_block_stop", "index": 0},
                    ]
                    return self.sse(message_events(model, content, reason="tool_use"))
                assistant, user = messages[-2:]
                call, result = assistant["content"][0], user["content"][0]
                if (assistant["role"], call["type"], call["id"], call["input"], user["role"],
                        result["type"], result["tool_use_id"]) != (
                        "assistant", "tool_use", "toolu_fixture", {"topic": "fixture"},
                        "user", "tool_result", "toolu_fixture"):
                    return self.fail()
                if not isinstance(result["content"], str):
                    return self.fail()
                return self.sse(message_events(model, text_events("Claude TEST received: ", result["content"])))
        except (IndexError, KeyError, TypeError, ValueError):
            return self.fail()
        return self.sse(message_events(model, text_events("Claude TEST ", "reply.")))

    def managed(self, state, method, resource, rest, query, body):
        if resource == "agents" and method == "POST" and not rest:
            if not isinstance(body.get("model"), str):
                return self.fail()
            identity = state.identify("agent")
            state.agents[identity] = {"id": identity, "name": body.get("name"), "model": body["model"]}
            return self.reply(state.agents[identity])
        if (resource == "agents" and method == "POST" and len(rest) == 2
                and rest[1] == "archive" and rest[0] in state.agents):
            state.agents[rest[0]]["archived"] = True
            return self.reply(state.agents[rest[0]])
        if resource == "environments":
            if method == "POST" and not rest:
                if not isinstance(body.get("config"), dict) or body["config"].get("type") != "cloud":
                    return self.fail()
                identity = state.identify("env")
                state.environments[identity] = {"id": identity, "name": body.get("name")}
                return self.reply(state.environments[identity])
            if method == "DELETE" and len(rest) == 1 and rest[0] in state.environments:
                if any(session["environment_id"] == rest[0] and not session.get("archived")
                       for session in state.sessions.values()):
                    return self.fail(409, "conflict_error")
                del state.environments[rest[0]]
                return self.reply({"id": rest[0], "deleted": True})
        if resource == "sessions":
            return self.sessions(state, method, rest, query, body)
        if resource == "files":
            return self.files(state, method, rest, query, body)
        return self.fail(404, "not_found_error")

    def sessions(self, state, method, rest, query, body):
        if method == "POST" and not rest:
            agent, environment = body.get("agent"), body.get("environment_id")
            if not isinstance(agent, str) or not isinstance(environment, str):
                return self.fail()
            if (agent not in state.agents or state.agents[agent].get("archived")
                    or environment not in state.environments):
                return self.fail(404, "not_found_error")
            initial = body.get("initial_events", [])
            metadata = body.get("metadata", {})
            if not isinstance(initial, list) or not all(self.valid_message(event) for event in initial):
                return self.fail()
            if not isinstance(metadata, dict) or not all(isinstance(value, str) for value in metadata.values()):
                return self.fail()
            identity = state.identify("sesn")
            session = {"id": identity, "environment_id": environment, "status": "idle", "events": [],
                       "title": body.get("title"), "agent": {"type": "agent", "id": agent}, "metadata": metadata}
            state.sessions[identity] = session
            for event in initial:
                state.input(session, event)
            return self.reply(self.session_record(session))
        if method == "GET" and not rest:
            rows = [self.session_record(session) for session in reversed(state.sessions.values())
                    if not session.get("archived")]
            return self.page(rows, query)
        if not rest or rest[0] not in state.sessions:
            return self.fail(404, "not_found_error")
        session = state.sessions[rest[0]]
        tail = rest[1:]
        if not tail:
            if method == "GET":
                return self.reply(self.session_record(session))
            if method == "DELETE":
                if session["status"] == "running" or session["title"] == "archive-only":
                    return self.fail(409, "conflict_error")
                del state.sessions[rest[0]]
                output = state.file_scopes.pop(rest[0], None)
                if output:
                    del state.files[output]
                return self.reply({"id": rest[0], "deleted": True})
        if tail == ["archive"] and method == "POST":
            if session["status"] == "running":
                return self.fail(409, "conflict_error")
            session["archived"] = True
            return self.reply(self.session_record(session))
        if tail == ["events"] and method == "POST":
            events = body.get("events")
            if not isinstance(events, list) or len(events) != 1 or not self.valid_event(session, events[0]):
                return self.fail()
            state.input(session, events[0])
            return self.reply(None, 202)
        if tail == ["events"] and method == "GET":
            rows = session["events"]
            if query.get("order") == ["desc"]:
                rows = rows[::-1]
            return self.page(rows, query)
        if tail == ["events", "stream"] and method == "GET":
            return self.sse(session["events"])
        return self.fail(404, "not_found_error")

    @staticmethod
    def session_record(session):
        return {key: session[key] for key in ("id", "environment_id", "status", "title", "agent", "metadata")}

    def page(self, rows, query):
        try:
            offset = int(query.get("page", ["0"])[0])
            limit = int(query.get("limit", ["20"])[0])
            if offset < 0 or not 1 <= limit <= 100:
                return self.fail()
        except ValueError:
            return self.fail()
        end = offset + limit
        return self.reply({"data": rows[offset:end], "next_page": str(end) if end < len(rows) else None})

    @staticmethod
    def valid_message(event):
        try:
            block = event["content"][0]
            return event["type"] == "user.message" and block["type"] == "text" and isinstance(block["text"], str)
        except (IndexError, KeyError, TypeError):
            return False

    def valid_event(self, session, event):
        if not isinstance(event, dict) or session.get("archived"):
            return False
        pending = session.get("pending")
        kind = event.get("type")
        if kind == "user.tool_confirmation":
            return pending == (kind, event.get("tool_use_id")) and event.get("result") in ("allow", "deny")
        if kind == "user.custom_tool_result":
            return pending == (kind, event.get("custom_tool_use_id")) and isinstance(event.get("content"), list)
        return kind == "user.interrupt" or self.valid_message(event)

    @staticmethod
    def file_record(identity, record):
        filename, mime, data, downloadable = record
        return {"id": identity, "type": "file", "filename": filename,
                "mime_type": mime, "size_bytes": len(data), "downloadable": downloadable}

    def files(self, state, method, rest, query, body):
        if method == "GET" and not rest:
            scope = query.get("scope_id", [None])[0]
            if scope not in state.sessions:
                return self.fail(404, "not_found_error")
            identity = state.file_scopes.get(scope)
            return self.page([self.file_record(identity, state.files[identity])] if identity else [], query)
        if method == "POST" and not rest:
            mime = self.headers.get("Content-Type", "")
            if not mime.startswith("multipart/form-data;"):
                return self.fail()
            form = BytesParser(policy=policy.default).parsebytes(
                ("Content-Type: " + mime + "\r\n\r\n").encode() + body)
            parts = list(form.iter_parts())
            if len(parts) != 1 or parts[0].get_param("name", header="content-disposition") != "file":
                return self.fail()
            file = parts[0]
            filename, data = file.get_filename(), file.get_payload(decode=True)
            if not filename or data is None:
                return self.fail()
            identity = state.identify("file")
            state.files[identity] = (filename, file.get_content_type(), data, False)
            return self.reply(self.file_record(identity, state.files[identity]))
        if method == "GET" and len(rest) == 2 and rest[1] == "content" and rest[0] in state.files:
            _, mime, data, downloadable = state.files[rest[0]]
            if not downloadable:
                return self.fail()
            return self.output(data, 200, mime)
        return self.fail(404, "not_found_error")

    def log_message(self, *_):
        pass


def make_server(port):
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.fixtures = FixtureState()
    return server


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8766
    with make_server(port) as server:
        print("Claude API TEST server on 127.0.0.1:%d. Not Anthropic." % server.server_port, flush=True)
        server.serve_forever()
