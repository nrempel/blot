import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum GrokAgentConfiguration {
    static let endpoint = URL(string: "https://api.cursor.com/v1")!
    static let dashboard = URL(string: "https://grok.com/dashboard/api-keys")!
    static let automations = URL(string: "https://cursor.com/automations")!
    static let route = ProviderRoute(
        providerID: "grok", providerName: "Grok Build", accountType: .apiKey,
        payerLabel: "your Grok plan", capabilities: [.hostedRun, .background])
}

enum GrokKeyKind: String, Sendable {
    case chat, cloudAgent

    var route: ProviderRoute {
        switch self {
        case .chat: GrokChatConfiguration.route
        case .cloudAgent: GrokAgentConfiguration.route
        }
    }

    init?(key: String) {
        if key.hasPrefix("xai-"), key.count > 4 {
            self = .chat
        } else if key.hasPrefix("crsr_"), key.utf8.count == 69,
            key.utf8.dropFirst(5).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        {
            self = .cloudAgent
        } else {
            return nil
        }
    }
}

protocol GrokKeyStorage: Sendable {
    func load(_ kind: GrokKeyKind) throws -> String?
    func save(_ key: String, as kind: GrokKeyKind) throws
    func delete(_ kind: GrokKeyKind) throws
}

struct GrokKeyRouter: Sendable {
    let storage: any GrokKeyStorage
    let transport: any AgentsTransport
    var chatEndpoint = GrokChatConfiguration.endpoint
    var agentEndpoint = GrokAgentConfiguration.endpoint

    func connect(_ pasted: String) async throws -> GrokKeyKind {
        let key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let kind = GrokKeyKind(key: key) else { throw GrokAPIError.unsupportedKey }
        switch kind {
        case .chat:
            try await GrokChatClient(key: key, transport: transport, endpoint: chatEndpoint).checkKey()
        case .cloudAgent:
            _ = try await GrokAgentClient(key: key, transport: transport, endpoint: agentEndpoint).validate()
        }
        try Task.checkCancellation()
        try storage.save(key, as: kind)
        return kind
    }

    func chatProvider() throws -> (any ChatProvider)? {
        try storage.load(.chat).map { GrokChatClient(key: $0, transport: transport, endpoint: chatEndpoint) }
    }

    func hostedProvider(model: GrokAgentClient.ModelSelection) throws -> (any HostedAgentProvider)? {
        try storage.load(.cloudAgent).map {
            GrokAgentClient(key: $0, transport: transport, endpoint: agentEndpoint, model: model)
        }
    }
}

struct GrokAgentClient: HostedAgentProvider {
    var route: ProviderRoute { GrokAgentConfiguration.route }

    struct Agent: Decodable, Equatable {
        let id, name, status: String
        let latestRunId: String?
    }

    struct Run: Decodable, Equatable {
        let id, agentId, status: String
        let result: String?
        let durationMs: Int?
    }

    struct Receipt: Equatable {
        let runID: String
        let durationMs: Int?
        let totalTokens: Int?
        let agentArtifacts: [Artifact]
        var payer: String { GrokAgentConfiguration.route.payerLabel }
        var costInUSD: Decimal? { nil }
    }

    struct Artifact: Decodable, Equatable {
        let path: String
        let sizeBytes: Int
    }

    struct CatalogModel: Decodable, Equatable {
        let id, displayName: String
    }

    struct Automation: Decodable, Equatable {
        let id, name: String
        let enabled: Bool
    }

    struct Page<T: Decodable>: Decodable {
        let items: [T]
        let nextCursor: String?
    }

    struct ModelSelection: Encodable, Sendable {
        struct Parameter: Encodable, Sendable {
            let id, value: String
        }

        let id: String
        var params: [Parameter]?
    }

    struct MCPServer: Encodable {
        enum Transport: String, Encodable { case http, sse }

        let name: String
        let type: Transport
        let url: URL
    }

    struct CreatedAgent: Decodable {
        let agent: Agent
        let run: Run
    }

    private struct KeyInfo: Decodable { let userId: Int? }

    private struct Prompt: Encodable { let text: String }

    private struct Create: Encodable {
        struct Env: Encodable {
            let type = "cloud"
            let name: String
        }

        let agentId: String
        let prompt: Prompt
        let model: ModelSelection
        let env: Env?
        let mcpServers: [MCPServer]?
        let autoCreatePR = false
    }

