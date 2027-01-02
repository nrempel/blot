import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(CryptoKit)
    import CryptoKit
#endif

/// MCP authorization for a public client, following revision 2026-07-28 of
/// https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization
/// Everything a resource or authorization server returns is untrusted.
enum OAuthFailure: LocalizedError, Equatable {
    case notProtected, needsRegistration, unsupported, invalid, stateMismatch, issuerMismatch
    case wrongAudience, denied, reconnect, unavailable, storage, busy, excess, moved, unconfirmed, listing

    var errorDescription: String? {
        switch self {
        case .notProtected: return "This server didn’t ask for sign-in, so there is nothing to connect."
        case .needsRegistration:
            return "This server needs its own app registration. Blot can’t connect to it yet."
        case .unsupported:
            return "This server’s sign-in doesn’t offer the protections Blot requires. Nothing was sent."
        case .invalid:
            return "This server described its sign-in in a way Blot couldn’t verify. Nothing was sent."
        case .stateMismatch, .issuerMismatch:
            return "The sign-in reply didn’t match this request, so Blot discarded it. Start again."
        case .wrongAudience: return "The sign-in issued access for a different server. Blot discarded it."
        case .denied: return "Access wasn’t granted. Nothing was saved."
        case .reconnect: return "This connection needs you to sign in again."
        case .unavailable: return "The sign-in service couldn’t complete this. Try again later."
        case .storage: return "Unlock Keychain and try again."
        case .busy: return "Another sign-in is in progress."
        case .excess:
            return "The server granted more access than Blot asked for. Blot discarded it and saved nothing."
        case .moved: return "This server now signs in somewhere else. Disconnect and add it again."
        case .unconfirmed: return "Confirm the access that can make changes before signing in."
        case .listing:
            return "This server’s sign-in no longer matches what was reviewed. Blot didn’t open sign-in."
        }
    }
}

enum OAuthText {
    /// RFC 6749 scope tokens, bounded.
    static func scope(_ value: String) -> Bool {
        (1...128).contains(value.utf8.count)
            && value.utf8.allSatisfy {
                $0 == 0x21 || (0x23...0x5B).contains($0) || (0x5D...0x7E).contains($0)
            }
    }

    static func scopes(_ value: Any?) -> [String]? {
        let list = (value as? [String]) ?? (value as? String)?.split(separator: " ").map(String.init)
        guard let list else { return nil }
        var seen = Set<String>()
        return Array(list.filter { scope($0) && seen.insert($0).inserted }.prefix(32))
    }

    /// Visible ASCII without quotes or backslashes, safe in a header or form.
    static func token(_ value: String, limit: Int = 8192) -> Bool {
        (1...limit).contains(value.utf8.count)
            && value.utf8.allSatisfy { (0x21...0x7E).contains($0) && $0 != 0x22 && $0 != 0x5C }
    }

    static func url(_ value: Any?) -> URL? {
        guard let text = value as? String, let url = URL(string: text), url.absoluteString == text,
            ConnectorEntry.safe(url)
        else { return nil }
        return url
    }

    static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).urlEncoded
    }

    static func form(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func escape(_ text: String) -> String {
            text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        return Data(fields.map { escape($0.0) + "=" + escape($0.1) }.joined(separator: "&").utf8)
    }

    static func object(_ data: Data) -> [String: Any]? {
        guard data.count <= 65_536 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// The S256 challenge for a PKCE verifier (RFC 7636).
enum PKCE {
    static func challenge(_ verifier: String) -> String {
        #if canImport(CryptoKit)
            return Data(SHA256.hash(data: Data(verifier.utf8))).urlEncoded
        #else
            return Data(digest(Array(verifier.utf8))).urlEncoded
        #endif
    }

    /// SHA-256 for platforms without CryptoKit. The app uses CryptoKit.
    static func digest(_ message: [UInt8]) -> [UInt8] {
        let k: [UInt32] = [
            0x428a_2f98, 0x7137_4491, 0xb5c0_fbcf, 0xe9b5_dba5, 0x3956_c25b, 0x59f1_11f1, 0x923f_82a4,
            0xab1c_5ed5, 0xd807_aa98, 0x1283_5b01, 0x2431_85be, 0x550c_7dc3, 0x72be_5d74, 0x80de_b1fe,
            0x9bdc_06a7, 0xc19b_f174, 0xe49b_69c1, 0xefbe_4786, 0x0fc1_9dc6, 0x240c_a1cc, 0x2de9_2c6f,
            0x4a74_84aa, 0x5cb0_a9dc, 0x76f9_88da, 0x983e_5152, 0xa831_c66d, 0xb003_27c8, 0xbf59_7fc7,
            0xc6e0_0bf3, 0xd5a7_9147, 0x06ca_6351, 0x1429_2967, 0x27b7_0a85, 0x2e1b_2138, 0x4d2c_6dfc,
            0x5338_0d13, 0x650a_7354, 0x766a_0abb, 0x81c2_c92e, 0x9272_2c85, 0xa2bf_e8a1, 0xa81a_664b,
            0xc24b_8b70, 0xc76c_51a3, 0xd192_e819, 0xd699_0624, 0xf40e_3585, 0x106a_a070, 0x19a4_c116,
            0x1e37_6c08, 0x2748_774c, 0x34b0_bcb5, 0x391c_0cb3, 0x4ed8_aa4a, 0x5b9c_ca4f, 0x682e_6ff3,
            0x748f_82ee, 0x78a5_636f, 0x84c8_7814, 0x8cc7_0208, 0x90be_fffa, 0xa450_6ceb, 0xbef9_a3f7,
            0xc671_78f2,
        ]
        var h: [UInt32] = [
            0x6a09_e667, 0xbb67_ae85, 0x3c6e_f372, 0xa54f_f53a, 0x510e_527f, 0x9b05_688c, 0x1f83_d9ab,
            0x5be0_cd19,
        ]
        var bytes = message + [0x80]
        while bytes.count % 64 != 56 { bytes.append(0) }
        let bits = UInt64(message.count) * 8
        bytes += (0..<8).map { UInt8(truncatingIfNeeded: bits >> (56 - 8 * UInt64($0))) }
        func rotate(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        for block in stride(from: 0, to: bytes.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let at = block + i * 4
                w[i] =
                    UInt32(bytes[at]) << 24 | UInt32(bytes[at + 1]) << 16 | UInt32(bytes[at + 2]) << 8
                    | UInt32(bytes[at + 3])
            }
            for i in 16..<64 {
                let s0 = rotate(w[i - 15], 7) ^ rotate(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotate(w[i - 2], 17) ^ rotate(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var v = h
            for i in 0..<64 {
                let s1 = rotate(v[4], 6) ^ rotate(v[4], 11) ^ rotate(v[4], 25)
                let choose = (v[4] & v[5]) ^ (~v[4] & v[6])
                let t1 = v[7] &+ s1 &+ choose &+ k[i] &+ w[i]
                let s0 = rotate(v[0], 2) ^ rotate(v[0], 13) ^ rotate(v[0], 22)
                let majority = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2])
                v = [t1 &+ s0 &+ majority, v[0], v[1], v[2], v[3] &+ t1, v[4], v[5], v[6]]
            }
            for i in 0..<8 { h[i] = h[i] &+ v[i] }
        }
        return h.flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> (24 - 8 * UInt32($0))) } }
    }
}

