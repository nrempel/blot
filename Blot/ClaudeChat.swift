import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum ClaudeConfiguration {
    static let endpoint = URL(string: "https://api.anthropic.com/v1")!
    static let anthropicVersion = "2023-06-01"
    static let defaultMaxTokens = 4096
    static let providerName = "Claude"
    static let payerLabel = "your Claude account"

    static func plausibleKey(_ key: String) -> Bool {
        key.hasPrefix("sk-ant-") && (20...400).contains(key.utf8.count)
            && key.unicodeScalars.allSatisfy {
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-")
            }
    }
}

struct ClaudeKeyIdentity: Codable, Equatable, Sendable {
    let requestId: String?
    let availableModelCount: Int
    let checked: Date
}

enum ClaudeChatError: Error, Equatable, Sendable {
    case invalidKeyFormat, authentication, permission, billing
    case rateLimit(retryAfter: TimeInterval?, isSpendCap: Bool)
    case overloaded
    case invalidRequest(String?)
    case server(Int, String?)
    case streamInterrupted(String?)
    case network

    var asBlotProblem: Problem {
        switch self {
        case .invalidKeyFormat:
            return Problem("Enter a Claude API key.")
        case .authentication:
            return Problem("Claude rejected this key. Check or replace it.", recovery: .pause(.access))
        case .permission:
            return Problem(
                "This key doesn’t have access. Check permissions in Claude Console.",
                recovery: .pause(.access))
        case .billing, .rateLimit(_, true):
            return Problem(
                "Check credits and spending limits for your Claude account.", recovery: .pause(.limit))
        case .rateLimit(let delay, false):
            var problem = Problem(
                "Claude’s rate limit was reached. Try again later.", recovery: .pause(.limit))
            problem.planRetryAfter = delay.map { Date.now.addingTimeInterval($0) }
            return problem
        case .overloaded, .server:
            return Problem(
                "Claude is temporarily unavailable. Try again later.", recovery: .pause(.unavailable))
        case .invalidRequest:
            return Problem("Claude couldn’t accept this request.")
        case .streamInterrupted:
            return Problem("Claude’s reply ended early and may be incomplete.", recovery: .interrupted)
        case .network:
            return Problem("Couldn’t reach Claude. Check your connection.", recovery: .interrupted)
        }
    }

    static func response(_ response: AgentsResponse) -> Self {
        let body = ClaudeWire.object(response.body)
        let delay = ClaudeWire.header("retry-after", in: response.headers)
            .flatMap { AuthorizationUnavailable.retryDelay($0) }.map(TimeInterval.init)
        let requestId = ClaudeWire.requestId(in: response.headers, body: body)
        return failure(status: response.status, body: body, delay: delay, requestId: requestId)
    }

    fileprivate static func failure(
        status: Int, body: [String: Any]?, delay: TimeInterval? = nil, requestId: String? = nil
    ) -> Self {
        let error = body?["error"] as? [String: Any]
        let type = error?["type"] as? String
        let code = (error?["details"] as? [String: Any])?["error_code"] as? String
        let message = (error?["message"] as? String)?.lowercased() ?? ""
        if (status == 400 || type == "invalid_request_error")
            && (message.contains("credit balance")
                || message.hasPrefix("you have reached your specified api usage limits")
                || message.hasPrefix("you have reached your specified workspace api usage limits"))
        {
            return .billing
        }
        switch (status, type) {
        case (401, _), (_, "authentication_error"): return .authentication
        case (403, _), (_, "permission_error"): return .permission
        case (402, _), (_, "billing_error"): return .billing
        case (429, _), (_, "rate_limit_error"):
            return .rateLimit(retryAfter: delay, isSpendCap: code == "enforced_spend_limit_reached")
        case (529, _), (_, "overloaded_error"): return .overloaded
        case (_, "api_error"): return .server(status == 200 ? 500 : status, requestId)
        case (_, "timeout_error"): return .server(status == 200 ? 504 : status, requestId)
        case (400..<500, _), (_, "invalid_request_error"): return .invalidRequest(requestId)
        case (500..<600, _): return .server(status, requestId)
        default: return .streamInterrupted(requestId)
        }
    }
}

struct ClaudeToolDefinition: Sendable {
    let name: String
    let description: String
    let inputSchema: Data

