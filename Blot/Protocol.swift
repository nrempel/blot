import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Retrieved text can hide characters from the person reviewing it. Labels
/// mark it as evidence. This removes what a review cannot show.
enum Untrusted {
    private static func hidden(_ scalar: Unicode.Scalar) -> Bool {
        // Tag characters spell invisible ASCII. Embeddings, overrides and
        // isolates reorder the text beside them.
        (0xE0000...0xE007F).contains(scalar.value) || (0x202A...0x202E).contains(scalar.value)
            || (0x2066...0x2069).contains(scalar.value)
    }

    /// The copy sent to the model matches what the person could read.
    static func visible(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: hidden) else { return text }
        let scalars = Array(text.unicodeScalars)
        var kept = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            index += 1
            if !hidden(scalar) { kept.append(scalar) }
            // England, Scotland and Wales are a black flag, five tag letters and
            // a closing tag. These are the only flags iOS draws from tags.
            guard scalar.value == 0x1F3F4 else { continue }
            let code = scalars[index...].prefix { (0xE0061...0xE007A).contains($0.value) }
            let letters = String(
                String.UnicodeScalarView(code.compactMap { Unicode.Scalar($0.value - 0xE0000) }))
            guard ["gbeng", "gbsct", "gbwls"].contains(letters), code.endIndex < scalars.count,
                scalars[code.endIndex].value == 0xE007F
            else { continue }
            kept.append(contentsOf: scalars[index...code.endIndex])
            index = code.endIndex + 1
        }
        return String(kept)
    }

    /// One provider-supplied line shown beside a control.
    static func line(_ text: String) -> String {
        let first = text.prefix { !$0.isNewline }
        return String(
            String.UnicodeScalarView(
                first.unicodeScalars.filter {
                    !hidden($0) && $0.properties.generalCategory != .control
                        && !(0x200B...0x200F).contains($0.value) && $0.value != 0x2060 && $0.value != 0xFEFF
                        || $0.value == 0x200C || $0.value == 0x200D
                }))
    }

    /// A public DNS name exactly as displayed. Encoded separators, addresses
    /// and local names would show a different destination from the one opened.
    static func publicHost(_ url: URL) -> String? {
        guard url.scheme == "https", url.user == nil, url.password == nil,
            let host = url.host?.lowercased(), host.utf8.count <= 253,
            host.wholeMatch(
                of: #/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?/#) != nil
        else { return nil }
        // Foundation decodes the host. Require the same characters in the link.
        let rest = url.absoluteString.lowercased().dropFirst("https://".count)
        guard rest.hasPrefix(host), rest.dropFirst(host.count).first.map({ "/:?#".contains($0) }) ?? true
        else { return nil }
        return host
    }

    /// Rejects non-UTF-8 or deeply nested JSON before recursive decoders touch the stack.
    static func withinDepth(_ data: Data, limit: Int = 64) -> Bool {
        // Require valid UTF-8 with no NUL bytes so Foundation cannot reinterpret
        // the payload as UTF-16/UTF-32 and bypass the UTF-8 byte scan below.
        guard String(data: data, encoding: .utf8) != nil else { return false }
        var depth = 0
        var inString = false
        var escaped = false
        for byte in data {
            if byte == 0 { return false }
            if inString {
                if escaped {
                    escaped = false
                } else if byte == 0x5C {
                    escaped = true
                } else if byte == 0x22 {
                    inString = false
                }
                continue
            }
            switch byte {
            case 0x22: inString = true
            case 0x7B, 0x5B:
                depth += 1
                if depth > limit { return false }
            case 0x7D, 0x5D:
                if depth > 0 { depth -= 1 }
            default: break
            }
        }
        return true
    }
}

enum PlanPause: String, Codable {
    case limit, unavailable, access, ineligible

    var problem: Problem {
        switch self {
        case .limit: return .limit
        case .unavailable: return AccessFailure.unavailable.problem
        case .access: return AccessFailure.identity.problem
        case .ineligible: return AccessFailure.ineligible.problem
        }
    }
    static let usage = URL(string: "https://chatgpt.com/settings/usage")!
}

struct Problem: LocalizedError {
    enum StreamInterruption: String, Sendable {
        case offline = "Connection unavailable"
        case lost = "Connection lost"
        case changed = "Network changed"
        case stalled = "Stream stalled"
        case ended = "Connection ended"
        case unreachable = "Couldn’t reach OpenAI"

        var problem: Problem {
            var problem = Problem(rawValue + ". The reply may be incomplete.", recovery: .interrupted)
            problem.streamInterruption = self
            return problem
        }
    }

    enum Recovery: Equatable {
        case none, login, consent, declined, callbackFailed, interrupted, contextChanged, catalog
        case pause(PlanPause)
        case renewalDelayed(Date)
        case toolNeedsForeground
    }
    var diagnostic: RequestDiagnostic?
    var retryDenied = false
    var planRetryAfter: Date?
    var streamInterruption: StreamInterruption?
    var renewalFailed = false

    func received(_ response: URLResponse, now: Date = .now) -> Self {
        var problem = self
        let http = response as? HTTPURLResponse
        problem.retryDenied =
            retryDenied || http?.value(forHTTPHeaderField: "x-should-retry")?.lowercased() == "false"
        // A retry delay is a lower bound for another attempt. It says
        // nothing about the account’s remaining allowance or reset time.
        if let http, http.statusCode == 429 || http.statusCode == 503,
            recovery == .pause(.limit) || recovery == .pause(.unavailable),
            let value = http.value(forHTTPHeaderField: "Retry-After"),
            let seconds = AuthorizationUnavailable.retryDelay(value, now: now)
        {
            problem.planRetryAfter = now.addingTimeInterval(TimeInterval(seconds))
        }
        problem.diagnostic =
            (diagnostic ?? RequestDiagnostic(status: nil, shape: .stream, code: nil, parameter: nil))
            .identified(by: response)
        return problem
    }

    static func transport(_ error: URLError) -> Self {
        switch error.code {
        case .notConnectedToInternet:
            return Problem("You’re offline. Check your connection before retrying.", recovery: .interrupted)
        case .networkConnectionLost:
            return Problem("Connection lost. Delivery couldn’t be confirmed.", recovery: .interrupted)
        case .timedOut:
            return Problem("The request timed out. Delivery couldn’t be confirmed.", recovery: .interrupted)
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return Problem("Couldn’t reach OpenAI. Check your connection.", recovery: .interrupted)
        default:
            return Problem("Couldn’t confirm delivery. Check your connection before sending again.")
        }
    }
    let recovery: Recovery
    let message: String
    init(_ message: String, recovery: Recovery = .none) {
        self.message = message
        self.recovery = recovery
    }
    var errorDescription: String? { message }
    static let login = Problem("Sign in again to use your ChatGPT plan.", recovery: .login)
    static let limit = Problem(
        "Usage limit reached. Review your plan or Blot’s limit in ChatGPT settings.",
        recovery: .pause(.limit))
    static let interrupted = Problem(
        "The stream ended before completion. Delivery may be partial.", recovery: .interrupted)
    static let invalid = Problem("Couldn’t verify this sign-in. Start again.")
    var renewalDeadline: Date? {
        guard case .renewalDelayed(let deadline) = recovery else { return nil }
        return deadline
    }
    static func renewalDelayed(until date: Date) -> Problem {
        let time = date.formatted(date: .abbreviated, time: .standard)
        return Problem(
            "OpenAI asked Blot to wait before renewing this session. Try again after " + time + ".",
            recovery: .renewalDelayed(date))
    }
    static func renewalFailure(_ message: String) -> Problem {
        var problem = Problem(message, recovery: .interrupted)
        problem.renewalFailed = true
        return problem
    }
    static let uncertainRenewal = Problem(
        "Blot couldn’t confirm the renewed session. Sign in again with the same ChatGPT account.",
        recovery: .login)
    static let unconfirmedSignOut = Problem(
        "Signed out locally. Couldn’t confirm revocation. Disconnect Blot in ChatGPT Settings.")
    static let planOff = Problem(
        "You’re signed in. ChatGPT plan usage is off. Enable it when you’re ready to send.",
        recovery: .consent)
    static let incompleteCallback = Problem(
        "ChatGPT returned an incomplete sign-in. Start again. Your draft is saved.", recovery: .callbackFailed
    )
    static let wrongRegistration = Problem(
        "This sign-in doesn’t match the saved registration. Try again with the original ChatGPT account.",
        recovery: .callbackFailed)
    static let denied = Problem(
        "ChatGPT plan access wasn’t granted. Your draft is saved.", recovery: .declined)
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    static let session = makeSession(requestTimeout: 60)

