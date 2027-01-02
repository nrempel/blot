"""Loopback-only fictional Grok fixtures; never a real xAI or Grok Build backend."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from urllib.parse import parse_qs, urlsplit

CHAT_KEY = "xai-fictional"
BUILD_KEY = "crsr_" + "0" * 64
MODEL = "grok-fictional"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def reply(self, status, value, content_type="application/json"):
        body = json.dumps(value).encode() if content_type == "application/json" else value.encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self.route()

    def do_POST(self):
        size = int(self.headers.get("Content-Length", 0))
        try:
            self.route(json.loads(self.rfile.read(size)) if size else {})
        except (KeyError, TypeError, ValueError):
            self.reply(400, {})

    def route(self, body=None):
        url = urlsplit(self.path)
        _, service, version, *parts = url.path.split("/")
        key = self.headers.get("Authorization")
        if version != "v1" or service not in ("chat", "build"):
            return self.reply(404, {})
        required = CHAT_KEY if service == "chat" else BUILD_KEY
        if key != "Bearer " + required:
            return self.reply(401, {})
        if service == "chat":
            return self.chat(parts, body)
        return self.build(parts, parse_qs(url.query), body)

    def chat(self, parts, body):
        if body is None:
            if parts == ["api-key"]:
                return self.reply(200, dict(api_key_blocked=False, api_key_disabled=False, team_blocked=False))
            if parts == ["language-models"]:
                return self.reply(200, {"models": [{"id": MODEL}]})
        if parts != ["chat", "completions"] or not body:
            return self.reply(404, {})
        if body["model"] != MODEL or body["stream"] is not True or body["stream_options"] != {"include_usage": True}:
            return self.reply(400, {})
        message = body["messages"][-1]
        content = message["content"]
        if content in ("402", "403", "429", "500"):
            return self.reply(int(content), {"error": {"message": "untrusted detail"}})
        if content == "empty":
            chunks = [self.choice({}, "stop"), "[DONE]"]
        elif content == "interrupted":
            chunks = [self.choice({"content": "Partial"})]
        elif content == "connector":
            if any(tool["function"]["name"] == "fixture_read" for tool in body.get("tools", [])):
                name = "fixture_read"
            else:
                name = "unoffered"
            chunks = [
                self.choice({"tool_calls": [{"index": 0, "id": "connector_one", "type": "function",
                            "function": {"name": name, "arguments": "{}"}}]}, "tool_calls"),
                "[DONE]",
            ]
        elif content in ("tool", "unoffered"):
            if body["parallel_tool_calls"] is not False or not any(
                tool["function"]["name"] == "open_page" for tool in body["tools"]
            ):
                return self.reply(400, {})
            chunks = [
                self.choice({"tool_calls": [{"index": 0, "id": "call_", "type": "function",
                            "function": {"name": "open_" if content == "tool" else "other_", "arguments": '{"u'}}]}),
                self.choice({"tool_calls": [{"index": 0, "id": "one",
                            "function": {"name": "page", "arguments": 'rl":"https://example.com"}'}}]}, "tool_calls"),
                "[DONE]",
            ]
        else:
            if message["role"] == "tool":
                call = body["messages"][-2]["tool_calls"][0]
                if message["tool_call_id"] != call["id"] or content != "Fictional tool output":
                    return self.reply(400, {})
            chunks = [self.choice({"content": "Fixture "}), self.choice({"content": "answer"}, "stop"),
                      {"choices": [], "usage": {"cost_in_usd_ticks": 25000000}}, "[DONE]"]
        data = "".join("data: " + (chunk if isinstance(chunk, str) else json.dumps(chunk)) + "\n\n" for chunk in chunks)
        return self.reply(200, data, "text/event-stream")

    @staticmethod
    def choice(delta, finish=None):
        return {"choices": [{"index": 0, "delta": delta, "finish_reason": finish}]}

    def build(self, parts, query, body):
        if parts == ["me"] and body is None:
            return self.reply(200, {"apiKeyName": "Fixture only", "userId": 42})
        if parts == ["models"] and body is None:
            return self.reply(200, {"items": [{"id": MODEL, "displayName": "Fixture Grok"},
                                             {"id": "other-fictional", "displayName": "Fixture third party"}]})
        if parts == ["automations"] and body is None and query == {"scope": ["personal"]}:
            return self.reply(200, {"items": []})
        agents = self.server.agents
        if parts == ["agents"] and body is not None:
            agent_id = body["agentId"]
            if agent_id in agents:
                return self.reply(409, {})
            if "repos" in body or body["model"]["id"] != MODEL or body["autoCreatePR"] is not False:
                return self.reply(400, {})
            if body["prompt"]["text"] == "Named environment":
                if body["env"] != {"type": "cloud", "name": "fixture-cloud"} or body["mcpServers"] != [
                    {"name": "fixture", "type": "http", "url": "https://example.com/mcp"}
                ]:
                    return self.reply(400, {})
            elif "env" in body or "mcpServers" in body:
                return self.reply(400, {})
            first = self.run(agent_id, 1, "FINISHED", result="Fictional result", durationMs=200)
            agent = {"id": agent_id, "name": "Fictional agent", "status": "ACTIVE", "latestRunId": first["id"]}
            agents[agent_id] = (agent, [first])
            return self.reply(200, {"agent": agent, "run": first})
        if len(parts) < 2 or parts[0] != "agents" or parts[1] not in agents:
            return self.reply(404, {})
        agent_id = parts[1]
        agent, runs = agents[agent_id]
        rest = parts[2:]
        if rest == [] and body is None:
            return self.reply(200, agent)
        if rest == ["runs"] and body is None:
            return self.reply(200, {"items": runs})
        if rest == ["runs"] and body is not None:
            run = self.run(agent_id, len(runs) + 1, "RUNNING")
            agent["latestRunId"] = run["id"]
            runs.append(run)
            return self.reply(200, {"run": run})
        if rest == ["artifacts"] and body is None:
            return self.reply(200, {"items": [{"path": "artifacts/fixture.txt", "sizeBytes": len(b"Fictional artifact")}]})
        if rest == ["artifacts", "download"] and body is None:
            if query.get("path") == ["artifacts/fixture.txt"]:
                return self.reply(200, {"url": "https://cloud-agent-artifacts.s3.us-east-1.amazonaws.com/fixture"})
            return self.reply(200, {"url": "https://example.com/fixture?token=fictional"})
        if rest == ["usage"] and body is None and "runId" in query:
            return self.reply(200, {"runs": [{"id": query["runId"][0], "usage": {"totalTokens": 12}}]})
        if len(rest) >= 2 and rest[0] == "runs":
            for run in runs:
                if rest[1] != run["id"]:
                    continue
                if len(rest) == 2 and body is None:
                    return self.reply(200, run)
                if rest[2:] == ["cancel"] and body == {}:
                    if run["status"] != "RUNNING":
                        return self.reply(409, {})
                    run["status"] = "CANCELLED"
                    return self.reply(200, {"id": run["id"]})
        self.reply(404, {})

    @staticmethod
    def run(agent_id, number, status, **fields):
        return dict(id=f"run-{number}", agentId=agent_id, status=status, **fields)


def listener(port=0):
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.agents = {}
    return server


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=0)
    with listener(parser.parse_args().port) as server:
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        server.serve_forever()