    init(name: String, description: String, inputSchema: Data) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }

    init?(blot definition: [String: Any]) {
        guard let name = definition["name"] as? String, let description = definition["description"] as? String
        else { return nil }
        let schema: [String: Any]
        switch definition["type"] as? String {
        case "function":
            guard let parameters = definition["parameters"] as? [String: Any] else { return nil }
            schema = parameters
        case "custom":
            schema = [
                "type": "object", "properties": ["input": ["type": "string"]],
                "required": ["input"], "additionalProperties": false,
            ]
        default: return nil
        }
        guard let data = try? JSONSerialization.data(withJSONObject: schema) else { return nil }
        self.init(name: name, description: description, inputSchema: data)
    }

    fileprivate func wire() throws -> [String: Any] {
        guard let schema = ClaudeWire.object(inputSchema), schema["type"] as? String == "object" else {
            throw ClaudeChatError.invalidRequest(nil)
        }
        return ["name": name, "description": description, "input_schema": schema]
    }
}

struct ClaudeToolCall: Equatable, Sendable {
    let id: String
    let name: String
    let input: String

    var functionCall: [String: Any] {
        ["type": "function_call", "namespace": "blot", "call_id": id, "name": name, "arguments": input]
    }

    var customInput: String? {
        let object = ClaudeWire.object(Data(input.utf8))
        guard object?.count == 1 else { return nil }
        return object?["input"] as? String
    }

    func deviceCall(
        round: Int, allowSecond: Bool = false, data: Bool = false, afterClock: Bool = false,
        remainingData: Set<DeviceDataKind>? = nil, pagesLeft: Int = 0, pagesOpened: Int = 0
    ) throws -> DeviceCall? {
        try DeviceCall(
            output: [functionCall], round: round, allowSecond: allowSecond, data: data,
            afterClock: afterClock, remainingData: remainingData, pagesLeft: pagesLeft,
            pagesOpened: pagesOpened)
    }
}

struct ClaudeToolResult: Equatable, Sendable {
    let content: String
    var isError = false

    fileprivate func wire(for call: ClaudeToolCall) -> [String: Any] {
        ["type": "tool_result", "tool_use_id": call.id, "content": content, "is_error": isError]
    }
}

struct ClaudeMessage: Equatable, Sendable {
    enum Role: String, Sendable { case user, assistant }
    let role: Role
    let text: String

    fileprivate var wire: [String: Any] { ["role": role.rawValue, "content": text] }
}

struct ClaudeMessageResult: Equatable, Sendable {
    struct Usage: Equatable, Sendable {
        var inputTokens = 0
        var outputTokens = 0

        fileprivate mutating func update(_ fields: [String: Any]?) {
            if let count = fields?["input_tokens"] as? Int { inputTokens = count }
            if let count = fields?["output_tokens"] as? Int { outputTokens = count }
        }
    }

    var text = ""
    var toolCalls: [ClaudeToolCall] = []
    var usage = Usage()
    var stopReason: String?
    var requestId: String?
}

protocol ClaudeStreamingTransport: AgentsTransport {
    func open(_ request: URLRequest) async throws -> (
        status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
    )
}

extension ClaudeStreamingTransport {
    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, Error>)
    {
        let opened = try await open(request)
        return (opened.status, opened.lines)
    }
}

struct ClaudeChatClient: Sendable {
    private let key: String
    private let endpoint: URL
    private let transport: any AgentsTransport

    init(key: String) {
        self.init(key: key, endpoint: ClaudeConfiguration.endpoint, transport: ClaudeHTTPTransport())
    }

    init(key: String, endpoint: URL = ClaudeConfiguration.endpoint, transport: any AgentsTransport) {
        self.key = key
        self.endpoint = endpoint
        self.transport = transport
    }

    func validateKey() async throws -> ClaudeKeyIdentity {
        let (page, response) = try await modelPage(limit: 1)
        return ClaudeKeyIdentity(
            requestId: ClaudeWire.requestId(in: response.headers), availableModelCount: page.data.count,
            checked: .now)
    }