    static func makeSession(requestTimeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Fixed provider destinations. Public discovery is never allowed to
/// redirect a sign-in, token exchange or signing-key request.
enum ChatGPTIdentity {
    static let issuer = "https://auth.openai.com"
    static let authorization = URL(string: issuer + "/api/accounts/authorize")!
    static let token = URL(string: issuer + "/api/accounts/oauth/token")!
    static let discovery = URL(string: issuer + "/.well-known/openid-configuration")!
    static let keys = URL(string: issuer + "/.well-known/jwks.json")!

    static func revocation(in data: Data) throws -> URL {
        guard Untrusted.withinDepth(data) else { throw Problem.invalid }
        let config = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let address = config?["revocation_endpoint"] as? String, let url = URL(string: address),
            url.scheme == "https", url.host == authorization.host, url.port == nil, url.user == nil,
            url.password == nil, url.fragment == nil, !url.path.isEmpty
        else { throw Problem.invalid }
        return url
    }
}

struct Attempt {
    let generation: UUID?
    let registration: String?
    let savedClient: String?
    let host: String
    let state = UUID().uuidString
    let nonce = UUID().uuidString
    let verifier = UUID().uuidString + UUID().uuidString
    let redirect: String
    let askAgain: Bool
    let identityHint: String?

    func validate() throws {
        guard let port = URLComponents(string: redirect)?.port, (1...65535).contains(port),
            redirect == "http://127.0.0.1:\(port)/auth/callback", !host.isEmpty,
            savedClient == nil || savedClient == registration,
            registration != "", registration != "dynamic_agent_client"
        else { throw Problem.invalid }
    }

    func authorization(challenge: String) throws -> URL {
        try validate()
        var url = URLComponents(url: ChatGPTIdentity.authorization, resolvingAgainstBaseURL: false)!
        var fields = [
            "client_id": registration ?? "dynamic_agent_client", "ext_agent_host_id": host,
            "response_type": "code", "redirect_uri": redirect, "state": state, "nonce": nonce,
            "resource": "https://api.openai.com/v1", "code_challenge_method": "S256",
            "code_challenge": challenge,
            "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
        ]
        if registration == nil { fields["agent_name_hint"] = "Blot" }
        if askAgain { fields["prompt"] = "consent" }
        if savedClient != nil, let identityHint { fields["id_token_hint"] = identityHint }
        url.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let result = url.url else { throw Problem.invalid }
        return result
    }
}

struct ExpiredCode: Error {}

/// An unavailable authentication service does not establish revocation or
/// tell us anything about the subscriber's plan allowance.
struct AuthorizationUnavailable: Error {
    var throttled = false
    var retryAfter: Int?

    var retryMessage: String {
        guard let retryAfter else { return "Try again later." }
        let minutes = (retryAfter + 59) / 60
        return minutes == 1 ? "Try again in a minute." : "Try again in \(minutes) minutes."
    }

    // Accept bounded delta-seconds and the standard HTTP date format.
    // Never persist or display arbitrary response header text.
    static func retryDelay(_ value: String, now: Date = .now, maximum: Int = 3600) -> Int? {
        if value.utf8.count <= String(maximum).utf8.count, value.utf8.allSatisfy({ (48...57).contains($0) }),
            let seconds = Int(value), (1...maximum).contains(seconds)
        {
            return seconds
        }
        guard value.utf8.count == 29 else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        guard let date = parser.date(from: value), parser.string(from: date) == value else { return nil }
        let delay = Int(date.timeIntervalSince(now).rounded(.up))
        return (1...maximum).contains(delay) ? delay : nil
    }

    static func check(_ response: URLResponse, code: String? = nil) throws {
        guard let http = response as? HTTPURLResponse else { return }
        // Only a recognized code can establish a plan limit at the OAuth
        // endpoint. A generic 429 here or at JWKS is a temporary throttle.
        let throttled = http.statusCode == 429 && AccessFailure.classify(code: code) == nil
        guard throttled || (500...599).contains(http.statusCode) else { return }
        let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap { retryDelay($0) }
        throw AuthorizationUnavailable(throttled: throttled, retryAfter: delay)
    }
}

enum TokenExchange {
    case authorization(Attempt, Callback)
    case refresh(client: String, secret: String)

    func perform(
        using read: (URLRequest) async throws -> (Data, URLResponse) = {
            try await NoRedirect.session.data(for: $0)
        }
    ) async throws -> Tokens {
        var fields = ["resource": "https://api.openai.com/v1"]
        switch self {
        case .authorization(let attempt, let callback):
            try attempt.validate()
            guard attempt.state == callback.state,
                attempt.registration == nil || attempt.registration == callback.client
            else { throw Problem.invalid }
            fields["grant_type"] = "authorization_code"
            fields["client_id"] = callback.client
            fields["code"] = callback.code
            fields["code_verifier"] = attempt.verifier
            fields["redirect_uri"] = attempt.redirect
        case .refresh(let client, let secret):
            guard !client.isEmpty, client != "dynamic_agent_client", !secret.isEmpty else {
                throw Problem.invalid
            }
            fields["grant_type"] = "refresh_token"
            fields["client_id"] = client
            fields["refresh_token"] = secret
        }
        let url = ChatGPTIdentity.token
        let (data, response) = try await read(Self.form(url, fields))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let nested = envelope?["error"] as? [String: Any]
            let code = envelope?["error"] as? String ?? nested?["code"] as? String
            try AuthorizationUnavailable.check(response, code: code)
            if code == "invalid_grant", case .authorization = self {
                throw ExpiredCode()
            }
            if let reason = AccessFailure.classify(
                code: code, status: (response as? HTTPURLResponse)?.statusCode)
            {
                throw reason
            }
            throw Problem("Couldn’t renew authorization. Try signing in again.")
        }
        var result = try JSONDecoder().decode(Tokens.self, from: data)
        result.saved = Date()
        guard result.tokenType.lowercased() == "bearer", !result.accessToken.isEmpty,
            result.expiresIn.isFinite, result.expiresIn > 0
        else {
            throw Problem.invalid
        }
        return result
    }

    static func form(_ url: URL, _ fields: [String: String], timeout: TimeInterval = 60)
        -> URLRequest
    {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(
            fields.map { key, value in
                key + "=" + (value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            }.joined(separator: "&").utf8)
        return request
    }
}

extension Tokens {
    static func revoke(
        client: String, refresh: String, using read: (URLRequest) async throws -> (Data, URLResponse)
    ) async throws {
        let discovery = ChatGPTIdentity.discovery
        let (data, response) = try await read(URLRequest(url: discovery, timeoutInterval: 8))
        guard response.url == discovery else { throw Problem.invalid }
        try Sessions.checkStatus((response as? HTTPURLResponse)?.statusCode)
        let url = try ChatGPTIdentity.revocation(in: data)
        let request = TokenExchange.form(
            url,
            [
                "client_id": client, "token": refresh, "token_type_hint": "refresh_token",
            ], timeout: 8)
        let (receipt, result) = try await read(request)
        guard result.url == url else { throw Problem.invalid }
        try Sessions.checkStatus((result as? HTTPURLResponse)?.statusCode)
        // Only the documented empty 200 confirms remote sign-out. Keep an
        // unexpected success body out of diagnostics and out of the retry loop.
        guard receipt.isEmpty else { throw Problem.invalid }
    }
}

/// Frame a single browser request before inspecting any OAuth fields. Only
/// the loopback authority advertised for this attempt is a valid destination.
enum BrowserRequest: Equatable {
    case incomplete, reject
    case get(String)

    static func read(_ bytes: Data, redirect: String) -> Self {
        guard bytes.count <= 16_384 else { return .reject }
        guard let end = bytes.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard end.upperBound == bytes.endIndex,
            let header = String(data: bytes[..<end.lowerBound], encoding: .utf8),
            let port = URLComponents(string: redirect)?.port,
            redirect == "http://127.0.0.1:\(port)/auth/callback"
        else { return .reject }
        let lines = header.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "GET", parts[2] == "HTTP/1.1",
            parts[1].hasPrefix("/"), parts[1].utf8.allSatisfy({ (33...126).contains($0) })
        else { return .reject }
        var matched = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                !line.contains(where: { $0 == "\r" || $0 == "\n" })
            else { return .reject }
            let name = line[..<colon].lowercased()
            guard !name.contains(where: { $0.isWhitespace }) else { return .reject }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch name {
            case "host":
                guard !matched, value == "127.0.0.1:\(port)" else { return .reject }
                matched = true
            case "transfer-encoding": return .reject
            case "content-length" where value != "0": return .reject
            default: break
            }
        }
        return matched ? .get(String(parts[1])) : .reject
    }

    static let acknowledgement = Data(
        ("HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\n"
            + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n"
            + "Connection: close\r\n\r\nReturn to Blot.").utf8)
}

struct Callback {
    fileprivate let state: String
    let code: String
    let client: String

