#!/usr/bin/env python3
"""Serve scripted Responses fixtures on IPv4 loopback; never use a real account."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
from socketserver import TCPServer
import threading
import time
from urllib.parse import urlsplit


TOKEN = "blot-test-server-token"
MODEL = {"slug": "gpt-test", "display_name": "Test Model", "visibility": "list"}
SCENARIOS = Path(__file__).resolve().parents[1] / "Tests" / "scenarios"
ROUTE = re.compile(r"(?:/s/([a-z0-9-]+))?/v1/(models|responses)")
RESET = re.compile(r"/s/([a-z0-9-]+)/__reset")
RELEASE = re.compile(r"/s/([a-z0-9-]+)/__release/([a-z0-9-]+)")
OUTPUT_TYPES = {"function_call_output", "custom_tool_call_output"}


def body_bytes(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


class Scenario:
    def __init__(self, path):
        self.name = path.stem
        self.data = json.loads(path.read_text(encoding="utf-8"))
        self.position = {}
        self.gates = {}
        self.lock = threading.Lock()

    def reset(self):
        with self.lock:
            self.position.clear()
            self.gates.clear()

    def gate(self, name):
        with self.lock:
            return self.gates.setdefault(name, threading.Event())

    def next_step(self, items):
        messages = [
            item["content"] for item in items
            if item.get("role") == "user" and isinstance(item.get("content"), str)
        ]
        roles = [
            item["content"] for item in items
            if item.get("role") == "developer" and isinstance(item.get("content"), str)
        ]
        answers = [
            item["content"] for item in items
            if item.get("role") == "assistant" and isinstance(item.get("content"), str)
        ]
        outputs = [item for item in items if item.get("type") in OUTPUT_TYPES]
        with self.lock:
            for index, rule in enumerate(self.data["rules"]):
                if "match" in rule and not any(rule["match"] in message for message in messages):
                    continue
                if not all(any(text in message for message in messages) for text in rule.get("match_all", [])):
                    continue
                if "assistant_match" in rule and not any(rule["assistant_match"] in text for text in answers):
                    continue
                if "role_match" in rule and not any(rule["role_match"] in role for role in roles):
                    continue
                if "has_tool_output" in rule and rule["has_tool_output"] != bool(outputs):
                    continue
                if "tool_call_id" in rule and not any(
                    output.get("call_id") == rule["tool_call_id"]
                    and isinstance(output.get("output"), str) and output["output"]
                    and rule.get("output_contains", "") in output["output"]
                    for output in outputs
                ):
                    continue
                steps = rule["steps"]
                position = self.position.get(index, 0)
                if position >= len(steps):
                    return {"error": {"status": 409, "code": "test_scenario_exhausted"}}
                self.position[index] = position + 1
                return {**steps[position], "response_id": f"resp_{self.name}_{index}_{position}"}
        return {"error": {"status": 400, "code": "test_no_scenario_match"}}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, _format, *_args):
        pass

    def reply(self, status, value, retry_after=None):
        data = body_bytes(value)
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Connection", "close")
        if retry_after is not None:
            self.send_header("Retry-After", str(retry_after))
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def error(self, status, code, retry_after=None):
        self.reply(status, {"error": {"code": code}}, retry_after)

    def endpoint(self, resource):
        match = ROUTE.fullmatch(urlsplit(self.path).path)
        if match is None or match[2] != resource:
            self.error(404, "test_endpoint_not_found")
            return None
        if self.headers.get_all("Authorization") != ["Bearer " + TOKEN]:
            self.error(401, "test_token_required")
            return None
        scenario = self.server.scenarios.get(match[1]) if match[1] else self.server.default
        if scenario is None:
            self.error(404, "test_scenario_not_found")
        return scenario

    def do_GET(self):
        if urlsplit(self.path).path == "/__health":
            self.reply(200, {"ok": True})
            return
        scenario = self.endpoint("models")
        if scenario is not None:
            self.reply(200, {"models": scenario.data.get("models", [MODEL])})

    def do_POST(self):
        release = RELEASE.fullmatch(urlsplit(self.path).path)
        if release is not None:
            scenario = self.server.scenarios.get(release[1])
            if scenario is None:
                self.error(404, "test_scenario_not_found")
            else:
                scenario.gate(release[2]).set()
                self.reply(200, {"ok": True})
            return
        reset = RESET.fullmatch(urlsplit(self.path).path)
        if reset is not None:
            scenario = self.server.scenarios.get(reset[1])
            if scenario is None:
                self.error(404, "test_scenario_not_found")
            else:
                scenario.reset()
                self.reply(200, {"ok": True})
            return

        scenario = self.endpoint("responses")
        if scenario is None:
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if self.headers.get("Transfer-Encoding") or not 0 < length <= 2_000_000:
                raise ValueError
            payload = json.loads(self.rfile.read(length))
            items = payload.get("input") if isinstance(payload, dict) else None
            if not isinstance(items, list) or not all(
                isinstance(item, dict) and isinstance(item.get("type", ""), str) for item in items
            ):
                raise ValueError
        except (ValueError, TimeoutError):
            self.error(400, "test_invalid_request")
            return

        step = scenario.next_step(items)
        if "error" in step:
            error = step["error"]
            self.error(error["status"], error["code"], error.get("retry_after"))
        else:
            self.stream(step, scenario)

    def send_event(self, kind, **fields):
        frame = b"data: " + body_bytes({"type": kind, **fields}) + b"\n\n"
        self.wfile.write(f"{len(frame):X}\r\n".encode("ascii") + frame + b"\r\n")
        self.wfile.flush()

    def stream(self, step, scenario):
        self.close_connection = True
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.send_header("Connection", "close")
        chunks = step.get("chunks", [])
        # A call is returned only in the completed output, the same place Blot validates it.
        call = step.get("tool_call")
        output = [] if not chunks else [{
            "type": "message", "role": "assistant", "status": "completed",
            "content": [{"type": "output_text", "text": "".join(chunks)}],
        }]
        if call is not None:
            output.append(call)
        try:
            self.end_headers()
            response_id = step["response_id"]
            self.send_event("response.created", response={"id": response_id})
            for index, chunk in enumerate(chunks):
                time.sleep(step.get("delay_ms", 0) / 1000)
                self.send_event("response.output_text.delta", delta=chunk)
                if index == 0:
                    time.sleep(step.get("stall_ms", 0) / 1000)
                    if "gate" in step:
                        gate = scenario.gate(step["gate"])
                        deadline = time.monotonic() + 240
                        while not gate.wait(2):
                            if time.monotonic() >= deadline:
                                return
                            self.send_event("fixture.keepalive")
            if not chunks:
                time.sleep(step.get("stall_ms", 0) / 1000)
            if step.get("disconnect", False):
                return
            if call is not None:
                self.send_event("response.output_item.done", output_index=len(output) - 1, item=call)
            if "stream_error" in step:
                self.send_event("error", code=step["stream_error"])
            else:
                self.send_event(
                    "response.completed",
                    response={"id": response_id, "status": "completed", "output": output},
                )
            self.wfile.write(b"0\r\n\r\n")
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass


class Server(ThreadingHTTPServer):
    def __init__(self, host, port, scenarios_dir, default):
        self.scenarios = {
            path.stem: Scenario(path) for path in sorted(scenarios_dir.glob("*.json"))
            if re.fullmatch(r"[a-z0-9-]+", path.stem)
        }
        self.default = Scenario(default) if default else self.scenarios["streamed-answer"]
        super().__init__((host, port), Handler)

    def server_bind(self):
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address

    def get_request(self):
        connection, address = super().get_request()
        connection.settimeout(10)
        return connection, address

    def handle_error(self, request, client_address):
        # Never print request details, even on a client disconnect.
        pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1", choices=["127.0.0.1"])
    parser.add_argument("--port", default=0, type=int, choices=range(65536), metavar="0–65535")
    parser.add_argument("--scenarios-dir", type=Path, default=SCENARIOS)
    parser.add_argument("--scenario", type=Path, help="Override the default scenario at /v1")
    args = parser.parse_args()
    try:
        server = Server(args.host, args.port, args.scenarios_dir, args.scenario)
    except (OSError, ValueError, KeyError) as error:
        parser.exit(1, f"Cannot start test server: {error}\n")
    with server:
        print(f"http://{args.host}:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
