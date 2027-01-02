import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Security)
    import Security
#endif

/// This build's own GitHub App registration. A fork supplies it in Config/Local.xcconfig.
/// Without a client ID there is no write access and nothing to configure on the phone.
struct GitHubWriteConfig: Equatable {
    let clientID: String
    /// Only used to link to the app's install page. Optional.
    let slug: String?

    init?(clientID: String?, slug: String? = nil) {
        guard let id = clientID?.trimmingCharacters(in: .whitespacesAndNewlines), (8...64).contains(id.count),
            id.utf8.allSatisfy(Self.plain), !id.hasPrefix("$(")
        else { return nil }
        self.clientID = id
        let name = slug?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.slug = Self.slug(name) ? name : nil
    }

    private static func plain(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
            || byte == 0x2E
    }

    static func slug(_ name: String) -> Bool {
        (1...100).contains(name.count) && name.utf8.allSatisfy { plain($0) && $0 != 0x2E || $0 == 0x2D }
    }

    var installPage: URL? { slug.flatMap { URL(string: "https://github.com/apps/\($0)/installations/new") } }
}

enum GitHubWriteFailure: LocalizedError, Equatable {
    case repository
    case deviceFlowOff
    case registration
    case denied
    case expired
    case notInstalled(URL?)
    case permissions
    case excess
    case permanent
    case suspended
    case tooMany
    case storage
    case unavailable

    var errorDescription: String? {
        switch self {
        case .repository: "Use a repository like owner/project."
        case .deviceFlowOff: "This build’s GitHub App has device flow turned off. Nothing was connected."
        case .registration:
            "This build’s GitHub registration can’t be used for publishing. Nothing was connected."
        case .denied: "GitHub sign-in was cancelled. Nothing was connected."
        case .expired: "The code expired. Start again for a new one."
        case .notInstalled:
            "This build’s GitHub App isn’t installed on that repository for your account. Install it there,"
                + " then connect again."
        case .permissions:
            "The GitHub App needs Issues and Pull requests set to Read and write. Nothing was connected."
        case .excess:
            "This build’s GitHub App has permissions beyond Issues and Pull requests. Blot only connects an"
                + " app limited to those two. Nothing was connected."
        case .permanent:
            "This build’s GitHub App issues sign-ins that never expire. Turn on “Expire user authorization"
                + " tokens” in the app’s settings, then connect again. Nothing was connected."
        case .suspended: "The GitHub App is suspended for that repository’s owner."
        case .tooMany: "Too many repositories to check here. Limit the GitHub App to selected repositories."
        case .storage: "Unlock Keychain and try again."
        case .unavailable: "GitHub couldn’t be reached. Nothing was connected."
        }
    }
}

/// One GitHub account's permission to publish to one repository. Stored whole in its own Keychain item,
/// apart from any read connection, and never placed in a workspace, log or model request.
struct GitHubWriteGrant: Codable {
    let id: UUID
    /// The ChatGPT workspace that connected it. No other workspace on this iPhone sees or uses it.
    let owner: UUID
    let clientID: String
    let login: String
    let userID: Int
    /// owner/name as GitHub spells it.
    let repo: String
    let repoID: Int
    /// Whether GitHub was asked to limit the token itself to this one repository.
    let narrowed: Bool
    var access: String
    var refresh: String?
    var expires: Date?
    var refreshExpires: Date?
    var created = Date()
}

/// What a screen may know about a grant. No credential.
struct GitHubWriteAccount: Equatable, Identifiable {
    let id: UUID
    let login: String
    let repo: String
    let narrowed: Bool
    /// The stored sign-in ended or belongs to another registration. Connect again to use it.
    let stale: Bool

    var identity: WriteProposal.Identity {
        WriteProposal.Identity(account: id, provider: GitHubWrite.provider, login: login)
    }
}

/// The code a person types on github.com. The device code itself never leaves `GitHubWriteAccess`.
struct GitHubWriteCode: Equatable, Identifiable {
    let id: UUID
    let repo: String
    let userCode: String
    let page: URL
    let expires: Date
    /// False when GitHub could not be asked to limit the sign-in to this one repository.
    let narrowed: Bool
}

enum GitHubWriteStatus: Equatable {
    case ready
    /// The sign-in ended or was revoked. The stored credential is gone.
    case reconnect
    case notInstalled
    case permissions
    case excess
    case suspended
    case tooMany
    case unavailable