    /// Ignore unrelated traffic. Finish a matching attempt even on a provider failure.
    static func receive(_ path: String, state: String, registered: String?) -> Result<Self, Problem>? {
        do {
            return .success(try Self(path, state: state, registered: registered))
        } catch let problem as Problem
            where problem.recovery == .declined || problem.recovery == .callbackFailed
        {
            return .failure(problem)
        } catch {
            return nil
        }
    }

    init(_ path: String, state: String, registered: String?) throws {
        // Only one unambiguous state can finish the browser presentation.
        guard path.hasPrefix("/auth/callback?"), let parts = URLComponents(string: path),
            parts.fragment == nil, let items = parts.queryItems, !state.isEmpty,
            items.filter({ $0.name == "state" }).map(\.value) == [state]
        else { throw Problem.invalid }
        guard Set(items.map(\.name)).count == items.count else { throw Problem.incompleteCallback }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = items.first(where: { $0.name == "error" }) {
            // Never present error_description or echo unknown callback fields.
            switch error.value {
            case "access_denied": throw Problem.denied
            case "server_error", "temporarily_unavailable":
                throw Problem(
                    "ChatGPT couldn’t finish signing you in. Try again later. Your draft is saved.",
                    recovery: .callbackFailed)
            default: throw Problem.incompleteCallback
            }
        }
        let issued = items.first { $0.name == "client_id" }
        guard let code = value("code"), !code.isEmpty,
            let client = issued == nil ? registered : issued?.value,
            !client.isEmpty, client != "dynamic_agent_client"
        else { throw Problem.incompleteCallback }
        guard registered == nil || registered == client else { throw Problem.wrongRegistration }
        self.state = state
        self.code = code
        self.client = client
    }
}

/// Ephemeral support information. Never include arbitrary detail or message text.
struct RequestDiagnostic: Equatable {
    enum Shape: String { case empty, detail, structured, stream, truncated, unknown }
    let status: Int?
    let shape: Shape
    let code: String?
    let parameter: String?
    let requestID: String?

    init(status: Int?, shape: Shape, code: String?, parameter: String?, requestID: String? = nil) {
        self.status = status
        self.shape = shape
        self.code = AccessFailure.classify(code: code) == nil ? nil : code
        self.parameter = parameter.flatMap {
            ["model", "tools", "tool_choice", "service_tier", "input", "instructions", "stream", "store"]
                .contains($0) ? $0 : nil
        }
        self.requestID = Self.safeID(requestID)
    }

    private static func safeID(_ value: String?) -> String? {
        guard let value, value.hasPrefix("req_"), (5...128).contains(value.utf8.count),
            value.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
                    || $0 == 95
            })
        else { return nil }
        return value
    }

    func identified(by response: URLResponse) -> Self {
        let http = response as? HTTPURLResponse
        return Self(
            status: http?.statusCode, shape: shape, code: code, parameter: parameter,
            requestID: http?.value(forHTTPHeaderField: "x-request-id"))
    }

    var summary: String {
        var lines = [status.map { "HTTP " + String($0) + " · " + shape.rawValue } ?? shape.rawValue]
        if let code { lines.append(code) }
        if let parameter { lines.append("Parameter · " + parameter) }
        if let requestID { lines.append("Request ID · " + requestID) }
        return lines.joined(separator: "\n")
    }
}

struct StreamEvent: Decodable {
    struct Response: Decodable {
        struct Failure: Decodable { let code, param: String? }
        struct Incomplete: Decodable {
            let reason: String?
        }
        let error: Failure?
        let id: String?
        let incompleteDetails: Incomplete?
        enum CodingKeys: String, CodingKey {
            case error, id
            case incompleteDetails = "incomplete_details"
        }
    }
    let type: String
    let delta: String?
    let response: Response?
    let error: Response.Failure?
    let code, param: String?

    enum Action: Equatable {
        case append(String)
        case started, complete, ignore
    }
    // A terminal incomplete event differs from a dropped connection. Keep only
    // fixed guidance, never the raw provider reason or unfinished output items.
    private var incompleteProblem: Problem {
        switch response?.incompleteDetails?.reason {
        case "max_output_tokens":
            Problem("The answer reached its length limit. Ask for a shorter answer or one section at a time.")
        case "max_messages":
            Problem("This response reached its message limit. Start a new question with the essentials.")
        case "content_filter":
            Problem("OpenAI stopped this response because of a content filter.")
        case "reasoning_deadline_exceeded":
            Problem("The model ran out of time. Try asking one part of the question at a time.")
        default:
            Problem("OpenAI marked this response incomplete. Review the request before asking again.")
        }
    }

    /// One reader per HTTP response. The follow-up after a tool has its own ID.
    /// Keep provider identifiers in memory only and compare their exact bytes.
    struct Reader {
        private var identifier: String?

        mutating func read(_ line: String) throws -> Action {
            guard line.hasPrefix("data:") else { return .ignore }
            let payload = Data(line.dropFirst(5).utf8)
            guard Untrusted.withinDepth(payload) else { throw Problem.interrupted }
            let value = try JSONDecoder().decode(StreamEvent.self, from: payload)
            // A denial still pauses the plan even if its envelope is inconsistent.
            let action = try StreamEvent.action(value)
            if action == .complete, value.response?.incompleteDetails != nil { throw Problem.interrupted }
            if let id = value.response?.id {
                guard !id.isEmpty, id.utf8.count <= 512,
                    identifier?.utf8.elementsEqual(id.utf8) != false
                else { throw Problem.interrupted }
                identifier = id
            } else if value.type == "response.completed", identifier != nil {
                throw Problem.interrupted
            }
            return action
        }
    }

    static func read(_ line: String) throws -> Action {
        var reader = Reader()
        return try reader.read(line)
    }

