import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private let vaultKey = "sk-test-" + String(repeating: "v", count: 40)

/// OpenAI’s vault endpoints as documented, in memory. Fictional.
private final class FakeVaults: @unchecked Sendable {
    var vaults = [String: [String: Any]]()
    var credentials = [String: [String: Any]]()
    var made = 0
    /// Status for the next credential request, or 0 to lose it.
    var credentialStatus: Int?
    var deleteStatus: Int?
    var loseVaultReply = false
    var wrongServer = false
    var noVaults = false
    /// The list has not caught up with a vault that exists.
    var lagging = false
    var onCredential: (() -> Void)?
    var sessions = [[String: Any]]()

    private func reply(_ value: Any, _ status: Int = 200) -> AgentsResponse {
        AgentsResponse(status: status, body: try! JSONSerialization.data(withJSONObject: value))
    }

    func handle(_ sent: ScriptedAgents.Sent) throws -> AgentsResponse {
        assert(sent.host == "api.openai.com", "vault request sent to \(sent.host)")
        assert(
            sent.headers["authorization"] == "Bearer " + vaultKey
                && sent.headers["openai-beta"] == "agents=v1")
        let parts = sent.path.split(separator: "/").map(String.init)
        if noVaults, parts.count == 2 { return reply(["error": ["code": "insufficient_permissions"]], 403) }
        switch (sent.method, parts.count) {
        case ("POST", 2) where parts[1] == "vaults":
            made += 1
            let id = "vault_\(made)"
            vaults[id] = [
                "id": id, "object": "vault", "name": sent.body["name"] ?? "",
                "metadata": sent.body["metadata"] ?? [:],
            ]
            if loseVaultReply { throw URLError(.networkConnectionLost) }
            return reply(vaults[id]!, 201)
        case ("GET", 2) where parts[1] == "vaults":
            let marker = sent.query.removingPercentEncoding?.components(separatedBy: "&").first {
                $0.hasPrefix("metadata[blot_link]=")
            }?.dropFirst(20)
            let found = vaults.values.filter {
                ($0["metadata"] as? [String: String])?["blot_link"] == marker.map(String.init)
            }
            return reply(["object": "list", "data": lagging ? [] : found, "has_more": false])
        case ("POST", 4) where parts[3] == "credentials":
            if let status = credentialStatus {
                if status == 0 { throw URLError(.timedOut) }
                return reply(["error": ["code": "insufficient_permissions"]], status)
            }
            guard vaults[parts[2]] != nil else { return reply(["error": ["code": "not_found"]], 404) }
            onCredential?()
            made += 1
            let id = "cred_\(made)"
            var auth = sent.body["auth"] as! [String: Any]
            credentials[id] = ["vault": parts[2], "auth": auth, "name": sent.body["name"] ?? ""]
            // Secrets are write-only.
            for secret in ["access_token", "token"] { auth[secret] = nil }
            if var refresh = auth["refresh"] as? [String: Any] {
                refresh["refresh_token"] = nil
                auth["refresh"] = refresh
            }
            if wrongServer { auth["mcp_server_url"] = "https://elsewhere.example.com/mcp" }
            return reply(["id": id, "object": "vault.credential", "vault_id": parts[2], "auth": auth], 201)
        case ("POST", 5) where parts[3] == "credentials":
            if let status = credentialStatus {
                if status == 0 { throw URLError(.timedOut) }
                return reply(["error": ["code": "invalid_request"]], status)
            }
            guard var saved = credentials[parts[4]], saved["vault"] as? String == parts[2] else {
                return reply(["error": ["code": "not_found"]], 404)
            }
            var auth = saved["auth"] as! [String: Any]
            let change = sent.body["auth"] as! [String: Any]
            assert(change["type"] as? String == auth["type"] as? String && change["mcp_server_url"] == nil)
            for (name, value) in change where name != "refresh" { auth[name] = value }
            if let rotated = (change["refresh"] as? [String: Any])?["refresh_token"] {
                var refresh = auth["refresh"] as! [String: Any]
                refresh["refresh_token"] = rotated
                auth["refresh"] = refresh
            }
            saved["auth"] = auth
            credentials[parts[4]] = saved
            return reply([
                "id": parts[4], "object": "vault.credential", "vault_id": parts[2],
                "auth": ["type": auth["type"]],
            ])
        case ("DELETE", 3) where parts[1] == "vaults":
            if let status = deleteStatus { return reply(["error": ["code": "server_error"]], status) }
            guard vaults.removeValue(forKey: parts[2]) != nil else {
                return reply(["error": ["code": "not_found"]], 404)
            }
            credentials = credentials.filter { $0.value["vault"] as? String != parts[2] }
            return reply(["id": parts[2], "object": "vault.deleted", "deleted": true])
        case ("POST", 3) where parts[2] == "sessions":
            sessions.append(sent.body)
            return reply(["id": "asess_v\(sessions.count)", "object": "agent.session", "status": "idle"])
        case ("GET", 3) where parts[2] == "sessions":
            return reply(["object": "list", "data": [Any](), "has_more": false])
        default:
            return reply([
                "id": "asess_v1", "object": "agent.session", "status": "idle", "required_actions": [Any](),
            ])
        }
    }
}