    func listModels(limit: Int = 100) async throws -> [Model] {
        guard (1...1000).contains(limit) else { throw ClaudeChatError.invalidRequest(nil) }
        var models: [Model] = []
        var cursor: String?
        var seen: Set<String> = []
        repeat {
            let (page, _) = try await modelPage(limit: limit, after: cursor)
            models += page.data.map { Model(slug: $0.id, displayName: $0.displayName, visibility: "list") }
            guard page.hasMore else { return models }
            guard let next = page.lastID, !next.isEmpty, seen.insert(next).inserted else {
                throw ClaudeChatError.streamInterrupted(nil)
            }
            cursor = next
        } while true
    }

    func streamMessage(
        model: String, messages: [ClaudeMessage], system: String? = nil,
        maxTokens: Int = ClaudeConfiguration.defaultMaxTokens, tools: [ClaudeToolDefinition] = [],
        maxToolRounds: Int = 4,
        onTextDelta: @Sendable (String) async -> Void,
        onToolCall: (@Sendable (ClaudeToolCall) async throws -> ClaudeToolResult)? = nil
    ) async throws -> ClaudeMessageResult {
        guard !model.isEmpty, !messages.isEmpty, maxTokens > 0, maxToolRounds >= 0 else {
            throw ClaudeChatError.invalidRequest(nil)
        }
        let offered = Set(tools.map(\.name))
        guard offered.count == tools.count else { throw ClaudeChatError.invalidRequest(nil) }
        let definitions = try tools.map { try $0.wire() }
        var history = messages.map(\.wire)
        var result = ClaudeMessageResult()
        var executed: Set<String> = []
        for round in 0...maxToolRounds {
            var body: [String: Any] = [
                "model": model, "messages": history, "max_tokens": maxTokens, "stream": true,
            ]
            body["system"] = system
            if !definitions.isEmpty { body["tools"] = definitions }
            let request = try request("messages", body: body)
            let turn = try await streamTurn(request, onTextDelta: onTextDelta)
            result.text += turn.text
            result.toolCalls += turn.calls
            result.usage.inputTokens += turn.usage.inputTokens
            result.usage.outputTokens += turn.usage.outputTokens
            result.stopReason = turn.stopReason
            result.requestId = turn.requestId
            guard turn.stopReason == "tool_use", let onToolCall else { return result }
            guard round < maxToolRounds, !turn.calls.isEmpty,
                turn.calls.allSatisfy({ offered.contains($0.name) && executed.insert($0.id).inserted })
            else { throw ClaudeChatError.streamInterrupted(turn.requestId) }
            var outputs = [[String: Any]]()
            for call in turn.calls {
                try Task.checkCancellation()
                outputs.append(try await onToolCall(call).wire(for: call))
            }
            history.append(["role": "assistant", "content": turn.content])
            history.append(["role": "user", "content": outputs])
        }
        return result
    }

    private struct ModelPage: Decodable {
        struct Entry: Decodable {
            let id, displayName: String
            enum CodingKeys: String, CodingKey {
                case id
                case displayName = "display_name"
            }
        }
        let data: [Entry]
        let hasMore: Bool
        let lastID: String?
        enum CodingKeys: String, CodingKey {
            case data
            case hasMore = "has_more"
            case lastID = "last_id"
        }
    }

    private func modelPage(limit: Int, after: String? = nil) async throws -> (ModelPage, AgentsResponse) {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let after { query.append(URLQueryItem(name: "after_id", value: after)) }
        let request = try request("models", query: query)
        let response: AgentsResponse
        do { response = try await transport.send(request) } catch {
            try Task.checkCancellation()
            throw ClaudeChatError.network
        }
        guard (200..<300).contains(response.status) else { throw ClaudeChatError.response(response) }
        guard Untrusted.withinDepth(response.body),
            let page = try? JSONDecoder().decode(ModelPage.self, from: response.body)
        else { throw ClaudeChatError.streamInterrupted(ClaudeWire.requestId(in: response.headers)) }
        return (page, response)
    }