    private static func action(_ value: Self) throws -> Action {
        switch value.type {
        case "response.created", "response.in_progress":
            guard let response = value.response, response.error == nil,
                let id = response.id, !id.isEmpty
            else { return .ignore }
            return .started
        case "response.output_text.delta", "response.refusal.delta":
            guard let delta = value.delta else { throw Problem.interrupted }
            return delta.isEmpty ? .ignore : .append(delta)
        case "response.completed": return .complete
        case "response.failed", "error", "response.incomplete":
            let failure = value.response?.error ?? value.error
            let code = failure?.code ?? value.code
            var problem =
                AccessFailure.classify(code: code)?.problem
                ?? (value.type == "response.incomplete" ? value.incompleteProblem : Problem.interrupted)
            problem.diagnostic = RequestDiagnostic(
                status: nil, shape: .stream, code: code,
                parameter: failure?.param ?? value.param)
            throw problem
        default: return .ignore
        }
    }
}

/// Only a completed response may fill in a missing tail. A mismatch must
/// leave the visible partial answer intact and must never authorize a tool.
struct StreamCompletion {
    let output: [[String: Any]]
    let tail: String

    init(line: String, received: String) throws {
        let payload = Data(line.dropFirst(5).utf8)
        guard line.hasPrefix("data:"), Untrusted.withinDepth(payload),
            let event = try JSONSerialization.jsonObject(with: payload)
                as? [String: Any],
            event["type"] as? String == "response.completed",
            let response = event["response"] as? [String: Any],
            response["status"] == nil || response["status"] as? String == "completed",
            response["error"] == nil || response["error"] is NSNull,
            response["incomplete_details"] == nil || response["incomplete_details"] is NSNull,
            let items = response["output"] as? [[String: Any]]
        else { throw Problem.interrupted }
        var text = ""
        for item in items {
            guard let kind = item["type"] as? String else { throw Problem.interrupted }
            guard item["status"] == nil || item["status"] as? String == "completed" else {
                throw Problem.interrupted
            }
            if kind == "function_call" || kind == "reasoning" { continue }
            guard kind == "message", item["role"] as? String == "assistant",
                let parts = item["content"] as? [[String: Any]]
            else { throw Problem.interrupted }
            for part in parts {
                switch part["type"] as? String {
                case "output_text":
                    guard let value = part["text"] as? String else { throw Problem.interrupted }
                    text += value
                case "refusal":
                    guard let value = part["refusal"] as? String else { throw Problem.interrupted }
                    text += value
                default: throw Problem.interrupted
                }
            }
        }
        // Token boundaries can split a composed character. Compare bytes,
        // not grapheme counts, to preserve combining marks and joined emoji.
        guard text.utf8.starts(with: received.utf8) else { throw Problem.interrupted }
        tail = String(decoding: text.utf8.dropFirst(received.utf8.count), as: UTF8.self)
        output = items
    }
}

actor PublicHistoryCache {
    struct Entry: Codable {
        let key: String
        let etag: String
        let body: Data
        let hasNextPage: Bool
    }

    static let shared = PublicHistoryCache(
        file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Blot", isDirectory: true).appendingPathComponent("public-github-v1.json")
    )

    /// Keeps nothing. Reads made with a connected account use this, so private
    /// repository data is never written to disk or offered to another reader.
    static let none = PublicHistoryCache(file: nil)

    private let file: URL?
    private let byteLimit: Int
    private let entryLimit = 32

    init(file: URL?, byteLimit: Int = 512 * 1024) {
        self.file = file
        self.byteLimit = byteLimit
    }

    private func entries() -> [Entry] {
        guard let file, let handle = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: byteLimit + 1), data.count <= byteLimit
        else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    func entry(for key: String) -> Entry? {
        entries().first { $0.key == key }
    }

    func replace(_ key: String, with entry: Entry?) {
        guard let file else { return }
        var entries = entries()
        let previousCount = entries.count
        entries.removeAll { $0.key == key }
        if let entry, entry.body.count <= byteLimit { entries.insert(entry, at: 0) }
        if entry == nil && previousCount == entries.count { return }
        entries = Array(entries.prefix(entryLimit))
        let encoder = JSONEncoder()
        while let data = try? encoder.encode(entries) {
            if data.count <= byteLimit {
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: [.atomic, .completeFileProtection])
                return
            }
            guard !entries.isEmpty else { return }
            entries.removeLast()
        }
    }
}

struct PublicHistory {
    struct Commit: Decodable {
        struct Detail: Decodable {
            struct Stamp: Decodable { let date: String? }
            let message: String
            let committer: Stamp?
        }
        let sha: String
        let commit: Detail
    }

    private struct CommitPreview: Codable {
        let id: String
        let title: String
        let committed: Date?
    }
    let repo: String
    let until: Date
    let since: Date

    // Match GitHub's second-resolution query, even when the phone clock has fractions.
    var window: DateInterval {
        DateInterval(
            start: Date(timeIntervalSince1970: since.timeIntervalSince1970.rounded(.down)),
            end: Date(timeIntervalSince1970: until.timeIntervalSince1970.rounded(.down)))
    }

    /// Narrow a capped preview from the oldest boundary. Leave room to move
    /// past the one-second overlap when continuing a prior review.
    static func earlierHalf(_ repo: String, window: DateInterval) -> PublicHistory? {
        guard window.duration >= 4 else { return nil }
        let midpoint = window.start.addingTimeInterval((window.duration / 2).rounded(.down))
        return try? PublicHistory(repo, since: window.start, until: midpoint)
    }

    static func continuing(_ repo: String, from end: Date, now: Date = .now) throws -> PublicHistory {
        guard end <= now else { throw Problem("The saved review is in the future. Check the date.") }
        return try PublicHistory(repo, since: end.addingTimeInterval(-1), until: now)
    }

    init(_ repo: String, since: Date? = nil, until: Date = Date()) throws {
        let start = since ?? until.addingTimeInterval(-7 * 86400)
        guard start < until else { throw Problem("Choose a date before the end of this review.") }
        guard repo.wholeMatch(of: #/[a-zA-Z0-9-]{1,39}\/[a-zA-Z0-9_.-]{1,100}/#) != nil,
            !repo.hasSuffix("/."), !repo.hasSuffix("/..")
        else {
            throw Problem("Use a public GitHub address like owner/project.")
        }
        self.repo = repo
        self.until = until
        self.since = start
    }

    /// Never fetch a suggested URL. Only the validated owner/name is used on our fixed API origin.
    static func suggestedRepos(in text: String) -> [String] {
        var results = [String]()
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            let raw = token.trimmingCharacters(in: CharacterSet(charactersIn: "().,;<>[]!?"))
            guard let url = URLComponents(string: raw), url.scheme?.lowercased() == "https",
                url.host?.lowercased() == "github.com", url.user == nil, url.password == nil, url.port == nil
            else { continue }
            let path = url.percentEncodedPath.split(separator: "/")
            guard path.count >= 2 else { continue }
            var repo = String(path[0]) + "/" + String(path[1])
            if repo.hasSuffix(".git") { repo.removeLast(4) }
            guard (try? PublicHistory(repo)) != nil,
                !results.contains(where: { $0.caseInsensitiveCompare(repo) == .orderedSame })
            else { continue }
            results.append(repo)
        }
        return results
    }

    struct ReviewDates: Equatable {
        var start: Date
        var through: Date

        /// Resolve calendar days on approval. Midnight-to-midnight is not always 24 hours.
        func history(_ repo: String, now: Date = .now, calendar: Calendar = .current) throws -> PublicHistory
        {
            let since = calendar.startOfDay(for: start)
            let last = calendar.startOfDay(for: through)
            guard since <= last, last <= now, let end = calendar.dateInterval(of: .day, for: last)?.end
            else { throw Problem("Choose an end date on or after the start and no later than today.") }
            let until = min(now, end.addingTimeInterval(-1))
            guard since.timeIntervalSince1970 >= 0, until.timeIntervalSince1970 < 4_102_444_800
            else { throw Problem("Choose dates between 1970 and 2099.") }
            return try PublicHistory(repo, since: since, until: until)
        }
    }