    var summary: String {
        switch self {
        case .ready: "Ready. Each action still needs your review."
        case .reconnect: "GitHub ended this sign-in. Connect again to publish."
        case .notInstalled: "The GitHub App is no longer installed on this repository."
        case .permissions: "The GitHub App no longer has Issues and Pull requests write permission."
        case .excess:
            "The GitHub App now has permissions beyond Issues and Pull requests. Blot won’t publish with it."
        case .suspended: "The GitHub App is suspended for this repository’s owner."
        case .tooMany: "Too many repositories to check. Limit the GitHub App to selected repositories."
        case .unavailable: "GitHub couldn’t be checked right now."
        }
    }
}

/// A GitHub App user token obtained with the device flow, which needs no client secret.
/// Permissions are the app's fine-grained repository permissions, limited to where it is installed
/// and to what the person can already do.
actor GitHubWriteAccess {
    static let devicePage = URL(string: "https://github.com/login/device")!
    private static let site = "https://github.com"
    private static let api = "https://api.github.com"
    private static let deviceGrant = "urn:ietf:params:oauth:grant-type:device_code"
    private static let prefix = "github-write "
    private static let owed = "github-revoke "
    /// Everything a publishing app may hold. Metadata read comes with every GitHub App.
    private static let allowed = ["metadata": "read", "issues": "write", "pull_requests": "write"]
    private static let pages = 10

    private struct Attempt {
        let owner: UUID
        let repo: String
        let repoID: Int?
        let device: String
        var interval: TimeInterval
        let expires: Date
    }

    private struct Tokens {
        let access: String
        let refresh: String?
        let expires: Date?
        let refreshExpires: Date?
    }

    private enum Coverage: Equatable {
        case covered(name: String, id: Int)
        case status(GitHubWriteStatus)
        case unauthorized
    }

    let config: GitHubWriteConfig
    private let vault: OAuthVault
    private let transport: WriteTransport
    private let now: @Sendable () -> Date
    private var attempts = [UUID: Attempt]()
    private var refreshing = [UUID: Task<GitHubWriteGrant?, Never>]()
    private var settling: Task<Int, Never>?
    /// The latest time GitHub has reported on any answer.
    private var latest: Date?

    init(
        config: GitHubWriteConfig, vault: OAuthVault, transport: WriteTransport,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.config = config
        self.vault = vault
        self.transport = transport
        self.now = now
    }

    // MARK: Requests

    private func send(_ request: URLRequest) async -> (Int, [String: Any])? {
        await dated(request).map { ($0.0, $0.1) }
    }

    /// The answer with GitHub's own clock from its Date header, when it sent one.
    private func dated(_ request: URLRequest) async -> (Int, [String: Any], Date?)? {
        guard let (data, response) = try? await transport.send(request), response.url == request.url,
            data.count <= 8_388_608
        else { return nil }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let clock = response.value(forHTTPHeaderField: "Date").flatMap(GitHubWrite.httpDate)
        if let clock { latest = max(latest ?? clock, clock) }
        return (response.statusCode, object ?? [:], clock)
    }

    private func form(_ path: String, _ fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: URL(string: Self.site + path)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = OAuthText.form(fields)
        return request
    }

    private func read(_ path: String, token: String?) -> URLRequest {
        var request = URLRequest(url: URL(string: Self.api + path)!, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return request
    }

    /// The same account and repository always get the same local ID, so reviews made before a sign-in
    /// ended can be checked after connecting again.
    /// The workspace is part of it: the same GitHub account in two workspaces is two grants.
    private static func identifier(owner: UUID, userID: Int, repoID: Int) -> UUID {
        let mix = withUnsafeBytes(of: owner.uuid, Array.init)
        let plain =
            withUnsafeBytes(of: UInt64(truncatingIfNeeded: userID).bigEndian, Array.init)
            + withUnsafeBytes(of: UInt64(truncatingIfNeeded: repoID).bigEndian, Array.init)
        let bytes = zip(plain, mix).map { $0 ^ $1 }
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8],
                bytes[9],
                bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? Double) ?? (value as? Int).map(Double.init)
    }

    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    // MARK: Sign-in

    /// Ask GitHub for a code to show. Nothing is stored until the person enters it and the
    /// repository is confirmed.
    func begin(repo name: String, owner: UUID) async throws -> GitHubWriteCode {
        await settle()
        let repo = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard GitHubWrite.names(repo) else { throw GitHubWriteFailure.repository }
        // A public repository's ID lets GitHub limit the token itself to that repository.
        // A private one can't be looked up yet, so only Blot's own check limits it.
        var repoID: Int?
        if let (status, body) = await send(read("/repos/\(repo)", token: nil)), status == 200,
            let found = body["full_name"] as? String, Self.same(found, repo)
        {
            repoID = body["id"] as? Int
        }
        let request = form(
            "/login/device/code", [("client_id", config.clientID), ("scope", "offline_access")])
        guard let (status, body) = await send(request) else { throw GitHubWriteFailure.unavailable }
        if let error = body["error"] as? String { throw Self.failure(error) }
        guard status == 200, let device = body["device_code"] as? String, OAuthText.token(device, limit: 256),
            let user = body["user_code"] as? String, (4...16).contains(user.count),
            user.utf8.allSatisfy({ GitHubWriteConfig.slug(String(UnicodeScalar($0))) }),
            body["verification_uri"] as? String == Self.devicePage.absoluteString
        else { throw GitHubWriteFailure.unavailable }
        let life = min(max(Self.number(body["expires_in"]) ?? 900, 60), 1800)
        let attempt = Attempt(
            owner: owner, repo: repo, repoID: repoID, device: device,
            interval: min(max(Self.number(body["interval"]) ?? 5, 5), 60),
            expires: now().addingTimeInterval(life))
        let id = UUID()
        attempts = attempts.filter { $0.value.expires > now() }
        attempts[id] = attempt
        return GitHubWriteCode(
            id: id, repo: repo, userCode: user, page: Self.devicePage, expires: attempt.expires,
            narrowed: repoID != nil)
    }

    func cancel(_ code: UUID) { attempts[code] = nil }

    private static func failure(_ error: String) -> GitHubWriteFailure {
        switch error {
        case "access_denied": .denied
        case "expired_token", "bad_verification_code", "incorrect_device_code": .expired
        case "device_flow_disabled": .deviceFlowOff
        case "incorrect_client_credentials", "unsupported_grant_type", "unauthorized_client", "not_found":
            .registration
        default: .unavailable
        }
    }

    /// Poll at GitHub's pace until the person finishes, declines or the code expires.
    func finish(
        _ code: UUID,
        sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) async throws -> GitHubWriteAccount {
        while true {
            guard var attempt = attempts[code] else { throw GitHubWriteFailure.expired }
            do { try await sleep(attempt.interval) } catch {
                attempts[code] = nil
                throw GitHubWriteFailure.denied
            }
            guard attempts[code] != nil else { throw GitHubWriteFailure.denied }
            guard now() < attempt.expires else {
                attempts[code] = nil
                throw GitHubWriteFailure.expired
            }
            var fields = [
                ("client_id", config.clientID), ("device_code", attempt.device),
                ("grant_type", Self.deviceGrant),
            ]
            if let repoID = attempt.repoID { fields.append(("repository_id", String(repoID))) }
            // An outage while waiting is not an answer. Keep the code until it expires.
            guard let (status, body) = await send(form("/login/oauth/access_token", fields)) else { continue }
            guard attempts[code] != nil else {
                // Cancelled while GitHub answered. Whatever arrived is not kept.
                if let tokens = Self.tokens(body, now: now()) {
                    await revoke([tokens.access, tokens.refresh])
                }
                throw GitHubWriteFailure.denied
            }
            switch body["error"] as? String {
            case "authorization_pending": continue
            case "slow_down":
                attempt.interval = min(max(Self.number(body["interval"]) ?? attempt.interval + 5, 5), 120)
                attempts[code] = attempt
                continue
            case let error?:
                attempts[code] = nil
                throw Self.failure(error)
            case nil: break
            }
            attempts[code] = nil
            guard status == 200, let tokens = Self.tokens(body, now: now()) else {
                // A GitHub App token carries no scopes. Anything else is another kind of registration.
                if let stray = body["access_token"] as? String { await revoke([stray]) }
                throw status == 200 ? GitHubWriteFailure.registration : GitHubWriteFailure.unavailable
            }
            // A sign-in that never expires would sit in Keychain for good.
            guard tokens.refresh != nil, tokens.expires != nil else {
                await revoke([tokens.access, tokens.refresh])
                throw GitHubWriteFailure.permanent
            }
            do {
                return try await store(
                    tokens, owner: attempt.owner, repo: attempt.repo, narrowed: attempt.repoID)
            } catch {
                await revoke([tokens.access, tokens.refresh])
                throw error
            }
        }
    }

    private static func tokens(_ body: [String: Any], now: Date) -> Tokens? {
        guard let access = body["access_token"] as? String, OAuthText.token(access, limit: 512),
            (body["token_type"] as? String).map({ same($0, "bearer") }) ?? true
        else { return nil }
        let scope = (body["scope"] as? String ?? "").split(whereSeparator: { $0 == " " || $0 == "," })
        guard scope.allSatisfy({ $0 == "offline_access" }) else { return nil }
        let refresh = (body["refresh_token"] as? String).flatMap {
            OAuthText.token($0, limit: 512) ? $0 : nil
        }
        return Tokens(
            access: access, refresh: refresh,
            expires: (Self.number(body["expires_in"])).map { now.addingTimeInterval($0) },
            refreshExpires: (Self.number(body["refresh_token_expires_in"])).map { now.addingTimeInterval($0) }
        )
    }

    private func store(
        _ tokens: Tokens, owner: UUID, repo: String, narrowed: Int?
    ) async throws -> GitHubWriteAccount {
        guard let (status, me) = await send(read("/user", token: tokens.access)), status == 200,
            let login = me["login"] as? String, GitHubWrite.names(login + "/x"), let userID = me["id"] as? Int
        else { throw GitHubWriteFailure.unavailable }
        let name: String
        let repoID: Int
        switch await coverage(repo, token: tokens.access) {
        case .covered(let found, let id):
            guard narrowed == nil || narrowed == id else { throw GitHubWriteFailure.notInstalled(nil) }
            (name, repoID) = (found, id)
        case .status(.notInstalled): throw GitHubWriteFailure.notInstalled(config.installPage)
        case .status(.permissions): throw GitHubWriteFailure.permissions
        case .status(.excess): throw GitHubWriteFailure.excess
        case .status(.suspended): throw GitHubWriteFailure.suspended
        case .status(.tooMany): throw GitHubWriteFailure.tooMany
        case .unauthorized: throw GitHubWriteFailure.registration
        case .status: throw GitHubWriteFailure.unavailable
        }
        // Connecting the same account and repository again replaces the earlier grant.
        let earlier = grants().first { $0.owner == owner && $0.userID == userID && $0.repoID == repoID }
        let grant = GitHubWriteGrant(
            id: earlier?.id ?? Self.identifier(owner: owner, userID: userID, repoID: repoID), owner: owner,
            clientID: config.clientID,
            login: login, userID: userID, repo: name,
            repoID: repoID, narrowed: narrowed != nil, access: tokens.access, refresh: tokens.refresh,
            expires: tokens.expires, refreshExpires: tokens.refreshExpires, created: now())
        if let earlier { while let running = refreshing[earlier.id] { _ = await running.value } }
        do { try save(grant) } catch { throw GitHubWriteFailure.storage }
        if let earlier { await revoke([earlier.access, earlier.refresh]) }
        return account(grant)
    }

    // MARK: Repository check

    /// Whether this token can act in the repository through an installation that grants both
    /// write permissions. Asked at sign-in and again before every request.
    private func coverage(_ repo: String, token: String) async -> Coverage {
        let owner = String(repo.split(separator: "/")[0])
        var candidates = [Int]()
        var weak = false
        var excess = false
        var suspended = false
        pages: for page in 1...Self.pages {
            guard
                let (status, body) = await send(
                    read("/user/installations?per_page=100&page=\(page)", token: token))
            else { return .status(.unavailable) }
            if status == 401 { return .unauthorized }
            guard status == 200, let list = body["installations"] as? [[String: Any]] else {
                return .status(.unavailable)
            }
            for row in list {
                guard let id = row["id"] as? Int, let account = row["account"] as? [String: Any],
                    let name = account["login"] as? String, Self.same(name, owner)
                else { continue }
                if !(row["suspended_at"] is NSNull), row["suspended_at"] != nil {
                    suspended = true
                    continue
                }
                let permissions = row["permissions"] as? [String: Any] ?? [:]
                guard permissions["issues"] as? String == "write",
                    permissions["pull_requests"] as? String == "write"
                else {
                    weak = true
                    continue
                }
                // A token carries everything the app was given, so an app given more is refused.
                guard permissions.allSatisfy({ Self.allowed[$0.key] == $0.value as? String }) else {
                    excess = true
                    continue
                }
                candidates.append(id)
            }
            if list.count < 100 { break pages }
            if page == Self.pages { return .status(.tooMany) }
        }
        for installation in candidates {
            for page in 1...Self.pages {
                let path = "/user/installations/\(installation)/repositories?per_page=100&page=\(page)"
                guard let (status, body) = await send(read(path, token: token)) else {
                    return .status(.unavailable)
                }
                if status == 401 { return .unauthorized }
                guard status == 200, let list = body["repositories"] as? [[String: Any]] else {
                    return .status(.unavailable)
                }
                for row in list {
                    if let name = row["full_name"] as? String, Self.same(name, repo),
                        let id = row["id"] as? Int
                    {
                        return .covered(name: name, id: id)
                    }
                }
                if list.count < 100 { break }
                if page == Self.pages { return .status(.tooMany) }
            }
        }
        return .status(suspended ? .suspended : excess ? .excess : weak ? .permissions : .notInstalled)
    }

    // MARK: Storage

    private func key(_ id: UUID) -> String { Self.prefix + id.uuidString.lowercased() }

    private func save(_ grant: GitHubWriteGrant) throws {
        try vault.write(key(grant.id), JSONEncoder().encode(grant))
    }

    private func grant(_ id: UUID) -> GitHubWriteGrant? {
        (try? vault.read(key(id))).flatMap { $0 }.flatMap {
            try? JSONDecoder().decode(GitHubWriteGrant.self, from: $0)
        }
    }

    private func grants() -> [GitHubWriteGrant] {
        ((try? vault.keys()) ?? []).filter { $0.hasPrefix(Self.prefix) }
            .compactMap { UUID(uuidString: String($0.dropFirst(Self.prefix.count))) }.compactMap(grant)
    }

    private func account(_ grant: GitHubWriteGrant) -> GitHubWriteAccount {
        let ended = grant.expires.map { $0 <= now() } ?? false
        let renewable = grant.refresh != nil && grant.refreshExpires.map { $0 > now() } ?? true
        return GitHubWriteAccount(
            id: grant.id, login: grant.login, repo: grant.repo, narrowed: grant.narrowed,
            stale: grant.clientID != config.clientID || (ended && !renewable))
    }

    /// Only what this workspace connected.
    func accounts(owner: UUID) -> [GitHubWriteAccount] {
        grants().filter { $0.owner == owner }.sorted {
            ($0.repo.lowercased(), $0.login.lowercased()) < ($1.repo.lowercased(), $1.login.lowercased())
        }
        .map(account)
    }

    // MARK: Use

    /// The token GitHub replaces a used refresh token with is saved before anyone continues.
    /// Callers that arrive together share one request.
    private func refresh(_ id: UUID) async -> GitHubWriteGrant? {
        if let running = refreshing[id] { return await running.value }
        let task = Task { () -> GitHubWriteGrant? in
            guard var grant = grant(id), let secret = grant.refresh else { return nil }
            let request = form(
                "/login/oauth/access_token",
                [("client_id", config.clientID), ("grant_type", "refresh_token"), ("refresh_token", secret)])
            guard let (status, body) = await send(request) else { return nil }
            if body["error"] != nil {
                // GitHub no longer honours this sign-in. Keeping a dead credential helps no one.
                if body["error"] as? String == "bad_refresh_token" { try? vault.remove(key(id)) }
                return nil
            }
            guard status == 200, let tokens = Self.tokens(body, now: now()) else { return nil }
            guard tokens.refresh != nil, tokens.expires != nil else {
                // The app stopped expiring its sign-ins. This one ends here.
                try? vault.remove(key(id))
                await revoke([tokens.access, tokens.refresh])
                return nil
            }
            grant.access = tokens.access
            grant.refresh = tokens.refresh
            grant.expires = tokens.expires
            grant.refreshExpires = tokens.refreshExpires
            // Disconnected while refreshing: the new tokens are revoked, not kept.
            guard self.grant(id) != nil, (try? save(grant)) != nil else {
                await revoke([tokens.access, tokens.refresh])
                return nil
            }
            return grant
        }
        refreshing[id] = task
        let result = await task.value
        refreshing[id] = nil
        return result
    }

    /// Check the stored grant against GitHub now: same person, same repository, still installed
    /// with both write permissions. Returns the credential only when every check passes.
    private func verified(_ id: UUID) async -> (GitHubWriteStatus, GitHubWriteGrant?, clock: Date?) {
        guard var grant = grant(id) else { return (.reconnect, nil, nil) }
        guard grant.clientID == config.clientID else { return (.reconnect, nil, nil) }
        var renewed = false
        if let expires = grant.expires, expires.timeIntervalSince(now()) < 300 {
            guard let fresh = await refresh(id) else {
                return (self.grant(id) == nil || grant.refresh == nil ? .reconnect : .unavailable, nil, nil)
            }
            grant = fresh
            renewed = true
        }
        while true {
            guard let (status, me, clock) = await dated(read("/user", token: grant.access)) else {
                return (.unavailable, nil, nil)
            }
            var refused = status == 401
            var result = Coverage.unauthorized
            if status == 200 {
                // A renamed or different account is not the one that was chosen.
                guard me["id"] as? Int == grant.userID, let login = me["login"] as? String,
                    Self.same(login, grant.login)
                else {
                    try? vault.remove(key(id))
                    await revoke([grant.access, grant.refresh])
                    return (.reconnect, nil, nil)
                }
                result = await coverage(grant.repo, token: grant.access)
                refused = result == .unauthorized
            } else if !refused {
                return (.unavailable, nil, nil)
            }
            if refused {
                // One refresh, in case the token alone ended early. Otherwise the sign-in is over.
                if !renewed, grant.refresh != nil, let fresh = await refresh(id) {
                    grant = fresh
                    renewed = true
                    continue
                }
                if self.grant(id) != nil, renewed || grant.refresh == nil { try? vault.remove(key(id)) }
                return (self.grant(id) == nil ? .reconnect : .unavailable, nil, nil)
            }
            switch result {
            case .covered(_, let repoID):
                // A repository deleted and recreated under the same name is a different place.
                guard repoID == grant.repoID else { return (.notInstalled, nil, nil) }
                // Disconnected while checking.
                guard self.grant(id) != nil else { return (.reconnect, nil, nil) }
                return (.ready, grant, clock)
            case .status(let status): return (status, nil, nil)
            case .unauthorized: return (.unavailable, nil, nil)
            }
        }
    }

    func status(_ id: UUID, owner: UUID) async -> GitHubWriteStatus {
        guard grant(id)?.owner == owner else { return .reconnect }
        return await verified(id).0
    }

    /// Ask again for every request. Nothing is cached between a decision and its execution.
    func lease(for identity: WriteProposal.Identity, destination: String, owner: UUID) async -> WriteLease? {
        guard identity.provider == GitHubWrite.provider, let stored = grant(identity.account),
            stored.owner == owner,
            Self.same(stored.login, identity.login), Self.same(stored.repo, destination),
            case (.ready, let grant?, let clock) = await verified(identity.account), grant.owner == owner
        else { return nil }
        return WriteLease(
            identity: WriteProposal.Identity(
                account: grant.id, provider: GitHubWrite.provider, login: grant.login),
            destinations: [grant.repo], secret: WriteSecret(grant.access),
            // The last answer of the check, not its first: nothing older than the check can match later.
            clock: clock.map { max($0, latest ?? $0) })
    }

    // MARK: Disconnect

    /// Clears this iPhone first, then asks GitHub to revoke both tokens.
    /// Returns whether GitHub accepted the request. Another workspace's grant is left alone.
    @discardableResult
    func disconnect(_ id: UUID, owner: UUID) async throws -> Bool {
        while let running = refreshing[id] { _ = await running.value }
        guard let grant = grant(id) else {
            do { try vault.remove(key(id)) } catch { throw GitHubWriteFailure.storage }
            return false
        }
        guard grant.owner == owner else { return false }
        do { try vault.remove(key(id)) } catch { throw GitHubWriteFailure.storage }
        return await revoke([grant.access, grant.refresh])
    }

    /// GitHub's credential revocation endpoint takes no authentication and no client secret.
    /// 202 means accepted, not confirmed. Anything else leaves the tokens in a Keychain record that
    /// nothing reads for access, so `settle` can ask again later.
    @discardableResult
    private func revoke(_ secrets: [String?]) async -> Bool {
        let list = secrets.compactMap { $0 }
        guard !list.isEmpty else { return false }
        guard await revocation(list) else {
            if let data = try? JSONEncoder().encode(list) {
                try? vault.write(Self.owed + UUID().uuidString.lowercased(), data)
            }
            return false
        }
        return true
    }

    private func revocation(_ list: [String]) async -> Bool {
        var request = URLRequest(url: URL(string: Self.api + "/credentials/revoke")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["credentials": list])
        return await send(request)?.0 == 202
    }

    /// Ask GitHub again to revoke sign-ins it did not confirm revoking. Called at launch and before
    /// a new sign-in. Returns how many are still owed.
    @discardableResult
    func settle() async -> Int {
        if let settling { return await settling.value }
        let task = Task { () -> Int in
            var left = 0
            for name in ((try? vault.keys()) ?? []).filter({ $0.hasPrefix(Self.owed) }) {
                guard let data = (try? vault.read(name)).flatMap({ $0 }),
                    let list = try? JSONDecoder().decode([String].self, from: data), !list.isEmpty
                else {
                    try? vault.remove(name)
                    continue
                }
                if await revocation(list) { try? vault.remove(name) } else { left += 1 }
            }
            return left
        }
        settling = task
        let left = await task.value
        settling = nil
        return left
    }
}