/// The private-use redirect (RFC 8252 section 7.1) that the system sign-in
/// sheet returns to this app alone. A hosted client metadata document must
/// list exactly this address. A fork uses its own bundle identifier.
enum OAuthRedirect {
    static let path = "/oauth/callback"
    /// Schemes compare without case, so the redirect always uses lowercase.
    static func address(scheme: String) -> String { scheme.lowercased() + ":" + path }
    static let standard = address(scheme: "com.nrempel.blot")
}

/// How Blot identifies itself to an authorization server. No secret exists.
enum OAuthClient: Codable, Equatable {
    /// A Client ID Metadata Document URL the maintainer hosts.
    case document(String)
    /// Issued by Dynamic Client Registration, valid for one issuer only.
    case dynamic(String)

    var id: String {
        switch self {
        case .document(let id), .dynamic(let id): return id
        }
    }

    /// An HTTPS address with a path, as the metadata document draft requires.
    static func document(configured value: String?) -> OAuthClient? {
        guard let url = OAuthText.url(value), url.path.count > 1 else { return nil }
        return .document(url.absoluteString)
    }
}

/// Validated authorization server metadata (RFC 8414 or OIDC discovery).
struct OAuthIssuer: Codable, Equatable {
    let issuer: String
    let authorization: URL
    let token: URL
    let registration: URL?
    let revocation: URL?
    let documents: Bool
    let requiresIssuer: Bool
    let offline: Bool
    let refreshes: Bool

    /// Well-known addresses in the order the specification requires.
    static func locations(_ issuer: URL) -> [URL] {
        let origin = "https://" + (issuer.host ?? "")
        let path = issuer.path == "/" ? "" : issuer.path
        let names =
            path.isEmpty
            ? ["/.well-known/oauth-authorization-server", "/.well-known/openid-configuration"]
            : [
                "/.well-known/oauth-authorization-server" + path, "/.well-known/openid-configuration" + path,
                path + "/.well-known/openid-configuration",
            ]
        return names.compactMap { URL(string: origin + $0) }
    }

    init(_ document: Data, for issuer: URL) throws {
        guard let body = OAuthText.object(document), body["issuer"] as? String == issuer.absoluteString,
            let authorization = OAuthText.url(body["authorization_endpoint"]),
            let token = OAuthText.url(body["token_endpoint"])
        else { throw OAuthFailure.invalid }
        // Without advertised S256 there is no verified PKCE, so stop.
        guard (body["code_challenge_methods_supported"] as? [String])?.contains("S256") == true,
            (body["response_types_supported"] as? [String])?.contains("code") != false,
            (body["grant_types_supported"] as? [String])?.contains("authorization_code") != false
        else { throw OAuthFailure.unsupported }
        func optional(_ name: String) throws -> URL? {
            guard let value = body[name] else { return nil }
            guard let url = OAuthText.url(value) else { throw OAuthFailure.invalid }
            return url
        }
        self.issuer = issuer.absoluteString
        self.authorization = authorization
        self.token = token
        registration = try optional("registration_endpoint")
        revocation = try optional("revocation_endpoint")
        documents = body["client_id_metadata_document_supported"] as? Bool == true
        requiresIssuer = body["authorization_response_iss_parameter_supported"] as? Bool == true
        refreshes = (body["grant_types_supported"] as? [String])?.contains("refresh_token") != false
        offline = OAuthText.scopes(body["scopes_supported"])?.contains("offline_access") == true
    }
}

