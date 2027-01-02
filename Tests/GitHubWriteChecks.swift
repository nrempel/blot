import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A fictional GitHub answering from memory. Nothing here reaches the network.
private func ok(_ pass: Bool, _ note: String = "", line: UInt = #line) {
    precondition(pass, "GitHubWriteChecks line \(line) \(note)")
}

/// The workspace most checks run in. `security` adds a second one.
extension GitHubWriteAccess {
    fileprivate func begin(repo: String) async throws -> GitHubWriteCode {
        try await begin(repo: repo, owner: GitHubWriteChecks.owner)
    }
    fileprivate func accounts() -> [GitHubWriteAccount] { accounts(owner: GitHubWriteChecks.owner) }
    fileprivate func status(_ id: UUID) async -> GitHubWriteStatus {
        await status(id, owner: GitHubWriteChecks.owner)
    }
    fileprivate func lease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease? {
        await lease(for: identity, destination: destination, owner: GitHubWriteChecks.owner)
    }
    @discardableResult fileprivate func disconnect(_ id: UUID) async throws -> Bool {
        try await disconnect(id, owner: GitHubWriteChecks.owner)
    }
}

/// A Keychain in memory for the write grants.
final class WriteVault: OAuthVault {
    var items = [String: Data]()
    func read(_ key: String) throws -> Data? { items[key] }
    func write(_ key: String, _ value: Data) throws { items[key] = value }
    func remove(_ key: String) throws { items[key] = nil }
    func keys() throws -> [String] { items.keys.sorted() }
}

enum GitHubWriteChecks {
    static let owner = UUID()
    final class World: WriteTransport, @unchecked Sendable {
        struct Install {
            var id: Int
            var owner: String
            var permissions = ["issues": "write", "pull_requests": "write", "metadata": "read"]
            var suspended = false
            var repos: [(String, Int)]
        }
        struct User {
            var id: Int
            var login: String
        }

        private let lock = NSLock()
        var requests = [URLRequest]()
        var publicRepos = ["example-studio/checkout": 41]
        var installs = [Install(id: 7, owner: "example-studio", repos: [("example-studio/checkout", 41)])]
        /// Access token to the person it belongs to.
        var live = [String: User]()
        var refreshTokens = [String: User]()
        var next = User(id: 1001, login: "finn-example")
        var pending = 1
        var slow = false
        var deviceError: String?
        var tokenError: String?
        var scope = ""
        var expiring = true
        var refreshError: String?
        var down = false
        var issued = 0
        var refreshes = 0
        var revoked = [String]()
        var posts = [URLRequest]()
        var delay: UInt64 = 0
        /// GitHub's own clock, sent as the Date header.
        var clock = ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z")!
        /// Seconds GitHub's clock advances with each answer.
        var tick: TimeInterval = 0

        static func fields(_ request: URLRequest) -> [String: String] {
            var result = [String: String]()
            for pair in String(decoding: request.httpBody ?? Data(), as: UTF8.self).split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                result[parts[0]] = parts.count > 1 ? parts[1].removingPercentEncoding : ""
            }
            return result
        }

        private func grant(_ user: User) -> [String: Any] {
            issued += 1
            let access = "ghu_synthetic\(issued)"
            live[access] = user
            var body: [String: Any] = ["access_token": access, "token_type": "bearer", "scope": scope]
            if expiring {
                let refresh = "ghr_synthetic\(issued)"
                refreshTokens[refresh] = user
                body["refresh_token"] = refresh
                body["expires_in"] = 28800
                body["refresh_token_expires_in"] = 15_897_600
            }
            return body
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            if delay > 0 { try await Task.sleep(nanoseconds: delay) }
            let (status, object): (Int, Any) = try lock.withLock {
                requests.append(request)
                if down { throw URLError(.notConnectedToInternet) }
                return answer(request)
            }
            return (
                try JSONSerialization.data(withJSONObject: object),
                HTTPURLResponse(
                    url: request.url!, statusCode: status, httpVersion: nil,
                    headerFields: [
                        "Date": WriteChecks.Wire.http(
                            lock.withLock {
                                clock += tick
                                return clock
                            })
                    ])!
            )
        }