    /// Only interpret a single unambiguous, whole-day expression. A URL path,
    /// a time of day or a second date must not silently alter the selection.
    static func suggestedDates(_ text: String, now: Date = .now, calendar: Calendar = .current)
        -> ReviewDates?
    {
        let words = text.lowercased().split(whereSeparator: { $0.isWhitespace })
            .filter { !$0.contains("://") }
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
        let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let today = calendar.startOfDay(for: now)
        let candidates = words.indices.filter {
            days.contains(words[$0]) || ["today", "yesterday"].contains(words[$0])
                || words[$0].wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil
        }
        guard candidates.count == 1, let i = candidates.first, i == words.count - 1 else { return nil }
        let word = words[i]
        guard words.allSatisfy({ !["before", "until", "between", "through", "after", "from"].contains($0) })
        else { return nil }
        let since = i > 0 && words[i - 1] == "since"
        let last = i > 0 && words[i - 1] == "last"
        let sinceLast = last && i > 1 && words[i - 2] == "since"
        let start: Date
        if word == "today" {
            start = today
        } else if word == "yesterday" {
            guard let date = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }
            start = calendar.startOfDay(for: date)
        } else if let weekday = days.firstIndex(of: word) {
            guard since || last else { return nil }
            let distance = (calendar.component(.weekday, from: now) - 1 - weekday + 7) % 7
            guard let date = calendar.date(byAdding: .day, value: distance == 0 ? -7 : -distance, to: today)
            else { return nil }
            start = calendar.startOfDay(for: date)
        } else {
            guard since || (i > 0 && words[i - 1] == "on") else { return nil }
            let fields = word.split(separator: "-").compactMap { Int($0) }
            var iso = Calendar(identifier: .gregorian)
            iso.timeZone = calendar.timeZone
            guard fields.count == 3, (1970...2099).contains(fields[0]),
                let date = iso.date(from: DateComponents(year: fields[0], month: fields[1], day: fields[2])),
                iso.component(.month, from: date) == fields[1], iso.component(.day, from: date) == fields[2],
                date <= now
            else { return nil }
            start = iso.startOfDay(for: date)
        }
        return ReviewDates(start: start, through: since || sinceLast ? today : start)
    }

    var range: String {
        let interval = DateIntervalFormatter()
        interval.locale = .current
        interval.timeZone = TimeZone(secondsFromGMT: 0)
        interval.dateStyle = .medium
        interval.timeStyle = .short
        return interval.string(from: since, to: until) + " UTC"
    }

    private static func title(_ message: String) -> String {
        let first = Untrusted.line(String(message.prefix(160)))
        return first.replacingOccurrences(
            of: #"(?i)(github_pat_|gh[pousr]_|sk-|bearer |password|token|secret|api[_-]?key).*"#,
            with: "[redacted]", options: .regularExpression)
    }

    func decode(_ data: Data) throws -> [Evidence] {
        try evidence(from: Self.commitPreviews(data))
    }

    private static func commitPreviews(_ data: Data) throws -> [CommitPreview] {
        guard Untrusted.withinDepth(data) else { throw Problem("Invalid commit information.") }
        return try JSONDecoder().decode([Commit].self, from: data).map { item in
            guard item.sha.utf8.count == 40, item.sha.allSatisfy({ $0.isASCII && $0.isHexDigit })
            else {
                throw Problem("Invalid commit information.")
            }
            let title = Self.title(item.commit.message)
            let committed = item.commit.committer?.date.flatMap { ISO8601DateFormatter().date(from: $0) }
            return CommitPreview(id: item.sha, title: title, committed: committed)
        }
    }

    private func evidence(from rows: [CommitPreview]) throws -> [Evidence] {
        try rows.map { row in
            guard let url = URL(string: "https://github.com/\(repo)/commit/\(row.id)") else {
                throw Problem("Invalid commit information.")
            }
            return Evidence(id: row.id, title: row.title, url: url, committed: row.committed)
        }
    }

    typealias Read = (URLRequest) async throws -> (Data, URLResponse)

    struct RateLimit: Error {
        let reset: Date?

        init?(_ response: HTTPURLResponse, now: Date = .now) {
            let exhausted = response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
            guard exhausted || [403, 429].contains(response.statusCode) else { return nil }
            let reset: Date? =
                exhausted
                ? response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap { value in
                    guard value.utf8.count <= 10, let epoch = Int64(value) else { return nil }
                    let date = Date(timeIntervalSince1970: TimeInterval(epoch))
                    return date > now ? date : nil
                } : nil
            let retry = response.value(forHTTPHeaderField: "Retry-After")
                .flatMap { AuthorizationUnavailable.retryDelay($0, now: now, maximum: 7 * 86400) }
                .map { now.addingTimeInterval(TimeInterval($0)) }
            self.reset = [reset, retry].compactMap { $0 }.max()
        }

        var message: String {
            guard let reset else { return "GitHub limited access. Try later or paste changes." }
            let time = reset.formatted(
                date: Calendar.current.isDateInToday(reset) ? .omitted : .abbreviated, time: .shortened)
            return "GitHub allows more checks at \(time)."
        }
    }

    struct Result {
        let rows: [Evidence]
        let incomplete: Bool
        var missingSecondPage = false
        var rateLimit: RateLimit?
    }

    private func response<Value: Codable>(
        for original: URLRequest, cache: PublicHistoryCache, using read: Read,
        failure: (Int?) -> Problem, decode: (Data) throws -> Value
    ) async throws -> (value: Value, more: Bool, rateLimit: RateLimit?) {
        var request = original
        var parts = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        parts.path = parts.path.lowercased()
        let key = parts.string!
        let cached = await cache.entry(for: key)
        let cachedValue = cached.flatMap { try? JSONDecoder().decode(Value.self, from: $0.body) }
        if cachedValue != nil { request.setValue(cached?.etag, forHTTPHeaderField: "If-None-Match") }
        try Task.checkCancellation()
        let (data, response) = try await read(request)
        try Task.checkCancellation()
        let http = response as? HTTPURLResponse
        let limit = http.flatMap { RateLimit($0) }
        let link = http?.value(forHTTPHeaderField: "Link")
        let more = link.map { $0.contains("rel=\"next\"") }
        if http?.statusCode == 304, let cachedValue {
            return (cachedValue, more ?? cached?.hasNextPage ?? false, limit)
        }
        guard http?.statusCode == 200 else {
            if let limit { throw limit }
            throw failure(http?.statusCode)
        }
        let value = try decode(data)
        var entry: PublicHistoryCache.Entry?
        if let etag = http?.value(forHTTPHeaderField: "ETag"), !etag.isEmpty, etag.utf8.count <= 1024,
            let body = try? JSONEncoder().encode(value)
        {
            entry = .init(key: key, etag: etag, body: body, hasNextPage: more == true)
        }
        await cache.replace(key, with: entry)
        try Task.checkCancellation()
        return (value, more == true, limit)
    }

    func read(
        cache: PublicHistoryCache = .shared,
        using read: Read = { try await NoRedirect.session.data(for: $0) }
    ) async throws -> Result {
        try await readPages(cache: cache, using: read)
    }

    func readPages(
        after first: [Evidence] = [], cache: PublicHistoryCache = .shared, using read: Read,
        checkpoint: @MainActor ([Evidence]) -> Bool = { _ in true }
    ) async throws -> Result {
        var results = first
        var seen = Set(first.map { $0.id.lowercased() })
        // The default branch could have changed during a pause. Never certify
        // coverage from pages fetched on opposite sides of an interruption.
        var inconsistent = !first.isEmpty
        for page in (first.isEmpty ? 1 : 2)...2 {
            if page == 2 && first.isEmpty {
                try Task.checkCancellation()
                guard await checkpoint(results) else { throw CancellationError() }
            }
            try Task.checkCancellation()
            var parts = URLComponents(string: "https://api.github.com/repos/\(repo)/commits")!
            let iso = ISO8601DateFormatter()
            parts.queryItems = [
                URLQueryItem(name: "since", value: iso.string(from: window.start)),
                URLQueryItem(name: "until", value: iso.string(from: window.end)),
                URLQueryItem(name: "per_page", value: "20"),
                URLQueryItem(name: "page", value: String(page)),
            ]
            var request = URLRequest(url: parts.url!)
            request.setValue("Blot-iOS", forHTTPHeaderField: "User-Agent")
            do {
                let (value, more, limit) = try await response(
                    for: request, cache: cache, using: read,
                    failure: { status in
                        if status == 401 {
                            return Problem(
                                "GitHub denied this public read. Try again later or paste changes.")
                        }
                        return Problem("Can’t read this public repository. Check the name or paste changes.")
                    }, decode: Self.commitPreviews)
                let rows = try evidence(from: value)
                guard rows.count <= 20, !rows.isEmpty || !more else {
                    throw Problem("GitHub returned inconsistent pages. Check a shorter period.")
                }
                // The default branch can move between reads. A repeated SHA
                // may displace a different commit, leaving an unseen gap.
                for row in rows where row.committed.map(window.contains) != false {
                    if seen.insert(row.id.lowercased()).inserted {
                        results.append(row)
                    } else {
                        inconsistent = true
                    }
                }
                let dates = rows.compactMap(\.committed)
                let covered =
                    dates.count == rows.count && dates.last.map { $0 < window.start } == true
                    && zip(dates, dates.dropFirst()).allSatisfy { $0 >= $1 }
                if covered || !more {
                    return Result(rows: results, incomplete: inconsistent, rateLimit: limit)
                }
                if let limit {
                    return Result(
                        rows: results, incomplete: true, missingSecondPage: page == 1, rateLimit: limit)
                }
            } catch {
                try Task.checkCancellation()
                let limit = error as? RateLimit
                if results.isEmpty, let limit { throw Problem(limit.message) }
                if results.isEmpty { throw error }
                return Result(rows: results, incomplete: true, missingSecondPage: true, rateLimit: limit)
            }
        }
        return Result(rows: results, incomplete: true)
    }
}