private func check(_ condition: Bool, _ message: String = "", line: UInt = #line) {
    if !condition { fatalError("Vault check failed at line \(line). \(message)") }
}

private func fails(_ expected: BackgroundFailure, line: UInt = #line, _ action: () async throws -> Void) async
{
    do {
        try await action()
        fatalError("Expected \(expected) at line \(line)")
    } catch let failure as BackgroundFailure {
        check(failure == expected, "\(failure) is not \(expected)", line: line)
        check(failure.errorDescription?.isEmpty == false)
    } catch { fatalError("Unexpected \(error) at line \(line)") }
}

private func text(_ value: Any) -> String {
    String(
        decoding: try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), as: UTF8.self)
}

@MainActor func checkVaults() async throws {
    let world = AuthWorld()
    let keychain = MemoryVault()
    let connections = OAuthConnections(vault: keychain, send: world.send)
    let agents = ScriptedAgents()
    let openai = FakeVaults()
    agents.answer(openai.handle)
    let api = AgentsAPI(key: vaultKey, transport: agents)
    let access = BackgroundAccess(connections: connections, api: api, organization: "org-fictional")

    // The account on this iPhone, signed in as PR #46 does.
    var plan = try await connections.plan(for: AuthWorld.endpoint)
    var attempt = try await connections.begin(plan)
    let account = try await connections.finish(attempt, callback: world.authorize(attempt.url), label: "Work")
    let device = try await connections.grant(account.id)!
    let tools = ["search_notes", "list_tags", "search_notes", "bad name"]

    /// The second browser sign-in for the same account.
    func signIn() async throws -> (OAuthAttempt, String) {
        let plan = try await connections.plan(for: AuthWorld.endpoint, reconnecting: account.id)
        let attempt = try await connections.begin(plan)
        return (attempt, world.authorize(attempt.url))
    }

    // Off by default: nothing is stored and nothing reached OpenAI.
    check(await access.links().isEmpty && agents.sent.isEmpty)
    check(try await access.link(account.id) == nil)

    // Refused before any sign-in is spent: no key, another endpoint, the test server, no tools.
    var (spare, spareCallback) = try await signIn()
    await fails(.key) {
        _ = try await BackgroundAccess(connections: connections, api: nil).enable(
            account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    var elsewhere = ComputerConfiguration()
    elsewhere.endpoint = URL(string: "https://api.example.com/v1")!
    var local = ComputerConfiguration()
    local.testServer = true
    for configuration in [elsewhere, local] {
        let other = AgentsAPI(configuration: configuration, key: vaultKey, transport: agents)
        check(!other.reachesVault)
        await fails(.unavailable) {
            _ = try await BackgroundAccess(connections: connections, api: other).enable(
                account.id, attempt: spare, callback: spareCallback, tools: tools)
        }
        do {
            _ = try await other.createCredential(vault: "vault_1", name: "x", secret: VaultSecret(device)!)
            fatalError("A sign-in was sent somewhere else")
        } catch {}
    }
    await fails(.noTools) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: ["bad name"])
    }
    check(agents.sent.isEmpty && world.issued == 3, "Nothing was exchanged or sent")

    // On: a separate sign-in goes to the vault. The device’s own tokens never do.
    var link = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    check(link.usable && link.phase == .on && link.vault == "vault_1" && link.credential == "cred_2")
    check(link.tools == ["search_notes", "list_tags"] && link.kind == .oauth && link.refreshes)
    check(link.organization == "org-fictional" && link.expires == nil && link.label == "Work")
    check(
        agents.sent.map { $0.method + " " + $0.path } == [
            "POST /v1/vaults", "POST /v1/vaults/vault_1/credentials",
        ])
    let vaultBody = agents.sent[0].body
    check(vaultBody["name"] as? String == "Blot · mcp.example.com")
    check(vaultBody["metadata"] as? [String: String] == ["app": "blot", "blot_link": link.id.uuidString])
    check(!text(vaultBody).contains("Work"), "The person’s account name stays on the phone")
    let stored = openai.credentials["cred_2"]!["auth"] as! [String: Any]
    let refresh = stored["refresh"] as! [String: Any]
    check(
        stored["type"] as? String == "mcp_oauth"
            && stored["mcp_server_url"] as? String == "https://mcp.example.com/mcp")
    check(
        stored["access_token"] as? String == "access-4"
            && (stored["expires_at"] as? String)?.hasSuffix("Z") == true)
    check(
        refresh["refresh_token"] as? String == "refresh-4" && refresh["client_id"] as? String == "dynamic-1")
    check(refresh["token_endpoint"] as? String == "https://login.example.com/tenant/token")
    check(refresh["token_endpoint_auth"] as? [String: String] == ["type": "none"])
    check(refresh["resource"] as? String == "https://mcp.example.com/mcp" && refresh["client_secret"] == nil)
    check(device.access == "access-2" && device.refresh == "refresh-2")
    check(try await connections.grant(account.id) == device, "The device sign-in is untouched")
    for sent in agents.sent {
        check(!text(sent.body).contains("access-2") && !text(sent.body).contains("refresh-2"))
    }
    check(try await connections.accounts().count == 1, "The second sign-in is not another account")
    // What screens and saved tasks hold carries no token.
    let shown = String(decoding: try JSONEncoder().encode(link), as: UTF8.self)
    check(!shown.contains("access-") && !shown.contains("refresh-"))
    check(await access.links() == [link])
    // The device keeps refreshing its own sign-in without disturbing OpenAI’s.
    _ = try await connections.token(account.id, for: AuthWorld.endpoint, now: .now.addingTimeInterval(3590))
    check(world.refreshTokens.contains("refresh-4") && world.reuse == 0)

    // A hosted job names the vault and the credential, never a token.
    let sources = ComputerConnection.list([link])
    check(sources.count == 1 && sources[0].name == "mcp_example_com" && sources[0].tools == link.tools)
    let request = UUID()
    let creation = ComputerConfiguration().creation(
        prompt: "Read my notes", request: request, connections: sources)
    check(creation["vault_ids"] as? [String] == ["vault_1"])
    let agent = creation["agent"] as! [String: Any]
    let mcp = (agent["tools"] as! [[String: Any]]).last!
    check(mcp["type"] as? String == "mcp" && mcp["server_label"] as? String == "mcp_example_com")
    check(
        mcp["allowed_tools"] as? [String] == ["search_notes", "list_tags"] && mcp["required"] as? Bool == true
    )
    check(mcp["credential_id"] as? String == "cred_2" && mcp["connection_origin"] as? String == "service")
    let transport = mcp["transport"] as! [String: Any]
    check(
        transport["server_url"] as? String == "https://mcp.example.com/mcp"
            && transport["authorization"] == nil)
    check(
        transport["headers"] == nil && !text(creation).contains("access-")
            && !text(creation).contains("refresh-"))
    check((agent["instructions"] as! String).contains("only to read"))
    // Without a chosen server the request is exactly what it was before.
    let plain = ComputerConfiguration().creation(prompt: "Read", request: request)
    check(plain["vault_ids"] == nil && !text(plain).contains("\"mcp\""))
    check((plain["agent"] as! [String: Any])["instructions"] as? String == ComputerConfiguration.instructions)
    // Unusable links never reach a job, and two servers on one host get distinct labels.
    var off = link
    off.phase = .leftover
    var empty = link
    empty.tools = []
    check(ComputerConnection.list([off, empty]).isEmpty)
    // A sign-in OpenAI can’t refresh stops being offered once it has expired.
    var lapsed = link
    lapsed.expires = Date(timeIntervalSince1970: 100)
    check(ComputerConnection.list([lapsed], now: Date(timeIntervalSince1970: 101)).isEmpty)
    check(ComputerConnection.list([lapsed], now: Date(timeIntervalSince1970: 99)).count == 1)
    check(ComputerConnection.list([link, link]).map(\.name) == ["mcp_example_com", "mcp_example_com_2"])

    // A tool no longer read-only here stops reaching jobs. Nothing is ever added.
    await access.narrow(account.id, to: ["list_tags", "delete_note"])
    link = try await access.link(account.id)!
    check(link.tools == ["list_tags"])

    // Signing in again updates the same credential and revokes the one it replaced.
    (spare, spareCallback) = try await signIn()
    var count = agents.sent.count
    link = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    check(agents.sent.count == count + 1 && agents.sent.last!.path == "/v1/vaults/vault_1/credentials/cred_2")
    let rotation = agents.sent.last!.body["auth"] as! [String: Any]
    check(rotation["type"] as? String == "mcp_oauth" && rotation["access_token"] as? String == "access-7")
    check(
        (rotation["refresh"] as? [String: String]) == ["refresh_token": "refresh-7"]
            && rotation["expires_at"] is String)
    check(link.credential == "cred_2" && link.tools == ["search_notes", "list_tags"])
    check(world.revoked == ["refresh-4", "access-4"] && world.valid.contains("access-7"))

    // A definite refusal keeps the earlier credential and revokes only the new sign-in.
    (spare, spareCallback) = try await signIn()
    openai.credentialStatus = 400
    await fails(.refused(ComputerFailure.refused(400, "invalid_request").message)) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    check(world.revoked.suffix(2) == ["refresh-9", "access-9"] && world.valid.contains("access-7"))
    check(try await access.link(account.id) == link)
    // A lost reply leaves both revocable, since OpenAI may hold either.
    (spare, spareCallback) = try await signIn()
    openai.credentialStatus = 0
    await fails(.unconfirmed) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    openai.credentialStatus = nil
    check(world.valid.contains("access-7") && world.valid.contains("access-11"))

    // Off: the vault is deleted and every sign-in Blot handed over is revoked.
    var removal = await access.remove(account.id)
    check(
        removal == .init(deleted: true, revoked: true) && openai.vaults.isEmpty && openai.credentials.isEmpty)
    check(agents.sent.last!.method == "DELETE" && agents.sent.last!.path == "/v1/vaults/vault_1")
    check(!world.valid.contains("access-7") && !world.valid.contains("access-11"))
    check(try await access.link(account.id) == nil)
    check(try await connections.backgrounds().isEmpty)
    check(
        try await connections.grant(account.id)?.access != nil, "The account on this iPhone stays connected")
    check(await !access.remove(account.id).deleted, "Nothing to remove is not a confirmed deletion")

    // A refused credential leaves nothing behind, here or upstream.
    (spare, spareCallback) = try await signIn()
    openai.credentialStatus = 403
    await fails(.permission) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    openai.credentialStatus = nil
    check(openai.vaults.isEmpty)
    check(try await access.link(account.id) == nil)
    check(world.revoked.suffix(2) == ["refresh-13", "access-13"])

    // A key that can’t create or list vaults leaves no record to clean up.
    (spare, spareCallback) = try await signIn()
    openai.noVaults = true
    await fails(.permission) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    openai.noVaults = false
    check(try await access.link(account.id) == nil)
    check(try await connections.backgrounds().isEmpty)

    // OpenAI bound the credential to another server: treated as unknown and removed.
    (spare, spareCallback) = try await signIn()
    openai.wrongServer = true
    await fails(.unconfirmed) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    openai.wrongServer = false
    check(openai.vaults.isEmpty && openai.credentials.isEmpty)
    check(try await access.link(account.id) == nil)

    // Unknown outcome and a failed cleanup: kept visible, never used, removable later.
    (spare, spareCallback) = try await signIn()
    openai.credentialStatus = 0
    openai.deleteStatus = 500
    await fails(.unconfirmed) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    var left = try await access.link(account.id)!
    check(left.phase == .leftover && !left.usable && left.vault != nil && left.credential == nil)
    check(ComputerConnection.list(await access.links()).isEmpty)
    (spare, spareCallback) = try await signIn()
    await fails(.leftover) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    check(await access.removeAll() == 1)
    openai.credentialStatus = nil
    openai.deleteStatus = nil
    check(await access.removeAll() == 0)
    check(openai.vaults.isEmpty)
    check(try await connections.backgrounds().isEmpty)

    // The vault was made but its reply was lost: found again by its marker and deleted.
    (spare, spareCallback) = try await signIn()
    openai.loseVaultReply = true
    await fails(.unconfirmed) {
        _ = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    }
    openai.loseVaultReply = false
    check(agents.sent.suffix(2).map(\.method) == ["GET", "DELETE"] && openai.vaults.isEmpty)
    check(try await access.link(account.id) == nil)

    // Without a key, turning off still revokes upstream and says what OpenAI may hold.
    (spare, spareCallback) = try await signIn()
    link = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    count = agents.sent.count
    // Deleting a key from another organization leaves this one’s vault and sign-in alone.
    let foreign = BackgroundAccess(connections: connections, api: api, organization: "org-other")
    let untouched = await foreign.removeAll()
    check(untouched == 0 && agents.sent.count == count && openai.vaults.count == 1)
    check(try await access.link(account.id) == link)
    // A record that can’t be read counts as left, so the key is kept.
    let unreadable = UUID()
    try await connections.keepBackground(unreadable, scope: "primary", Data("{".utf8))
    let unread = await foreign.removeAll()
    check(unread == 1)
    try await connections.dropBackground(unreadable, scope: "primary")
    let keyless = BackgroundAccess(connections: connections, api: nil)
    removal = await keyless.remove(account.id)
    check(removal == .init(deleted: false, revoked: true) && agents.sent.count == count)
    left = try await keyless.link(account.id)!
    check(left.phase == .leftover && left.vault == link.vault && openai.vaults.count == 1)
    // Forgetting clears only this iPhone.
    try await keyless.forget(account.id)
    check(try await connections.backgrounds().isEmpty)
    check(openai.vaults.count == 1)
    openai.vaults = [:]
    openai.credentials = [:]

    // A sign-in with no refresh token is stored without one, and one with no expiry as a bearer token.
    world.rotate = false
    (spare, spareCallback) = try await signIn()
    link = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    var auth = openai.credentials[link.credential!]!["auth"] as! [String: Any]
    check(auth["type"] as? String == "mcp_oauth" && auth["refresh"] == nil && auth["expires_at"] is String)
    check(!link.refreshes && link.expires != nil)
    // A sign-in that now refreshes can’t update that credential, so it is replaced whole.
    world.rotate = true
    (spare, spareCallback) = try await signIn()
    let earlier = link.vault!
    link = try await access.enable(account.id, attempt: spare, callback: spareCallback, tools: tools)
    check(
        link.vault != earlier && openai.vaults.count == 1 && link.refreshes && openai.credentials.count == 1)
    check(await access.remove(account.id).deleted)
    var bare = try await connections.grant(account.id)!
    bare.refresh = nil
    bare.expires = nil
    let bearer = VaultSecret(bare)!
    check(bearer.kind == .bearer && bearer.refresher == nil)
    check(
        text(bearer.creation)
            == text([
                "type": "static_bearer", "mcp_server_url": "https://mcp.example.com/mcp",
                "token": bare.access!,
            ]))
    check(text(bearer.rotation) == text(["type": "static_bearer", "token": bare.access!]))
    bare.access = nil
    check(VaultSecret(bare) == nil)

    // The second sign-in must be for the same server and issuer, and each callback works once.
    plan = try await connections.plan(for: AuthWorld.endpoint)
    attempt = try await connections.begin(plan)
    let callback = world.authorize(attempt.url)
    do {
        _ = try await connections.issue(attempt, callback: callback, for: UUID())
        fatalError("Issued for an unknown account")
    } catch let failure as OAuthFailure { check(failure == .reconnect) }
    do {
        _ = try await connections.issue(attempt, callback: callback, for: account.id)
        fatalError("A callback was accepted twice")
    } catch let failure as OAuthFailure { check(failure == .stateMismatch) }

    // An MCP approval request is shown, and only a listed tool can be approved.
    let approval: [String: Any] = [
        "type": "mcp_approval_request", "request_id": "mcpr_1", "turn_id": "turn_1",
        "request": [
            "type": "mcp_tool_call", "name": "search_notes", "server_label": "mcp_example_com",
            "message": "Run search_notes\u{202E}?", "arguments": ["q": "tax"],
        ],
    ]
    let action = ComputerAction.parse(approval)!
    check(action.kind == .tool && action.name == "search_notes" && action.server == "mcp_example_com")
    check(action.arguments == "{\"q\":\"tax\"}" && action.reason == "Run search_notes?")
    var task = ComputerTask(prompt: "Read my notes")
    check(!task.permits(action), "No connection was chosen for this task")
    task.connections = [
        ComputerConnection(
            account: account.id, name: "mcp_example_com", host: "mcp.example.com", label: "Work",
            url: "https://mcp.example.com/mcp", vault: "vault_1", credential: "cred_2",
            tools: ["search_notes"])
    ]
    check(task.permits(action))
    var other = approval
    other["request"] = [
        "type": "mcp_tool_call", "name": "delete_note", "server_label": "mcp_example_com", "message": "",
    ]
    let unlisted = ComputerAction.parse(other)!
    check(!task.permits(unlisted) && unlisted.arguments == nil)
    other["request"] = [
        "type": "mcp_tool_call", "name": NSNull(), "server_label": "mcp_example_com", "message": "",
    ]
    check(!task.permits(ComputerAction.parse(other)!))
    let approve = ComputerReply.tool(approve: true).event(for: action)!
    check(approve["type"] as? String == "agent.session.input.mcp_approval_request_result")
    check(approve["request_id"] as? String == "mcpr_1")
    check(approve["response"] as? [String: String] == ["type": "mcp_tool_call", "decision": "approve"])
    let deny = ComputerReply.decline.event(for: unlisted)!
    check(deny["response"] as? [String: String] == ["type": "mcp_tool_call", "decision": "deny"])
    check(ComputerReply.origin(approve: true).event(for: action) == nil)
    // A saved task keeps its connections, and one saved before this change still opens.
    let saved = try JSONEncoder().encode(task)
    check(try JSONDecoder().decode(ComputerTask.self, from: saved) == task)
    var old = try JSONSerialization.jsonObject(with: saved) as! [String: Any]
    old["connections"] = nil
    let reopened = try JSONDecoder().decode(
        ComputerTask.self, from: JSONSerialization.data(withJSONObject: old))
    check(reopened.connections == nil)

    try await checkVaultOwners(
        world: world, keychain: keychain, connections: connections, agents: agents, openai: openai,
        account: account.id, tools: tools)
    try await checkVaultCenter(world: world, connections: connections, account: account.id, tools: tools)
    print("Background sign-ins: vault create, update, delete, revoke, recovery and job attachment passed")
}

