import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum ClaudeManagedAgentsChecks {
    private actor Wire: AgentsTransport {
        var requests: [URLRequest] = []
        var responses: [AgentsResponse] = []
        var stream: [String] = []
        var events: [ClaudeManagedEvent] = []

        func reply(_ json: String = "", status: Int = 200) {
            responses.append(AgentsResponse(status: status, body: Data(json.utf8)))
        }

        func setStream(_ lines: [String]) { stream = lines }
        func record(_ event: ClaudeManagedEvent) { events.append(event) }

        func send(_ request: URLRequest) async throws -> AgentsResponse {
            requests.append(request)
            return responses.removeFirst()
        }

        func lines(_ request: URLRequest) async throws -> (
            status: Int, lines: AsyncThrowingStream<String, Error>
        ) {
            requests.append(request)
            let stream = self.stream
            return (
                200,
                AsyncThrowingStream { continuation in
                    for line in stream { continuation.yield(line) }
                    continuation.finish()
                }
            )
        }
    }

    private static let key = "sk-ant-blot-fixture-key"
    private static let session = #"{"id":"sesn_fixture","environment_id":"env_fixture","status":"idle"}"#
    private static let running = #"{"id":"sesn_fixture","environment_id":"env_fixture","status":"running"}"#
    private static let message =
        #"{"type":"agent.message","id":"evt_message","content":[{"type":"text","text":"Ready."}]}"#
    private static let ready =
        #"{"type":"session.status_idle","id":"evt_ready","stop_reason":{"type":"end_turn"}}"#

    static func run() async throws {
        try await requests()
        try await eventsAndReceipt()
        try await cleanup()
        print(
            "Claude Managed Agents fixture checks passed: requests, files, event paging and streaming, receipts and cleanup"
        )
    }

    private static func requests() async throws {
        let wire = Wire()
        let client = ClaudeManagedAgentsClient(
            configuration: .init(spendLimitCents: 250), key: key, transport: wire)
        await wire.reply(#"{"id":"agent_fixture","name":"Blot"}"#)
        let server = ClaudeManagedMCPServer(
            name: "docs", url: URL(string: "https://example.com/mcp")!, allowedTools: ["list_docs"])
        let tool = ClaudeToolDefinition(
            name: "current_time", description: "Read a clock", inputSchema: Data(#"{"type":"object"}"#.utf8))
        let agent = try await client.createAgent(
            name: "Blot", webSearch: true, mcpServers: [server], customTools: [tool])
        assert(agent.id == "agent_fixture")
        await wire.reply(#"{"id":"env_fixture"}"#)
        let environment = try await client.createEnvironment(name: "Sandbox")
        assert(environment.id == "env_fixture")
        await wire.reply(session)
        _ = try await client.createSession(
            agentId: agent.id, environmentId: environment.id, title: "Read docs", vaultIds: ["vault_fixture"],
            resources: [.file(id: "file_fixture")], initialMessage: "Read the docs.")
        await wire.reply()
        try await client.sendMessage(sessionId: "sesn_fixture", text: "Only include current results.")
        await wire.reply()
        try await client.sendToolConfirmation(
            sessionId: "sesn_fixture", toolUseId: "evt_tool", approved: false)
        await wire.reply()
        try await client.sendCustomToolResult(
            sessionId: "sesn_fixture", toolUseId: "evt_tool", content: "No result", isError: true)
        await wire.reply(
            #"{"id":"file_fixture","filename":"notes.txt","mime_type":"text/plain","size_bytes":4,"downloadable":false}"#
        )
        let uploaded = try await client.uploadFile(
            filename: "notes.txt", mimeType: "text/plain", data: Data("note".utf8))
        assert(uploaded.computerFile.name == "notes.txt")
        await wire.reply("note")
        let data = try await client.downloadFile(id: "file_generated")
        assert(data == Data("note".utf8))
        do {
            _ = try await client.uploadFile(filename: "notes\r\n.txt", mimeType: "text/plain", data: Data())
            assertionFailure("Unsafe filename accepted")
        } catch ClaudeManagedAgentsError.invalidConfiguration {}
        do {
            _ = try await client.getSession(id: "../sessions")
            assertionFailure("Unsafe path accepted")
        } catch ClaudeManagedAgentsError.invalidConfiguration {}

        let sent = await wire.requests
        assert(
            sent.map { $0.url!.path } == [
                "/v1/agents", "/v1/environments", "/v1/sessions", "/v1/sessions/sesn_fixture/events",
                "/v1/sessions/sesn_fixture/events", "/v1/sessions/sesn_fixture/events",
                "/v1/files", "/v1/files/file_generated/content",
            ])
        assert(sent.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == key })
        assert(sent.allSatisfy { $0.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01" })
        assert(
            sent.prefix(6).allSatisfy {
                $0.value(forHTTPHeaderField: "anthropic-beta") == "managed-agents-2026-04-01"
            })
        assert(
            sent.suffix(2).allSatisfy {
                $0.value(forHTTPHeaderField: "anthropic-beta")
                    == "files-api-2025-04-14,managed-agents-2026-04-01"
            })
        let agentBody = try body(sent[0])
        let tools = agentBody["tools"] as! [[String: Any]]
        assert(
            tools.compactMap { $0["type"] as? String } == ["agent_toolset_20260401", "mcp_toolset", "custom"])
        let switches = tools[0]["configs"] as! [[String: Any]]
        assert(switches.first { $0["name"] as? String == "web_search" }?["enabled"] as? Bool == true)
        assert(switches.first { $0["name"] as? String == "bash" }?["enabled"] as? Bool == false)
        let payload = try body(sent[2])
        let cost = (payload["budget"] as? [String: Any])?["max_list_cost"] as? [String: String]
        assert(cost == ["amount": "250", "currency": "USD"])
        let initial = payload["initial_events"] as? [[String: Any]]
        assert(initial?.first?["type"] as? String == "user.message")
        let confirmation = try body(sent[4])["events"] as? [[String: String]]
        assert(confirmation?.first?["result"] == "deny")
        let result = try body(sent[5])["events"] as? [[String: Any]]
        assert(result?.first?["custom_tool_use_id"] as? String == "evt_tool")
        assert(result?.first?["is_error"] as? Bool == true)
        assert(String(decoding: sent[6].httpBody!, as: UTF8.self).contains("filename=\"notes.txt\""))
    }

    private static func eventsAndReceipt() async throws {
        let wire = Wire()
        let client = ClaudeManagedAgentsClient(key: key, transport: wire)
        await wire.reply(session)
        let remote = try await client.getSession(id: "sesn_fixture")
        await wire.reply(#"{"data":[],"next_page":"fixture+cursor"}"#)
        await wire.reply(#"{"data":["# + message + "," + ready + "]}")
        let history = try await client.listEvents(sessionId: remote.id)
        let sent = await wire.requests
        assert(sent.last?.url?.absoluteString.contains("page=fixture%2Bcursor") == true)
        await wire.setStream([
            ": keepalive", "event: agent.message", "data: " + message, "", "data: " + ready, "",
        ])
        try await client.streamEvents(sessionId: remote.id) { event in await wire.record(event) }
        let events = await wire.events
        assert(events == history)
        let id = UUID()
        let channel = UUID()
        let file = ComputerFile(id: "file_fixture", path: "notes.txt", bytes: 4)
        let task = ClaudeHostedRun.toComputerTask(
            id: id, channel: channel, prompt: "Read notes", session: remote, events: events, files: [file])
        assert(task.id == id && task.hostedSource?.channel == channel && !task.environment.browses)
        assert(task.sourceLabel == "Claude · billed to your Claude account")
        assert(task.state == .ready && task.hasFinalAnswer && task.answer == "Ready.")
        let receipt = ClaudeHostedRun.receipt(for: task, session: remote, events: events)
        assert(receipt.files == [file] && receipt.summary == "Ready." && receipt.status == "idle")
        assert(!receipt.capabilities.supportsBrowserClicks && receipt.retentionNote.contains("HIPAA"))
        let decoded = try JSONDecoder().decode(ClaudeHostedReceipt.self, from: JSONEncoder().encode(receipt))
        assert(decoded == receipt)

        await wire.setStream(["data: {\"type\":\"session.status_running\"}", ""])
        do {
            try await client.streamEvents(sessionId: remote.id) { _ in }
            assertionFailure("Unconfirmed running stream succeeded")
        } catch ClaudeManagedAgentsError.streamInterrupted {}
    }

    private static func cleanup() async throws {
        let wire = Wire()
        let client = ClaudeManagedAgentsClient(key: key, transport: wire, cleanupWait: {})
        await wire.reply(running)
        await wire.reply()
        await wire.reply(session)
        await wire.reply(status: 409)
        await wire.reply()
        await wire.reply()
        let result = try await client.cleanup(sessionId: "sesn_fixture", environmentId: "env_fixture")
        assert(result.session == .archived && result.environment == .deleted)
        let sent = await wire.requests
        assert(sent.map { $0.httpMethod } == ["GET", "POST", "GET", "DELETE", "POST", "DELETE"])
        let interrupt = try body(sent[1])["events"] as? [[String: String]]
        assert(interrupt == [["type": "user.interrupt"]])
        assert(sent[4].url?.path == "/v1/sessions/sesn_fixture/archive")
        assert(sent[5].url?.path == "/v1/environments/env_fixture")

        await wire.reply(status: 404)
        let missing = try await client.cleanup(sessionId: "sesn_fixture")
        assert(missing.session == .alreadyMissing && missing.environment == nil)
    }

    private static func body(_ request: URLRequest) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    }
}