    private func request(
        _ path: String, query: [URLQueryItem] = [], body: [String: Any]? = nil
    ) throws -> URLRequest {
        try Task.checkCancellation()
        guard ClaudeConfiguration.plausibleKey(key) else { throw ClaudeChatError.invalidKeyFormat }
        var parts = URLComponents(url: endpoint.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            parts?.queryItems = query
            let encodedQuery = parts?.percentEncodedQuery
            parts?.percentEncodedQuery = encodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts?.url else { throw ClaudeChatError.invalidRequest(nil) }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(ClaudeConfiguration.anthropicVersion, forHTTPHeaderField: "anthropic-version")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func streamTurn(
        _ request: URLRequest, onTextDelta: @Sendable (String) async -> Void
    ) async throws -> ClaudeTurn {
        var turn = ClaudeTurn()
        do {
            let opened: (status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>)
            if let streaming = transport as? any ClaudeStreamingTransport {
                opened = try await streaming.open(request)
            } else {
                let (status, lines) = try await transport.lines(request)
                opened = (status, [:], lines)
            }
            turn.requestId = ClaudeWire.requestId(in: opened.headers)
            guard (200..<300).contains(opened.status) else {
                var body = Data()
                for try await line in opened.lines {
                    guard body.count + line.utf8.count < 65_536 else { break }
                    body.append(contentsOf: line.utf8)
                    body.append(10)
                }
                throw ClaudeChatError.response(
                    AgentsResponse(status: opened.status, headers: opened.headers, body: body))
            }
            var frame = ClaudeEventFrame()
            for try await line in opened.lines {
                try Task.checkCancellation()
                if let payload = frame.append(line) {
                    if let text = try turn.consume(payload), !text.isEmpty { await onTextDelta(text) }
                    if turn.finished { return turn }
                }
            }
            if let payload = frame.take() {
                if let text = try turn.consume(payload), !text.isEmpty { await onTextDelta(text) }
                if turn.finished { return turn }
            }
            throw ClaudeChatError.streamInterrupted(turn.requestId)
        } catch let error as ClaudeChatError {
            throw error
        } catch {
            try Task.checkCancellation()
            throw turn.started ? ClaudeChatError.streamInterrupted(turn.requestId) : ClaudeChatError.network
        }
    }
}

private enum ClaudeWire {
    static func object(_ data: Data) -> [String: Any]? {
        guard Untrusted.withinDepth(data) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func header(_ name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    static func requestId(in headers: [String: String], body: [String: Any]? = nil) -> String? {
        let id = header("request-id", in: headers) ?? body?["request_id"] as? String
        guard let id, id.hasPrefix("req_"), (5...128).contains(id.utf8.count),
            id.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
                    || $0 == 95
            })
        else { return nil }
        return id
    }
}

private struct ClaudeEventFrame {
    private var data: [String] = []

    mutating func append(_ line: String) -> String? {
        if line.isEmpty || line.hasPrefix("event:") { return take() }
        guard line.hasPrefix("data:") else { return nil }
        let value = line.dropFirst(5)
        data.append(String(value.first == " " ? value.dropFirst() : value))
        return nil
    }

    mutating func take() -> String? {
        guard !data.isEmpty else { return nil }
        defer { data.removeAll(keepingCapacity: true) }
        return data.joined(separator: "\n")
    }
}

private struct ClaudeTurn {
    private struct Block {
        var body: [String: Any]
        var partialInput = ""
        var closed = false
    }

    private var blocks: [Int: Block] = [:]
    var content: [[String: Any]] { blocks.keys.sorted().compactMap { blocks[$0]?.body } }
    var text = ""
    var calls: [ClaudeToolCall] = []
    var usage = ClaudeMessageResult.Usage()
    var requestId: String?
    var stopReason: String?
    var started = false
    var finished = false

    mutating func consume(_ payload: String) throws -> String? {
        let interrupted = ClaudeChatError.streamInterrupted(requestId)
        guard let event = ClaudeWire.object(Data(payload.utf8)), let type = event["type"] as? String else {
            throw interrupted
        }
        switch type {
        case "message_start":
            guard !started, let message = event["message"] as? [String: Any] else { throw interrupted }
            started = true
            usage.update(message["usage"] as? [String: Any])
        case "content_block_start":
            guard started, let index = event["index"] as? Int, index >= 0, blocks[index] == nil,
                let body = event["content_block"] as? [String: Any]
            else { throw interrupted }
            blocks[index] = Block(body: body)
            if body["type"] as? String == "text", let initial = body["text"] as? String {
                text += initial
                return initial
            }
        case "content_block_delta":
            guard let index = event["index"] as? Int, var block = blocks[index], !block.closed,
                let delta = event["delta"] as? [String: Any], let kind = delta["type"] as? String
            else { throw interrupted }
            let blockKind = block.body["type"] as? String
            switch (kind, blockKind) {
            case ("text_delta", "text"):
                guard let fragment = delta["text"] as? String else { throw interrupted }
                block.body["text"] = (block.body["text"] as? String ?? "") + fragment
                blocks[index] = block
                text += fragment
                return fragment
            case ("input_json_delta", "tool_use"):
                guard let fragment = delta["partial_json"] as? String else { throw interrupted }
                block.partialInput += fragment
            case ("thinking_delta", "thinking"):
                guard let fragment = delta["thinking"] as? String else { throw interrupted }
                block.body["thinking"] = (block.body["thinking"] as? String ?? "") + fragment
            case ("signature_delta", "thinking"):
                guard let signature = delta["signature"] as? String else { throw interrupted }
                block.body["signature"] = signature
            default: break
            }
            blocks[index] = block
        case "content_block_stop":
            guard let index = event["index"] as? Int, var block = blocks[index], !block.closed else {
                throw interrupted
            }
            if block.body["type"] as? String == "tool_use" {
                guard let id = block.body["id"] as? String, !id.isEmpty,
                    let name = block.body["name"] as? String, !name.isEmpty,
                    let input = block.partialInput.isEmpty
                        ? block.body["input"] as? [String: Any]
                        : ClaudeWire.object(Data(block.partialInput.utf8)),
                    let encoded = try? JSONSerialization.data(withJSONObject: input, options: .sortedKeys),
                    let arguments = String(data: encoded, encoding: .utf8)
                else { throw interrupted }
                block.body["input"] = input
                calls.append(ClaudeToolCall(id: id, name: name, input: arguments))
            }
            block.closed = true
            blocks[index] = block
        case "message_delta":
            guard started, let delta = event["delta"] as? [String: Any] else { throw interrupted }
            if let reason = delta["stop_reason"] as? String { stopReason = reason }
            usage.update(event["usage"] as? [String: Any])
        case "message_stop":
            guard started, stopReason != nil, blocks.values.allSatisfy(\.closed) else { throw interrupted }
            finished = true
        case "error":
            throw ClaudeChatError.failure(
                status: 200, body: event, requestId: requestId ?? ClaudeWire.requestId(in: [:], body: event))
        default: break
        }
        return nil
    }
}

struct ClaudeHTTPTransport: ClaudeStreamingTransport {
    func send(_ request: URLRequest) async throws -> AgentsResponse {
        let (data, response) = try await NoRedirect.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return AgentsResponse(status: http.statusCode, headers: headers(http), body: data)
    }

    func open(_ request: URLRequest) async throws -> (
        status: Int, headers: [String: String], lines: AsyncThrowingStream<String, Error>
    ) {
        #if canImport(Darwin)
            let (bytes, response) = try await NoRedirect.session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                bytes.task.cancel()
                throw URLError(.badServerResponse)
            }
            let lines = AsyncThrowingStream<String, Error> { continuation in
                let reader = Task {
                    do {
                        var line: [UInt8] = []
                        var afterCR = false
                        for try await byte in bytes {
                            if byte == 10 || byte == 13 {
                                if byte == 13 || !afterCR {
                                    continuation.yield(String(decoding: line, as: UTF8.self))
                                    line.removeAll(keepingCapacity: true)
                                }
                            } else {
                                line.append(byte)
                            }
                            afterCR = byte == 13
                        }
                        if !line.isEmpty { continuation.yield(String(decoding: line, as: UTF8.self)) }
                        continuation.finish()
                    } catch { continuation.finish(throwing: error) }
                }
                continuation.onTermination = { _ in
                    reader.cancel()
                    bytes.task.cancel()
                }
            }
            return (http.statusCode, headers(http), lines)
        #else
            let response = try await send(request)
            let lines = AsyncThrowingStream<String, Error> { continuation in
                let text = String(decoding: response.body, as: UTF8.self)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                for line in text.components(separatedBy: "\n") { continuation.yield(line) }
                continuation.finish()
            }
            return (response.status, response.headers, lines)
        #endif
    }

    private func headers(_ response: HTTPURLResponse) -> [String: String] {
        Dictionary(
            response.allHeaderFields.compactMap { name, value in
                guard let name = name as? String, let value = value as? String else { return nil }
                return (name, value)
            }, uniquingKeysWith: { first, _ in first })
    }
}
