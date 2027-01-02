import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum ClaudeChatChecks {
    private static let key = "sk-ant-blot-fixture-key"
    private static let model = "claude-sonnet-4-6"
    private static let endpoint = URL(string: "http://127.0.0.1:8766/v1")!
    private static let messages = [ClaudeMessage(role: .user, text: "Fixture prompt")]
    private static let tool = ClaudeToolDefinition(
        name: "fixture_lookup", description: "Fixture lookup", inputSchema: Data(#"{"type":"object"}"#.utf8))

    private actor Wire: ClaudeStreamingTransport {
        struct Reply: Sendable {
            var status = 200
            var headers = ["request-id": "req_fixture"]
            let lines: [String]
        }

        private var replies: [Reply]
        private(set) var requests: [URLRequest] = []
        private(set) var deltas: [String] = []
        private(set) var calls: [ClaudeToolCall] = []

        init(_ replies: [Reply] = []) { self.replies = replies }

        func text(_ delta: String) { deltas.append(delta) }

        func execute(_ call: ClaudeToolCall) -> ClaudeToolResult {
            calls.append(call)
            return ClaudeToolResult(content: "Fixture result")
        }

        private func take(_ request: URLRequest) throws -> Reply {
            requests.append(request)
            guard !replies.isEmpty else { throw URLError(.badServerResponse) }
            return replies.removeFirst()
        }

        func send(_ request: URLRequest) async throws -> AgentsResponse {
            let reply = try take(request)
            return AgentsResponse(
                status: reply.status, headers: reply.headers,
                body: Data(reply.lines.joined(separator: "\n").utf8))
        }

        func open(_ request: URLRequest) async throws -> (
            status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
        ) {
            let reply = try take(request)
            return (
                reply.status, reply.headers,
                AsyncThrowingStream { stream in
                    for line in reply.lines { stream.yield(line) }
                    stream.finish()
                }
            )
        }
    }

    static func run() async throws {
        try await models()
        try await stream()
        try await tools()
        try await errors()
        try await sharedProvider()
        print(
            "Claude chat fixture checks passed: shared route, key, models, SSE, tools, recovery and no fallback"
        )
    }

    @MainActor private static func sharedProvider() async throws {
        let clock = start() + toolBlock("utc_now", input: "{}") + end("tool_use")
        let wire = Wire([.init(lines: clock), .init(lines: start() + text() + end())])
        let provider: any ChatProvider = client(wire)
        assert(provider.route.providerID == "claude" && provider.route.accountType == .apiKey)
        assert(provider.route.payerLabel == "your Claude account")
        assert(provider.route.capabilities == [.chat, .functionTools, .mcp])
        let request = ProviderChatRequest(
            model: model, input: [["role": "user", "content": "What time is it?"]], preference: "Brief")
        var updates: [String] = []
        var clockCalls = 0
        let tools = ProviderChatTools(perform: { call, _ in
            assert(call.isClock)
            clockCalls += 1
            return nil
        })
        try await provider.stream(
            request, tools: tools, started: { updates.append("start") }, deliver: { updates.append($0) })
        assert(updates == ["start", "Hel", "lo"] && clockCalls == 1)
        let requests = try await messageBodies(wire, count: 2)
        assert((requests[0]["system"] as? String)?.contains("Brief") == true)

        let refused = Wire([.init(status: 401, lines: [])])
        let failing: any ChatProvider = client(refused)
        do {
            try await failing.stream(
                request, tools: tools, started: { assertionFailure("Started a denied request") },
                deliver: { _ in assertionFailure("Delivered from a denied request") })
            assertionFailure("Accepted a rejected key")
        } catch let problem as Problem {
            assert(problem.recovery == .pause(.access))
        }
        _ = try await messageBodies(refused, count: 1)
    }

    private static func client(_ wire: Wire, key: String = key) -> ClaudeChatClient {
        ClaudeChatClient(key: key, endpoint: endpoint, transport: wire)
    }

    private static func route(_ request: URLRequest, path: String, method: String) {
        assert(request.url?.host == endpoint.host && request.url?.port == endpoint.port)
        assert(request.url?.path == "/v1/" + path && request.httpMethod == method)
        assert(request.value(forHTTPHeaderField: "x-api-key") == key)
        assert(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        assert(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    private static func models() async throws {
        for valid in [
            key, "sk-ant-" + String(repeating: "a", count: 13),
            "sk-ant-" + String(repeating: "_", count: 393),
        ] {
            assert(ClaudeConfiguration.plausibleKey(valid))
        }
        let refused = Wire()
        for invalid in [
            "", "sk-proj-not-a-claude-key", "sk-ant-short", key + "é", key + " ", key + "\n",
            "sk-ant-" + String(repeating: "a", count: 394),
        ] {
            assert(!ClaudeConfiguration.plausibleKey(invalid))
            do {
                _ = try await client(refused, key: invalid).validateKey()
                assertionFailure("Invalid key accepted")
            } catch ClaudeChatError.invalidKeyFormat {}
        }
        let refusedRequests = await refused.requests
        assert(refusedRequests.isEmpty)

        let first =
            #"{"data":[{"id":"claude-sonnet-4-6","display_name":"Sonnet"}],"has_more":true,"last_id":"claude-sonnet-4-6"}"#
        let second =
            #"{"data":[{"id":"claude-opus-4-6","display_name":"Opus"}],"has_more":false,"last_id":"claude-opus-4-6"}"#
        let empty = #"{"data":[],"has_more":false,"last_id":null}"#
        let wire = Wire([
            .init(lines: [first]), .init(lines: [first]), .init(lines: [second]), .init(lines: [empty]),
        ])
        let start = Date()
        let identity = try await client(wire).validateKey()
        assert(identity.availableModelCount == 1 && identity.requestId == "req_fixture")
        assert((start...Date()).contains(identity.checked))
        let catalog = try await client(wire).listModels(limit: 1)
        assert(catalog.map(\.slug) == [model, "claude-opus-4-6"])
        assert(
            catalog.map(\.displayName) == ["Sonnet", "Opus"] && catalog.allSatisfy { $0.visibility == "list" }
        )
        let emptyCatalog = try await client(wire).listModels()
        assert(emptyCatalog.isEmpty)
        let requests = await wire.requests
        assert(
            requests.map { $0.url?.query } == [
                "limit=1", "limit=1", "limit=1&after_id=claude-sonnet-4-6", "limit=100",
            ])
        for request in requests { route(request, path: "models", method: "GET") }
    }

    private static func frame(_ kind: String, _ fields: String = "") -> [String] {
        ["event: " + kind, "data: {\"type\":\"" + kind + "\"" + fields + "}", ""]
    }

    private static func start() -> [String] {
        frame("message_start", #","message":{"usage":{"input_tokens":5,"output_tokens":0}}"#)
    }

    private static func end(_ reason: String = "end_turn") -> [String] {
        frame("message_delta", #","delta":{"stop_reason":"\#(reason)"},"usage":{"output_tokens":2}"#)
            + frame("message_stop")
    }

    private static func text() -> [String] {
        frame("content_block_start", #","index":0,"content_block":{"type":"text","text":""}"#)
            + frame("content_block_delta", #","index":0,"delta":{"type":"text_delta","text":"Hel"}"#)
            + frame("ping")
            + frame("content_block_delta", #","index":0,"delta":{"type":"text_delta","text":"lo"}"#)
            + frame("content_block_stop", #","index":0"#)
    }

    private static func stream() async throws {
        let wire = Wire([.init(lines: start() + text() + end())])
        let reply = try await client(wire).streamMessage(
            model: model, messages: messages, system: "Fixture system", maxTokens: 23,
            onTextDelta: { await wire.text($0) })
        let deltas = await wire.deltas
        assert(deltas == ["Hel", "lo"])
        assert(reply.text == "Hello" && reply.stopReason == "end_turn" && reply.requestId == "req_fixture")
        assert(reply.usage.inputTokens == 5 && reply.usage.outputTokens == 2 && reply.toolCalls.isEmpty)
        let bodies = try await messageBodies(wire, count: 1)
        assert(bodies[0]["system"] as? String == "Fixture system" && bodies[0]["max_tokens"] as? Int == 23)
        assert(
            (bodies[0]["messages"] as? [[String: String]]) == [["role": "user", "content": messages[0].text]])
    }

    private static func toolBlock(_ name: String = tool.name, index: Int = 0, input: String? = nil)
        -> [String]
    {
        if let input {
            return frame(
                "content_block_start",
                #","index":\#(index),"content_block":{"type":"tool_use","id":"toolu_fixture","name":"\#(name)","input":\#(input)}"#
            )
                + frame("content_block_stop", #","index":\#(index)"#)
        }
        return frame(
            "content_block_start",
            #","index":\#(index),"content_block":{"type":"tool_use","id":"toolu_fixture","name":"\#(name)","input":{}}"#
        )
            + frame(
                "content_block_delta",
                #","index":\#(index),"delta":{"type":"input_json_delta","partial_json":"{\"input\":"}"#)
            + frame(
                "content_block_delta",
                #","index":\#(index),"delta":{"type":"input_json_delta","partial_json":"\"fixture\"}"}"#)
            + frame("content_block_stop", #","index":\#(index)"#)
    }

    private static func tools() async throws {
        let turn = start() + toolBlock() + end("tool_use")
        let wire = Wire([.init(lines: turn), .init(lines: start() + text() + end())])
        let reply = try await withTools(wire)
        let calls = await wire.calls
        assert(calls.count == 1 && reply.toolCalls == calls && reply.text == "Hello")
        assert(
            calls[0].id == "toolu_fixture" && calls[0].name == tool.name && calls[0].customInput == "fixture")
        assert(reply.usage.inputTokens == 10 && reply.usage.outputTokens == 4)

        let bodies = try await messageBodies(wire, count: 2)
        let definitions = bodies[0]["tools"] as? [[String: Any]]
        assert(definitions?.first?["name"] as? String == tool.name)
        assert((definitions?.first?["input_schema"] as? [String: String]) == ["type": "object"])
        let history = bodies[1]["messages"] as? [[String: Any]]
        assert(history?.compactMap { $0["role"] as? String } == ["user", "assistant", "user"])
        let replayed = (history?[1]["content"] as? [[String: Any]])?.first
        assert(replayed?["type"] as? String == "tool_use" && replayed?["id"] as? String == calls[0].id)
        assert(replayed?["input"] as? [String: String] == ["input": "fixture"])
        let result = (history?[2]["content"] as? [[String: Any]])?.first
        assert(
            result?["type"] as? String == "tool_result" && result?["tool_use_id"] as? String == calls[0].id)
        assert(result?["content"] as? String == "Fixture result" && result?["is_error"] as? Bool == false)

        let unoffered = start() + toolBlock("not_offered") + end("tool_use")
        let duplicate = start() + toolBlock() + toolBlock(index: 1) + end("tool_use")
        for (replies, requestCount, callCount) in [
            ([unoffered], 1, 0), ([duplicate], 1, 0), ([turn, turn], 2, 1),
        ] {
            let rejected = Wire(replies.map { Wire.Reply(lines: $0) })
            do {
                _ = try await withTools(rejected)
                assertionFailure("Unexpected tool execution")
            } catch ClaudeChatError.streamInterrupted("req_fixture") {}
            let recorded = await rejected.calls
            assert(recorded.count == callCount)
            _ = try await messageBodies(rejected, count: requestCount)
        }
    }

    private static func withTools(_ wire: Wire) async throws -> ClaudeMessageResult {
        try await client(wire).streamMessage(
            model: model, messages: messages, tools: [tool],
            onTextDelta: { await wire.text($0) }, onToolCall: { await wire.execute($0) })
    }

    private static func messageBodies(_ wire: Wire, count: Int) async throws -> [[String: Any]] {
        let requests = await wire.requests
        assert(requests.count == count, "Unexpected extra request or fallback")
        return try requests.map { request in
            route(request, path: "messages", method: "POST")
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            assert(body["model"] as? String == model && body["stream"] as? Bool == true)
            return body
        }
    }

    private static func errors() async throws {
        let cases: [(Int, String, String, ClaudeChatError, Problem.Recovery)] = [
            (401, "authentication_error", "", .authentication, .pause(.access)),
            (402, "billing_error", "", .billing, .pause(.limit)),
            (403, "permission_error", "", .permission, .pause(.access)),
            (429, "rate_limit_error", "", .rateLimit(retryAfter: 3, isSpendCap: false), .pause(.limit)),
            (
                429, "rate_limit_error", #","details":{"error_code":"enforced_spend_limit_reached"}"#,
                .rateLimit(retryAfter: 3, isSpendCap: true), .pause(.limit)
            ),
            (529, "overloaded_error", "", .overloaded, .pause(.unavailable)),
            (500, "api_error", "", .server(500, "req_fixture"), .pause(.unavailable)),
            (504, "timeout_error", "", .server(504, "req_fixture"), .pause(.unavailable)),
            (200, "overloaded_error", "", .overloaded, .pause(.unavailable)),
            (200, "unknown_error", "", .streamInterrupted("req_fixture"), .interrupted),
        ]
        for (status, kind, details, expected, recovery) in cases {
            let fields = #","error":{"type":"\#(kind)","message":"Fixture error"\#(details)}"#
            let lines =
                status == 200
                ? start() + text() + frame("error", fields) : ["{\"type\":\"error\"" + fields + "}"]
            let wire = Wire([
                .init(
                    status: status, headers: ["Request-Id": "req_fixture", "Retry-After": "3"], lines: lines)
            ])
            let now = Date()
            do {
                _ = try await client(wire).streamMessage(
                    model: model, messages: messages, onTextDelta: { await wire.text($0) })
                assertionFailure("Expected \(kind)")
            } catch let error as ClaudeChatError {
                assert(error == expected)
                let problem = error.asBlotProblem
                assert(problem.recovery == recovery && problem.message.contains("Claude"))
                if case .rateLimit(_, false) = error {
                    assert(
                        (now.addingTimeInterval(3)...Date().addingTimeInterval(3)).contains(
                            problem.planRetryAfter!))
                } else {
                    assert(problem.planRetryAfter == nil)
                }
            }
            let deltas = await wire.deltas
            assert(deltas == (status == 200 ? ["Hel", "lo"] : []))
            _ = try await messageBodies(wire, count: 1)
        }

        let empty = Wire([.init(lines: [])])
        do {
            _ = try await client(empty).streamMessage(model: model, messages: messages, onTextDelta: { _ in })
            assertionFailure("Empty stream accepted")
        } catch ClaudeChatError.streamInterrupted("req_fixture") {}
        _ = try await messageBodies(empty, count: 1)
    }
}
