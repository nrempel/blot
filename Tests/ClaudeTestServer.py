"""Verify the loopback Claude fixtures over HTTP. These are not live Anthropic checks."""

import json
import runpy
import threading
import unittest
from urllib.error import HTTPError
from urllib.request import Request, urlopen

fixture = runpy.run_path("scripts/claude-test-server.py")
MODEL = "claude-sonnet-4-6"


def events(raw):
    parsed = []
    for frame in raw.decode().split("\n\n"):
        if not frame or frame.startswith(":"):
            continue
        lines = frame.splitlines()
        name = lines[0].removeprefix("event: ")
        event = json.loads("\n".join(line.removeprefix("data: ") for line in lines[1:]))
        assert name == event["type"]
        parsed.append(event)
    return parsed


def message(text):
    return {"type": "user.message", "content": [{"type": "text", "text": text}]}


class ClaudeTestServer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = fixture["make_server"](0)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def call(self, method, path, body=None, expected=200, **headers):
        baseline = {"x-api-key": fixture["KEY"], "anthropic-version": "2023-06-01",
                    "anthropic-beta": "managed-agents-2026-04-01"}
        if path.startswith("/files"):
            baseline["anthropic-beta"] = "files-api-2025-04-14,managed-agents-2026-04-01"
        if isinstance(body, dict):
            body = json.dumps(body).encode()
            baseline["Content-Type"] = "application/json"
        baseline.update(headers)
        request = Request("http://127.0.0.1:%d/v1%s" % (self.server.server_port, path),
                          method=method, data=body, headers=baseline)
        try:
            response = urlopen(request, timeout=5)
        except HTTPError as error:
            response = error
        with response:
            self.assertEqual(response.code, expected, path)
            return response.headers, response.read()

    def record(self, *args, **kwargs):
        return json.loads(self.call(*args, **kwargs)[1])

    def chat(self, prompt):
        return {"stream": True, "model": MODEL, "max_tokens": 16,
                "messages": [{"role": "user", "content": prompt}]}

    def test_model_pagination_and_headers(self):
        for header, value, status in [("x-api-key", "wrong", 401), ("anthropic-version", "wrong", 400)]:
            failure = self.record("GET", "/models", expected=status, **{header: value})
            self.assertEqual(failure["type"], "error")
        headers, raw = self.call("GET", "/models?limit=1")
        first = json.loads(raw)
        self.assertEqual(headers["request-id"], "req_fixture")
        self.assertTrue(first["has_more"])
        self.assertEqual([model["id"] for model in first["data"]], [MODEL])
        second = self.record("GET", "/models?limit=1&after_id=" + first["last_id"])
        self.assertFalse(second["has_more"])
        self.assertEqual(second["first_id"], "claude-opus-4-6")
        empty = self.record("GET", "/models?limit=1&after_id=" + second["last_id"])
        self.assertEqual(empty, {"data": [], "first_id": None, "last_id": None, "has_more": False})
        self.call("GET", "/models?limit=0", expected=400)

    def test_chat_stream_and_tool_round_trip(self):
        headers, raw = self.call("POST", "/messages", self.chat("text"))
        self.assertEqual(headers.get_content_type(), "text/event-stream")
        rows = events(raw)
        self.assertEqual([row["delta"]["text"] for row in rows if row["type"] == "content_block_delta"],
                         ["Claude TEST ", "reply."])
        self.assertEqual(rows[-1]["type"], "message_stop")
        body = self.chat("tool")
        body["tools"] = [{"name": "fixture_lookup", "input_schema": {"type": "object"}}]
        rows = events(self.call("POST", "/messages", body)[1])
        call = next(row["content_block"] for row in rows if row["type"] == "content_block_start")
        call["input"] = json.loads(next(row["delta"]["partial_json"] for row in rows
                                        if row["type"] == "content_block_delta"))
        self.assertEqual(rows[-2]["delta"]["stop_reason"], "tool_use")
        result = {"type": "tool_result", "tool_use_id": "wrong", "content": "lookup result", "is_error": False}
        body["messages"] += [{"role": "assistant", "content": [call]}, {"role": "user", "content": [result]}]
        self.call("POST", "/messages", body, expected=400)
        result["tool_use_id"] = call["id"]
        rows = events(self.call("POST", "/messages", body)[1])
        self.assertEqual(rows[-2]["delta"]["stop_reason"], "end_turn")
        self.assertEqual(rows[3]["delta"]["text"], "lookup result")

    def test_chat_errors(self):
        for prompt, code, kind in [("auth", 401, "authentication_error"), ("billing", 402, "billing_error"),
                                   ("rate-limit", 429, "rate_limit_error"), ("overload", 529, "overloaded_error")]:
            with self.subTest(prompt=prompt):
                headers, raw = self.call("POST", "/messages", self.chat(prompt), expected=code)
                self.assertEqual(json.loads(raw)["error"]["type"], kind)
                if code == 429:
                    self.assertEqual(headers["retry-after"], "3")
        rows = events(self.call("POST", "/messages", self.chat("stream-error"))[1])
        self.assertEqual(rows[2]["delta"]["text"], "Claude TEST partial")
        self.assertEqual(rows[-1]["type"], "error")
        self.assertEqual(rows[-1]["error"]["type"], "overloaded_error")

    def test_managed_lifecycle(self):
        agent_body = {"name": "Test agent", "model": MODEL, "tools": [{"type": "agent_toolset_20260401"}]}
        self.call("POST", "/agents", agent_body, expected=400, **{"anthropic-beta": ""})
        agent = self.record("POST", "/agents", agent_body)
        environment = self.record("POST", "/environments", {"name": "Test sandbox", "config": {"type": "cloud"}})
        sandbox = "/environments/" + environment["id"]
        setup = {"agent": agent["id"], "environment_id": environment["id"], "initial_events": [message("start")],
                 "metadata": {"blot_request_id": "fixture"}}
        session = self.record("POST", "/sessions", setup)
        path = "/sessions/" + session["id"]

        def send(event, status=202):
            return self.call("POST", path + "/events", {"events": [event]}, expected=status)

        self.assertEqual(self.record("GET", path)["status"], "running")
        self.assertEqual(self.record("GET", "/sessions?limit=1")["data"][0]["metadata"], setup["metadata"])
        self.call("DELETE", path, expected=409)
        self.call("DELETE", sandbox, expected=409)
        send(message("steer"))
        send({"type": "user.interrupt"})
        self.assertEqual(self.record("GET", path)["status"], "idle")
        send(message("tools"))
        stream = events(self.call("GET", path + "/events/stream?beta=true")[1])
        self.assertIn("Claude TEST server: steer", [row["content"][0]["text"] for row in stream
                                                   if row["type"] == "agent.message"])
        self.assertIn("user.interrupt", [row["type"] for row in stream])
        self.assertEqual(stream[-1]["stop_reason"]["type"], "requires_action")
        tool = stream[-1]["stop_reason"]["event_ids"][0]
        send({"type": "user.tool_confirmation", "result": "allow", "tool_use_id": "wrong"}, 400)
        send({"type": "user.tool_confirmation", "result": "allow", "tool_use_id": tool})
        stream = events(self.call("GET", path + "/events/stream")[1])
        custom = stream[-2]
        self.assertEqual(custom["type"], "agent.custom_tool_use")
        send({"type": "user.custom_tool_result", "custom_tool_use_id": custom["id"],
              "content": [{"type": "text", "text": "fixture result"}], "is_error": False})
        page = self.record("GET", path + "/events?limit=2&order=asc")
        self.assertEqual(len(page["data"]), 2)
        rest = self.record("GET", path + "/events?page=" + page["next_page"])
        self.assertIsNone(rest["next_page"])
        self.assertEqual(rest["data"][-1]["stop_reason"]["type"], "end_turn")
        self.assertEqual(page["data"] + rest["data"], events(self.call("GET", path + "/events/stream")[1]))
        files = self.record("GET", "/files?scope_id=" + session["id"],
                            **{"anthropic-beta": "managed-agents-2026-04-01"})
        output = files["data"][0]
        self.assertTrue(output["downloadable"])
        self.assertEqual(self.call("GET", "/files/" + output["id"] + "/content")[1], b"Claude TEST output.\n")
        self.assertTrue(self.record("DELETE", path)["deleted"])
        self.call("GET", path, expected=404)
        self.call("GET", "/files/" + output["id"] + "/content", expected=404)

        archived = self.record("POST", "/sessions", setup | {"title": "archive-only", "initial_events": []})
        archived_path = "/sessions/" + archived["id"]
        self.call("DELETE", archived_path, expected=409)
        self.call("POST", archived_path + "/archive")
        self.assertTrue(self.record("DELETE", sandbox)["deleted"])
        self.call("DELETE", sandbox, expected=404)
        self.assertEqual(self.record("GET", archived_path)["id"], archived["id"])
        self.assertTrue(self.record("POST", "/agents/" + agent["id"] + "/archive")["archived"])

    def test_files(self):
        data = (b'--fixture\r\nContent-Disposition: form-data; name="file"; filename="notes.bin"\r\n'
                b'Content-Type: application/octet-stream\r\n\r\n\x00\xff\r\n--fixture--\r\n')
        uploaded = self.record("POST", "/files", data, **{"Content-Type": "multipart/form-data; boundary=fixture"})
        self.assertEqual(uploaded["filename"], "notes.bin")
        self.assertEqual(uploaded["mime_type"], "application/octet-stream")
        self.assertEqual(uploaded["size_bytes"], 2)
        self.assertFalse(uploaded["downloadable"])
        self.call("GET", "/files/" + uploaded["id"] + "/content", expected=400)
        headers, body = self.call("GET", "/files/file_fixture_output/content")
        self.assertEqual(headers.get_content_type(), "text/plain")
        self.assertEqual(body, b"Claude TEST output.\n")
        self.call("GET", "/files/unknown/content", expected=404)


if __name__ == "__main__":
    unittest.main()
