import Foundation

enum ProviderAccountType: String, Codable, Sendable {
    case chatGPTPlan
    case apiKey
    case blotSubscription
}

struct ProviderCapabilities: OptionSet, Codable, Sendable {
    let rawValue: Int

    static let chat = Self(rawValue: 1 << 0)
    static let functionTools = Self(rawValue: 1 << 1)
    static let hostedRun = Self(rawValue: 1 << 2)
    static let browser = Self(rawValue: 1 << 3)
    static let webSearch = Self(rawValue: 1 << 4)
    /// Blot's on-device MCP client, not provider-hosted MCP.
    static let mcp = Self(rawValue: 1 << 5)
    static let background = Self(rawValue: 1 << 6)
    static let schedules = Self(rawValue: 1 << 7)
    static let hostedMCP = Self(rawValue: 1 << 8)
    static let perRunSpendCap = Self(rawValue: 1 << 9)
}

struct ProviderRoute: Codable, Equatable, Sendable {
    let providerID: String
    let providerName: String
    let accountType: ProviderAccountType
    let payerLabel: String
    let capabilities: ProviderCapabilities
}

protocol ModelProvider {
    var route: ProviderRoute { get }
}

struct ProviderChatRequest {
    let model: String
    let input: [[String: String]]
    var preference = ""
    var image: CameraImage? = nil
}

struct ProviderFunctionCall {
    let id: String
    let name: String
    let arguments: String
}

typealias ProviderDeviceDataRead = @MainActor (DeviceDataQuery, Date) async throws -> DeviceDataReading

struct ProviderChatTools {
    var connectors: ConnectorToolbox? = nil
    var perform: @MainActor (DeviceCall, Date) throws -> Calculation? = { call, _ in try call.calculate() }
    var openPage: (@MainActor (String, Date) async throws -> PageOutcome)? = nil
    var readData: ProviderDeviceDataRead? = nil
}

protocol ChatProvider: ModelProvider {
    func models() async throws -> [Model]
    @MainActor func stream(
        _ request: ProviderChatRequest, tools: ProviderChatTools,
        started: @escaping @MainActor () -> Void,
        deliver: @escaping @MainActor (String) -> Void
    ) async throws
}

extension ChatProvider {
    @MainActor func stream(
        model: String, input: [[String: String]], preference: String,
        image: CameraImage?, connectors: ConnectorToolbox?,
        started: @escaping @MainActor () -> Void,
        performTool: @escaping @MainActor (DeviceCall, Date) throws -> Calculation?,
        openPage: (@MainActor (String, Date) async throws -> PageOutcome)?,
        readData: ProviderDeviceDataRead?,
        deliver: @escaping @MainActor (String) -> Void
    ) async throws {
        try await stream(
            ProviderChatRequest(model: model, input: input, preference: preference, image: image),
            tools: ProviderChatTools(
                connectors: connectors, perform: performTool, openPage: openPage, readData: readData),
            started: started, deliver: deliver)
    }
}

protocol WebSearchProvider: ChatProvider {
    func lookup(model: String, question: String) async throws -> WebAnswer
}

protocol HostedAgentProvider: ModelProvider, Sendable {
    func validate() async throws -> KeyIdentity
    func create(
        prompt: String, request id: UUID, kind: ComputerTask.Kind, input: String?,
        connections: [ComputerConnection]
    ) async throws -> String
    func find(request id: UUID) async throws -> [String]
    func retrieve(_ session: String) async throws -> ComputerSnapshot
    func items(_ session: String) async throws -> [ComputerItem]
    func latestTurn(_ session: String) async throws -> (id: String, status: String, code: String?)?
    func agentEvents(_ session: String) async throws -> any AsyncSequence<AgentEvent, Error> & Sendable
    func respond(_ reply: ComputerReply, to action: ComputerAction, in session: String) async throws -> Bool
    func cancel(_ session: String) async throws
    func delete(_ session: String) async throws
    func artifacts(_ session: String) async throws -> [ComputerFile]
    func content(_ file: ComputerFile, in session: String) async throws -> Data
}