enum AccessFailure: Error, Equatable {
    case revoked, limit, unavailable, restricted, ineligible, unsupported, configuration, permission,
        identity, route, throttled

    static func classify(code: String?, status: Int? = nil) -> AccessFailure? {
        switch code {
        case "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
            "refresh_token_invalidated", "refresh_token_reused":
            return .revoked
        case "subscription_sharing_usage_limit_exceeded": return .limit
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable":
            return .unavailable
        case "subscription_sharing_unsupported_capability": return .unsupported
        case "subscription_sharing_user_not_eligible": return .ineligible
        case "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context":
            return .permission
        case "subscription_sharing_invalid_user": return .identity
        case "subscription_sharing_route_not_supported": return .route
        case "invalid_client": return .configuration
        default:
            switch status {
            case 401: return .identity
            case 403: return .restricted
            // Only the documented code establishes a usage limit.
            case 429: return .throttled
            case 503: return .unavailable
            default: return nil
            }
        }
    }

    var problem: Problem {
        switch self {
        case .revoked: return .login
        case .limit: return .limit
        case .unavailable:
            return Problem(
                "Plan availability couldn’t be checked. Try later.", recovery: .pause(.unavailable))
        case .throttled:
            return Problem(
                "OpenAI is limiting requests right now. Nothing was resent. Try later.",
                recovery: .pause(.unavailable))
        case .ineligible:
            return Problem(
                "This ChatGPT account or workspace isn’t eligible for plan use in Blot. Choose another account or check your workspace policy.",
                recovery: .pause(.ineligible))
        case .restricted: return Problem("This account, workspace or region doesn’t allow this request.")
        case .unsupported:
            return Problem(
                "This request includes an unsupported option. Review the selected model and tools.")
        case .permission:
            return Problem(
                "ChatGPT didn’t authorize this operation. Check the selected workspace and plan permissions.")
        case .identity:
            return Problem(
                "ChatGPT couldn’t verify access. Check the selected account and its plan permissions.",
                recovery: .pause(.access))
        case .route:
            return Problem("This version of Blot used an unsupported OpenAI route. Check for an app update.")
        case .configuration:
            return Problem("OpenAI didn’t accept this app registration. Check for an app update.")
        }
    }
}

struct Grant {
    static func permitsInference(_ scope: String) -> Bool {
        let scopes = Set(scope.split(separator: " "))
        return scopes.contains("chatgpt.tokens.use.direct") && scopes.contains("resource.invoke")
    }
}

/// No expression evaluator. The worker can only supply bounded decimal strings.
struct Calculation: Codable, Equatable {
    enum Operation: String, CaseIterable, Codable {
        case sum, average, median, subtract, multiply, divide
        case percentOf = "percent_of"
        case change = "percent_change"
    }

    let expression: String
    let value: String
    let rounded: Bool
    private(set) var steps: [String]?
    var equation: String {
        if let steps {
            return steps.enumerated().map { "\($0.offset + 1). " + $0.element }.joined(separator: "\n")
        }
        return expression + (rounded ? " ≈ " : " = ") + value
    }

    private static let instructions =
        "Use 2 to 20 values for sum, average (arithmetic mean) or median, otherwise exactly two in order. percent_of takes rate then base. percent_change takes positive starting value then ending value. Use plain decimal strings with up to 12 integer and 6 fractional digits. No units or commas."
    private static let parameters: [String: Any] = [
        "type": "object", "additionalProperties": false,
        "properties": [
            "operation": ["type": "string", "enum": Operation.allCases.map(\.rawValue)] as [String: Any],
            "values": ["type": "array", "items": ["type": "string"]] as [String: Any],
        ], "required": ["operation", "values"],
    ]

    static let definition: [String: Any] = [
        "type": "function", "name": "calculate", "strict": true,
        "description": "Check decimal arithmetic. " + instructions,
        "parameters": parameters,
    ]

    static let stepsDefinition: [String: Any] = [
        "type": "function", "name": "calculate_steps", "strict": true,
        "description": "Check 2 to 6 calculations in order. " + instructions
            + " An input like $1 uses the exact numeric result of step 1. Only refer to earlier steps within the same digit limits. A percent change of 12% supplies 12. Never reference a rounded result.",
        "parameters": [
            "type": "object", "additionalProperties": false,
            "properties": ["steps": ["type": "array", "items": parameters] as [String: Any]],
            "required": ["steps"],
        ] as [String: Any],
    ]