    private struct NewRun: Encodable { let prompt: Prompt }
    private struct RunResponse: Decodable { let run: Run }
    private struct Cancelled: Decodable { let id: String }
    private struct Download: Decodable { let url: URL }
    private struct Usage: Decodable {
        struct Entry: Decodable {
            struct Tokens: Decodable { let totalTokens: Int }
            let id: String
            let usage: Tokens
        }
        let runs: [Entry]
    }

    private let http: GrokHTTP
    private let model: ModelSelection?

    init(
        key: String, transport: any AgentsTransport, endpoint: URL = GrokAgentConfiguration.endpoint,
        model: ModelSelection? = nil
    ) {
        http = GrokHTTP(endpoint: endpoint, key: key, transport: transport)
        self.model = model
    }

    func validate() async throws -> KeyIdentity {
        let info: KeyInfo = try await http.decode(["me"])
        guard let user = info.userId, user > 0 else { throw GrokAPIError.permission }
        return KeyIdentity()
    }

    func listModels() async throws -> [CatalogModel] {
        let page: Page<CatalogModel> = try await http.decode(["models"])
        return page.items.filter { $0.id.hasPrefix("grok-") }
    }

    func createAgent(
        id: UUID, prompt: String, model: ModelSelection, cloudEnvironment: String? = nil,
        mcpServers: [MCPServer] = []
    ) async throws -> CreatedAgent {
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, model.id.hasPrefix("grok-"),
            mcpServers.count <= 50,
            mcpServers.allSatisfy({
                $0.url.scheme == "https" && $0.url.host != nil && $0.url.user == nil && $0.url.password == nil
            })
        else { throw GrokAPIError.invalidRequest }
        let agentID = Self.agentID(id)
        let value = Create(
            agentId: agentID, prompt: Prompt(text: prompt), model: model,
            env: cloudEnvironment.map { Create.Env(name: $0) },
            mcpServers: mcpServers.isEmpty ? nil : mcpServers)
        let created: CreatedAgent = try await http.decode(["agents"], body: JSONEncoder().encode(value))
        guard created.agent.id == agentID, created.run.agentId == agentID else {
            throw GrokAPIError.invalidResponse
        }
        return created
    }

    func getAgent(id: String) async throws -> Agent {
        let agent: Agent = try await http.decode(["agents", id])
        guard agent.id == id else { throw GrokAPIError.invalidResponse }
        return agent
    }

    func createRun(agentID: String, prompt: String) async throws -> Run {
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GrokAPIError.invalidRequest
        }
        let output: RunResponse = try await http.decode(
            ["agents", agentID, "runs"], body: JSONEncoder().encode(NewRun(prompt: Prompt(text: prompt))))
        guard output.run.agentId == agentID else { throw GrokAPIError.invalidResponse }
        return output.run
    }

    func listRuns(agentID: String, cursor: String? = nil) async throws -> Page<Run> {
        let page: Page<Run> = try await http.decode(["agents", agentID, "runs"], query: Self.query(cursor))
        guard page.items.allSatisfy({ $0.agentId == agentID }) else { throw GrokAPIError.invalidResponse }
        return page
    }

    func getRun(agentID: String, runID: String) async throws -> Run {
        let run: Run = try await http.decode(["agents", agentID, "runs", runID])
        guard run.id == runID, run.agentId == agentID else { throw GrokAPIError.invalidResponse }
        return run
    }

    func stopRun(agentID: String, runID: String) async throws {
        let cancelled: Cancelled = try await http.decode(
            ["agents", agentID, "runs", runID, "cancel"], body: Data())
        guard cancelled.id == runID else { throw GrokAPIError.invalidResponse }
    }

    func listAutomations(cursor: String? = nil) async throws -> Page<Automation> {
        try await http.decode(
            ["automations"], query: [URLQueryItem(name: "scope", value: "personal")] + Self.query(cursor))
    }

    func receipt(agentID: String, runID: String) async throws -> Receipt {
        async let run = getRun(agentID: agentID, runID: runID)
        async let usage: Usage = http.decode(
            ["agents", agentID, "usage"], query: [URLQueryItem(name: "runId", value: runID)])
        async let artifacts: Page<Artifact> = http.decode(["agents", agentID, "artifacts"])
        return try await Receipt(
            runID: runID, durationMs: run.durationMs,
            totalTokens: usage.runs.first { $0.id == runID }?.usage.totalTokens,
            agentArtifacts: artifacts.items)
    }

    private static func query(_ cursor: String?) -> [URLQueryItem] {
        cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? []
    }

    private static func agentID(_ id: UUID) -> String { "bc-" + id.uuidString.lowercased() }
}

