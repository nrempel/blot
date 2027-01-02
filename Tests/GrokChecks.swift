import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum GrokChecks {
    private struct Loopback: AgentsTransport {
        func send(_ request: URLRequest) async throws -> AgentsResponse {
            if request.url?.host == "cloud-agent-artifacts.s3.us-east-1.amazonaws.com" {
                assert(request.value(forHTTPHeaderField: "Authorization") == nil)
                return AgentsResponse(status: 200, body: Data("Fictional artifact".utf8))
            }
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

    @MainActor static func run(_ root: URL) async throws {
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
        let provider = try router.chatProvider()!
        assert(
            provider.route == chatKind.route && provider.route.capabilities == [.chat, .functionTools, .mcp])
        try storage.delete(.chat)
        let clearedChat = try storage.load(.chat)
        let preservedBuild = try storage.load(.cloudAgent)
        assert(clearedChat == nil && preservedBuild == buildKey)

        let chat = GrokChatClient(key: chatKey, transport: transport, endpoint: router.chatEndpoint)
        let model = "grok-fictional"
        let catalog = try await provider.models()
        assert(catalog.map(\.slug) == [model])
        var deltas = [String]()
        let reply = try await chat.streamChat(model: model, messages: [.user("Hello")]) { deltas.append($0) }
        assert(deltas == ["Fixture ", "answer"] && reply.text == "Fixture answer")
        assert(reply.costInUSDTicks == 25_000_000 && reply.costInUSD == Decimal(25) / 10_000)
        assert(reply.sourceLabel == "Grok · your Grok API account")
        let tools = [DeviceCall.pageDefinition]
        let first = try await chat.streamChat(model: model, messages: [.user("tool")], tools: tools)
        assert(first.calls.first?.id == "call_one" && first.calls.first?.name == "open_page")
        assert(first.costInUSD == nil)
        let afterTool = try await chat.streamChat(
            model: model,
            messages: [
                .user("tool"), .assistant(first.text, calls: first.calls),
                .tool(callID: first.calls[0].id, output: "Fictional tool output"),
            ], tools: tools)
        assert(afterTool.text == reply.text)
        var starts = 0
        var pages = [String]()
        var answer = ""
        let pageTool = ProviderChatTools(openPage: { address, _ in
            pages.append(address)
            return PageOutcome(
                receipt: PageReceipt(host: "example.com", url: address), content: "Fictional tool output")
        })
        let toolRequest = ProviderChatRequest(model: model, input: [["role": "user", "content": "tool"]])
        try await provider.stream(
            toolRequest, tools: pageTool, started: { starts += 1 }, deliver: { answer += $0 })
        assert(starts == 1 && pages == ["https://example.com"] && answer == "Fixture answer")
        let connectorRequest = ProviderChatRequest(
            model: model, input: [["role": "user", "content": "connector"]])
        var bound = true
        var reads = 0
        let connector = ConnectorToolbox(
            definitions: [
                [
                    "type": "function", "name": "fixture_read",
                    "parameters": ["type": "object", "properties": [:]],
                ]
            ], names: ["fixture_read"], instruction: "Read fictional evidence.",
            read: { name, arguments, _ in
                assert(name == "fixture_read" && arguments.isEmpty)
                reads += 1
                return ("Fictional tool output", true)
            }, bound: { bound })
        answer = ""
        try await provider.stream(
            connectorRequest, tools: .init(connectors: connector), started: {}, deliver: { answer += $0 })
        assert(reads == 1 && answer == "Fixture answer")
        bound = false
        try await rejects(.invalidResponse) {
            try await provider.stream(
                connectorRequest, tools: .init(connectors: connector), started: {}, deliver: { _ in })
        }
        assert(reads == 1)
        try await rejects(.invalidRequest) {
            try await provider.stream(
                ProviderChatRequest(model: model, input: []), tools: .init(), started: {}, deliver: { _ in })
        }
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
        let hosted = try router.hostedProvider(model: selection)!
        assert(hosted.route == buildKind.route && hosted.route.payerLabel == "your Grok plan")
        assert(hosted.route.capabilities == [.hostedRun, .background])
        _ = try await hosted.validate()
        let localID = UUID()
        try await rejects(.unsupportedCapability) {
            _ = try await hosted.create(
                prompt: "Browser", request: UUID(), kind: .computer, input: nil, connections: [])
        }
        let id = try await hosted.create(
            prompt: "Fixture task", request: localID, kind: .keepGoing, input: nil, connections: [])
        try await rejects(.rejected(409)) {
            _ = try await build.createAgent(id: localID, prompt: "Fixture task", model: selection)
        }
        let recovered = try await hosted.find(request: localID)
        let notFound = try await hosted.find(request: UUID())
        assert(recovered == [id] && notFound.isEmpty)
        let snapshot = try await hosted.retrieve(id)
        let items = try await hosted.items(id)
        let initial = try await hosted.latestTurn(id)
        assert(snapshot.status == "idle" && snapshot.actions.isEmpty && snapshot.consumed == nil)
        assert(items.first?.text == "Fictional result" && initial?.status == "completed")
        let initialID = initial!.id
        let receipt = try await build.receipt(agentID: id, runID: initialID)
        assert(receipt.totalTokens == 12 && receipt.durationMs == 200 && receipt.costInUSD == nil)
        assert(
            receipt.agentArtifacts.map(\.path) == ["artifacts/fixture.txt"]
                && receipt.payer == "your Grok plan")
        let files = try await hosted.artifacts(id)
        assert(files.map(\.path) == ["artifacts/fixture.txt"])
        let downloaded = try await hosted.content(files[0], in: id)
        assert(downloaded == Data("Fictional artifact".utf8))
        var invalidFile = files[0]
        invalidFile.path = "artifacts/untrusted.txt"
        try await rejects(.invalidResponse) { _ = try await hosted.content(invalidFile, in: id) }
        let next = try await build.createRun(agentID: id, prompt: "Next")
        let runs = try await build.listRuns(agentID: id)
        assert(runs.items.map(\.id) == [initialID, next.id] && runs.nextCursor == nil)
        try await hosted.cancel(id)
        let stopped = try await hosted.latestTurn(id)
        let stoppedItems = try await hosted.items(id)
        assert(stopped?.status == "cancelled" && stoppedItems.isEmpty)
        try await rejects(.unsupportedCapability) { try await hosted.delete(id) }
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