/// The only `WriteAuthorizer` a real build has. It holds no credential between requests.
@MainActor final class GitHubWriteAuthorizer: WriteAuthorizer {
    private let access: GitHubWriteAccess
    /// The ChatGPT workspace in use right now. Signed out, nothing can be published.
    private let owner: () -> UUID?
    init(_ access: GitHubWriteAccess, owner: @escaping () -> UUID?) {
        self.access = access
        self.owner = owner
    }

    func writeLease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease? {
        guard let owner = owner() else { return nil }
        return await access.lease(for: identity, destination: destination, owner: owner)
    }
}

/// Never follows a redirect, so a credential only reaches the address it was prepared for.
struct GitHubWriteWire: WriteTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await NoRedirect.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// The account and repository a channel publishes to. Names only. The credential stays in Keychain.
struct GitHubWriteBinding: Codable, Equatable {
    let account: UUID
    let login: String
    let repo: String

    var identity: WriteProposal.Identity {
        WriteProposal.Identity(account: account, provider: GitHubWrite.provider, login: login)
    }
}

extension GitHubWrite {
    /// owner/name in the characters GitHub allows.
    static func names(_ repo: String) -> Bool {
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2
            && parts.allSatisfy { part in
                (1...100).contains(part.count) && part != "." && part != ".."
                    && part.utf8.allSatisfy { byte in
                        GitHubWriteConfig.slug(String(UnicodeScalar(byte))) || byte == 0x2E || byte == 0x5F
                    }
            }
    }
}