/// Sorts a server’s scope names by what the name alone shows. Names are
/// the server’s claim, so this only ever narrows a request.
enum OAuthScope {
    private static let identity: Set = ["openid", "profile", "email", "offline_access"]
    private static let reading: Set = ["read", "readonly", "ro", "view", "viewer", "reader"]
    private static let changing: Set = [
        "write", "readwrite", "rw", "admin", "manage", "create", "update", "delete", "edit", "modify", "send",
        "all", "full",
    ]

    private static func words(_ scope: String) -> Set<String> {
        Set(scope.lowercased().split { !$0.isLetter }.map(String.init))
    }

    /// Sign-in plumbing that grants no access to the server’s data.
    static func neutral(_ scope: String) -> Bool { identity.contains(scope) }

    /// The name says reading and nothing in it says changing.
    static func readOnly(_ scope: String) -> Bool {
        let words = words(scope)
        return !words.isDisjoint(with: reading) && words.isDisjoint(with: changing)
    }

    /// What to ask for when the 401 named no scope: the read-only ones
    /// when any can be told apart. Otherwise everything the resource
    /// lists, which the plan then holds back for explicit confirmation.
    static func fallback(_ supported: [String]) -> [String] {
        let reads = supported.filter(readOnly)
        return reads.isEmpty ? supported : reads
    }

    /// Granted scopes the person never saw. Sign-in plumbing doesn’t
    /// count. With nothing requested, only read-only names are expected.
    static func excess(granted: [String], requested: [String]) -> [String] {
        granted.filter { scope in
            !requested.contains(scope) && !neutral(scope) && !(requested.isEmpty && readOnly(scope))
        }
    }

    /// Plain words for the one scope name people can’t be expected to know.
    static func meaning(_ scope: String) -> String? {
        scope == "offline_access" ? "Stays signed in" : nil
    }
}

/// What the person reviews before any browser opens.
struct OAuthPlan: Equatable {
    enum Registration: Equatable { case document, dynamic }
    let endpoint: URL
    /// The RFC 8707 resource indicator the server published for itself.
    let resource: String
    let issuer: OAuthIssuer
    let scopes: [String]
    let registration: Registration
    let redirect: String

    var server: String { endpoint.host ?? "" }
    /// Where the browser opens, which can differ from the issuer’s own host.
    var signIn: String { issuer.authorization.host ?? "" }
    /// Requested scopes whose names don’t show they are read-only. The
    /// person must accept these by name before the browser opens.
    var unconfirmed: [String] { scopes.filter { !OAuthScope.neutral($0) && !OAuthScope.readOnly($0) } }
    /// Said plainly above the confirmation, or nil when every scope reads.
    var warning: String? {
        guard !unconfirmed.isEmpty else { return nil }
        return scopes.contains(where: OAuthScope.readOnly)
            ? "This server asks for access that can make changes."
            : "This server only offers access that can make changes."
    }
    /// What Blot does with the sign-in, apart from what the sign-in permits.
    var calls: String { "Read-only tools only" }
    var permits: String {
        if !unconfirmed.isEmpty { return "May include changes" }
        return scopes.contains(where: OAuthScope.readOnly) ? "Reading" : "Whatever the server decides"
    }
    /// Hosts that receive sign-in requests besides the two named on the card.
    var others: [String] {
        var seen = Set([server, signIn])
        return [issuer.token, issuer.registration, issuer.revocation].compactMap { $0?.host }.filter {
            seen.insert($0).inserted
        }
    }
}

/// One authorization request. Lives in memory only and is used once.
struct OAuthAttempt {
    let plan: OAuthPlan
    let client: OAuthClient
    let state = OAuthText.random()
    let verifier = OAuthText.random()

    var url: URL {
        var parts = URLComponents(url: plan.issuer.authorization, resolvingAgainstBaseURL: false)!
        var fields = [
            ("response_type", "code"), ("client_id", client.id), ("redirect_uri", plan.redirect),
            ("state", state), ("code_challenge", PKCE.challenge(verifier)), ("code_challenge_method", "S256"),
            ("resource", plan.resource),
        ]
        if !plan.scopes.isEmpty { fields.append(("scope", plan.scopes.joined(separator: " "))) }
        parts.percentEncodedQuery = String(decoding: OAuthText.form(fields), as: UTF8.self)
        return parts.url!
    }

    /// The authorization code from the address the browser returned. State
    /// is checked first, then the issuer (RFC 9207), before any error is read.
    func code(from callback: String) throws -> String {
        guard callback.utf8.count <= 8192, let colon = callback.firstIndex(of: ":"),
            (callback[..<colon].lowercased() + callback[colon...]).hasPrefix(plan.redirect + "?"),
            let parts = URLComponents(string: callback), parts.fragment == nil, let items = parts.queryItems
        else { throw OAuthFailure.stateMismatch }
        func values(_ name: String) -> [String] { items.filter { $0.name == name }.compactMap(\.value) }
        guard values("state") == [state] else { throw OAuthFailure.stateMismatch }
        let issuers = values("iss")
        guard issuers.count <= 1, issuers.first ?? plan.issuer.issuer == plan.issuer.issuer,
            !(plan.issuer.requiresIssuer && issuers.isEmpty)
        else { throw OAuthFailure.issuerMismatch }
        // Never show error_description or error_uri. They are server text.
        if let error = values("error").first {
            throw error == "access_denied" ? OAuthFailure.denied : OAuthFailure.unavailable
        }
        let codes = values("code")
        guard codes.count == 1, OAuthText.token(codes[0], limit: 2048) else { throw OAuthFailure.invalid }
        return codes[0]
    }
}

