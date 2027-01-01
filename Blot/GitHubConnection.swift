import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Security)
    import Security
#endif

/// The maintainer registers one GitHub App with device flow enabled and
/// read-only repository permissions. Builds without a client ID offer no
/// private connection. There is no client secret in the app.
enum GitHubRegistration {
    static let infoKey = "BlotGitHubClientID"
    static let deviceCode = URL(string: "https://github.com/login/device/code")!
    static let token = URL(string: "https://github.com/login/oauth/access_token")!
    static let verification = URL(string: "https://github.com/login/device")!
    static let user = URL(string: "https://api.github.com/user")!
    static let authorizations = URL(string: "https://github.com/settings/apps/authorizations")!

    static func installation(_ info: [String: Any]? = Bundle.main.infoDictionary) -> URL? {
        guard let slug = info?["BlotGitHubAppSlug"] as? String,
            slug.wholeMatch(of: #/[a-z0-9][a-z0-9-]{0,99}/#) != nil
        else { return nil }
        return URL(string: "https://github.com/apps/\(slug)/installations/new")
    }

    static func clientID(_ info: [String: Any]? = Bundle.main.infoDictionary) -> String? {
        guard let raw = info?[infoKey] as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.wholeMatch(of: #/[A-Za-z0-9._-]{8,64}/#) != nil else { return nil }
        return value
    }
}

/// Never printed, logged or encoded into workspace state.
struct GitHubSecret: Codable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    let value: String
    init(_ value: String) { self.value = value }
    init(from decoder: Decoder) throws { value = try decoder.singleValueContainer().decode(String.self) }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
    var description: String { "[redacted]" }
    var debugDescription: String { "[redacted]" }
}

struct GitHubGrant: Codable, Equatable {
    var access: GitHubSecret
    var refresh: GitHubSecret?
    var expires: Date?
    var refreshExpires: Date?
}

enum GitHubFailure: Error, Equatable, LocalizedError {
    case notConfigured, declined, codeExpired, registration, expired, disconnected, forbidden,
        unavailable, invalidResponse
    case noAccess(String)
    case rateLimited(Date?)
    case wrongAccount(expected: String, received: String)

    var reconnect: Bool { self == .expired }

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "This build has no GitHub registration. Public commits still work."
        case .declined: return "GitHub access wasn’t granted. Nothing was read. Your draft is unchanged."
        case .codeExpired: return "The GitHub code expired before approval. Start again for a new code."
        case .registration:
            return "GitHub didn’t accept this build’s registration. Public commits still work."
        case .expired: return "GitHub access expired or was revoked. Reconnect to read private commits."
        case .disconnected: return "This GitHub account was disconnected. Nothing more was read."
        case .forbidden:
            return "GitHub refused this read. An organization policy or SSO may block Blot. Nothing was attached."
        case .unavailable: return "GitHub is unavailable. Try again later or paste changes."
        case .invalidResponse: return "GitHub returned an unexpected response. Nothing was saved."
        case .noAccess(let login):
            return "@" + login
                + " can’t read this repository. It may not exist, or Blot isn’t allowed there. Check the name or choose repositories on GitHub."
        case .rateLimited(let until):
            guard let until else { return "GitHub limited requests. Try later. Nothing was attached." }
            return "GitHub limited requests until "
                + until.formatted(date: .omitted, time: .shortened) + ". Nothing new was attached."
        case .wrongAccount(let expected, let received):
            return "You approved @" + received + ", not @" + expected
                + ". Nothing changed. Sign in to GitHub as @" + expected + " and try again."
        }
    }
}

/// RFC 8628 device authorization with a public client. Codes and tokens travel
/// only in form bodies to fixed GitHub origins.
struct GitHubDeviceFlow {
    typealias Read = (URLRequest) async throws -> (Data, URLResponse)
    typealias Sleep = (Duration) async throws -> Void

    struct Code: Equatable {
        let device: GitHubSecret
        let user: String
        let expires: Date
        var interval: Int
    }

    let clientID: String
    var read: Read
    var sleep: Sleep = { try await Task.sleep(for: $0) }
    var now: () -> Date = Date.init

