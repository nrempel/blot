"""Account-free wire checks for the local Responses fixture server."""
from contextlib import contextmanager
from concurrent.futures import ThreadPoolExecutor
import http.client
import json
from pathlib import Path
import runpy
import select
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit


SERVER = Path(__file__).resolve().parents[1] / "scripts" / "fake-responses.py"
TOKEN = "blot-test-server-token"


@contextmanager
def running_server(*args):
    with subprocess.Popen(
        [sys.executable, str(SERVER), *args],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    ) as process:
        try:
            if not select.select([process.stdout], [], [], 20)[0]:
                raise RuntimeError("Test server did not announce its URL")
            origin = urlsplit(process.stdout.readline().strip())
            if origin.hostname != "127.0.0.1" or not origin.port:
                raise RuntimeError("Test server did not bind to loopback")
            yield origin
        finally:
            if process.poll() is None:
                process.terminate()
            _, errors = process.communicate(timeout=5)
            if errors:
                raise RuntimeError(errors)


@contextmanager
def request(origin, method, path, payload=None, *, token=TOKEN):
    headers = {"Authorization": "Bearer " + token} if token is not None else {}
    if payload is not None:
        headers["Content-Type"] = "application/json"
    connection = http.client.HTTPConnection(origin.hostname, origin.port, timeout=5)
    try:
        connection.request(method, path, json.dumps(payload) if payload is not None else None, headers)
        with connection.getresponse() as response:
            yield response
    finally:
        connection.close()


def user(message):
    return {"role": "user", "content": message}


def responses(origin, name, *items):
    prefix = f"/s/{name}" if name else ""
    return request(origin, "POST", prefix + "/v1/responses", {
        "model": "gpt-test", "input": list(items), "stream": True, "store": False,
    })


def events(response):
    for line in response:
        if line.startswith(b"data:"):
            yield json.loads(line[5:])


def deltas(stream):
    return "".join(event["delta"] for event in stream if event["type"] == "response.output_text.delta")


class FakeResponsesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        server = running_server()
        cls.origin = server.__enter__()
        cls.addClassCleanup(server.__exit__, None, None, None)

    def reset(self, scenario):
        with request(self.origin, "POST", f"/s/{scenario}/__reset", token=None) as result:
            self.assertEqual((result.status, json.load(result)), (200, {"ok": True}))

    def assert_error(self, result, status, code):
        self.assertEqual(result.status, status)
        self.assertEqual(json.load(result), {"error": {"code": code}})

    def test_health_and_models(self):
        with request(self.origin, "GET", "/__health", token=None) as result:
            self.assertEqual((result.status, json.load(result)), (200, {"ok": True}))
        for path in ["/v1/models", "/s/clock-tool/v1/models"]:
            with request(self.origin, "GET", path) as result:
                self.assertEqual(result.status, 200)
                self.assertEqual(json.load(result), {"models": [{
                    "slug": "gpt-test", "display_name": "Test Model", "visibility": "list",
                }]})
        with request(self.origin, "GET", "/s/unknown/v1/models") as result:
            self.assert_error(result, 404, "test_scenario_not_found")

    def test_deltas_arrive_separately_and_complete(self):
        self.reset("streamed-answer")
        with responses(self.origin, "streamed-answer", user("Show a streamed answer")) as result:
            self.assertEqual(result.status, 200)
            self.assertEqual(result.getheader("Content-Type"), "text/event-stream")
            stream = events(result)
            created = next(stream)
            first = next(stream)
            self.assertEqual(next(stream)["type"], "fixture.keepalive")
            with request(self.origin, "POST", "/s/streamed-answer/__release/finish", token=None) as release:
                self.assertEqual(release.status, 200)
            started = time.monotonic()
            remaining = list(stream)
        self.assertGreater(time.monotonic() - started, 0.5)
        self.assertEqual(first["delta"], "A streamed ")
        self.assertEqual(deltas([first, *remaining]), "A streamed answer from the test server.")
        completed = remaining[-1]
        self.assertEqual(completed["type"], "response.completed")
        self.assertEqual(completed["response"]["id"], created["response"]["id"])
        self.assertEqual(completed["response"]["output"][0]["content"][0]["text"],
                         "A streamed answer from the test server.")

    def test_clock_requires_matching_nonempty_result(self):
        self.reset("clock-tool")
        prompt = user("Check the clock")
        with responses(self.origin, "clock-tool", prompt) as result:
            call = list(events(result))[-1]["response"]["output"][0]
        self.assertEqual(call, {
            "type": "function_call", "namespace": "blot", "name": "utc_now",
            "arguments": "{}", "call_id": "call_blot_clock",
        })
        output = {"type": "function_call_output", "call_id": "wrong", "output": "2030-01-01T00:00:00Z"}
        with responses(self.origin, "clock-tool", prompt, call, output) as result:
            self.assert_error(result, 400, "test_no_scenario_match")
        output["call_id"] = call["call_id"]
        with responses(self.origin, "clock-tool", prompt, call, output) as result:
            stream = list(events(result))
            self.assertEqual(deltas(stream), "The device clock returned a UTC reading.")
            self.assertEqual(stream[-1]["type"], "response.completed")

    def test_concurrent_worker_streams_are_independent(self):
        self.reset("two-workers")

        def first_delta(role):
            with responses(
                self.origin, "two-workers", {"role": "developer", "content": role},
                user("Compare the launch plan"),
            ) as result:
                self.assertEqual(result.status, 200)
                stream = events(result)
                return next(stream), next(stream)["delta"]

        with ThreadPoolExecutor(max_workers=2) as pool:
            main = pool.submit(first_delta, "Answer the user's question directly.")
            review = pool.submit(first_delta, "Independently check the request.")
            main_start, main_delta = main.result()
            review_start, review_delta = review.result()
        self.assertNotEqual(main_start["response"]["id"], review_start["response"]["id"])
        self.assertEqual((main_delta, review_delta), ("Main worker started. ", "Review worker started. "))

    def test_limit_then_recovery_and_reset(self):
        self.reset("usage-limit")
        prompt = user("Check plan allowance")
        with responses(self.origin, "usage-limit", prompt) as result:
            self.assert_error(result, 429, "subscription_sharing_usage_limit_exceeded")
        with request(self.origin, "GET", "/s/usage-limit/v1/models") as result:
            self.assertEqual(result.status, 200)
        with responses(self.origin, "usage-limit", prompt) as result:
            self.assertEqual(deltas(events(result)), "Plan allowance recovered.")
        with responses(self.origin, "usage-limit", prompt) as result:
            self.assert_error(result, 409, "test_scenario_exhausted")
        self.reset("usage-limit")
        with responses(self.origin, "usage-limit", prompt) as result:
            self.assert_error(result, 429, "subscription_sharing_usage_limit_exceeded")

    def test_revocation(self):
        self.reset("revocation")
        with responses(self.origin, "revocation", user("Check revoked access")) as result:
            self.assert_error(result, 401, "invalid_grant")

    def test_disconnect_then_reviewed_retry(self):
        self.reset("review-retry")
        prompt = user("Check retry behavior")
        with responses(self.origin, "review-retry", prompt) as result:
            with self.assertRaises(http.client.IncompleteRead) as dropped:
                result.read()
            stream = list(events(dropped.exception.partial.splitlines()))
            self.assertEqual([event["type"] for event in stream],
                             ["response.created", "response.output_text.delta"])
            self.assertEqual(deltas(stream), "Partial answer before disconnect.")
        continuation = {"role": "developer", "content": "The preceding assistant text is the saved ending of an interrupted answer."}
        for _ in range(2):
            with responses(self.origin, "review-retry", prompt, continuation) as result:
                self.assertEqual(result.status, 200)
                with self.assertRaises(http.client.IncompleteRead) as dropped:
                    result.read()
                self.assertEqual([event["type"] for event in events(dropped.exception.partial.splitlines())],
                                 ["response.created"])
        with responses(self.origin, "review-retry", prompt) as result:
            stream = list(events(result))
            self.assertEqual(deltas(stream), "The reviewed retry completed.")
            self.assertEqual(stream[-1]["type"], "response.completed")

    def test_rejects_missing_and_non_test_bearer(self):
        for token in [None, "fixture-that-is-not-the-test-token"]:
            with request(self.origin, "GET", "/v1/models", token=token) as result:
                self.assert_error(result, 401, "test_token_required")
            with request(self.origin, "POST", "/s/clock-tool/v1/responses", {}, token=token) as result:
                self.assert_error(result, 401, "test_token_required")

    def test_rejects_invalid_request_body(self):
        with request(self.origin, "POST", "/v1/responses", {"input": [None]}) as result:
            self.assert_error(result, 400, "test_invalid_request")

    def test_single_scenario_override_custom_call_and_errors(self):
        call = {"type": "custom_tool_call", "name": "fixture", "input": "hello", "call_id": "custom"}
        with tempfile.TemporaryDirectory() as folder:
            fixture = Path(folder) / "override.json"
            fixture.write_text(json.dumps({
                "models": [],
                "rules": [
                    {"has_tool_output": False, "steps": [{"tool_call": call}]},
                    {"has_tool_output": True, "tool_call_id": "custom", "steps": [
                        {"error": {"status": 500, "code": "server_error"}},
                        {"stream_error": "token_expired"},
                    ]},
                ],
            }), encoding="utf-8")
            with running_server("--scenarios-dir", folder, "--scenario", str(fixture)) as origin:
                with request(origin, "GET", "/v1/models") as result:
                    self.assertEqual(json.load(result), {"models": []})
                with responses(origin, None) as result:
                    stream = list(events(result))
                    self.assertEqual(stream[-2]["item"], call)
                    self.assertEqual(stream[-1]["response"]["output"], [call])
                output = {"type": "custom_tool_call_output", "call_id": "custom", "output": "fixture"}
                with responses(origin, None, call, output) as result:
                    self.assert_error(result, 500, "server_error")
                with responses(origin, None, call, output) as result:
                    self.assertEqual(list(events(result))[-1], {"type": "error", "code": "token_expired"})

    def test_refuses_a_non_loopback_bind(self):
        result = subprocess.run(
            [sys.executable, str(SERVER), "--host", "0.0.0.0"],
            capture_output=True, text=True, timeout=5,
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("invalid choice", result.stderr)

    def test_loopback_bind_needs_no_hostname_lookup(self):
        fixture = runpy.run_path(str(SERVER))
        with patch("socket.getfqdn", side_effect=AssertionError("Unexpected hostname lookup")):
            with fixture["Server"]("127.0.0.1", 0, fixture["SCENARIOS"], None) as server:
                self.assertEqual(server.server_name, "127.0.0.1")
                self.assertEqual(server.server_port, server.socket.getsockname()[1])


if __name__ == "__main__":
    unittest.main()
