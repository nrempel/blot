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
        unavailable, invalidResponse, storage, unreadable, keychain
    case noAccess(String)
    case rateLimited(Date?)
    case wrongAccount(expected: String, received: String)

    var reconnect: Bool { self == .expired }

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "GitHub sign-in isn’t available. Public commits still work."
        case .declined: return "GitHub access wasn’t granted. Nothing was read. Your draft is unchanged."
        case .codeExpired: return "The GitHub code expired before approval. Start again for a new code."
        case .registration:
            return "GitHub didn’t accept Blot’s sign-in request. Public commits still work."
        case .expired: return "GitHub access expired or was revoked. Reconnect to read private commits."
        case .disconnected: return "This GitHub account was disconnected. Nothing more was read."
        case .forbidden:
            return
                "GitHub refused this read. An organization policy or SSO may block Blot. Nothing was attached."
        case .unavailable: return "GitHub is unavailable. Try again later or paste changes."
        case .invalidResponse: return "GitHub returned an unexpected response. Nothing was saved."
        case .storage:
            return
                "Couldn’t save GitHub connections on this iPhone. Nothing changed. Free up space and try again."
        case .unreadable:
            return
                "Blot couldn’t read its saved GitHub connections. Nothing was changed. Try again, or remove saved GitHub access in channel settings."
        case .keychain:
            return "Couldn’t save renewed GitHub access to Keychain. Reconnect to read private commits."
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
            device: GitHubSecret(device), user: user,
            expires: now().addingTimeInterval(TimeInterval(lifetime)),
            interval: min(max(interval, 1), 60))
    }

    func poll(_ code: Code) async throws -> GitHubGrant {
        var interval = code.interval
        while true {
            try await sleep(.seconds(interval))
            guard now() < code.expires else { throw GitHubFailure.codeExpired }
            let json: [String: Any]
            do {
                json = try await post(
                    GitHubRegistration.token,
                    [
                        ("client_id", clientID), ("device_code", code.device.value),
                        ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
                    ])
            } catch let failure as GitHubFailure {
                // Approval happens in another app. A dropped or throttled poll
                // must not discard a code the person is still entering.
                switch failure {
                case .unavailable: continue
                case .rateLimited(let until):
                    let wait = until.map { Int($0.timeIntervalSince(now()).rounded(.up)) } ?? interval + 5
                    interval = min(max(interval, wait), 120)
                    continue
                default: throw failure
                }
            } catch let error as URLError where error.code != .cancelled {
                try Task.checkCancellation()
                continue
            }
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
    /// The local workspace that connected it. Other workspaces never see or use it.
    var owner: UUID?
    /// Where it was connected. Identifies the workspace until it has an owner.
    var workspace: String?
    /// Disconnected, but its Keychain item could not be deleted yet.
    var removing: Bool?
}

extension GitHubDeviceFlow.Code {
    /// The code authorizes a grant. A copy stays on this device and expires with the code.
    var pasteboard: (text: String, localOnly: Bool, expires: Date) { (user, true, expires) }
}

protocol GitHubVault: AnyObject {
    func load(_ account: UUID) throws -> GitHubGrant?
    func save(_ grant: GitHubGrant, for account: UUID) throws
    func remove(_ account: UUID) throws
    /// Every account with a saved grant, including ones no record points to.
    func stored() throws -> [UUID]
}

final class MemoryGitHubVault: GitHubVault {
    var grants = [UUID: GitHubGrant]()
    var failRemoval = false
    var failSave = false
    func stored() throws -> [UUID] { Array(grants.keys) }
    func load(_ account: UUID) throws -> GitHubGrant? { grants[account] }
    func save(_ grant: GitHubGrant, for account: UUID) throws {
        if failSave { throw Problem("Couldn’t save GitHub access to Keychain.") }
        grants[account] = grant
    }
    func remove(_ account: UUID) throws {
        if failRemoval { throw Problem("Couldn’t clear Keychain.") }
        grants[account] = nil
    }
}

#if canImport(Security)
    /// One generic password per GitHub connection, separate from ChatGPT registrations.
    final class KeychainGitHubVault: GitHubVault {
        /// Follows the build's bundle identifier so forks keep their own items.
        static let service = (Bundle.main.bundleIdentifier ?? "blot") + ".github"

        /// Same item attributes as the connector vault: never in iCloud Keychain.
        private var base: [String: Any] {
            [
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
                kSecAttrSynchronizable as String: false, kSecUseDataProtectionKeychain as String: true,
            ]
        }

        private func query(_ account: UUID) -> [String: Any] {
            base.merging([kSecAttrAccount as String: account.uuidString]) { _, new in new }
        }

        func stored() throws -> [UUID] {
            var lookup = base
            lookup[kSecMatchLimit as String] = kSecMatchLimitAll
            lookup[kSecReturnAttributes as String] = true
            var value: CFTypeRef?
            let status = SecItemCopyMatching(lookup as CFDictionary, &value)
            if status == errSecItemNotFound { return [] }
            guard status == errSecSuccess, let items = value as? [[String: Any]] else {
                throw Problem("Unlock Keychain to use GitHub.")
            }
            return items.compactMap {
                ($0[kSecAttrAccount as String] as? String).flatMap(UUID.init(uuidString:))
            }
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

/// Accounts, the app-wide account choice and authenticated GitHub reads.
/// Tokens stay inside this type and the vault. Callers only receive a read
/// closure that adds authorization to fixed read-only API requests.
@MainActor
final class GitHubConnections: ObservableObject {
    /// A nil channel is an app-wide choice; older records name a channel.
    struct Link: Codable, Equatable {
        let channel: UUID?
        let account: UUID
    }

    struct Stored: Codable {
        var accounts: [GitHubAccount] = []
        var links: [Link] = []
    }

    struct Pending: Equatable {
        let id = UUID()
        let reconnecting: UUID?
        let channel: UUID?
        var code: GitHubDeviceFlow.Code?
    }

    /// A read may only use the account and generation it had when it started.
    struct Lease: Equatable {
        let channel: UUID
        let account: UUID
        let login: String
        fileprivate let generation: UUID
    }

    typealias Save = (Data, URL) throws -> Void

    /// Accounts of every local workspace. Views and reads use `accounts`.
    @Published private var everyAccount: [GitHubAccount]
    @Published private var links: [Link]
    @Published private(set) var owner: UUID?
    @Published private var workspace: String?
    @Published private(set) var pending: Pending?
    /// The last change could not be written. Shown until a later save succeeds.
    @Published private(set) var storageProblem: String?
    /// The saved list exists but could not be read. Nothing is changed or
    /// cleaned up until it loads or the person removes saved access.
    @Published private(set) var unreadable = false
    let clientID: String?
    let fictional: Bool
    private let vault: GitHubVault
    private let file: URL?
    private let save: Save
    private let read: GitHubDeviceFlow.Read
    private let sleep: GitHubDeviceFlow.Sleep
    private let now: () -> Date
    private var generations = [UUID: UUID]()
    private var refreshing = [UUID: Task<GitHubGrant, Error>]()
    private var knownChannels = Set<UUID>()
    @Published private var disabledChannels = Set<UUID>()

    init(
        clientID: String?, vault: GitHubVault, file: URL?, owner: UUID? = nil,
        read: @escaping GitHubDeviceFlow.Read = { try await NoRedirect.session.data(for: $0) },
        sleep: @escaping GitHubDeviceFlow.Sleep = { try await Task.sleep(for: $0) },
        now: @escaping () -> Date = Date.init, fictional: Bool = false, stored: Stored? = nil,
        save: @escaping Save = GitHubConnections.write
    ) {
        self.clientID = clientID
        self.vault = vault
        self.file = file
        self.owner = owner
        self.save = save
        self.read = read
        self.sleep = sleep
        self.now = now
        self.fictional = fictional
        everyAccount = stored?.accounts ?? []
        links = stored?.links ?? []
        if stored == nil { load() }
        tidy()
    }

    nonisolated static func write(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    var configured: Bool { clientID != nil }

    /// Accounts connected in the current workspace.
    var accounts: [GitHubAccount] { everyAccount.filter(mine) }

    /// Unclaimed accounts belong to the workspace that connected them, signed in or not.
    private func mine(_ account: GitHubAccount) -> Bool {
        account.owner.map { $0 == owner } ?? (account.workspace == workspace)
    }

    var globalAccounts: Set<UUID> {
        let visible = Set(accounts.map(\.id))
        return Set(links.lazy.filter { $0.channel == nil && visible.contains($0.account) }.map(\.account))
    }

    var selectedAccount: UUID? {
        let chosen = globalAccounts
        return chosen.count == 1 ? chosen.first : nil
    }

    func account(for channel: UUID) -> GitHubAccount? {
        guard !disabledChannels.contains(channel) else { return nil }
        return accounts.first { $0.id == selectedAccount && $0.removing != true }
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

    /// Still the selected account and grant. Rows read before access expired stay usable.
    private func isBound(_ lease: Lease) -> Bool {
        account(for: lease.channel)?.id == lease.account && generations[lease.account] == lease.generation
    }

    func select(_ account: UUID?) throws {
        guard !unreadable else { throw GitHubFailure.unreadable }
        if let account {
            guard accounts.contains(where: { $0.id == account && $0.removing != true }) else { return }
        }
        let visible = Set(accounts.map(\.id))
        try commit { next in
            next.links.removeAll { visible.contains($0.account) }
            if let account { next.links.append(Link(channel: nil, account: account)) }
        }
    }

    // MARK: Workspaces and storage

    /// Connections belong to one local workspace. Switching stops pending
    /// approvals and reads, and hides the other workspace's accounts.
    /// A workspace gets its owner at ChatGPT sign-in. Accounts connected
    /// before that stay visible in the same workspace and are claimed for
    /// its owner. They never move to a different workspace.
    func use(owner next: UUID?, workspace key: String) {
        guard !fictional else { return }
        if next != owner || key != workspace { pending = nil }
        owner = next
        workspace = key
        claim()
    }

    /// Record the owner on accounts connected before sign-in. A failed save
    /// is reported and tried again on every launch, sign-in and later change.
    /// Until it succeeds the accounts stay usable here through their workspace.
    private func claim() {
        guard let owner, let workspace, !unreadable,
            everyAccount.contains(where: { $0.owner == nil && $0.workspace == workspace })
        else { return }
        try? commit { stored in
            stored.accounts = stored.accounts.map { account in
                var account = account
                if account.owner == nil, account.workspace == workspace { account.owner = owner }
                return account
            }
        }
    }

    /// Never fall back to anonymous reads while a private choice is pending or unknown.
    func blocksAnonymous(_ channel: UUID) -> Bool {
        if unreadable { return true }
        guard !disabledChannels.contains(channel) else { return false }
        return !globalAccounts.isEmpty || legacyLinks(in: knownChannels).contains { $0.channel == channel }
    }

    /// Saved by an earlier build before accounts recorded their workspace, and
    /// not signed in then, so nothing says whose they are. Never shown or used.
    private var legacy: [GitHubAccount] {
        everyAccount.filter { $0.owner == nil && $0.workspace == nil && $0.removing != true }
    }

    /// Settle records without a workspace once this workspace's channels are
    /// known. A channel here that chose the account proves it belongs here, so
    /// it is claimed with the same path as a sign-in. Every other such record
    /// is unclaimable: its grant is deleted from Keychain with its bindings, so
    /// no workspace ever sees another's login and no grant stays behind hidden.
    func adopt(channels: Set<UUID>) {
        guard let workspace, !unreadable, !fictional, !channels.isEmpty else { return }
        let waiting = legacy
        guard !waiting.isEmpty else { return }
        let here = Set(
            waiting.map(\.id).filter { id in
                links.contains { $0.account == id && $0.channel.map(channels.contains) == true }
            })
        if !here.isEmpty {
            do {
                try commit { stored in
                    stored.accounts = stored.accounts.map { account in
                        var account = account
                        if here.contains(account.id) { account.workspace = workspace }
                        return account
                    }
                    // Only the choices made in this workspace come along.
                    stored.links.removeAll {
                        here.contains($0.account) && $0.channel.map(channels.contains) != true
                    }
                }
            } catch { return }
            claim()
        }
        for account in waiting where !here.contains(account.id) { try? remove(account.id) }
    }

    private func legacyLinks(in channels: Set<UUID>) -> [Link] {
        let visible = Set(accounts.map(\.id))
        return links.filter { visible.contains($0.account) && $0.channel.map(channels.contains) == true }
    }

    func useChannels(_ channels: Set<UUID>, disabled: Set<UUID> = []) {
        knownChannels = channels
        disabledChannels = disabled
        adopt(channels: channels)
        migrateLinks()
    }

    private func migrateLinks() {
        guard !unreadable else { return }
        let legacy = legacyLinks(in: knownChannels)
        guard !legacy.isEmpty else { return }
        let global = globalAccounts
        let chosen = legacy.map(\.account).filter { !global.contains($0) }
        try? commit { next in
            next.links.removeAll { legacy.contains($0) }
            var seen = Set<UUID>()
            next.links += chosen.filter { seen.insert($0).inserted }.map { Link(channel: nil, account: $0) }
        }
    }

    private func load() {
        guard let file, !fictional, FileManager.default.fileExists(atPath: file.path) else {
            unreadable = false
            return
        }
        do {
            let saved = try JSONDecoder().decode(Stored.self, from: Data(contentsOf: file))
            everyAccount = saved.accounts
            links = saved.links.filter { link in saved.accounts.contains { $0.id == link.account } }
            unreadable = false
        } catch {
            // Never treat an unreadable list as empty: that would drop accounts
            // and bindings silently and overwrite them on the next change.
            unreadable = true
        }
    }

    /// Try the saved list again, for example after the device unlocks.
    func reload() {
        guard unreadable else { return }
        load()
        tidy()
        useChannels(knownChannels, disabled: disabledChannels)
    }

    /// The explicit way out of an unreadable list: delete every saved grant
    /// and start empty. Nothing is removed unless this succeeds in Keychain.
    func reset() throws {
        pending = nil
        for task in refreshing.values { task.cancel() }
        refreshing = [:]
        generations = [:]
        for id in try vault.stored() { try vault.remove(id) }
        try persist(Stored())
        everyAccount = []
        links = []
        unreadable = false
    }

    /// Finish interrupted disconnects and delete grants no account record
    /// points to, such as ones left by a reinstall.
    func tidy() {
        for account in everyAccount where generations[account.id] == nil && account.removing != true {
            generations[account.id] = UUID()
        }
        guard !unreadable, !fictional else { return }
        for account in everyAccount where account.removing == true { try? finishRemoval(account.id) }
        guard let saved = try? vault.stored() else { return }
        let known = Set(everyAccount.map(\.id))
        for id in saved where !known.contains(id) { try? vault.remove(id) }
    }

    private func persist(_ next: Stored) throws {
        guard let file, !fictional else { return }
        do {
            try save(try JSONEncoder().encode(next), file)
            storageProblem = nil
        } catch {
            storageProblem = GitHubFailure.storage.errorDescription
            throw GitHubFailure.storage
        }
    }

    /// Disk first, then memory. A failed save changes nothing.
    private func commit(_ change: (inout Stored) -> Void) throws {
        var next = Stored(accounts: everyAccount, links: links)
        change(&next)
        try persist(next)
        everyAccount = next.accounts
        links = next.links
    }

    // MARK: Connecting

    func cancelPending() { pending = nil }

    /// Start or reconnect. Publishes the user code, then waits for approval.
    /// A reconnect must return the same GitHub user. No silent account switch.
    @discardableResult
    func connect(reconnecting: UUID? = nil, channel: UUID? = nil) async throws -> GitHubAccount {
        guard let clientID else { throw GitHubFailure.notConfigured }
        guard !unreadable else { throw GitHubFailure.unreadable }
        let expected = reconnecting.flatMap { id in accounts.first { $0.id == id } }
        if reconnecting != nil && expected == nil { throw GitHubFailure.disconnected }
        let owner = owner
        let workspace = workspace
        let chosen = globalAccounts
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
        guard pending?.id == attempt.id, self.owner == owner, self.workspace == workspace else {
            throw CancellationError()
        }
        if let expected, expected.userID != userID {
            throw GitHubFailure.wrongAccount(expected: expected.login, received: login)
        }
        let existing =
            reconnecting.map { id in accounts.first { $0.id == id } }
            ?? accounts.first { $0.userID == userID }
        if reconnecting != nil && existing == nil { throw GitHubFailure.disconnected }
        var record = existing ?? GitHubAccount(id: UUID(), userID: userID, login: login, connected: now())
        record.login = login
        record.connected = now()
        record.needsReconnect = nil
        record.removing = nil
        record.owner = owner
        record.workspace = workspace
        let visible = Set(accounts.map(\.id)).union([record.id])
        let previous = existing == nil ? nil : try? vault.load(record.id)
        try vault.save(grant, for: record.id)
        do {
            try commit { next in
                if let index = next.accounts.firstIndex(where: { $0.id == record.id }) {
                    next.accounts[index] = record
                } else {
                    next.accounts.append(record)
                }
                // Approval never overrides a choice made while the code was pending.
                if channel != nil, globalAccounts == chosen {
                    next.links.removeAll { visible.contains($0.account) }
                    next.links.append(Link(channel: nil, account: record.id))
                }
            }
        } catch {
            // Never keep a grant without its account record.
            if let previous {
                try? vault.save(previous, for: record.id)
            } else {
                try? vault.remove(record.id)
            }
            throw error
        }
        generations[record.id] = UUID()
        refreshing[record.id]?.cancel()
        refreshing[record.id] = nil
        return record
    }

    private func identify(_ token: GitHubSecret) async throws -> (Int, String) {
        var request = URLRequest(url: GitHubRegistration.user)
        Self.prepare(&request, token: token)
        let (data, response) = try await read(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw GitHubFailure.invalidResponse }
        guard http.statusCode == 200 else { throw Self.classify(http, data: data, login: "", now: now()) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let id = json["id"] as? Int, id > 0, let login = json["login"] as? String,
            login.wholeMatch(of: #/[A-Za-z0-9-]{1,39}/#) != nil
        else { throw GitHubFailure.invalidResponse }
        return (id, login)
    }

    // MARK: Disconnecting

    /// Invalidates in-flight reads and pending approvals, clears local
    /// credentials and bindings. A public client cannot revoke upstream.
    /// The account stays listed as removing until its Keychain item is gone,
    /// so a failure is visible and retried.
    func disconnect(_ id: UUID) throws {
        guard !unreadable else { throw GitHubFailure.unreadable }
        guard accounts.contains(where: { $0.id == id }) else { return }
        try remove(id)
    }

    private func remove(_ id: UUID) throws {
        let ambiguous = globalAccounts
        try commit { next in
            next.links.removeAll {
                $0.account == id
                    || ($0.channel == nil && ambiguous.count > 1 && ambiguous.contains(id)
                        && ambiguous.contains($0.account))
            }
            if let index = next.accounts.firstIndex(where: { $0.id == id }) {
                next.accounts[index].removing = true
            }
        }
        if pending?.reconnecting == id { pending = nil }
        try finishRemoval(id)
    }

    private func finishRemoval(_ id: UUID) throws {
        generations[id] = nil
        refreshing[id]?.cancel()
        refreshing[id] = nil
        try vault.remove(id)
        // If this save fails the record stays marked and the next launch retries.
        try? commit { next in next.accounts.removeAll { $0.id == id } }
    }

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

    /// The only requests that ever carry a token: the commit list and the
    /// pull requests of one commit, for one validated repository.
    static func permits(_ request: URLRequest) -> Bool {
        guard request.httpMethod ?? "GET" == "GET", request.httpBody == nil, request.httpBodyStream == nil,
            request.value(forHTTPHeaderField: "Authorization") == nil,
            let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme == "https", parts.host == "api.github.com", parts.port == nil, parts.user == nil,
            parts.password == nil, parts.fragment == nil,
            let match = parts.percentEncodedPath.wholeMatch(
                of:
                    #/\/repos\/[A-Za-z0-9-]{1,39}\/([A-Za-z0-9_.-]{1,100})\/commits(\/[0-9a-fA-F]{40}\/pulls)?/#
            ),
            match.1 != ".", match.1 != ".."
        else { return false }
        let allowed: Set<String> = match.2 == nil ? ["since", "until", "per_page", "page"] : ["per_page"]
        let names = (parts.queryItems ?? []).map(\.name)
        return Set(names).count == names.count && allowed.isSuperset(of: names)
    }

    private static func message(_ data: Data) -> String {
        guard data.count <= 65_536, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return "" }
        return (json["message"] as? String ?? "").lowercased()
    }

    private static func classify(_ http: HTTPURLResponse, data: Data, login: String, now: Date)
        -> GitHubFailure
    {
        switch http.statusCode {
        case 401: return .expired
        case 403, 429:
            // Secondary limits can arrive without rate-limit headers.
            return GitHubAPI.isRateLimit(http) || message(data).contains("rate limit")
                ? .rateLimited(GitHubAPI.limit(http, now: now)) : .forbidden
        case 404: return .noAccess(login)
        default: return .unavailable
        }
    }

    private func send(_ original: URLRequest, lease: Lease) async throws -> (Data, URLResponse) {
        guard Self.permits(original), let url = original.url else { throw GitHubFailure.invalidResponse }
        var retried = false
        var renewed: GitHubGrant?
        while true {
            guard isCurrent(lease) else { throw GitHubFailure.disconnected }
            var grant: GitHubGrant
            if let renewed {
                grant = renewed
            } else if let saved = try vault.load(lease.account) {
                grant = saved
            } else {
                markReconnect(lease)
                throw GitHubFailure.expired
            }
            renewed = nil
            if let expires = grant.expires, expires <= now().addingTimeInterval(60) {
                grant = try await renew(lease, failed: grant)
                // Never sign with a grant whose account was disconnected meanwhile.
                guard isCurrent(lease) else { throw GitHubFailure.disconnected }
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
            // An empty repository has no commits. That is an empty result, not an outage.
            if http.statusCode == 409, url.path.hasSuffix("/commits"), Self.message(data).contains("empty"),
                let empty = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
            {
                return (Data("[]".utf8), empty)
            }
            if http.statusCode == 401, !retried, grant.refresh != nil {
                retried = true
                renewed = try await renew(lease, failed: grant)
                continue
            }
            let failure = Self.classify(http, data: data, login: lease.login, now: now())
            if failure == .expired { markReconnect(lease) }
            throw failure
        }
    }

    /// Refresh tokens rotate and work once. Concurrent reads share one
    /// renewal, and a read that failed with an older grant takes the saved one.
    private func renew(_ lease: Lease, failed grant: GitHubGrant) async throws -> GitHubGrant {
        do {
            if let task = refreshing[lease.account] { return try await task.value }
            if let saved = try vault.load(lease.account), saved.access != grant.access { return saved }
            guard let clientID, let token = grant.refresh,
                grant.refreshExpires.map({ $0 > now() }) ?? true
            else { throw GitHubFailure.expired }
            let flow = GitHubDeviceFlow(clientID: clientID, read: read, sleep: sleep, now: now)
            // The shared task saves before anyone resumes, so no reader can
            // load the rotated-out grant afterwards.
            let task = Task { [weak self] () throws -> GitHubGrant in
                let fresh = try await flow.refresh(token)
                guard let self else { throw GitHubFailure.disconnected }
                // GitHub has already retired the old refresh token. Keep the new grant for
                // its account even when this read may no longer use it, for example after a
                // workspace switch. A disconnect or a newer approval ends the generation.
                if self.generations[lease.account] == lease.generation,
                    self.everyAccount.contains(where: { $0.id == lease.account && $0.removing != true })
                {
                    do { try self.vault.save(fresh, for: lease.account) } catch {
                        throw GitHubFailure.keychain
                    }
                }
                guard self.isCurrent(lease) else { throw GitHubFailure.disconnected }
                return fresh
            }
            refreshing[lease.account] = task
            defer { if refreshing[lease.account] == task { refreshing[lease.account] = nil } }
            return try await task.value
        } catch let error as CancellationError {
            // Disconnect cancels the shared refresh. Readers report the disconnect.
            if !isCurrent(lease) { throw GitHubFailure.disconnected }
            throw error
        } catch let failure as GitHubFailure where failure == .keychain {
            markReconnect(lease)
            throw failure
        } catch let failure as GitHubFailure where failure == .expired || failure == .registration {
            markReconnect(lease)
            throw GitHubFailure.expired
        }
    }

    private func markReconnect(_ lease: Lease) {
        guard generations[lease.account] == lease.generation,
            let index = everyAccount.firstIndex(where: { $0.id == lease.account })
        else { return }
        // Stop reads now even if the flag can't be saved. The next 401 sets it again.
        everyAccount[index].needsReconnect = true
        try? persist(Stored(accounts: everyAccount, links: links))
    }
}

extension GitHubConnections {
    /// The same capped, source-linked commit read as public GitHub. Rows that
    /// arrive after disconnect or reauthorization are discarded, not shown.
    func read(_ source: PublicHistory, lease: Lease) async throws -> PublicHistory.Result {
        let result = try await source.read(cache: .none, using: reader(lease))
        guard isBound(lease) else { throw GitHubFailure.disconnected }
        return result
    }

    func pulls(_ source: PublicHistory, for commit: Evidence, lease: Lease) async throws -> PullReview {
        let result = try await source.pulls(for: commit, cache: .none, using: reader(lease))
        guard isBound(lease) else { throw GitHubFailure.disconnected }
        return result
    }
}