        private func answer(_ request: URLRequest) -> (Int, Any) {
            let url = request.url!
            let bearer = request.value(forHTTPHeaderField: "Authorization").map { String($0.dropFirst(7)) }
            let form = Self.fields(request)
            ok(form["client_secret"] == nil, "A client secret must never be sent")
            switch (url.host!, url.path) {
            case ("github.com", "/login/device/code"):
                ok(form["client_id"] == clientID && bearer == nil)
                if let deviceError { return (200, ["error": deviceError]) }
                return (
                    200,
                    [
                        "device_code": "synthetic-device-code", "user_code": "WDJB-MJHT",
                        "verification_uri": "https://github.com/login/device", "expires_in": 900,
                        "interval": 5,
                    ]
                )
            case ("github.com", "/login/oauth/access_token"):
                ok(form["client_id"] == clientID && bearer == nil)
                if form["grant_type"] == "refresh_token" {
                    refreshes += 1
                    if let refreshError { return (200, ["error": refreshError]) }
                    guard let user = refreshTokens.removeValue(forKey: form["refresh_token"] ?? "") else {
                        return (200, ["error": "bad_refresh_token"])
                    }
                    live = live.filter { $0.value.id != user.id }
                    return (200, grant(user))
                }
                ok(form["grant_type"] == "urn:ietf:params:oauth:grant-type:device_code")
                ok(form["device_code"] == "synthetic-device-code")
                if let tokenError { return (200, ["error": tokenError]) }
                if slow {
                    slow = false
                    return (200, ["error": "slow_down", "interval": 10])
                }
                if pending > 0 {
                    pending -= 1
                    return (200, ["error": "authorization_pending"])
                }
                return (200, grant(next))
            case ("api.github.com", "/credentials/revoke"):
                ok(bearer == nil, "Revocation is unauthenticated")
                let body = try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: [String]]
                for secret in body["credentials"]! {
                    revoked.append(secret)
                    live[secret] = nil
                    refreshTokens[secret] = nil
                }
                return (202, [:] as [String: Any])
            case ("api.github.com", let path):
                if request.httpMethod == "POST" {
                    posts.append(request)
                    guard bearer.flatMap({ live[$0] }) != nil else { return (401, [:] as [String: Any]) }
                    return (
                        201,
                        ["html_url": "https://github.com/example-studio/checkout/issues/12#issuecomment-5"]
                    )
                }
                if path.hasPrefix("/repos/"), bearer == nil {
                    let name = String(path.dropFirst(7))
                    guard let id = publicRepos[name] else { return (404, [:] as [String: Any]) }
                    return (200, ["id": id, "full_name": name])
                }
                guard let user = bearer.flatMap({ live[$0] }) else { return (401, [:] as [String: Any]) }
                if path == "/user" { return (200, ["id": user.id, "login": user.login]) }
                if path == "/user/installations" {
                    return (
                        200,
                        [
                            "installations": installs.map {
                                [
                                    "id": $0.id, "account": ["login": $0.owner],
                                    "permissions": $0.permissions,
                                    "suspended_at": $0.suspended ? "2030-01-01T00:00:00Z" as Any : NSNull(),
                                ] as [String: Any]
                            }
                        ]
                    )
                }
                if let install = installs.first(where: { path == "/user/installations/\($0.id)/repositories" }
                ) {
                    return (200, ["repositories": install.repos.map { ["full_name": $0.0, "id": $0.1] }])
                }
                return (404, [:] as [String: Any])
            default:
                ok(false, "Unexpected host \(url)")
                return (500, [:] as [String: Any])
            }
        }
    }

    static let clientID = "Iv23liSYNTHETIC0001"
    static let repo = "example-studio/checkout"
    static let start = ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z")!

    final class Clock: @unchecked Sendable {
        var time = start
    }

    @MainActor static func access(
        _ world: World, _ vault: WriteVault = WriteVault(), clock: Clock = Clock()
    )
        -> GitHubWriteAccess
    {
        GitHubWriteAccess(
            config: GitHubWriteConfig(clientID: clientID, slug: "blot-example")!, vault: vault,
            transport: world,
            now: { clock.time })
    }

    @MainActor static func connect(_ access: GitHubWriteAccess, repo name: String = repo) async throws
        -> GitHubWriteAccount
    {
        let code = try await access.begin(repo: name)
        return try await access.finish(code.id, sleep: { _ in })
    }

    @MainActor static func failure(_ work: () async throws -> Void) async -> GitHubWriteFailure? {
        do { try await work() } catch { return error as? GitHubWriteFailure }
        return nil
    }

    @MainActor static func run() async throws {
        config()
        try await signIn()
        await refusals()
        try await leases()
        try await refresh()
        try await disconnect()
        try await endToEnd()
        try await security()
        print("GitHub write access checks passed")
    }

    @MainActor static func config() {
        // Unset, an unexpanded build setting and anything that isn't a plain identifier all mean off.
        for value in [nil, "", "  ", "$(BLOT_GITHUB_CLIENT_ID)", "short", "has space in it", "a/b/c/d/e/f"] {
            ok(GitHubWriteConfig(clientID: value) == nil)
        }
        let config = GitHubWriteConfig(clientID: " \(clientID) ", slug: "blot-example")!
        ok(config.clientID == clientID)
        ok(config.installPage?.absoluteString == "https://github.com/apps/blot-example/installations/new")
        ok(GitHubWriteConfig(clientID: clientID, slug: "../evil")!.installPage == nil)
        ok(WriteCapability.github(nil, demo: false, owner: { owner }) == nil)
        ok(GitHubWriteAccess.device == nil, "A test binary has no registration")
        for name in ["owner", "owner/", "/x", "a/b/c", "a b/c", "a/..", "a/b?x=1", "a/b#c", "a%2F/b"] {
            ok(!GitHubWrite.names(name))
        }
        ok(GitHubWrite.names("example-studio/check_out.ios"))
    }

    @MainActor static func signIn() async throws {
        let world = World()
        let vault = WriteVault()
        let access = Self.access(world, vault)
        world.slow = true
        let code = try await access.begin(repo: " \(repo) ")
        ok(code.userCode == "WDJB-MJHT" && code.page.absoluteString == "https://github.com/login/device")
        ok(code.repo == repo)
        ok(try vault.keys().isEmpty, "Nothing is stored before the person finishes on GitHub")
        final class Waits: @unchecked Sendable { var list = [TimeInterval]() }
        let waits = Waits()
        let account = try await access.finish(code.id, sleep: { waits.list.append($0) })
        // GitHub's pace is respected, including the longer interval after slow_down.
        ok(waits.list == [5, 10, 10])
        ok(account.login == "finn-example" && account.repo == repo && account.narrowed && !account.stale)
        let polls = world.requests.filter { $0.url?.path == "/login/oauth/access_token" }
        ok(polls.count == 3 && polls.allSatisfy { World.fields($0)["repository_id"] == "41" })
        ok(
            World.fields(world.requests.first { $0.url?.path == "/login/device/code" }!)["scope"]
                == "offline_access")
        // One Keychain item, under its own name, holding the tokens.
        let keys = try vault.keys()
        ok(keys == ["github-write " + account.id.uuidString.lowercased()])
        ok(String(decoding: try vault.read(keys[0])!, as: UTF8.self).contains("ghu_synthetic1"))
        ok("\(account)".contains("ghu_") == false)
        // The code is single use.
        ok(await failure { _ = try await access.finish(code.id, sleep: { _ in }) } == .expired)
        // Connecting the same account and repository again replaces the grant and revokes the old tokens.
        let again = try await connect(access)
        ok(try again.id == account.id && (try vault.keys()).count == 1)
        ok(world.revoked == ["ghu_synthetic1", "ghr_synthetic1"])
        // A second account gets its own item.
        world.next = .init(id: 2002, login: "rowan-example")
        let other = try await connect(access)
        ok(try other.id != account.id && (try vault.keys()).count == 2)
        ok(await access.accounts().map(\.login) == ["finn-example", "rowan-example"])
        // A private repository can't be looked up first, so the token isn't narrowed by GitHub.
        world.installs[0].repos.append(("example-studio/private", 77))
        let hidden = try await connect(access, repo: "example-studio/private")
        ok(!hidden.narrowed && hidden.repo == "example-studio/private")
        ok(
            World.fields(world.requests.last { $0.url?.path == "/login/oauth/access_token" }!)[
                "repository_id"] == nil)
    }

    @MainActor static func refusals() async {
        func attempt(_ change: (World) -> Void, repo name: String = repo) async -> (
            GitHubWriteFailure?, World, WriteVault
        ) {
            let world = World()
            let vault = WriteVault()
            change(world)
            let access = Self.access(world, vault)
            let problem = await failure { _ = try await connect(access, repo: name) }
            ok((try? vault.keys()) == [], "A refused sign-in stores nothing")
            return (problem, world, vault)
        }
        ok(await attempt({ _ in }, repo: "not a repo").0 == .repository)
        ok(await attempt({ $0.deviceError = "device_flow_disabled" }).0 == .deviceFlowOff)
        ok(await attempt({ $0.deviceError = "incorrect_client_credentials" }).0 == .registration)
        ok(await attempt({ $0.tokenError = "access_denied" }).0 == .denied)
        ok(await attempt({ $0.tokenError = "expired_token" }).0 == .expired)
        ok(await attempt({ $0.down = true }).0 == .unavailable)
        // An OAuth app token carries scopes. It is revoked, not kept.
        var (problem, world, _) = await attempt { $0.scope = "repo" }
        ok(problem == .registration && world.revoked == ["ghu_synthetic1"])
        // Not installed on the repository, read-only permissions and a suspended installation.
        (problem, world, _) = await attempt { $0.installs = [] }
        ok(
            problem == .notInstalled(URL(string: "https://github.com/apps/blot-example/installations/new")))
        ok(world.revoked == ["ghu_synthetic1", "ghr_synthetic1"])
        (problem, world, _) = await attempt { $0.installs[0].repos = [("example-studio/other", 9)] }
        ok(
            problem == .notInstalled(URL(string: "https://github.com/apps/blot-example/installations/new")))
        (problem, world, _) = await attempt { $0.installs[0].permissions["pull_requests"] = "read" }
        ok(problem == .permissions && world.revoked.count == 2)
        (problem, world, _) = await attempt { $0.installs[0].permissions["issues"] = nil }
        ok(problem == .permissions)
        (problem, world, _) = await attempt { $0.installs[0].suspended = true }
        ok(problem == .suspended)
        // Another owner's installation with a look-alike repository name doesn't count.
        (problem, world, _) = await attempt {
            $0.installs = [.init(id: 8, owner: "someone-else", repos: [("example-studio/checkout", 41)])]
        }
        ok(
            problem == .notInstalled(URL(string: "https://github.com/apps/blot-example/installations/new")))
        // The code page must be GitHub's own.
        let lying = World()
        final class Redirect: WriteTransport, @unchecked Sendable {
            let world: World
            init(_ world: World) { self.world = world }
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                let (data, response) = try await world.send(request)
                guard request.url?.path == "/login/device/code" else { return (data, response) }
                let text = String(decoding: data, as: UTF8.self)
                    .replacingOccurrences(of: "github.com\\/login\\/device", with: "github.example\\/login")
                    .replacingOccurrences(of: "github.com/login/device", with: "github.example/login")
                return (Data(text.utf8), response)
            }
        }
        let access = GitHubWriteAccess(
            config: GitHubWriteConfig(clientID: clientID)!, vault: WriteVault(), transport: Redirect(lying))
        ok(await failure { _ = try await access.begin(repo: repo) } == .unavailable)
        // Cancelling while waiting keeps nothing, even if GitHub grants a moment later.
        let world2 = World()
        let vault2 = WriteVault()
        let access2 = Self.access(world2, vault2)
        let code = try! await access2.begin(repo: repo)
        world2.pending = 0
        let cancelled = await failure {
            _ = try await access2.finish(code.id, sleep: { _ in await access2.cancel(code.id) })
        }
        ok(cancelled == .denied && (try? vault2.keys()) == [] && world2.live.isEmpty)
    }

    @MainActor static func leases() async throws {
        let world = World()
        let vault = WriteVault()
        let access = Self.access(world, vault)
        let account = try await connect(access)
        let me = account.identity
        var lease = await access.lease(for: me, destination: repo)
        ok(lease?.covers(me, destination: repo) == true && lease?.destinations == [repo])
        // The lease carries GitHub's clock from the check, so a lost answer can be placed later.
        world.clock = start.addingTimeInterval(90)
        ok(await access.lease(for: me, destination: repo)?.clock == start.addingTimeInterval(90))
        // It is the time of the check's last answer, so slow installation reads don't widen the window.
        world.tick = 7
        ok(await access.lease(for: me, destination: repo)?.clock == start.addingTimeInterval(90 + 3 * 7))
        world.tick = 0
        world.clock = start
        ok("\(lease!)".contains("ghu_") == false, "A lease never prints its credential")
        // Every lease asks GitHub again: who this is and whether the repository is still covered.
        let before = world.requests.count
        _ = await access.lease(for: me, destination: repo)
        let paths = world.requests[before...].map { $0.url!.path }
        ok(paths == ["/user", "/user/installations", "/user/installations/7/repositories"])
        // Another repository, login, account or provider is never a fallback, and costs no request.
        let quiet = world.requests.count
        ok(await access.lease(for: me, destination: "example-studio/other") == nil)
        ok(
            await access.lease(
                for: .init(account: me.account, provider: "GitHub", login: "rowan-example"), destination: repo
            ) == nil)
        ok(
            await access.lease(
                for: .init(account: UUID(), provider: "GitHub", login: me.login), destination: repo) == nil)
        ok(
            await access.lease(
                for: .init(account: me.account, provider: "GitLab", login: me.login), destination: repo)
                == nil)
        ok(world.requests.count == quiet)
        // An outage is not a revocation. The grant stays and nothing is leased.
        world.down = true
        ok(await access.lease(for: me, destination: repo) == nil)
        ok(try await access.status(me.account) == .unavailable && (try vault.keys()).count == 1)
        world.down = false
        // Permission reduced, app suspended or uninstalled from the repository: no lease, grant kept.
        world.installs[0].permissions["issues"] = "read"
        ok(await access.lease(for: me, destination: repo) == nil)
        ok(await access.status(me.account) == .permissions)
        world.installs[0].permissions["issues"] = "write"
        world.installs[0].suspended = true
        ok(await access.status(me.account) == .suspended)
        world.installs[0].suspended = false
        world.installs[0].repos = []
        ok(await access.lease(for: me, destination: repo) == nil)
        ok(await access.status(me.account) == .notInstalled)
        // The same name with another ID is a different repository.
        world.installs[0].repos = [(repo, 999)]
        ok(await access.lease(for: me, destination: repo) == nil)
        world.installs[0].repos = [(repo, 41)]
        ok(try await access.status(me.account) == .ready && (try vault.keys()).count == 1)
        // The token now answers for someone else: removed and revoked.
        let token = world.live.keys.first!
        world.live[token] = .init(id: 9, login: "finn-example")
        ok(await access.lease(for: me, destination: repo) == nil)
        ok(try vault.keys().isEmpty && world.revoked.contains(token))
        ok(await access.status(me.account) == .reconnect)
        // Revoked on GitHub, with the refresh token gone too: the stored grant is deleted.
        let second = try await connect(access)
        world.live.removeAll()
        world.refreshTokens.removeAll()
        ok(await access.lease(for: second.identity, destination: repo) == nil)
        ok(try vault.keys().isEmpty)
        // A grant made under another registration is never used.
        let third = try await connect(access)
        let moved = GitHubWriteAccess(
            config: GitHubWriteConfig(clientID: "Iv23liANOTHERBUILD01")!, vault: vault, transport: world)
        let asked = world.requests.count
        ok(await moved.lease(for: third.identity, destination: repo) == nil)
        ok(await moved.accounts().first?.stale == true && world.requests.count == asked)
        lease = await access.lease(for: third.identity, destination: repo)
        ok(lease != nil)
    }

    @MainActor static func refresh() async throws {
        let world = World()
        let vault = WriteVault()
        let clock = Clock()
        let access = Self.access(world, vault, clock: clock)
        let me = try await connect(access).identity
        // Close to expiry, simultaneous callers share one refresh and the rotated token is saved.
        clock.time = start.addingTimeInterval(28800 - 60)
        world.delay = 5_000_000
        async let first = access.lease(for: me, destination: repo)
        async let second = access.lease(for: me, destination: repo)
        let both = await [first, second]
        world.delay = 0
        ok(both.allSatisfy { $0 != nil } && world.refreshes == 1)
        let stored = String(decoding: try vault.read(try vault.keys()[0])!, as: UTF8.self)
        ok(stored.contains("ghr_synthetic2") && !stored.contains("ghr_synthetic1"))
        ok(
            World.fields(world.requests.last { World.fields($0)["grant_type"] == "refresh_token" }!)[
                "refresh_token"] == "ghr_synthetic1")
        // A token that ended early gets one refresh and the check is repeated.
        world.live.removeAll()
        ok(await access.lease(for: me, destination: repo) != nil && world.refreshes == 2)
        // A refresh outage keeps the grant.
        clock.time = clock.time.addingTimeInterval(28800)
        world.refreshError = "temporarily_unavailable"
        ok(try await access.lease(for: me, destination: repo) == nil && (try vault.keys()).count == 1)
        ok(await access.status(me.account) == .unavailable)
        // A refused refresh token ends the sign-in.
        world.refreshError = "bad_refresh_token"
        ok(try await access.lease(for: me, destination: repo) == nil && (try vault.keys()).isEmpty)
        ok(await access.status(me.account) == .reconnect)
        // Connecting the same account and repository again restores the same local ID, so a channel's
        // choice and an earlier unconfirmed review still resolve.
        world.refreshError = nil
        let back = try await connect(access)
        ok(back.id == me.account)
        ok(await access.lease(for: me, destination: repo) != nil)
        _ = try await access.disconnect(back.id)
        // A refresh that comes back with scopes is not accepted.
        world.refreshError = nil
        let other = try await connect(access).identity
        clock.time = clock.time.addingTimeInterval(28800)
        world.scope = "repo"
        ok(await access.lease(for: other, destination: repo) == nil)
    }

    @MainActor static func disconnect() async throws {
        let world = World()
        let vault = WriteVault()
        let access = Self.access(world, vault)
        let finn = try await connect(access)
        world.next = .init(id: 2002, login: "rowan-example")
        let rowan = try await connect(access)
        var state = Workspace(Channel(name: "Studio"))
        state.channels.append(Channel(name: "Docs"))
        state.channels[0].writeAccess = .init(account: finn.id, login: finn.login, repo: finn.repo)
        state.channels[1].writeAccess = .init(account: rowan.id, login: rowan.login, repo: rowan.repo)
        // A channel with no choice can't start anything, and the form can't redirect the destination.
        let loose = Channel(name: "Loose")
        state.channels.append(loose)
        do {
            try state.proposeWrite(
                in: loose.id, adapter: "github.issue-comment", target: ["number": "1"], content: ["body": "x"]
            )
            ok(false)
        } catch {}
        let pending = try state.proposeWrite(
            in: state.channels[0].id, adapter: "github.issue-comment",
            target: ["repo": "someone-else/elsewhere", "number": "12"], content: ["body": "Confirmed."])
        ok(
            state.write(pending)?.target["repo"] == repo && state.write(pending)?.identity == finn.identity)
        ok(state.write(pending)?.phase == .pending)
        do {
            try state.proposeWrite(
                in: state.channels[0].id, adapter: "github.issue-comment", target: ["number": "0"],
                content: ["body": "x"])
            ok(false)
        } catch {}
        do {
            try state.proposeWrite(
                in: state.channels[0].id, adapter: "github.merge", target: [:], content: [:])
            ok(false, "Only the two reviewed adapters exist")
        } catch {}
        let kept = try state.proposeWrite(
            in: state.channels[1].id, adapter: "github.issue-comment", target: ["number": "3"],
            content: ["body": "Thanks."])
        // Stopping or changing a channel's choice closes the reviews made for it and keeps the grant.
        var stopped = state
        let refused = try stopped.proposeWrite(
            in: stopped.channels[0].id, adapter: "github.issue-comment", target: ["number": "4"],
            content: ["body": "Later."])
        stopped.changeWrite(refused) { $0.phase = .notSent }
        stopped.setWriteAccess(nil, in: stopped.channels[0].id)
        ok(stopped.channels[0].writeAccess == nil && stopped.write(pending)?.phase == .withdrawn)
        ok(stopped.write(refused)?.phase == .declined && stopped.write(kept)?.phase == .pending)
        var same = state
        same.setWriteAccess(same.channels[0].writeAccess, in: same.channels[0].id)
        ok(same.write(pending)?.phase == .pending)
        ok(try vault.keys().count == 2)
        // The saved workspace names the choice and never holds a credential.
        let saved = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        ok(saved.contains("finn-example") && !saved.contains("ghu_") && !saved.contains("ghr_"))
        // Disconnect clears this device first, then asks GitHub to revoke both tokens, unauthenticated.
        world.revoked = []
        let accepted = try await access.disconnect(finn.id)
        state.removeWriteAccess(finn.id)
        ok(accepted && world.revoked == ["ghu_synthetic1", "ghr_synthetic1"])
        ok(try vault.keys() == ["github-write " + rowan.id.uuidString.lowercased()])
        ok(state.channels[0].writeAccess == nil && state.write(pending)?.phase == .withdrawn)
        ok(await access.lease(for: finn.identity, destination: repo) == nil)
        // The other account is untouched.
        ok(state.channels[1].writeAccess?.account == rowan.id && state.write(kept)?.phase == .pending)
        ok(await access.lease(for: rowan.identity, destination: repo) != nil)
        // GitHub unreachable: still removed here, and reported as unconfirmed.
        world.down = true
        world.revoked = []
        ok(try await access.disconnect(rowan.id) == false)
        // Nothing usable is left. What GitHub still owes a revocation for waits in its own record.
        var left = try vault.keys()
        let none = await access.accounts().isEmpty
        ok(left.count == 1 && left[0].hasPrefix("github-revoke ") && none)
        ok(await access.lease(for: rowan.identity, destination: repo) == nil)
        ok(try await access.disconnect(rowan.id) == false)
        ok(await access.settle() == 1 && world.revoked.isEmpty)
        // Back online, the next launch or sign-in asks GitHub again and then forgets the tokens.
        world.down = false
        ok(await access.settle() == 0)
        ok(world.revoked == ["ghu_synthetic2", "ghr_synthetic2"])
        left = try vault.keys()
        ok(left.isEmpty && world.live.isEmpty && world.refreshTokens.isEmpty)
        // A new sign-in settles what is owed first.
        let third = try await connect(access)
        world.down = true
        _ = try await access.disconnect(third.id)
        world.down = false
        world.revoked = []
        _ = try await access.begin(repo: repo)
        ok(world.revoked == ["ghu_synthetic3", "ghr_synthetic3"])
    }

    /// One check for each finding of the independent security review.
    @MainActor static func security() async throws {
        // Another ChatGPT workspace on the same iPhone never sees or uses a grant.
        let world = World()
        let vault = WriteVault()
        let access = Self.access(world, vault)
        let mine = try await connect(access)
        let other = UUID()
        let (hidden, shown) = (await access.accounts(owner: other), await access.accounts(owner: owner))
        ok(hidden.isEmpty && shown.count == 1)
        let quiet = world.requests.count
        ok(await access.lease(for: mine.identity, destination: repo, owner: other) == nil)
        ok(await access.status(mine.id, owner: other) == .reconnect && world.requests.count == quiet)
        ok(try await access.disconnect(mine.id, owner: other) == false)
        ok(try vault.keys().count == 1 && world.revoked.isEmpty)
        // Signed out, the authorizer leases nothing.
        final class Seat { var owner: UUID? }
        let seat = Seat()
        let gate = GitHubWriteAuthorizer(access) { seat.owner }
        ok(await gate.writeLease(for: mine.identity, destination: repo) == nil)
        seat.owner = other
        ok(await gate.writeLease(for: mine.identity, destination: repo) == nil)
        seat.owner = owner
        ok(await gate.writeLease(for: mine.identity, destination: repo) != nil)
        // The same GitHub account and repository in the other workspace is a second grant.
        let code = try await access.begin(repo: repo, owner: other)
        let theirs = try await access.finish(code.id, sleep: { _ in })
        ok(theirs.id != mine.id && theirs.login == mine.login)
        ok(try vault.keys().count == 2 && world.revoked.isEmpty)
        ok(await access.lease(for: theirs.identity, destination: repo, owner: owner) == nil)
        ok(try await access.disconnect(theirs.id, owner: other))
        ok(await access.accounts(owner: owner).map(\.id) == [mine.id])
        ok(await access.lease(for: mine.identity, destination: repo) != nil)

        // A refused review does not outlive disconnect, and a channel that stopped publishing sends nothing.
        let box = WriteChecks.Box()
        let channel = box.state.channels[0].id
        box.state.channels[0].writeAccess = .init(account: mine.id, login: mine.login, repo: mine.repo)
        let desk = WriteDesk(
            capability: WriteCapability.github(access, demo: false, transport: world, owner: { owner })!,
            read: { box.state }, change: { box.state.changeWrite($0, $1) }, persist: { true })
        let refused = try box.state.proposeWrite(
            in: channel, adapter: "github.issue-comment", target: ["number": "12"], content: ["body": "One."])
        let repos = world.installs[0].repos
        world.installs[0].repos = []
        await desk.approve(refused, revision: desk.proposal(refused)!.revision)
        ok(desk.proposal(refused)!.phase == .notSent)
        world.installs[0].repos = repos
        _ = try await access.disconnect(mine.id)
        box.state.removeWriteAccess(mine.id)
        ok(box.state.channels[0].writeAccess == nil && desk.proposal(refused)!.phase == .declined)
        let back = try await connect(access)
        ok(back.id == mine.id)
        desk.reviewAgain(refused)
        await desk.approve(refused, revision: desk.proposal(refused)!.revision)
        ok(desk.proposal(refused)!.phase == .declined && world.posts.isEmpty)
        // Even a review left pending by some other path needs its channel to publish there still.
        var loose = WriteProposal(
            channel: channel, adapter: "github.issue-comment", identity: back.identity,
            target: ["repo": repo, "number": "12"], content: ["body": "Two."])
        loose.phase = .pending
        box.state.channels[0].writes?.append(loose)
        for binding in [
            nil, GitHubWriteBinding(account: UUID(), login: back.login, repo: repo),
            GitHubWriteBinding(account: back.id, login: back.login, repo: "example-studio/other"),
        ] {
            box.state.channels[0].writeAccess = binding
            await desk.approve(loose.id, revision: loose.revision)
            ok(desk.proposal(loose.id)!.phase == .pending && world.posts.isEmpty)
            ok(desk.proposal(loose.id)!.note?.contains("no longer publishes") == true)
        }
        box.state.channels[0].writeAccess = .init(account: back.id, login: back.login, repo: repo)
        await desk.approve(loose.id, revision: loose.revision)
        ok(desk.proposal(loose.id)!.phase == .completed && world.posts.count == 1)

        // An app given more than Issues and Pull requests is refused at sign-in and at every lease.
        for extra in ["contents", "administration", "workflows", "secrets"] {
            let world = World()
            let vault = WriteVault()
            world.installs[0].permissions[extra] = "write"
            let problem = await failure { _ = try await connect(Self.access(world, vault)) }
            ok(problem == .excess && (try? vault.keys()) == [] && world.revoked.count == 2)
        }
        world.installs[0].permissions["contents"] = "read"
        ok(await access.lease(for: back.identity, destination: repo) == nil)
        ok(await access.status(back.id) == .excess)
        ok(try vault.keys().count == 1, "The grant is kept so removing the permission restores it")
        world.installs[0].permissions["contents"] = nil
        ok(await access.lease(for: back.identity, destination: repo) != nil)
        // The consent screen is told when GitHub could not limit the sign-in to one repository.
        world.installs[0].repos.append(("example-studio/private", 77))
        ok(try await access.begin(repo: repo).narrowed)
        ok(try await access.begin(repo: "example-studio/private").narrowed == false)

        // A sign-in that never expires is refused and revoked, at connect and at refresh.
        let forever = World()
        let safe = WriteVault()
        forever.expiring = false
        let problem = await failure { _ = try await connect(Self.access(forever, safe)) }
        ok(problem == .permanent && (try? safe.keys()) == [] && forever.revoked == ["ghu_synthetic1"])
        ok(problem?.errorDescription?.contains("Expire user authorization tokens") == true)
        let clock = Clock()
        let turning = World()
        let turned = Self.access(turning, safe, clock: clock)
        let short = try await connect(turned)
        turning.expiring = false
        clock.time = start.addingTimeInterval(28800)
        ok(await turned.lease(for: short.identity, destination: repo) == nil)
        ok(try safe.keys().isEmpty && turning.live.isEmpty)
    }

    /// The real authorizer behind the existing desk: approval, recheck, one POST with that grant's token.
    @MainActor static func endToEnd() async throws {
        let world = World()
        let access = Self.access(world)
        let account = try await connect(access)
        let box = WriteChecks.Box()
        box.state.channels[0].writeAccess = .init(
            account: account.id, login: account.login, repo: account.repo)
        let capability = WriteCapability.github(access, demo: false, transport: world, owner: { owner })!
        ok(
            WriteCapability.github(access, demo: true, owner: { owner }) == nil,
            "The demo never gets real access")
        let desk = WriteDesk(
            capability: capability,
            read: { box.state }, change: { box.state.changeWrite($0, $1) }, persist: { true })
        let id = try box.state.proposeWrite(
            in: box.state.channels[0].id, adapter: "github.issue-comment", target: ["number": "12"],
            content: ["body": "Confirmed on iOS."])
        ok(world.posts.isEmpty, "Creating the decision sends nothing")
        // Uninstalled between the card appearing and the tap: nothing is sent.
        let repos = world.installs[0].repos
        world.installs[0].repos = []
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        ok(desk.proposal(id)!.phase == .notSent && world.posts.isEmpty)
        world.installs[0].repos = repos
        desk.reviewAgain(id)
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        ok(desk.proposal(id)!.phase == .completed && world.posts.count == 1)
        ok(desk.proposal(id)!.placed == start, "GitHub's time of the access check is kept with the attempt")
        let post = world.posts[0]
        ok(
            post.url?.absoluteString
                == "https://api.github.com/repos/example-studio/checkout/issues/12/comments")
        ok(post.value(forHTTPHeaderField: "Authorization") == "Bearer ghu_synthetic1")
        ok(WriteChecks.json(post) == ["body": "Confirmed on iOS."])
        // The token only ever went to GitHub's two hosts.
        ok(world.requests.allSatisfy { ["github.com", "api.github.com"].contains($0.url!.host!) })
        ok(!String(decoding: try JSONEncoder().encode(box.state), as: UTF8.self).contains("ghu_"))
    }
}