/// One server and account. Stored whole in one Keychain item and never
/// placed in workspace history, model input, logs or fixtures.
struct OAuthGrant: Codable, Equatable {
    let id: UUID
    /// The person’s own name for this account. Never taken from the server.
    let label: String
    let endpoint: URL
    let resource: String
    let issuer: OAuthIssuer
    let client: OAuthClient
    var scopes: [String]
    var access: String?
    var refresh: String?
    var expires: Date?
    /// Tools without a read-only annotation that the person chose to
    /// trust, each bound to the fingerprint of the inputs it took then.
    var marked = [String: String]()
    let added: Date

    var connected: Bool { access != nil }
}

/// What screens may hold about a grant. It carries no token.
struct OAuthAccount: Equatable, Identifiable {
    let id: UUID
    let label: String
    let endpoint: URL
    let signIn: String
    let scopes: [String]
    let connected: Bool
    let revocable: Bool
    let marked: [String: String]

    init(_ grant: OAuthGrant) {
        id = grant.id
        label = grant.label
        endpoint = grant.endpoint
        signIn = grant.issuer.authorization.host ?? ""
        scopes = grant.scopes
        connected = grant.connected
        revocable = grant.issuer.revocation != nil
        marked = grant.marked
    }
}

/// Where grants and registrations live. The app uses Keychain items that
/// stay on this device. Tests use memory.
protocol OAuthVault: AnyObject {
    func read(_ key: String) throws -> Data?
    func write(_ key: String, _ value: Data) throws
    func remove(_ key: String) throws
    func keys() throws -> [String]
}