    // No expressions or recursive evaluation. Reapply the literal input bounds
    // after substitution so intermediate results cannot amplify precision or size.
    init(worksheet: [String: Any]) throws {
        let invalid = Problem("Blot couldn’t verify every step. Try fewer calculations or simpler numbers.")
        guard worksheet.count == 1, let list = worksheet["steps"] as? [[String: Any]],
            (2...6).contains(list.count)
        else { throw invalid }
        var checked = [Calculation]()
        for var step in list {
            guard let inputs = step["values"] as? [String] else { throw invalid }
            step["values"] = try inputs.map { input -> String in
                guard input.hasPrefix("$") else { return input }
                guard input.wholeMatch(of: #/\$[1-5]/#) != nil, let number = Int(input.dropFirst()),
                    number <= checked.count, !checked[number - 1].rounded
                else { throw invalid }
                let value = checked[number - 1].value
                return value.hasSuffix("%") ? String(value.dropLast()) : value
            }
            checked.append(try Calculation(arguments: step))
        }
        guard let last = checked.last else { throw invalid }
        expression = last.expression
        value = last.value
        rounded = checked.contains(where: \.rounded)
        steps = checked.map(\.equation)
    }

    init(arguments: [String: Any]) throws {
        let invalid = Problem("Blot couldn’t check this calculation. Try a simpler set of numbers.")
        guard let step = PendingDeviceTool.Step(arguments, prior: 0) else { throw invalid }
        let operation = step.operation
        let locale = Locale(identifier: "en_US_POSIX")
        let numbers = try step.values.map { text -> Decimal in
            guard let number = Decimal(string: text, locale: locale) else { throw invalid }
            return number
        }
        let labels = numbers.map { NSDecimalNumber(decimal: $0).stringValue }
        let a = numbers[0]
        let b = numbers[1]
        var result: Decimal
        switch operation {
        case .sum:
            result = numbers.reduce(.zero, +)
            expression = labels.joined(separator: " + ")
        case .average:
            result = numbers.reduce(.zero, +) / Decimal(numbers.count)
            expression = "Average(" + labels.joined(separator: ", ") + ")"
        case .median:
            let sorted = numbers.sorted()
            let middle = sorted.count / 2
            result =
                sorted.count.isMultiple(of: 2)
                ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
            expression = "Median(" + labels.joined(separator: ", ") + ")"
        case .subtract:
            result = a - b
            expression = labels[0] + " − " + labels[1]
        case .multiply:
            result = a * b
            expression = labels.joined(separator: " × ")
        case .divide:
            guard b != 0 else { throw Problem("Can’t divide by zero. Check the numbers.") }
            result = a / b
            expression = labels.joined(separator: " ÷ ")
        case .percentOf:
            result = a * b / 100
            expression = labels[0] + "% of " + labels[1]
        case .change:
            guard a > 0 else { throw Problem("Percent change needs a positive starting value.") }
            result = (b - a) * 100 / a
            expression = "Change from " + labels[0] + " to " + labels[1]
        }
        guard !result.isNaN else { throw invalid }
        var displayed = result
        if operation == .divide || operation == .change || operation == .average {
            NSDecimalRound(&displayed, &result, 10, .plain)
            if displayed == 0 && result != 0 { NSDecimalRound(&displayed, &result, 18, .plain) }
        }
        rounded = displayed != result
        value = NSDecimalNumber(decimal: displayed).stringValue + (operation == .change ? "%" : "")
    }
}

/// Persist only the local operation, never the response, call ID or provider history.
/// Parsing a request must not perform arithmetic or read the clock.
enum PendingDeviceTool: Codable, Equatable, Error {
    struct Step: Codable, Equatable {
        let operation: Calculation.Operation
        let values: [String]

        init?(_ fields: [String: Any], prior: Int) {
            guard fields.count == 2, let name = fields["operation"] as? String,
                let operation = Calculation.Operation(rawValue: name),
                let values = fields["values"] as? [String], (2...20).contains(values.count),
                values.count == 2 || [.sum, .average, .median].contains(operation),
                values.allSatisfy({ value in
                    guard value.utf8.count <= 20 else { return false }
                    if value.wholeMatch(of: #/\$[1-5]/#) != nil {
                        return Int(value.dropFirst()).map { $0 <= prior } ?? false
                    }
                    return value.wholeMatch(of: #/-?[0-9]{1,12}(\.[0-9]{1,6})?/#) != nil
                })
            else { return nil }
            self.operation = operation
            self.values = values
        }

        var fields: [String: Any] { ["operation": operation.rawValue, "values": values] }
    }

    case clock
    case calculator([Step])
    /// A Calendar or Reminders read waiting for the person. Nothing was read.
    case data(DeviceDataQuery)

    var action: String {
        switch self {
        case .clock: "Read clock and draft reply"
        case .calculator: "Calculate and draft reply"
        case .data(let query): "Choose " + query.kind.containers
        }
    }

    var query: DeviceDataQuery? {
        if case .data(let query) = self { return query }
        return nil
    }

    var name: String {
        switch self {
        case .clock: "device clock"
        case .calculator: "calculator"
        case .data(let query): query.kind.name
        }
    }

    func calculate() throws -> Calculation? {
        switch self {
        case .clock: return nil
        case .data: throw Problem.invalid
        case .calculator(let steps):
            if steps.count == 1 { return try Calculation(arguments: steps[0].fields) }
            return try Calculation(worksheet: ["steps": steps.map(\.fields)])
        }
    }
}

/// One locally permitted function per user request. No dynamic dispatch.
struct DeviceCall {
    enum Effect {
        case readOnly, sideEffect
    }

    let id: String
    private enum Action {
        case clock
        case calculate([String: Any])
        case worksheet([String: Any])
        case page(String)
        case data(DeviceDataQuery)
    }
    private let action: Action

    var effect: Effect {
        switch action {
        case .clock, .calculate, .worksheet, .page, .data: .readOnly
        }
    }

    /// The address of an `open_page` request, not yet validated.
    var page: String? {
        if case .page(let address) = action { return address }
        return nil
    }

    static let pageDefinition: [String: Any] = [
        "type": "function", "name": "open_page",
        "description":
            "Read the text of one public HTTPS page whose address already appears in the conversation. Read-only. No sign-in, forms or scripts.",
        "strict": true,
        "parameters": [
            "type": "object", "properties": ["url": ["type": "string"]], "required": ["url"],
            "additionalProperties": false,
        ] as [String: Any],
    ]

    /// `round` counts clock and calculator calls already made. `pagesLeft`
    /// is how many more pages this request may open.
    /// `data` offers the Calendar and Reminders reads. `afterClock` permits one
    /// of them in the round after a clock reading, so the model can learn the date first.
    init?(
        output: [[String: Any]], round: Int, allowSecond: Bool = false, data: Bool = false,
        afterClock: Bool = false, remainingData: Set<DeviceDataKind>? = nil,
        pagesLeft: Int = 0, pagesOpened: Int = 0
    ) throws {
        let calls = output.filter { $0["type"] as? String == "function_call" }
        if calls.isEmpty { return nil }
        guard calls.count == 1, let call = calls.first,
            call["namespace"] as? String == "blot",
            let id = call["call_id"] as? String,
            let args = call["arguments"] as? String
        else { throw Self.invalid(round: round, pagesOpened: pagesOpened) }
        try self.init(
            function: ProviderFunctionCall(id: id, name: call["name"] as? String ?? "", arguments: args),
            round: round, allowSecond: allowSecond, data: data, afterClock: afterClock,
            remainingData: remainingData, pagesLeft: pagesLeft, pagesOpened: pagesOpened)
    }

    private static func invalid(round: Int, pagesOpened: Int) -> Problem {
        Problem(
            round == 0 && pagesOpened == 0
                ? "Unsupported tool request. Nothing was executed."
                : "Blot stopped before running another device check.")
    }

    init(
        function: ProviderFunctionCall, round: Int, allowSecond: Bool = false, data: Bool = false,
        afterClock: Bool = false, remainingData: Set<DeviceDataKind>? = nil,
        pagesLeft: Int = 0, pagesOpened: Int = 0
    ) throws {
        let invalid = Self.invalid(round: round, pagesOpened: pagesOpened)
        let name = function.name
        let id = function.id
        let args = function.arguments
        let chained = round == 1 && data && afterClock && DeviceDataQuery.names.contains(name)
        guard !id.isEmpty, id.utf8.count <= 512, args.utf8.count <= 2048,
            Untrusted.withinDepth(Data(args.utf8)),
            let object = try? JSONSerialization.jsonObject(with: Data(args.utf8)) as? [String: Any]
        else { throw invalid }
        if name == "open_page" {
            guard pagesLeft > 0 else {
                throw pagesOpened == 0
                    ? invalid
                    : Problem(
                        "ChatGPT asked for more than \(pagesOpened) web pages. Blot stopped before opening another."
                    )
            }
            guard object.count == 1, let address = object["url"] as? String else { throw invalid }
            action = .page(address)
            self.id = id
            return
        }
        if let remainingData {
            guard data, round < 3, !remainingData.isEmpty,
                (round == 0 && name == "utc_now") || remainingData.contains(where: { $0.tool == name })
            else { throw invalid }
        } else {
            guard round == 0 || (round == 1 && allowSecond) || chained else { throw invalid }
        }
        switch name {
        case "utc_now" where object.isEmpty: action = .clock
        case "calculate": action = .calculate(object)
        case "calculate_steps": action = .worksheet(object)
        case "calendar_events" where data, "reminders" where data:
            guard let query = DeviceDataQuery(name: name, arguments: object) else { throw invalid }
            action = .data(query)
        default: throw invalid
        }
        self.id = id
    }

