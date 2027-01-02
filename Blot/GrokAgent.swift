import Foundation

enum GrokAgentConfiguration {
    static let endpoint = URL(string: "https://api.cursor.com/v1")!
    static let payer = "your Grok plan"
    static let dashboard = URL(string: "https://grok.com/dashboard/api-keys")!
    static let automations = URL(string: "https://cursor.com/automations")!
    static let supportsSiteApprovals = false
}

enum GrokKeyKind: String, Sendable {
    case chat, cloudAgent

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
            try await GrokAgentClient(key: key, transport: transport, endpoint: agentEndpoint).checkKey()
        }
        try Task.checkCancellation()
        try storage.save(key, as: kind)
        return kind
    }
}

struct GrokAgentClient: Sendable {
    struct Agent: Decodable, Equatable {
        let id, name, status: String
        let latestRunId: String?
    }

    struct Run: Decodable, Equatable {
        let id, agentId, status: String
        let result: String?
        let durationMs: Int?
    }

    struct Card: Equatable {
        let agentID, runID: String
        let state: ComputerTask.State
        let note: String
        let answer: String?

        var sourceLabel: String { "Grok Build · " + GrokAgentConfiguration.payer }
    }

    struct Receipt: Equatable {
        let runID: String
        let durationMs: Int?
        let totalTokens: Int?
        let agentArtifacts: [Artifact]
        var payer: String { GrokAgentConfiguration.payer }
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

    struct ModelSelection: Encodable {
        struct Parameter: Encodable {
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
    private struct Usage: Decodable {
        struct Entry: Decodable {
            struct Tokens: Decodable { let totalTokens: Int }
            let id: String
            let usage: Tokens
        }
        let runs: [Entry]
    }

    private let http: GrokHTTP

    init(key: String, transport: any AgentsTransport, endpoint: URL = GrokAgentConfiguration.endpoint) {
        http = GrokHTTP(endpoint: endpoint, key: key, transport: transport)
    }

    func checkKey() async throws {
        let info: KeyInfo = try await http.decode(["me"])
        guard let user = info.userId, user > 0 else { throw GrokAPIError.permission }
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
        let agentID = "bc-" + id.uuidString.lowercased()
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

    func card(agentID: String, runID: String) async throws -> Card {
        let run = try await getRun(agentID: agentID, runID: runID)
        let answer = run.result.map(ComputerTask.clean).flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        }
        let state: ComputerTask.State
        let note: String
        switch run.status {
        case "CREATING": (state, note) = (.working, "Starting")
        case "RUNNING": (state, note) = (.working, "Running")
        case "WAITING_FOR_BACKGROUND_WORK": (state, note) = (.working, "Waiting for background work")
        case "FINISHED" where answer != nil: (state, note) = (.ready, "Finished")
        case "FINISHED": (state, note) = (.paused, "Grok Build finished without an answer.")
        case "CANCELLED": (state, note) = (.stopped, "Stopped")
        case "EXPIRED": (state, note) = (.paused, "The Grok Build run expired.")
        case "ERROR": (state, note) = (.paused, "The Grok Build run failed.")
        default: (state, note) = (.paused, "Couldn’t confirm the Grok Build run status.")
        }
        return Card(agentID: agentID, runID: runID, state: state, note: note, answer: answer)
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
}