/// Ownership fails closed, a lost create reply is never taken for deleted,
/// and a disconnect during setup leaves nothing behind.
@MainActor private func checkVaultOwners(
    world: AuthWorld, keychain: MemoryVault, connections: OAuthConnections, agents: ScriptedAgents,
    openai: FakeVaults, account: UUID, tools: [String]
) async throws {
    let api = AgentsAPI(key: vaultKey, transport: agents)
    let access = BackgroundAccess(connections: connections, api: api, organization: "org-fictional")
    func signIn() async throws -> (OAuthAttempt, String) {
        let plan = try await connections.plan(for: AuthWorld.endpoint, reconnecting: account)
        let attempt = try await connections.begin(plan)
        return (attempt, world.authorize(attempt.url))
    }
    var (attempt, callback) = try await signIn()
    var count = agents.sent.count

    // No organization known for the key: nothing is sent and nothing is owned.
    let nameless = BackgroundAccess(connections: connections, api: api)
    await fails(.identity) {
        _ = try await nameless.enable(account, attempt: attempt, callback: callback, tools: tools)
    }
    check(agents.sent.count == count && openai.vaults.isEmpty)
    var link = try await access.enable(account, attempt: attempt, callback: callback, tools: tools)
    check(
        link.project == nil && link.key != nil && link.key != vaultKey
            && !link.key!.contains(vaultKey.suffix(20)))
    check(access.owns(link) && !nameless.owns(link))
    var unnamed = link
    unnamed.organization = nil
    check(!access.owns(unnamed))
    // With no project reported, only the very key that made the vault counts.
    let otherKey = AgentsAPI(key: "sk-test-" + String(repeating: "w", count: 40), transport: agents)
    let sibling = BackgroundAccess(connections: connections, api: otherKey, organization: "org-fictional")
    check(!sibling.owns(link))
    check(ComputerConnection.list(await sibling.links().filter(sibling.owns)).isEmpty)
    count = agents.sent.count
    let spared = await sibling.removeAll()
    check(spared == 0 && agents.sent.count == count && openai.vaults.count == 1)
    (attempt, callback) = try await signIn()
    await fails(.leftover) {
        _ = try await sibling.enable(account, attempt: attempt, callback: callback, tools: tools)
    }
    check(agents.sent.count == count)
    // A reported project decides, whatever the key.
    var placed = link
    placed.project = "proj_a"
    let inA = BackgroundAccess(
        connections: connections, api: otherKey, organization: "org-fictional", project: "proj_a")
    let inB = BackgroundAccess(
        connections: connections, api: api, organization: "org-fictional", project: "proj_b")
    check(inA.owns(placed) && !inB.owns(placed) && !access.owns(placed) && !inA.owns(link))

    // Another local account or workspace has its own records and sees none of these.
    let elsewhere = BackgroundAccess(
        connections: connections, api: api, organization: "org-fictional", scope: "other slot")
    let theirs = try await elsewhere.link(account)
    let none = await elsewhere.links()
    let kept = await elsewhere.removeAll()
    check(theirs == nil && none.isEmpty && kept == 0 && agents.sent.count == count)
    check(openai.vaults.count == 1)
    // Unmarking a tool there narrows this record too: the marks are device-wide.
    await elsewhere.narrow(account, to: ["list_tags"])
    let narrowed = try await access.link(account)
    check(narrowed?.tools == ["list_tags"] && narrowed?.usable == true)
    // Disconnecting there can’t delete this vault, so it revokes the sign-in and leaves it listed here.
    let revokedBefore = world.revoked.count
    let away = await elsewhere.removeEverywhere(account)
    check(!away.deleted && world.revoked.count > revokedBefore && openai.vaults.count == 1)
    link = try await access.link(account)!
    check(link.phase == .leftover && !link.usable)
    let mine = await access.remove(account)
    check(mine.deleted && openai.vaults.isEmpty)
    let gone = try await connections.backgrounds()
    check(gone.isEmpty)

    // The create reply was lost and the list has not caught up: never taken for deleted.
    (attempt, callback) = try await signIn()
    openai.loseVaultReply = true
    openai.lagging = true
    await fails(.unconfirmed) {
        _ = try await access.enable(account, attempt: attempt, callback: callback, tools: tools)
    }
    openai.loseVaultReply = false
    link = try await access.link(account)!
    check(link.phase == .leftover && link.vault == nil && openai.vaults.count == 1)
    let waiting = await access.removeAll()
    check(waiting == 1 && openai.vaults.count == 1)
    let still = try await access.link(account)
    check(still?.phase == .leftover)
    // Later the list shows it, and the retry deletes it.
    openai.lagging = false
    let later = await access.remove(account)
    let cleared = try await access.link(account)
    check(later.deleted && openai.vaults.isEmpty && cleared == nil)

    // Disconnected while the sign-in was on its way to OpenAI: taken out again.
    (attempt, callback) = try await signIn()
    let saved = keychain.items["grant " + account.uuidString]
    openai.onCredential = { keychain.items["grant " + account.uuidString] = nil }
    await fails(.disconnected) {
        _ = try await access.enable(account, attempt: attempt, callback: callback, tools: tools)
    }
    openai.onCredential = nil
    let after = try await connections.backgrounds()
    check(openai.vaults.isEmpty && openai.credentials.isEmpty && after.isEmpty)
    keychain.items["grant " + account.uuidString] = saved
}