extension Workspace {
    /// A person starts a publication themselves, in a channel that chose where it may go.
    /// It only creates the decision. Nothing is sent until that exact text is approved.
    @discardableResult
    mutating func proposeWrite(
        in channel: UUID, adapter id: String, target fields: [String: String], content: [String: String],
        now: Date = .now
    ) throws -> UUID {
        guard let index = channels.firstIndex(where: { $0.id == channel }),
            let binding = channels[index].writeAccess, let adapter = GitHubWrite.registry[id]
        else { throw WriteProblem("Choose where this channel can publish first.") }
        var target = fields
        // The destination is the channel's choice, never the form's.
        target["repo"] = binding.repo
        try adapter.validate(target: target, content: content)
        var item = WriteProposal(
            channel: channel, adapter: id, identity: binding.identity, target: target, content: content)
        item.created = now
        item.updated = now
        channels[index].writes = (channels[index].writes ?? []) + [item]
        return item.id
    }

    /// Change or clear where one channel may publish. Reviews made for the earlier choice can no longer be
    /// approved here. One that may already have reached GitHub stays so it can still be checked.
    mutating func setWriteAccess(_ binding: GitHubWriteBinding?, in channel: UUID, now: Date = .now) {
        guard let index = channels.firstIndex(where: { $0.id == channel }) else { return }
        let earlier = channels[index].writeAccess
        channels[index].writeAccess = binding
        guard let earlier, earlier.account != binding?.account || earlier.repo != binding?.repo else {
            return
        }
        for j in channels[index].writes?.indices ?? 0..<0
        where channels[index].writes?[j].identity.account == earlier.account {
            if channels[index].writes?[j].phase == .notSent {
                channels[index].writes?[j].decline(now: now)
            } else {
                channels[index].writes?[j].withdraw(
                    "Publishing from this channel was turned off. Nothing was sent.", now: now)
            }
        }
    }