/// Discovery, registration, exchange, refresh and revocation. One actor
/// serializes every read-modify-write of stored credentials.
actor OAuthConnections {
    typealias Send = MCPServer.Send
    private let vault: OAuthVault
    private let send: Send
    private let document: OAuthClient?
    private let redirect: String
    private var refreshing = [UUID: Task<String, Error>]()
    /// States of sign-ins in progress. Each is spent by its first reply.
    private var pending = [String: Date]()

    init(
        vault: OAuthVault, document: OAuthClient? = nil, redirect: String = OAuthRedirect.standard,
        send: @escaping Send = MCPServer.bounded
    ) {
        self.vault = vault
        self.redirect = redirect
        self.document = document
        self.send = send
    }

    // MARK: Discovery

    private func fetch(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await send(request), let http = response as? HTTPURLResponse,
            http.url == url
        else { throw OAuthFailure.unavailable }
        return http.statusCode == 200 ? data : nil
    }

    /// Asks the server without credentials and follows its 401 to protected
    /// resource metadata (RFC 9728), then to one authorization server.
    /// `reconnecting` refuses a server that changed where it signs in.
    func plan(for endpoint: URL, reconnecting: UUID? = nil) async throws -> OAuthPlan {
        let plan = try await discover(endpoint)
        if let reconnecting { try same(plan, as: try grant(reconnecting)) }
        return plan
    }

    /// A reconnect keeps the account’s name and marks, so it must reach
    /// the same issuer for the same resource.
    private func same(_ plan: OAuthPlan, as previous: OAuthGrant?) throws {
        guard let previous else { throw OAuthFailure.reconnect }
        guard previous.endpoint == plan.endpoint, previous.issuer.issuer == plan.issuer.issuer,
            previous.resource == plan.resource
        else { throw OAuthFailure.moved }
    }

    private func discover(_ endpoint: URL) async throws -> OAuthPlan {
        guard ConnectorEntry.safe(endpoint) else { throw OAuthFailure.invalid }
        var probe = URLRequest(url: endpoint, timeoutInterval: 15)
        probe.httpMethod = "POST"
        probe.setValue("application/json", forHTTPHeaderField: "Content-Type")
        probe.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        probe.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": "probe", "method": "initialize",
            "params": [
                "protocolVersion": MCPServer.versions[0], "capabilities": [String: Any](),
                "clientInfo": ["name": "Blot", "version": "0.1"],
            ] as [String: Any],
        ])
        guard let (_, response) = try? await send(probe), let http = response as? HTTPURLResponse,
            http.url == endpoint
        else { throw OAuthFailure.unavailable }
        guard http.statusCode == 401 else {
            throw (200...299).contains(http.statusCode) ? OAuthFailure.notProtected : OAuthFailure.unavailable
        }
        let challenge = AuthChallenge(
            resource: endpoint, status: 401, header: http.value(forHTTPHeaderField: "WWW-Authenticate"))
        let origin = "https://" + (endpoint.host ?? "") + "/.well-known/oauth-protected-resource"
        let path = endpoint.path == "/" ? "" : endpoint.path
        // Only the well-known addresses this endpoint implies are read. A
        // header may pick one of them. It may not point anywhere else.
        var places = ((path.isEmpty ? [] : [origin + path]) + [origin]).compactMap { URL(string: $0) }
        guard !challenge.malformed else { throw OAuthFailure.invalid }
        if let named = challenge.metadata {
            guard places.contains(named) else { throw OAuthFailure.invalid }
            places = [named]
        }
        var described: [String: Any]?
        for place in places {
            guard let data = try await fetch(place) else { continue }
            guard data.count <= 65_536, Untrusted.withinDepth(data) else { throw OAuthFailure.invalid }
            described = OAuthText.object(data)
            break
        }
        guard let described, let resource = described["resource"] as? String,
            Self.covers(resource, endpoint),
            let names = described["authorization_servers"] as? [String], (1...4).contains(names.count)
        else { throw OAuthFailure.invalid }
        // The first listed server is used. Others are independent issuers.
        guard let issuer = OAuthText.url(names[0]) else { throw OAuthFailure.invalid }
        var metadata: OAuthIssuer?
        for place in OAuthIssuer.locations(issuer) {
            guard let data = try await fetch(place) else { continue }
            metadata = try OAuthIssuer(data, for: issuer)
            break
        }
        guard let metadata else { throw OAuthFailure.invalid }
        let registration: OAuthPlan.Registration
        if metadata.documents, document != nil {
            registration = .document
        } else if metadata.registration != nil {
            registration = .dynamic
        } else {
            throw OAuthFailure.needsRegistration
        }
        // Least privilege: the challenge, else the read-only scopes the
        // resource lists. Write scopes are never picked when reads exist.
        var scopes =
            challenge.scopes.isEmpty
            ? OAuthScope.fallback(OAuthText.scopes(described["scopes_supported"]) ?? []) : challenge.scopes
        if metadata.offline, !scopes.isEmpty, !scopes.contains("offline_access") {
            scopes.append("offline_access")
        }
        return OAuthPlan(
            endpoint: endpoint, resource: resource, issuer: metadata, scopes: scopes,
            registration: registration,
            redirect: redirect)
    }

    /// The published resource must be this endpoint (RFC 9728 section
    /// 3.3), give or take one trailing slash. A parent path would bind the
    /// token to every server on the host.
    static func covers(_ resource: String, _ endpoint: URL) -> Bool {
        guard OAuthText.url(resource) != nil else { return false }
        func plain(_ text: String) -> String { text.hasSuffix("/") ? String(text.dropLast()) : text }
        return plain(resource) == plain(endpoint.absoluteString)
    }

    // MARK: Registration and sign-in

    private func registrationKey(_ issuer: String, _ resource: String) -> String {
        "client " + issuer + " " + resource
    }
    private func grantKey(_ id: UUID) -> String { "grant " + id.uuidString }

    /// Registers after consent and before the browser. A dynamic client is
    /// kept per issuer and resource, since its registered scopes are that
    /// resource’s, and never reused with another issuer.
    /// `accepting` is the person’s separate yes to scopes that may allow
    /// changes. Without it such a plan goes nowhere.
    func begin(_ plan: OAuthPlan, accepting: Bool = false, now: Date = .now) async throws -> OAuthAttempt {
        guard plan.unconfirmed.isEmpty || accepting else { throw OAuthFailure.unconfirmed }
        let attempt = try await register(plan)
        pending = pending.filter { now.timeIntervalSince($0.value) < Self.patience }
        // Abandoned sign-ins give way to new ones, oldest first.
        while pending.count >= 8, let oldest = pending.min(by: { $0.value < $1.value }) {
            pending[oldest.key] = nil
        }
        pending[attempt.state] = now
        return attempt
    }

    /// How long a sign-in may take before its reply is refused.
    static let patience: TimeInterval = 600

    private func register(_ plan: OAuthPlan) async throws -> OAuthAttempt {
        switch plan.registration {
        case .document:
            guard let document else { throw OAuthFailure.needsRegistration }
            return OAuthAttempt(plan: plan, client: document)
        case .dynamic:
            let key = registrationKey(plan.issuer.issuer, plan.resource)
            if let saved = try stored(key), let id = String(data: saved, encoding: .utf8) {
                return OAuthAttempt(plan: plan, client: .dynamic(id))
            }
            guard let endpoint = plan.issuer.registration else { throw OAuthFailure.needsRegistration }
            var request = URLRequest(url: endpoint, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            var body: [String: Any] = [
                "client_name": "Blot", "redirect_uris": [plan.redirect],
                "grant_types": ["authorization_code"] + (plan.issuer.refreshes ? ["refresh_token"] : []),
                "response_types": ["code"],
                "token_endpoint_auth_method": "none", "application_type": "native",
            ]
            if !plan.scopes.isEmpty { body["scope"] = plan.scopes.joined(separator: " ") }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            guard let (data, response) = try? await send(request), let http = response as? HTTPURLResponse,
                http.url == endpoint
            else { throw OAuthFailure.unavailable }
            guard (200...299).contains(http.statusCode) else {
                throw http.statusCode >= 500 ? OAuthFailure.unavailable : OAuthFailure.needsRegistration
            }
            // A server that insists on a secret needs a registered app.
            guard let reply = OAuthText.object(data), let id = reply["client_id"] as? String,
                OAuthText.token(id, limit: 512), reply["client_secret"] == nil,
                reply["token_endpoint_auth_method"] as? String ?? "none" == "none",
                (reply["redirect_uris"] as? [String])?.contains(plan.redirect) != false
            else { throw OAuthFailure.needsRegistration }
            try store(key, Data(id.utf8))
            return OAuthAttempt(plan: plan, client: .dynamic(id))
        }
    }

    /// Exchanges the code and saves the grant. `reconnecting` keeps the
    /// same account’s record and its read-only choices.
    func finish(
        _ attempt: OAuthAttempt, callback: String, label: String = "", reconnecting: UUID? = nil,
        now: Date = .now
    ) async throws -> OAuthAccount {
        // One reply per attempt. A duplicate or late callback is refused.
        guard let began = pending.removeValue(forKey: attempt.state),
            now.timeIntervalSince(began) < Self.patience
        else { throw OAuthFailure.stateMismatch }
        let code = try attempt.code(from: callback)
        let plan = attempt.plan
        let previous = try reconnecting.flatMap(grant)
        if reconnecting != nil { try same(plan, as: previous) }
        var grant = OAuthGrant(
            id: previous?.id ?? UUID(), label: previous?.label ?? Self.label(label), endpoint: plan.endpoint,
            resource: plan.resource, issuer: plan.issuer,
            client: attempt.client, scopes: plan.scopes, marked: previous?.marked ?? [:],
            added: previous?.added ?? now)
        do {
            try await exchange(
                &grant,
                [
                    ("grant_type", "authorization_code"), ("code", code),
                    ("redirect_uri", plan.redirect), ("code_verifier", attempt.verifier),
                ], now: now)
        } catch OAuthFailure.reconnect {
            throw OAuthFailure.denied
        }
        // A cancelled or unsaved sign-in keeps nothing, here or upstream.
        do {
            try Task.checkCancellation()
            try save(grant)
        } catch {
            // A new task, because a cancelled one can’t send the revocation.
            let dropped = grant
            _ = await Task { await self.revoke(dropped) }.value
            throw error
        }
        return OAuthAccount(grant)
    }

    /// Printable, bounded and never empty.
    static func label(_ text: String) -> String {
        let clean = String(
            text.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint && $0.value >= 0x20 }.map(
                Character.init)
        ).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "Account" : String(clean.prefix(40))
    }

    /// One token request. Tokens go only to the token endpoint recorded
    /// with this grant and are checked before anything is kept.
    private func exchange(_ grant: inout OAuthGrant, _ fields: [(String, String)], now: Date) async throws {
        var request = URLRequest(url: grant.issuer.token, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = OAuthText.form(
            fields + [("client_id", grant.client.id), ("resource", grant.resource)])
        guard let (data, response) = try? await send(request), let http = response as? HTTPURLResponse,
            http.url == grant.issuer.token
        else { throw OAuthFailure.unavailable }
        let reply = OAuthText.object(data)
        guard http.statusCode == 200 else {
            let error = reply?["error"] as? String
            if error == "invalid_client", case .dynamic = grant.client {
                try? vault.remove(registrationKey(grant.issuer.issuer, grant.resource))
            }
            guard (400...401).contains(http.statusCode), error == "invalid_grant" || error == "invalid_client"
            else { throw OAuthFailure.unavailable }
            throw OAuthFailure.reconnect
        }
        guard let reply, let access = reply["access_token"] as? String, OAuthText.token(access),
            access.allSatisfy({ $0.isLetter || $0.isNumber || "-._~+/=".contains($0) }),
            (reply["token_type"] as? String)?.lowercased() == "bearer"
        else { throw OAuthFailure.invalid }
        var issued = grant
        issued.access = access
        issued.refresh = nil
        var failure: OAuthFailure?
        if let rotated = reply["refresh_token"] {
            if let rotated = rotated as? String, OAuthText.token(rotated) {
                issued.refresh = rotated
            } else {
                failure = .invalid
            }
        }
        let stated = reply["scope"] as? String
        let granted = OAuthText.scopes(stated)
        if !Self.audience(of: access, allows: grant) {
            failure = .wrongAudience
        } else if reply["scope"] != nil, !(reply["scope"] is NSNull), stated == nil {
            failure = .excess
        } else if let stated,
            granted.map({
                $0.count != stated.split(separator: " ").count
                    || !OAuthScope.excess(granted: $0, requested: grant.scopes).isEmpty
            }) ?? true
        {
            // Wider than the person approved, or not readable as scopes.
            failure = .excess
        }
        if let failure {
            // Tokens Blot won’t keep shouldn’t stay live upstream either.
            _ = await revoke(issued)
            throw failure
        }
        if let rotated = issued.refresh { grant.refresh = rotated }
        grant.access = access
        let life = (reply["expires_in"] as? NSNumber)?.doubleValue
        grant.expires = life.flatMap { (1...31_536_000).contains($0) ? now.addingTimeInterval($0) : nil }
        // A refresh that comes back narrower doesn’t shrink what the person
        // approved, so a later one that restores it isn’t taken as wider.
        if let granted, fields.contains(where: { $0 == ("grant_type", "authorization_code") }) {
            grant.scopes = granted
        }
    }

    /// An opaque token cannot be inspected. A readable one that names an
    /// audience must name this server, or it is never stored or sent.
    static func audience(of token: String, allows grant: OAuthGrant) -> Bool {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let payload = try? Data(urlEncoded: String(parts[1])),
            let claims = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
            let stated = claims["aud"]
        else { return true }
        let audiences = (stated as? [String]) ?? (stated as? String).map { [$0] } ?? []
        func plain(_ text: String) -> String { text.hasSuffix("/") ? String(text.dropLast()) : text }
        let accepted = [plain(grant.resource), plain(grant.endpoint.absoluteString)]
        return audiences.contains { accepted.contains(plain($0)) }
    }

    // MARK: Use

    /// A current token for exactly this endpoint and account, or a throw.
    func token(_ id: UUID, for resource: URL, now: Date = .now) async throws -> String {
        guard let grant = try grant(id), grant.endpoint == resource, let access = grant.access else {
            throw OAuthFailure.reconnect
        }
        // Without a refresh token the access token is used until it expires.
        if let expires = grant.expires, expires.timeIntervalSince(now) < (grant.refresh == nil ? 0 : 60) {
            return try await refresh(id, replacing: access)
        }
        return access
    }

    /// After a 401. True only when a different token was obtained for the
    /// same account. Otherwise the tokens are cleared and the person is asked.
    func renew(_ id: UUID, _ challenge: AuthChallenge, refused: String?) async throws -> Bool {
        guard var grant = try grant(id), grant.endpoint == challenge.resource else { return false }
        if let access = grant.access, let refused, access != refused { return true }
        if grant.refresh != nil, let refused {
            do {
                _ = try await refresh(id, replacing: refused)
                return true
            } catch OAuthFailure.reconnect {
                return false
            }
        }
        grant.access = nil
        grant.refresh = nil
        grant.expires = nil
        try save(grant)
        return false
    }

    /// Removes tokens the server refused, keeping the account’s record.
    /// The refresh token may still be live upstream, so it is revoked too.
    func expire(_ id: UUID) async throws {
        while let running = refreshing[id] { _ = try? await running.value }
        guard var grant = try grant(id) else { return }
        let held = grant
        grant.access = nil
        grant.refresh = nil
        grant.expires = nil
        try save(grant)
        _ = await revoke(held)
    }

    /// Concurrent callers share one refresh, so a rotated refresh token is
    /// spent once and its replacement is saved before anyone continues.
    private func refresh(_ id: UUID, replacing stale: String) async throws -> String {
        if let running = refreshing[id] { return try await running.value }
        guard var grant = try grant(id) else { throw OAuthFailure.reconnect }
        if let access = grant.access, access != stale { return access }
        guard let secret = grant.refresh else {
            grant.access = nil
            grant.expires = nil
            try save(grant)
            throw OAuthFailure.reconnect
        }
        let current = grant
        let task = Task { () throws -> String in
            // Cleared here, so disconnect can wait until no refresh is left.
            defer { self.refreshing[id] = nil }
            var next = current
            do {
                try await self.exchange(
                    &next, [("grant_type", "refresh_token"), ("refresh_token", secret)], now: .now)
            } catch let failure as OAuthFailure
                where [.reconnect, .wrongAudience, .invalid, .excess].contains(failure)
            {
                // A refused or unusable refresh ends the grant. An outage does not.
                next.access = nil
                next.refresh = nil
                next.expires = nil
                try self.settle(next)
                throw OAuthFailure.reconnect
            }
            do { try self.settle(next) } catch {
                // Disconnected meanwhile: the rotated tokens have no home.
                _ = await self.revoke(next)
                throw error
            }
            guard let access = next.access else { throw OAuthFailure.reconnect }
            return access
        }
        refreshing[id] = task
        return try await task.value
    }

    /// Saves a refresh result unless the person disconnected meanwhile.
    private func settle(_ grant: OAuthGrant) throws {
        guard let stored = try self.grant(grant.id) else { throw OAuthFailure.reconnect }
        var grant = grant
        grant.marked = stored.marked
        try save(grant)
    }

    // MARK: Storage

    private func stored(_ key: String) throws -> Data? {
        do { return try vault.read(key) } catch { throw OAuthFailure.storage }
    }

    private func store(_ key: String, _ value: Data) throws {
        do { try vault.write(key, value) } catch { throw OAuthFailure.storage }
    }

    /// Token-free summaries for screens.
    func accounts() throws -> [OAuthAccount] { try grants().map(OAuthAccount.init) }
    func account(_ id: UUID) throws -> OAuthAccount? { try grant(id).map(OAuthAccount.init) }

    /// The whole record with its tokens. Never hand this to a view.
    func grant(_ id: UUID) throws -> OAuthGrant? {
        guard let data = try stored(grantKey(id)) else { return nil }
        guard let grant = try? JSONDecoder().decode(OAuthGrant.self, from: data), grant.id == id else {
            throw OAuthFailure.storage
        }
        return grant
    }

    private func save(_ grant: OAuthGrant) throws {
        guard let data = try? JSONEncoder().encode(grant) else { throw OAuthFailure.storage }
        try store(grantKey(grant.id), data)
    }

    func grants() throws -> [OAuthGrant] {
        let keys: [String]
        do { keys = try vault.keys() } catch { throw OAuthFailure.storage }
        return try keys.compactMap { key -> OAuthGrant? in
            guard key.hasPrefix("grant "), let id = UUID(uuidString: String(key.dropFirst(6))) else {
                return nil
            }
            return try grant(id)
        }.sorted { ($0.added, $0.id.uuidString) < ($1.added, $1.id.uuidString) }
    }

    /// `print` binds the mark to the tool’s inputs as listed just now.
    func mark(_ id: UUID, tool: String, print: String?) throws {
        guard var grant = try grant(id), ConnectorEntry.identifier(tool) else { return }
        guard print.map({ OAuthText.token($0, limit: 64) }) != false else { return }
        grant.marked[tool] = print
        try save(grant)
    }

    /// Clears this device first, then revokes upstream where the server
    /// advertises it (RFC 7009). Returns whether the server confirmed.
    @discardableResult
    func disconnect(_ id: UUID) async throws -> Bool {
        // Let every running refresh land first, so its rotated token is revoked too.
        while let running = refreshing[id] { _ = try? await running.value }
        guard let grant = try grant(id) else { return false }
        do { try vault.remove(grantKey(id)) } catch { throw OAuthFailure.storage }
        // Registrations no remaining account uses go too, including ones an
        // abandoned sign-in left behind.
        let used = Set(try grants().map { registrationKey($0.issuer.issuer, $0.resource) })
        for key in (try? vault.keys()) ?? [] where key.hasPrefix("client ") && !used.contains(key) {
            try? vault.remove(key)
        }
        return await revoke(grant)
    }

    // MARK: Background copies

    /// A second, separate sign-in for the same server and issuer as the
    /// account `id`. It is returned and never saved as an account, so the
    /// copy OpenAI refreshes and the one on this iPhone never share a
    /// refresh token. Rotation would otherwise let one cancel the other.
    func issue(_ attempt: OAuthAttempt, callback: String, for id: UUID, now: Date = .now) async throws
        -> OAuthGrant
    {
        guard let began = pending.removeValue(forKey: attempt.state),
            now.timeIntervalSince(began) < Self.patience
        else { throw OAuthFailure.stateMismatch }
        let code = try attempt.code(from: callback)
        let plan = attempt.plan
        let account = try grant(id)
        try same(plan, as: account)
        var grant = OAuthGrant(
            id: UUID(), label: account?.label ?? "Account", endpoint: plan.endpoint, resource: plan.resource,
            issuer: plan.issuer, client: attempt.client, scopes: plan.scopes, added: now)
        do {
            try await exchange(
                &grant,
                [
                    ("grant_type", "authorization_code"), ("code", code),
                    ("redirect_uri", plan.redirect), ("code_verifier", attempt.verifier),
                ], now: now)
        } catch OAuthFailure.reconnect {
            throw OAuthFailure.denied
        }
        if Task.isCancelled {
            let dropped = grant
            _ = await Task { await self.revoke(dropped) }.value
            throw CancellationError()
        }
        return grant
    }

    /// Asks the server to revoke a sign-in that was never saved as an account.
    func release(_ grant: OAuthGrant) async -> Bool { await revoke(grant) }

    private func backgroundKey(_ id: UUID, _ scope: String) -> String {
        "background " + id.uuidString + " " + scope
    }

    /// One Keychain item per account and `scope` (the local account slot and
    /// workspace whose API key made the vault) for what OpenAI holds for it.
    func background(_ id: UUID, scope: String) throws -> Data? { try stored(backgroundKey(id, scope)) }
    func keepBackground(_ id: UUID, scope: String, _ value: Data) throws {
        try store(backgroundKey(id, scope), value)
    }
    func dropBackground(_ id: UUID, scope: String) throws {
        do { try vault.remove(backgroundKey(id, scope)) } catch { throw OAuthFailure.storage }
    }
    /// Every record as its account and scope.
    func backgrounds() throws -> [(account: UUID, scope: String)] {
        do {
            return try vault.keys().compactMap { key in
                guard key.hasPrefix("background "), key.count > 47 else { return nil }
                let rest = key.dropFirst(11)
                guard let id = UUID(uuidString: String(rest.prefix(36))) else { return nil }
                return (id, String(rest.dropFirst(37)))
            }
        } catch { throw OAuthFailure.storage }
    }
    func backgrounds(scope: String) throws -> [UUID] {
        try backgrounds().filter { $0.scope == scope }.map(\.account)
    }

    /// Whether the server confirmed revoking every token this grant held.
    private func revoke(_ grant: OAuthGrant) async -> Bool {
        guard let endpoint = grant.issuer.revocation else { return false }
        var confirmed = grant.refresh != nil || grant.access != nil
        for (secret, hint) in [(grant.refresh, "refresh_token"), (grant.access, "access_token")] {
            guard let secret else { continue }
            var request = URLRequest(url: endpoint, timeoutInterval: 10)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = OAuthText.form([
                ("token", secret), ("token_type_hint", hint), ("client_id", grant.client.id),
            ])
            guard let (_, response) = try? await send(request), let http = response as? HTTPURLResponse,
                http.url == endpoint, http.statusCode == 200
            else {
                confirmed = false
                continue
            }
        }
        return confirmed
    }
}

/// Hands one account’s token to the MCP client for one endpoint only.
final class GrantAuthorizer: ConnectorAuthorizer {
    private let connections: OAuthConnections
    private let id: UUID
    private var sent: String?

    init(_ connections: OAuthConnections, account id: UUID) {
        self.connections = connections
        self.id = id
    }

    func token(for resource: URL) async throws -> String? {
        do {
            sent = try await connections.token(id, for: resource)
            return sent
        } catch OAuthFailure.reconnect {
            throw ConnectorFailure.unauthorized
        } catch {
            throw ConnectorFailure.unavailable
        }
    }

    func renew(_ challenge: AuthChallenge) async throws -> Bool {
        do {
            return try await connections.renew(id, challenge, refused: sent)
        } catch {
            throw ConnectorFailure.unavailable
        }
    }
}