    private func post(_ url: URL, _ fields: [(String, String)]) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("Blot-iOS", forHTTPHeaderField: "User-Agent")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(
            fields.map { key, value in
                key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
            }.joined(separator: "&").utf8)
        let (data, response) = try await read(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw GitHubFailure.invalidResponse }
        if http.statusCode == 429 { throw GitHubFailure.rateLimited(GitHubAPI.limit(http, now: now())) }
        guard http.statusCode == 200 || http.statusCode == 400 || http.statusCode == 401,
            data.count <= 65_536,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw http.statusCode >= 500 ? GitHubFailure.unavailable : GitHubFailure.invalidResponse }
        return json
    }

    private static func failure(_ code: String) -> GitHubFailure {
        switch code {
        case "access_denied": return .declined
        case "expired_token", "incorrect_device_code", "bad_verification_code": return .codeExpired
        case "bad_refresh_token": return .expired
        case "device_flow_disabled", "incorrect_client_credentials", "unsupported_grant_type",
            "unauthorized_client", "invalid_client":
            return .registration
        default: return .invalidResponse
        }
    }

    func start() async throws -> Code {
        let json = try await post(GitHubRegistration.deviceCode, [("client_id", clientID)])
        if let error = json["error"] as? String { throw Self.failure(error) }
        // Only the fixed verification page is ever opened, never a provider-supplied link.
        guard let device = json["device_code"] as? String, (20...128).contains(device.utf8.count),
            let user = json["user_code"] as? String,
            user.wholeMatch(of: #/[A-Z0-9]{4}-[A-Z0-9]{4}/#) != nil,
            json["verification_uri"] as? String == GitHubRegistration.verification.absoluteString,
            let lifetime = json["expires_in"] as? Int, (60...1800).contains(lifetime)
        else { throw GitHubFailure.invalidResponse }
        let interval = json["interval"] as? Int ?? 5
        return Code(
            device: GitHubSecret(device), user: user, expires: now().addingTimeInterval(TimeInterval(lifetime)),
            interval: min(max(interval, 1), 60))
    }

    func poll(_ code: Code) async throws -> GitHubGrant {
        var interval = code.interval
        while true {
            try await sleep(.seconds(interval))
            guard now() < code.expires else { throw GitHubFailure.codeExpired }
            let json = try await post(
                GitHubRegistration.token,
                [
                    ("client_id", clientID), ("device_code", code.device.value),
                    ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
                ])
            switch json["error"] as? String {
            case nil: return try grant(json)
            case "authorization_pending": continue
            case "slow_down":
                interval = min(max((json["interval"] as? Int) ?? interval + 5, interval + 5), 120)
            case let error?: throw Self.failure(error)
            }
        }
    }

    /// Device flow tokens refresh without a client secret.
    func refresh(_ token: GitHubSecret) async throws -> GitHubGrant {
        let json = try await post(
            GitHubRegistration.token,
            [("client_id", clientID), ("grant_type", "refresh_token"), ("refresh_token", token.value)])
        if let error = json["error"] as? String { throw Self.failure(error) }
        return try grant(json)
    }

    private func grant(_ json: [String: Any]) throws -> GitHubGrant {
        guard let access = json["access_token"] as? String, (20...512).contains(access.utf8.count),
            (json["token_type"] as? String)?.lowercased() == "bearer"
        else { throw GitHubFailure.invalidResponse }
        let refresh = (json["refresh_token"] as? String).map(GitHubSecret.init)
        return GitHubGrant(
            access: GitHubSecret(access), refresh: refresh,
            expires: (json["expires_in"] as? Int).map { now().addingTimeInterval(TimeInterval($0)) },
            refreshExpires: (json["refresh_token_expires_in"] as? Int).map {
                now().addingTimeInterval(TimeInterval($0))
            })
    }
}

enum GitHubAPI {
    static func limit(_ response: HTTPURLResponse, now: Date) -> Date? {
        if let retry = response.value(forHTTPHeaderField: "Retry-After"),
            let seconds = Int(retry.trimmingCharacters(in: .whitespaces)), (1...86_400).contains(seconds)
        {
            return now.addingTimeInterval(TimeInterval(seconds))
        }
        if let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init) {
            let date = Date(timeIntervalSince1970: reset)
            if date > now && date < now.addingTimeInterval(86_400) { return date }
        }
        return nil
    }

    static func isRateLimit(_ response: HTTPURLResponse) -> Bool {
        response.statusCode == 429 || response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
            || response.value(forHTTPHeaderField: "Retry-After") != nil
    }
}

