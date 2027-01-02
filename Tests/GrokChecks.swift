import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum GrokChecks {
    private struct Loopback: AgentsTransport {
        func send(_ request: URLRequest) async throws -> AgentsResponse {
            let (data, response) = try await NoRedirect.session.data(for: request)
            return AgentsResponse(status: (response as! HTTPURLResponse).statusCode, body: data)
        }

        func lines(_ request: URLRequest) async throws -> (
            status: Int, lines: AsyncThrowingStream<String, Error>
        ) {
            #if canImport(Darwin)
                let (bytes, response) = try await NoRedirect.session.bytes(for: request)
                return (
                    (response as! HTTPURLResponse).statusCode,
                    AsyncThrowingStream { continuation in
                        let reader = Task {
                            do {
                                for try await line in bytes.lines { continuation.yield(line) }
                                continuation.finish()
                            } catch { continuation.finish(throwing: error) }
                        }
                        continuation.onTermination = { _ in reader.cancel() }
                    }
                )
            #else
                let response = try await send(request)
                return (
                    response.status,
                    AsyncThrowingStream { continuation in
                        for line in String(decoding: response.body, as: UTF8.self).components(
                            separatedBy: "\n")
                        {
                            continuation.yield(line)
                        }
                        continuation.finish()
                    }
                )
            #endif
        }
    }

    private final class MemoryKeys: GrokKeyStorage, @unchecked Sendable {
        private let lock = NSLock()
        private var keys = [GrokKeyKind: String]()

        func load(_ kind: GrokKeyKind) throws -> String? {
            lock.withLock { keys[kind] }
        }

        func save(_ key: String, as kind: GrokKeyKind) throws {
            lock.withLock { keys[kind] = key }
        }

        func delete(_ kind: GrokKeyKind) throws {
            _ = lock.withLock { keys.removeValue(forKey: kind) }
        }
    }

    private static func rejects(_ expected: GrokAPIError, _ action: () async throws -> Void) async throws {
        do {
            try await action()
            fatalError("Expected a Grok failure")
        } catch let error as GrokAPIError {
            assert(error == expected && !error.allowsFallback)
        }
    }

    static func run(_ root: URL) async throws {
        let transport = Loopback()
        let storage = MemoryKeys()
        let router = GrokKeyRouter(
            storage: storage, transport: transport, chatEndpoint: root.appendingPathComponent("chat/v1"),
            agentEndpoint: root.appendingPathComponent("build/v1"))
        let chatKey = "xai-fictional"
        let buildKey = "crsr_" + String(repeating: "0", count: 64)
        let chatKind = try await router.connect(" \(chatKey)\n")
        let buildKind = try await router.connect(buildKey)
        assert(chatKind == .chat && buildKind == .cloudAgent)
        try await rejects(.unsupportedKey) { _ = try await router.connect("other-account") }
        try await rejects(.credentials) { _ = try await router.connect("xai-invalid") }
        let savedChat = try storage.load(.chat)
        let savedBuild = try storage.load(.cloudAgent)
        assert(savedChat == chatKey && savedBuild == buildKey)
        try storage.delete(.chat)
        let clearedChat = try storage.load(.chat)
        let preservedBuild = try storage.load(.cloudAgent)
        assert(clearedChat == nil && preservedBuild == buildKey)

        let chat = GrokChatClient(key: chatKey, transport: transport, endpoint: router.chatEndpoint)
        let model = "grok-fictional"
        let catalog = try await chat.discoverModels()
        assert(catalog.map(\.slug) == [model])
        var deltas = [String]()
        let reply = try await chat.streamChat(model: model, messages: [.user("Hello")]) { deltas.append($0) }
        assert(deltas == ["Fixture ", "answer"] && reply.text == "Fixture answer")
        assert(reply.costInUSDTicks == 25_000_000 && reply.costInUSD == Decimal(25) / 10_000)
        assert(reply.sourceLabel == "Grok · your Grok API account")
        let tools = [DeviceCall.pageDefinition]
        let first = try await chat.streamChat(model: model, messages: [.user("tool")], tools: tools)
        let deviceCall = try DeviceCall(output: first.calls.map(\.deviceOutput), round: 0, pagesLeft: 1)
        assert(deviceCall?.id == "call_one" && deviceCall?.page == "https://example.com")
        assert(first.costInUSD == nil)
        let afterTool = try await chat.streamChat(
            model: model,
            messages: [
                .user("tool"), .assistant(first.text, calls: first.calls),
                .tool(callID: first.calls[0].id, output: "Fictional tool output"),
            ], tools: tools)
        assert(afterTool.text == reply.text)
        for (input, error) in [
            ("402", GrokAPIError.billing), ("403", .permission), ("429", .rateLimited), ("500", .unavailable),
            ("empty", .invalidResponse), ("interrupted", .interrupted), ("unoffered", .invalidResponse),
        ] {
            try await rejects(error) {
                _ = try await chat.streamChat(model: model, messages: [.user(input)], tools: tools)
            }
        }
        try await rejects(.invalidRequest) { _ = try await chat.streamChat(model: model, messages: []) }

        let build = GrokAgentClient(key: buildKey, transport: transport, endpoint: router.agentEndpoint)
        let buildModels = try await build.listModels()
        assert(buildModels.map(\.id) == [model])
        let selection = GrokAgentClient.ModelSelection(id: model)
        let localID = UUID()
        let created = try await build.createAgent(id: localID, prompt: "Fixture task", model: selection)
        try await rejects(.rejected(409)) {
            _ = try await build.createAgent(id: localID, prompt: "Fixture task", model: selection)
        }
        let id = created.agent.id
        let recovered = try await build.getAgent(id: id)
        assert(recovered == created.agent && recovered.latestRunId == created.run.id)
        let card = try await build.card(agentID: id, runID: created.run.id)
        assert(card.state == .ready && card.answer == "Fictional result")
        assert(card.sourceLabel == "Grok Build · your Grok plan")
        assert(!GrokAgentConfiguration.supportsSiteApprovals)
        let receipt = try await build.receipt(agentID: id, runID: created.run.id)
        assert(receipt.totalTokens == 12 && receipt.durationMs == 200 && receipt.costInUSD == nil)
        assert(
            receipt.agentArtifacts.map(\.path) == ["artifacts/fixture.txt"]
                && receipt.payer == "your Grok plan")
        let next = try await build.createRun(agentID: id, prompt: "Next")
        let runs = try await build.listRuns(agentID: id)
        assert(runs.items.map(\.id) == [created.run.id, next.id] && runs.nextCursor == nil)
        try await build.stopRun(agentID: id, runID: next.id)
        let stopped = try await build.card(agentID: id, runID: next.id)
        assert(stopped.state == .stopped && stopped.answer == nil)
        try await rejects(.rejected(409)) { try await build.stopRun(agentID: id, runID: next.id) }
        try await rejects(.invalidRequest) { _ = try await build.getAgent(id: "../me") }
        try await rejects(.rejected(404)) { _ = try await build.getAgent(id: "missing") }
        _ = try await build.createAgent(
            id: UUID(), prompt: "Named environment", model: selection, cloudEnvironment: "fixture-cloud",
            mcpServers: [.init(name: "fixture", type: .http, url: URL(string: "https://example.com/mcp")!)])
        let automations = try await build.listAutomations()
        assert(automations.items.isEmpty && automations.nextCursor == nil)
        print(
            "Grok fixture checks passed: key routing, discovery, streamed tool calls and cost, recovery, hosted runs and receipts"
        )
    }
}