@MainActor private func checkVaultCenter(
    world: AuthWorld, connections: OAuthConnections, account: UUID, tools: [String]
) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let agents = ScriptedAgents()
    let openai = FakeVaults()
    agents.answer(openai.handle)
    let keys = MemoryKeys()
    try keys.save(ComputerCredential(key: vaultKey, identity: KeyIdentity(organization: "org-fictional")))
    let store = Store(localFolder: root)
    store.computerServices = ComputerCenter.Services(
        keys: keys, transport: agents, files: MemoryFiles(), connections: connections,
        pause: { _ in try? await Task.sleep(for: .milliseconds(5)) })
    let computers = store.computers!
    computers.resume()
    check(computers.connected)
    check(await computers.sources().isEmpty, "Nothing is offered to a task before consent")

    let access = computers.background()!
    let plan = try await connections.plan(for: AuthWorld.endpoint, reconnecting: account)
    let attempt = try await connections.begin(plan)
    let link = try await access.enable(
        account, attempt: attempt, callback: world.authorize(attempt.url), tools: tools)
    let sources = await computers.sources()
    check(sources.map(\.account) == [account] && link.organization == "org-fictional")

    // Per task and off by default: a plain start attaches nothing.
    let channel = store.channel.id
    computers.request("Look up the weather", in: channel)
    computers.start(computers.setup!)
    while openai.sessions.count < 1 { try await Task.sleep(for: .milliseconds(5)) }
    check(openai.sessions[0]["vault_ids"] == nil && !text(openai.sessions[0]).contains("\"mcp\""))
    check(store.channel.computerTasks?.last?.connections == nil)

    // Chosen for this task: the request names the vault, and the saved task says what it could read.
    computers.request("Summarise my notes", in: channel)
    await computers.start(computers.setup!, reading: [account])
    while openai.sessions.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
    check(openai.sessions[1]["vault_ids"] as? [String] == [link.vault!])
    check(text(openai.sessions[1]).contains("\"credential_id\":\"" + link.credential! + "\""))
    check(!text(openai.sessions[1]).contains("access-") && !text(openai.sessions[1]).contains("refresh-"))
    check(store.channel.computerTasks?.last?.connections == sources && computers.setup == nil)
    let archive = String(decoding: try JSONEncoder().encode(store.state), as: UTF8.self)
    check(!archive.contains("access-") && !archive.contains("refresh-") && !archive.contains(vaultKey))

    // Turned off since the sheet opened: nothing is sent and the request stays.
    check(await access.remove(account).deleted)
    computers.request("Summarise my notes again", in: channel)
    await computers.start(computers.setup!, reading: [account])
    check(
        openai.sessions.count == 2 && computers.setup != nil
            && store.issue?.contains("no longer available") == true)
    computers.setup = nil
    for task in store.channel.computerTasks ?? [] { await computers.stop(task.id) }

    // Deleting the key first takes every sign-in back out of the vault, or keeps the key.
    let again = try await connections.begin(plan)
    _ = try await access.enable(account, attempt: again, callback: world.authorize(again.url), tools: tools)
    openai.deleteStatus = 500
    check(await computers.disconnect(stopping: false)?.contains("key was kept") == true)
    check(keys.current != nil && computers.connected)
    openai.deleteStatus = nil
    check(await computers.disconnect(stopping: false) == nil)
    check(keys.current == nil && openai.vaults.isEmpty)
    check(try await connections.backgrounds().isEmpty)
    check(await computers.sources().isEmpty)

    // The Debug test server and a build without connections never offer this.
    var local = ComputerConfiguration()
    local.testServer = true
    let second = Store(localFolder: root.appendingPathComponent("second"))
    second.computerServices = ComputerCenter.Services(
        keys: keys, transport: agents, files: MemoryFiles(), configuration: local, connections: connections)
    check(second.computers?.background() == nil)
    let third = Store(localFolder: root.appendingPathComponent("third"))
    third.computerServices = ComputerCenter.Services(keys: keys, transport: agents, files: MemoryFiles())
    check(third.computers?.background() == nil)
}