    /// Disconnecting a grant removes the choice from every channel and closes every review that
    /// could still be sent, including one GitHub refused earlier.
    mutating func removeWriteAccess(_ account: UUID, now: Date = .now) {
        for index in channels.indices where channels[index].writeAccess?.account == account {
            channels[index].writeAccess = nil
        }
        withdrawWrites(account: account, now: now)
        for i in channels.indices {
            for j in channels[i].writes?.indices ?? 0..<0
            where channels[i].writes?[j].identity.account == account
                && channels[i].writes?[j].phase == .notSent
            {
                channels[i].writes?[j].decline(now: now)
            }
        }
    }

    /// Whether the review's own channel still publishes to the account and repository it names.
    func publishes(_ item: WriteProposal) -> Bool {
        guard let binding = channels.first(where: { $0.id == item.channel })?.writeAccess else {
            return false
        }
        return binding.account == item.identity.account
            && binding.login.caseInsensitiveCompare(item.identity.login) == .orderedSame
            && binding.repo.caseInsensitiveCompare(item.target["repo"] ?? "") == .orderedSame
    }
}

#if canImport(Security)
    /// Its own Keychain service, so a write credential never sits beside a read connection.
    final class GitHubWriteKeychain: OAuthVault {
        private let service = "com.nrempel.blot.github-write"

        private func query(_ key: String?) -> [String: Any] {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrSynchronizable as String: false, kSecUseDataProtectionKeychain as String: true,
            ]
            if let key { query[kSecAttrAccount as String] = key }
            return query
        }

        func read(_ key: String) throws -> Data? {
            var query = query(key)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var value: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &value)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = value as? Data else { throw OAuthFailure.storage }
            return data
        }

        func write(_ key: String, _ value: Data) throws {
            let values: [String: Any] = [
                kSecValueData as String: value,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            var status = SecItemUpdate(query(key) as CFDictionary, values as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query(key).merging(values) { _, new in new } as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw OAuthFailure.storage }
        }

        func remove(_ key: String) throws {
            let status = SecItemDelete(query(key) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw OAuthFailure.storage }
        }

        func keys() throws -> [String] {
            var query = query(nil)
            query[kSecReturnAttributes as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitAll
            var value: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &value)
            if status == errSecItemNotFound { return [] }
            guard status == errSecSuccess, let items = value as? [[String: Any]] else {
                throw OAuthFailure.storage
            }
            return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
        }
    }