/// Non-secret account record. The local ID isolates Keychain items.
struct GitHubAccount: Codable, Identifiable, Equatable {
    let id: UUID
    let userID: Int
    var login: String
    var connected: Date
    var needsReconnect: Bool?
}

protocol GitHubVault: AnyObject {
    func load(_ account: UUID) throws -> GitHubGrant?
    func save(_ grant: GitHubGrant, for account: UUID) throws
    func remove(_ account: UUID) throws
}

final class MemoryGitHubVault: GitHubVault {
    var grants = [UUID: GitHubGrant]()
    var failRemoval = false
    func load(_ account: UUID) throws -> GitHubGrant? { grants[account] }
    func save(_ grant: GitHubGrant, for account: UUID) throws { grants[account] = grant }
    func remove(_ account: UUID) throws {
        grants[account] = nil
        if failRemoval { throw Problem("Couldn’t clear Keychain.") }
    }
}

#if canImport(Security)
    /// One generic password per GitHub connection, separate from ChatGPT registrations.
    final class KeychainGitHubVault: GitHubVault {
        private func query(_ account: UUID) -> [String: Any] {
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.nrempel.blot.github",
                kSecAttrAccount as String: account.uuidString,
            ]
        }

        func load(_ account: UUID) throws -> GitHubGrant? {
            var lookup = query(account)
            lookup[kSecReturnData as String] = true
            var value: CFTypeRef?
            let status = SecItemCopyMatching(lookup as CFDictionary, &value)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = value as? Data else {
                throw Problem("Unlock Keychain to use GitHub.")
            }
            return try JSONDecoder().decode(GitHubGrant.self, from: data)
        }

        func save(_ grant: GitHubGrant, for account: UUID) throws {
            let values: [String: Any] = [
                kSecValueData as String: try JSONEncoder().encode(grant),
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            var status = SecItemUpdate(query(account) as CFDictionary, values as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query(account).merging(values) { _, new in new } as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw Problem("Couldn’t save GitHub access to Keychain.") }
        }

        func remove(_ account: UUID) throws {
            let status = SecItemDelete(query(account) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw Problem("Couldn’t clear GitHub access from Keychain. Unlock and try again.")
            }
        }
    }
#endif

/// Accounts, explicit channel bindings and authenticated GitHub reads.
/// Tokens stay inside this type and the vault. Callers only receive a read
/// closure that adds authorization to fixed read-only API requests.
@MainActor
final class GitHubConnections: ObservableObject {
    struct Stored: Codable {
        var accounts: [GitHubAccount] = []
        var bindings: [UUID: UUID] = [:]
    }

    struct Pending: Equatable {
        let id = UUID()
        let reconnecting: UUID?
        let channel: UUID?
        var code: GitHubDeviceFlow.Code?
    }

    /// A read may only use the account and generation the channel had when it started.
    struct Lease: Equatable {
        let channel: UUID
        let account: UUID
        let login: String
        fileprivate let generation: UUID
    }

    @Published private(set) var accounts: [GitHubAccount]
    @Published private(set) var bindings: [UUID: UUID]
    @Published private(set) var pending: Pending?
    let clientID: String?
    let fictional: Bool
    private let vault: GitHubVault
    private let file: URL?
    private let read: GitHubDeviceFlow.Read
    private let sleep: GitHubDeviceFlow.Sleep
    private let now: () -> Date
    private var generations = [UUID: UUID]()
    private var refreshing = [UUID: Task<GitHubGrant, Error>]()

    init(
        clientID: String?, vault: GitHubVault, file: URL?,
        read: @escaping GitHubDeviceFlow.Read = { try await NoRedirect.session.data(for: $0) },
        sleep: @escaping GitHubDeviceFlow.Sleep = { try await Task.sleep(for: $0) },
        now: @escaping () -> Date = Date.init, fictional: Bool = false, stored: Stored? = nil
    ) {
        self.clientID = clientID
        self.vault = vault
        self.file = file
        self.read = read
        self.sleep = sleep
        self.now = now
        self.fictional = fictional
        let saved =
            stored ?? file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
        accounts = saved.accounts
        bindings = saved.bindings.filter { _, account in saved.accounts.contains { $0.id == account } }
        for account in accounts { generations[account.id] = UUID() }
    }

    var configured: Bool { clientID != nil }

    func account(for channel: UUID) -> GitHubAccount? {
        bindings[channel].flatMap { id in accounts.first { $0.id == id } }
    }