    var pending: PendingDeviceTool? {
        switch action {
        case .clock: return .clock
        case .calculate(let fields):
            guard let step = PendingDeviceTool.Step(fields, prior: 0) else { return nil }
            return .calculator([step])
        case .worksheet(let fields):
            guard fields.count == 1, let rows = fields["steps"] as? [[String: Any]],
                (2...6).contains(rows.count)
            else { return nil }
            var steps = [PendingDeviceTool.Step]()
            for row in rows {
                guard let step = PendingDeviceTool.Step(row, prior: steps.count) else { return nil }
                steps.append(step)
            }
            return .calculator(steps)
        case .page: return nil
        case .data(let query): return .data(query)
        }
    }

    var query: DeviceDataQuery? {
        if case .data(let query) = action { return query }
        return nil
    }

    var isClock: Bool {
        if case .clock = action { return true }
        return false
    }

    var needsForeground: Problem {
        let tool: String
        switch action {
        case .clock: tool = "the device clock"
        case .calculate, .worksheet: tool = "the calculator"
        case .page: tool = "a web page"
        case .data(let query): tool = query.kind.name
        }
        return Problem(
            "ChatGPT requested " + tool
                + " while Blot was in the background. The tool didn’t run. Keep Blot open if you retry.",
            recovery: .toolNeedsForeground)
    }

    func calculate() throws -> Calculation? {
        switch action {
        case .clock, .page, .data: nil
        case .calculate(let arguments): try Calculation(arguments: arguments)
        case .worksheet(let arguments): try Calculation(worksheet: arguments)
        }
    }

    func result(
        now: Date, calculation: Calculation? = nil, page: PageOutcome? = nil, zone: TimeZone = .current
    ) -> [String: String] {
        [
            "type": "function_call_output", "call_id": id,
            "output": page?.content ?? calculation?.equation ?? Self.clock(now, in: zone),
        ]
    }

    /// The clock reading sent to the model: UTC, plus this iPhone's offset and zone so "today" is the local day.
    static func clock(_ now: Date, in zone: TimeZone) -> String {
        let reading = [
            "utc": ISO8601DateFormatter().string(from: now), "local": stamp(now, in: zone),
            "utc_offset": offset(now, in: zone), "time_zone": zone.identifier,
        ]
        let data = try? JSONSerialization.data(withJSONObject: reading, options: [.sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? ISO8601DateFormatter().string(from: now)
    }

    static func offset(_ date: Date, in zone: TimeZone) -> String {
        let seconds = zone.secondsFromGMT(for: date)
        let minutes = abs(seconds) / 60
        func pad(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return (seconds < 0 ? "-" : "+") + pad(minutes / 60) + ":" + pad(minutes % 60)
    }

    /// Local date-time with a colon offset, written out because Foundation versions format it differently.
    static func stamp(_ date: Date, in zone: TimeZone) -> String {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let parts = local.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ value: Int?, _ width: Int = 2) -> String {
            let digits = String(value ?? 0)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return pad(parts.year, 4) + "-" + pad(parts.month) + "-" + pad(parts.day) + "T" + pad(parts.hour)
            + ":"
            + pad(parts.minute) + ":" + pad(parts.second)
            + (zone.secondsFromGMT(for: date) == 0 ? "Z" : offset(date, in: zone))
    }

    func result(data: DeviceDataReading) -> [String: String] {
        ["type": "function_call_output", "call_id": id, "output": data.output]
    }
}

extension PublicHistory {
    private struct PullRecord: Codable {
        let number: Int
        let title: String
        let state: String
        let mergedAt: String?
        enum CodingKeys: String, CodingKey {
            case number, title, state
            case mergedAt = "merged_at"
        }
    }

    /// One explicit lookup for one reviewed commit. Provider-supplied URLs,
    /// descriptions, author profiles and branch metadata are never retained.
    func pulls(
        for commit: Evidence, cache: PublicHistoryCache = .shared,
        using read: Read = { try await NoRedirect.session.data(for: $0) }
    ) async throws -> PullReview {
        do {
            return try await linkedPulls(for: commit, cache: cache, using: read).review
        } catch let limit as RateLimit {
            throw Problem(limit.message)
        }
    }

    func linkedPulls(
        for commit: Evidence, cache: PublicHistoryCache, using read: Read
    ) async throws -> (review: PullReview, rateLimit: RateLimit?) {
        try Task.checkCancellation()
        guard commit.id.utf8.count == 40, commit.id.allSatisfy({ $0.isASCII && $0.isHexDigit }),
            commit.url.absoluteString == "https://github.com/\(repo)/commit/\(commit.id)",
            let url = URL(
                string: "https://api.github.com/repos/\(repo)/commits/\(commit.id)/pulls?per_page=10")
        else { throw Problem("Choose a commit from this repository.") }
        var request = URLRequest(url: url)
        request.setValue("Blot-iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (rows, more, limit) = try await response(
            for: request, cache: cache, using: read,
            failure: { _ in
                Problem("Couldn’t check linked pull requests. Your commit selection is unchanged.")
            },
            decode: { data in
                guard Untrusted.withinDepth(data) else {
                    throw Problem("GitHub returned an invalid pull request.")
                }
                return try JSONDecoder().decode([PullRecord].self, from: data).prefix(11).map {
                    PullRecord(
                        number: $0.number, title: Self.title($0.title), state: $0.state,
                        mergedAt: $0.mergedAt == nil ? nil : "")
                }
            })
        var items = [PullReview.Item]()
        for row in rows.prefix(10) {
            guard row.number > 0, row.state == "open" || row.state == "closed",
                !items.contains(where: { $0.id == row.number }),
                let link = URL(string: "https://github.com/\(repo)/pull/\(row.number)")
            else { throw Problem("GitHub returned an invalid pull request.") }
            items.append(
                .init(
                    id: row.number, title: row.title,
                    status: row.mergedAt == nil ? row.state : "merged", url: link))
        }
        return (PullReview(items: items, limited: more || rows.count > 10), limit)
    }
}

/// The review sheet approves a fixed list. Never replace a deselected
/// commit with a different one or follow links returned by the provider.
struct PullLookup: Identifiable {
    let id = UUID()
    let repo: String
    let commits: [Evidence]

    init(repo: String, commit: Evidence) {
        self.repo = repo
        commits = [commit]
    }

    init(repo: String, selected: [Evidence]) {
        self.repo = repo
        var seen = Set(
            selected.filter { $0.pulls != nil && $0.pulls?.unavailable != true }.map { $0.id.lowercased() })
        commits = Array(selected.filter { seen.insert($0.id.lowercased()).inserted }.prefix(5))
    }

    @MainActor
    func run(
        cache: PublicHistoryCache = .shared,
        using read: PublicHistory.Read = { try await NoRedirect.session.data(for: $0) },
        current: (Evidence) -> Bool, starting: (Int) -> Void,
        received: (Evidence, PullReview) -> Void, limited: (String) -> Void = { _ in }
    ) async {
        guard let source = try? PublicHistory(repo) else { return }
        for (index, commit) in commits.enumerated() {
            guard !Task.isCancelled, current(commit) else { return }
            starting(index)
            let result: PullReview
            let limit: PublicHistory.RateLimit?
            do {
                (result, limit) = try await source.linkedPulls(for: commit, cache: cache, using: read)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                result = PullReview(items: [], limited: true, unavailable: true)
                limit = error as? PublicHistory.RateLimit
            }
            guard !Task.isCancelled, current(commit) else { return }
            received(commit, result)
            if let limit, result.unavailable == true || index + 1 < commits.count {
                limited(limit.message)
                return
            }
            if result.unavailable == true { return }
        }
    }
}