#endif

extension GitHubWriteAccess {
    /// Nil unless this build was given its own GitHub App client ID. See docs/providers.md.
    static let device: GitHubWriteAccess? = {
        #if canImport(Security)
            let info = Bundle.main.infoDictionary ?? [:]
            guard
                let config = GitHubWriteConfig(
                    clientID: info["BlotGitHubWriteClientID"] as? String,
                    slug: info["BlotGitHubWriteAppSlug"] as? String)
            else { return nil }
            return GitHubWriteAccess(
                config: config, vault: GitHubWriteKeychain(), transport: GitHubWriteWire())
        #else
            return nil
        #endif
    }()
}

extension Store {
    /// The workspace GitHub publishing acts for: the signed-in ChatGPT workspace, and none once
    /// signed out, even though the saved workspace keeps its owner.
    var publisher: UUID? { accountStatus == .signedOut ? nil : state.owner }
}

extension WriteCapability {
    /// Real publishing exists only in a build with its own registration, and never in the demo.
    @MainActor static func github(
        _ access: GitHubWriteAccess? = .device, demo: Bool, transport: WriteTransport = GitHubWriteWire(),
        owner: @escaping () -> UUID?
    ) -> WriteCapability? {
        guard !demo, let access else { return nil }
        let capability = WriteCapability(
            authorizer: GitHubWriteAuthorizer(access, owner: owner), transport: transport)
        capability.permits = { $0.publishes($1) }
        return capability
    }
}