    func lease(for channel: UUID) -> Lease? {
        guard let account = account(for: channel), account.needsReconnect != true,
            let generation = generations[account.id]
        else { return nil }
        return Lease(channel: channel, account: account.id, login: account.login, generation: generation)
    }

    func isCurrent(_ lease: Lease) -> Bool {
        isBound(lease) && accounts.contains { $0.id == lease.account && $0.needsReconnect != true }
    }

    /// Still the channel's account and grant. Rows read before access expired stay usable.
    private func isBound(_ lease: Lease) -> Bool {
        bindings[lease.channel] == lease.account && generations[lease.account] == lease.generation
    }

    func bind(_ channel: UUID, to account: UUID?) {
        if let account {
            guard accounts.contains(where: { $0.id == account }) else { return }
            bindings[channel] = account
        } else {
            bindings[channel] = nil
        }
        persist()
    }

    // MARK: Connecting

    func cancelPending() { pending = nil }

    /// Start or reconnect. Publishes the user code, then waits for approval.
    /// A reconnect must return the same GitHub user. No silent account switch.
    @discardableResult
    func connect(reconnecting: UUID? = nil, channel: UUID? = nil) async throws -> GitHubAccount {
        guard let clientID else { throw GitHubFailure.notConfigured }
        let expected = reconnecting.flatMap { id in accounts.first { $0.id == id } }
        if reconnecting != nil && expected == nil { throw GitHubFailure.disconnected }
        let attempt = Pending(reconnecting: reconnecting, channel: channel)
        pending = attempt
        defer { if pending?.id == attempt.id { pending = nil } }
        let wait = sleep
        // Stop polling as soon as the attempt is cancelled or replaced.
        let flow = GitHubDeviceFlow(
            clientID: clientID, read: read,
            sleep: { [weak self] interval in
                try await wait(interval)
                guard self?.pending?.id == attempt.id else { throw CancellationError() }
            }, now: now)
        let code = try await flow.start()
        guard pending?.id == attempt.id else { throw CancellationError() }
        pending?.code = code
        let grant = try await flow.poll(code)
        guard pending?.id == attempt.id else { throw CancellationError() }
        let (userID, login) = try await identify(grant.access)
        guard pending?.id == attempt.id else { throw CancellationError() }
        if let expected, expected.userID != userID {
            throw GitHubFailure.wrongAccount(expected: expected.login, received: login)
        }
        var record =
            expected ?? accounts.first { $0.userID == userID }
            ?? GitHubAccount(id: UUID(), userID: userID, login: login, connected: now())
        record.login = login
        record.connected = now()
        record.needsReconnect = nil
        try vault.save(grant, for: record.id)
        generations[record.id] = UUID()
        refreshing[record.id]?.cancel()
        refreshing[record.id] = nil
        if let index = accounts.firstIndex(where: { $0.id == record.id }) {
            accounts[index] = record
        } else {
            accounts.append(record)
        }
        if let channel { bindings[channel] = record.id }
        persist()
        return record
    }