extension GrokAgentClient {
    func create(
        prompt: String, request id: UUID, kind: ComputerTask.Kind, input: String?,
        connections: [ComputerConnection]
    ) async throws -> String {
        guard kind == .keepGoing, connections.isEmpty else { throw GrokAPIError.unsupportedCapability }
        guard let model else { throw GrokAPIError.invalidRequest }
        let text = input.map { prompt + "\n\n" + $0 } ?? prompt
        return try await createAgent(id: id, prompt: text, model: model).agent.id
    }

    func find(request id: UUID) async throws -> [String] {
        do { return try await [getAgent(id: Self.agentID(id)).id] } catch GrokAPIError.rejected(404) {
            return []
        }
    }

    private func latestRun(_ session: String) async throws -> Run? {
        let agent = try await getAgent(id: session)
        guard let id = agent.latestRunId else { return nil }
        return try await getRun(agentID: session, runID: id)
    }

    func retrieve(_ session: String) async throws -> ComputerSnapshot {
        let run = try await latestRun(session)
        let status = try run.map(Self.status)
        let snapshot =
            switch status {
            case "queued", "in_progress", "waiting": "in_progress"
            default: "idle"
            }
        return ComputerSnapshot(status: snapshot, error: nil, actions: [], consumed: nil)
    }

    func items(_ session: String) async throws -> [ComputerItem] {
        guard let run = try await latestRun(session),
            let answer = run.result.map(ComputerTask.clean),
            !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return [] }
        return [
            ComputerItem(
                id: run.id, kind: .message(phase: "final_answer"), text: answer,
                status: try Self.status(run), turn: run.id)
        ]
    }

    func latestTurn(_ session: String) async throws -> (id: String, status: String, code: String?)? {
        guard let run = try await latestRun(session) else { return nil }
        return (run.id, try Self.status(run), nil)
    }

    private static func status(_ run: Run) throws -> String {
        switch run.status {
        case "CREATING": "queued"
        case "RUNNING": "in_progress"
        case "WAITING_FOR_BACKGROUND_WORK": "waiting"
        case "FINISHED": "completed"
        case "CANCELLED": "cancelled"
        case "EXPIRED", "ERROR": "failed"
        default: throw GrokAPIError.invalidResponse
        }
    }

    func agentEvents(_ session: String) async throws -> any AsyncSequence<AgentEvent, Error> & Sendable {
        // The shared runner polls when a provider has no event feed attached.
        throw GrokAPIError.unsupportedCapability
    }

    func respond(_ reply: ComputerReply, to action: ComputerAction, in session: String) async throws -> Bool {
        throw GrokAPIError.unsupportedCapability
    }

    func cancel(_ session: String) async throws {
        guard let run = try await latestRun(session) else { return }
        if ["queued", "in_progress", "waiting"].contains(try Self.status(run)) {
            try await stopRun(agentID: session, runID: run.id)
        }
    }

    func delete(_ session: String) async throws {
        // Blot's shared runner requests deletion on Stop. Grok's delete also
        // destroys the durable conversation and workspace; Stop is not consent.
        throw GrokAPIError.unsupportedCapability
    }

    func artifacts(_ session: String) async throws -> [ComputerFile] {
        let page: Page<Artifact> = try await http.decode(["agents", session, "artifacts"])
        return page.items.compactMap {
            guard Self.artifactPath($0.path), $0.sizeBytes >= 0 else { return nil }
            return ComputerFile(id: $0.path, path: $0.path, bytes: $0.sizeBytes)
        }
    }

    func content(_ file: ComputerFile, in session: String) async throws -> Data {
        guard Self.artifactPath(file.path), (0...ComputerRunner<Self>.fileLimit).contains(file.bytes) else {
            throw GrokAPIError.invalidRequest
        }
        let download: Download = try await http.decode(
            ["agents", session, "artifacts", "download"],
            query: [URLQueryItem(name: "path", value: file.path)])
        guard let host = download.url.host, host.hasPrefix("cloud-agent-artifacts.s3."),
            host.hasSuffix(".amazonaws.com"), download.url.scheme == "https", download.url.port == nil,
            download.url.user == nil, download.url.password == nil
        else { throw GrokAPIError.invalidResponse }
        let response = try await http.transport.send(URLRequest(url: download.url))
        try GrokAPIError.check(response.status)
        guard response.body.count == file.bytes else { throw GrokAPIError.invalidResponse }
        return response.body
    }

    private static func artifactPath(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return components.count > 1 && components.first == "artifacts"
            && components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
