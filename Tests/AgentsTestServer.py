"""The local Agents API stand-in keeps the shapes one live probe showed. It is not OpenAI."""
import json
import runpy
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

server = runpy.run_path("scripts/agents-test-server.py")
server["LAG"].update(approval=0.3, work=0.3, cancel=0.3, stream=0.4)
listener = ThreadingHTTPServer(("127.0.0.1", 0), server["Handler"])
threading.Thread(target=listener.serve_forever, daemon=True).start()
root = "http://127.0.0.1:%d/v1/agents/sessions" % listener.server_port


def call(method, path="", body=None, key="same-key"):
    headers = {"Authorization": "Bearer sk-made-up", "OpenAI-Beta": "agents=v1", "Idempotency-Key": key}
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(root + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def wait(path, wanted):
    import time
    for _ in range(100):
        if wanted(json.loads(call("GET", path)[1])):
            return
        time.sleep(0.05)
    raise AssertionError("timed out waiting on " + path)


# The same Idempotency-Key makes two sessions, and the list filters on metadata.
first = json.loads(call("POST", body={"metadata": {"request_id": "one"}})[1])
second = json.loads(call("POST", body={"metadata": {"request_id": "one"}})[1])
other = json.loads(call("POST", body={"metadata": {"request_id": "two"}})[1])
assert len({first["id"], second["id"], other["id"]}) == 3
assert first["spend_control"] == {"limit": 500, "consumed": None}
listed = json.loads(call("GET", "?metadata%5Brequest_id%5D=one")[1])["data"]
assert sorted(row["id"] for row in listed) == sorted([first["id"], second["id"]])
assert len(json.loads(call("GET", "?limit=1&metadata%5Brequest_id%5D=none")[1])["data"]) == 0

# An approval answers an empty 202 and the old request is still listed for a moment.
path = "/" + first["id"]
approve = {"events": [{"type": "agent.session.input.computer_use_approval_request_result",
                       "request_id": "req_test1", "response": {"decision": "approve"}}]}
assert call("POST", path + "/events", approve) == (202, b"")
assert json.loads(call("GET", path)[1])["status"] == "requires_action"
wait(path, lambda row: row["status"] == "in_progress" and not row["required_actions"])

# Cancel answers an empty 202 first; the turn is cancelled later, and delete conflicts until then.
assert call("POST", path + "/events", {"events": [{"type": "agent.session.input.cancel"}]}) == (202, b"")
assert json.loads(call("GET", path)[1])["status"] == "in_progress"
assert json.loads(call("GET", path + "/turns")[1])["data"][0]["status"] == "in_progress"
assert call("DELETE", path)[0] == 409
wait(path + "/turns", lambda page: page["data"][0]["status"] == "cancelled")
assert json.loads(call("DELETE", path)[1]) == {
    "id": first["id"], "object": "agent.session.deleted", "deleted": True}
code, body = call("GET", path)
assert code == 404 and json.loads(body)["error"]["code"] == "not_found_error"
assert len(json.loads(call("GET", "?metadata%5Brequest_id%5D=one")[1])["data"]) == 1

# The event stream is held open and carries heartbeats only.
code, body = call("GET", "/" + second["id"] + "/events")
assert code == 200 and body and all(line in ("", ": heartbeat") for line in body.decode().split("\n"))
listener.shutdown()
print("Agents API test server keeps live shapes: no key dedupe, metadata filter, late cancel and a silent stream")