    private func identify(_ token: GitHubSecret) async throws -> (Int, String) {
        var request = URLRequest(url: GitHubRegistration.user)
        Self.prepare(&request, token: token)
        let (data, response) = try await read(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw GitHubFailure.invalidResponse }
        guard http.statusCode == 200 else { throw Self.classify(http, login: "", now: now()) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let id = json["id"] as? Int, id > 0, let login = json["login"] as? String,
            login.wholeMatch(of: #/[A-Za-z0-9-]{1,39}/#) != nil
        else { throw GitHubFailure.invalidResponse }
        return (id, login)
    }

    // MARK: Disconnecting

    /// Invalidates in-flight reads and pending approvals, clears local
    /// credentials and bindings. A public client cannot revoke upstream.
    func disconnect(_ id: UUID) throws {
        generations[id] = nil
        refreshing[id]?.cancel()
        refreshing[id] = nil
        if pending?.reconnecting == id { pending = nil }
        // Keep the account listed until its token is gone so a failure can be retried.
        try vault.remove(id)
        bindings = bindings.filter { $0.value != id }
        accounts.removeAll { $0.id == id }
        persist()
    }

    func channels(using id: UUID) -> [UUID] { bindings.filter { $0.value == id }.map(\.key) }

    // MARK: Reading

    /// Fixed read-only requests to api.github.com for one lease.
    func reader(_ lease: Lease) -> GitHubDeviceFlow.Read {
        { [weak self] request in
            guard let self else { throw GitHubFailure.disconnected }
            return try await self.send(request, lease: lease)
        }
    }

    private static func prepare(_ request: inout URLRequest, token: GitHubSecret) {
        request.setValue("Bearer " + token.value, forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Blot-iOS", forHTTPHeaderField: "User-Agent")
    }

    private static func classify(_ http: HTTPURLResponse, login: String, now: Date) -> GitHubFailure {
        switch http.statusCode {
        case 401: return .expired
        case 403, 429:
            return GitHubAPI.isRateLimit(http) ? .rateLimited(GitHubAPI.limit(http, now: now)) : .forbidden
        case 404: return .noAccess(login)
        default: return .unavailable
        }
    }

    private func send(_ original: URLRequest, lease: Lease) async throws -> (Data, URLResponse) {
        guard original.httpMethod ?? "GET" == "GET", original.httpBody == nil,
            let url = original.url, url.scheme == "https", url.host == "api.github.com", url.port == nil,
            url.user == nil, url.path.hasPrefix("/repos/"),
            original.value(forHTTPHeaderField: "Authorization") == nil
        else { throw GitHubFailure.invalidResponse }
        var retried = false
        while true {
            guard isCurrent(lease) else { throw GitHubFailure.disconnected }
            guard var grant = try vault.load(lease.account) else {
                markReconnect(lease)
                throw GitHubFailure.expired
            }
            if let expires = grant.expires, expires <= now().addingTimeInterval(60) {
                grant = try await renew(lease, grant)
            }
            var request = original
            request.httpMethod = "GET"
            Self.prepare(&request, token: grant.access)
            let (data, response) = try await read(request)
            try Task.checkCancellation()
            // Discard anything that arrives after disconnect or a new grant.
            guard isCurrent(lease) else { throw GitHubFailure.disconnected }
            guard let http = response as? HTTPURLResponse else { throw GitHubFailure.invalidResponse }
            if http.statusCode == 200 { return (data, response) }
            if http.statusCode == 401, !retried, grant.refresh != nil {
                retried = true
                _ = try await renew(lease, grant, force: true)
                continue
            }
            let failure = Self.classify(http, login: lease.login, now: now())
            if failure == .expired { markReconnect(lease) }
            throw failure
        }
    }

    /// Refresh tokens rotate. Concurrent reads share one renewal.
    private func renew(_ lease: Lease, _ grant: GitHubGrant, force: Bool = false) async throws -> GitHubGrant {
        if let task = refreshing[lease.account] { return try await task.value }
        guard let clientID, let token = grant.refresh,
            grant.refreshExpires.map({ $0 > now() }) ?? true
        else {
            markReconnect(lease)
            throw GitHubFailure.expired
        }
        let flow = GitHubDeviceFlow(clientID: clientID, read: read, sleep: sleep, now: now)
        let task = Task { try await flow.refresh(token) }
        refreshing[lease.account] = task
        defer { if refreshing[lease.account] == task { refreshing[lease.account] = nil } }
        do {
            let fresh = try await task.value
            guard isCurrent(lease) else { throw GitHubFailure.disconnected }
            try vault.save(fresh, for: lease.account)
            return fresh
        } catch let failure as GitHubFailure where failure == .expired || failure == .registration {
            markReconnect(lease)
            throw GitHubFailure.expired
        }
    }

    private func markReconnect(_ lease: Lease) {
        guard generations[lease.account] == lease.generation,
            let index = accounts.firstIndex(where: { $0.id == lease.account })
        else { return }
        accounts[index].needsReconnect = true
        persist()
    }

    private func persist() {
        guard let file, !fictional else { return }
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Stored(accounts: accounts, bindings: bindings))
                .write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {}
    }
}

extension GitHubConnections {
    /// The same capped, source-linked commit read as public GitHub. Rows that
    /// arrive after disconnect or reauthorization are discarded, not shown.
    func read(_ source: PublicHistory, lease: Lease) async throws -> PublicHistory.Result {
        let result = try await source.read(using: reader(lease))
        guard isBound(lease) else { throw GitHubFailure.disconnected }
        return result
    }

    func pulls(_ source: PublicHistory, for commit: Evidence, lease: Lease) async throws -> PullReview {
        let result = try await source.pulls(for: commit, using: reader(lease))
        guard isBound(lease) else { throw GitHubFailure.disconnected }
        return result
    }
}
