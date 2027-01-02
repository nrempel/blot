import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What OpenAI’s vault is given for one MCP server, as documented at
/// https://developers.openai.com/api/docs/guides/agents-api/tools/vaults
/// Built from a sign-in made for this purpose and sent nowhere else.
struct VaultSecret: Equatable {
    enum Kind: String, Codable, Sendable {
        case oauth = "mcp_oauth"
        /// A token with no refresh and no stated expiry.
        case bearer = "static_bearer"
    }
    struct Refresh: Equatable {
        let endpoint: String
        let client: String
        let token: String
        let resource: String
    }

    let server: String
    let access: String
    let expires: Date?
    let refresh: Refresh?

    var kind: Kind { refresh == nil && expires == nil ? .bearer : .oauth }
    /// Set at creation and fixed afterwards. An update can only replace tokens.
    var refresher: String? { refresh.map { $0.endpoint + " " + $0.client } }

    init?(_ grant: OAuthGrant) {
        guard let access = grant.access, ConnectorEntry.safe(grant.endpoint) else { return nil }
        server = grant.endpoint.absoluteString
        self.access = access
        expires = grant.expires
        // Blot is a public client, so there is never a client secret to store.
        refresh = grant.refresh.map {
            Refresh(
                endpoint: grant.issuer.token.absoluteString, client: grant.client.id, token: $0,
                resource: grant.resource)
        }
    }

    private var expiry: Any { expires.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull() }

    var creation: [String: Any] {
        guard kind == .oauth else {
            return ["type": kind.rawValue, "mcp_server_url": server, "token": access]
        }
        var auth: [String: Any] = ["type": kind.rawValue, "mcp_server_url": server, "access_token": access]
        if expires != nil { auth["expires_at"] = expiry }
        if let refresh {
            auth["refresh"] =
                [
                    "token_endpoint": refresh.endpoint, "client_id": refresh.client,
                    "refresh_token": refresh.token, "token_endpoint_auth": ["type": "none"],
                    "resource": refresh.resource,
                ] as [String: Any]
        }
        return auth
    }

    /// Replacement tokens for a credential of the same kind and refresher.
    var rotation: [String: Any] {
        guard kind == .oauth else { return ["type": kind.rawValue, "token": access] }
        var auth: [String: Any] = ["type": kind.rawValue, "access_token": access, "expires_at": expiry]
        if let refresh { auth["refresh"] = ["refresh_token": refresh.token] }
        return auth
    }
}

extension AgentsAPI {
    /// The only address a sign-in is ever sent to. The Debug test server
    /// and any other endpoint are refused before a request is built.
    static let vaultEndpoint = URL(string: "https://api.openai.com/v1")!
    var reachesVault: Bool { configuration.endpoint == Self.vaultEndpoint && !configuration.testServer }

    private func resource(_ response: AgentsResponse, _ kind: String) throws -> [String: Any] {
        let body = try object(response)
        guard body["object"] as? String == kind, let id = body["id"] as? String, Self.validSession(id) else {
            throw ComputerFailure.unknown
        }
        return body
    }

    /// An empty vault in the key’s project. `marker` finds it again if the
    /// reply is lost. No account name or address is sent.
    func createVault(name: String, marker: UUID) async throws -> String {
        guard reachesVault else { throw ComputerFailure.refused(0, nil) }
        let response = try await perform(
            request(
                "POST", "vaults",
                body: ["name": name, "metadata": ["app": "blot", "blot_link": marker.uuidString]]))
        return try resource(response, "vault")["id"] as? String ?? ""
    }

    /// Filtering is eventually consistent, so an empty list proves nothing.
    func vaults(marker: UUID) async throws -> [String] {
        guard reachesVault else { throw ComputerFailure.refused(0, nil) }
        return try await pages(
            "vaults",
            query: [
                URLQueryItem(name: "metadata[blot_link]", value: marker.uuidString),
                URLQueryItem(name: "limit", value: "100"),
            ]
        ).compactMap { row in
            guard let row = row as? [String: Any], let id = row["id"] as? String, Self.validSession(id),
                (row["metadata"] as? [String: Any])?["blot_link"] as? String == marker.uuidString
            else { return nil }
            return id
        }
    }

    /// The one request that carries a sign-in. OpenAI never returns it.
    func createCredential(vault: String, name: String, secret: VaultSecret) async throws -> String {
        guard reachesVault, Self.validSession(vault) else { throw ComputerFailure.refused(0, nil) }
        let response = try await perform(
            request(
                "POST", "vaults/" + vault + "/credentials", body: ["name": name, "auth": secret.creation]))
        let body = try resource(response, "vault.credential")
        // OpenAI must have bound it to this server and nothing else.
        guard let auth = body["auth"] as? [String: Any], auth["type"] as? String == secret.kind.rawValue,
            auth["mcp_server_url"] as? String == secret.server,
            body["vault_id"] as? String ?? vault == vault
        else { throw ComputerFailure.unknown }
        return body["id"] as? String ?? ""
    }

    func updateCredential(vault: String, credential: String, secret: VaultSecret) async throws {
        guard reachesVault, Self.validSession(vault), Self.validSession(credential) else {
            throw ComputerFailure.refused(0, nil)
        }
        let response = try await perform(
            request("POST", "vaults/" + vault + "/credentials/" + credential, body: ["auth": secret.rotation])
        )
        guard try resource(response, "vault.credential")["id"] as? String == credential else {
            throw ComputerFailure.unknown
        }
    }

    /// Deletes the vault and every credential in it.
    func deleteVault(_ vault: String) async throws {
        guard reachesVault, Self.validSession(vault) else { throw ComputerFailure.refused(0, nil) }
        let response = try await perform(request("DELETE", "vaults/" + vault))
        guard try object(response)["deleted"] as? Bool == true else { throw ComputerFailure.unknown }
    }
}

/// One account’s sign-in held in OpenAI’s vault for hosted jobs. Carries no token.
struct BackgroundLink: Codable, Equatable, Identifiable, Sendable {
    enum Phase: String, Codable, Sendable {
        case on
        /// Saved before anything was sent. Still set means it did not finish.
        case starting
        /// Turned off here, but OpenAI did not confirm the vault is gone.
        case leftover
    }

    /// Also the marker in the vault’s metadata.
    var id = UUID()
    let account: UUID
    let endpoint: URL
    /// The person’s own name for the account. Never sent to OpenAI.
    let label: String
    /// The only tools a hosted job may call, by name.
    var tools: [String]
    var vault: String?
    var credential: String?
    var kind: VaultSecret.Kind
    var refresher: String?
    /// When OpenAI cannot refresh it, the sign-in’s own expiry, if stated.
    var expires: Date?
    var organization: String?
    /// The key’s project, when OpenAI reports one.
    var project: String?
    /// A one-way mark of the API key that made the vault. Never the key.
    var key: String?
    var added: Date
    var phase = Phase.starting

    var host: String { endpoint.host ?? "" }
    var refreshes: Bool { refresher != nil }
    var usable: Bool { phase == .on && vault != nil && credential != nil && !tools.isEmpty }

    /// Names Blot would show as read-only, bounded.
    static func names(_ tools: [String]) -> [String] {
        var seen = Set<String>()
        return Array(tools.filter { ConnectorEntry.identifier($0) && seen.insert($0).inserted }.prefix(64))
    }
}

enum BackgroundFailure: LocalizedError, Equatable {
    case unavailable, key, identity, permission, noTools, leftover, unconfirmed, storage, disconnected
    case refused(String)
    case signIn(OAuthFailure)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Background sign-ins only work with OpenAI’s own API. Nothing was sent."
        case .key: return "Add your OpenAI API key under Use a computer first. Nothing was sent."
        case .identity:
            return
                "Blot can’t tell which OpenAI organization this API key belongs to, so it can’t keep track of a vault. Check the key again under Use a computer. Nothing was sent."
        case .disconnected: return "This account was disconnected, so the background sign-in was removed."
        case .permission:
            return
                "The API key can’t manage vaults. It needs api.vaults.read and api.vaults.write. Nothing was stored."
        case .noTools: return "This server has no read-only tools to offer a background job."
        case .leftover: return "Remove the earlier background sign-in first."
        case .unconfirmed:
            return "Blot couldn’t confirm what OpenAI stored. Turn this off to remove it, then try again."
        case .storage: return "Unlock Keychain and try again."
        case .refused(let reason): return "OpenAI didn’t store the sign-in. " + reason
        case .signIn(let failure): return failure.errorDescription
        }
    }
}

/// Puts a separate sign-in for one connected account into the vault of the
/// person’s own OpenAI project, replaces it, and takes it out again.
struct BackgroundAccess: Sendable {
    struct Removal: Equatable, Sendable {
        /// OpenAI confirmed the vault is gone, or never had one.
        var deleted: Bool
        /// The server confirmed revoking the sign-in Blot handed over.
        var revoked: Bool
    }

    private struct Record: Codable {
        var link: BackgroundLink
        /// Sign-ins that may be in the vault. Kept only to revoke them.
        var grants: [OAuthGrant]
    }

    let connections: OAuthConnections
    /// Nil without an API key. Removal still clears this iPhone and revokes.
    let api: AgentsAPI?
    var organization: String?
    var project: String?
    /// The local account slot and workspace whose records these are.
    var scope = "primary"

    /// A one-way mark of the key, for when OpenAI reports no project.
    private var mark: String? { api.map { String(PKCE.challenge("blot vault key " + $0.key).prefix(22)) } }

    private func record(_ account: UUID) async throws -> Record? {
        do {
            guard let data = try await connections.background(account, scope: scope) else { return nil }
            guard let record = try? JSONDecoder().decode(Record.self, from: data),
                record.link.account == account
            else { throw BackgroundFailure.storage }
            return record
        } catch { throw BackgroundFailure.storage }
    }

    private func save(_ record: Record) async throws {
        do {
            try await connections.keepBackground(
                record.link.account, scope: scope, JSONEncoder().encode(record))
        } catch { throw BackgroundFailure.storage }
    }

    func link(_ account: UUID) async throws -> BackgroundLink? { try await record(account)?.link }

    /// Whether any local account holds a record for this connection, readable or not.
    func stored(_ account: UUID) async -> Bool {
        guard let all = try? await connections.backgrounds() else { return true }
        return all.contains { $0.account == account }
    }

    /// True only when this key is known to reach the vault: the same
    /// organization and the same project. Vaults belong to a project, so
    /// when OpenAI reports none, only the very key that made it counts.
    func owns(_ link: BackgroundLink) -> Bool {
        guard let mine = organization, link.organization == mine else { return false }
        if let project, let theirs = link.project { return theirs == project }
        guard project == nil, link.project == nil, let mark else { return false }
        return link.key == mark
    }

    /// Every record on this iPhone, oldest first. A locked Keychain gives none.
    func links() async -> [BackgroundLink] {
        var found = [BackgroundLink]()
        for account in (try? await connections.backgrounds(scope: scope)) ?? [] {
            if let link = try? await link(account) { found.append(link) }
        }
        return found.sorted { ($0.added, $0.id.uuidString) < ($1.added, $1.id.uuidString) }
    }

    private static func explain(_ error: Error) -> BackgroundFailure {
        switch error {
        case let failure as BackgroundFailure: return failure
        case let failure as OAuthFailure: return failure == .storage ? .storage : .signIn(failure)
        case ComputerFailure.forbidden: return .permission
        case ComputerFailure.unknown: return .unconfirmed
        case let failure as ComputerFailure: return .refused(failure.message)
        default: return .unconfirmed
        }
    }

    /// Completes the second sign-in and hands it to the vault. `tools` is
    /// the read-only list the person saw. With a copy already on, the
    /// vault’s credential is updated in place when OpenAI allows that.
    func enable(
        _ account: UUID, attempt: OAuthAttempt, callback: String, tools: [String], now: Date = .now
    ) async throws -> BackgroundLink {
        guard let api else { throw BackgroundFailure.key }
        guard api.reachesVault else { throw BackgroundFailure.unavailable }
        let names = BackgroundLink.names(tools)
        guard !names.isEmpty else { throw BackgroundFailure.noTools }
        guard organization != nil else { throw BackgroundFailure.identity }
        var existing = try await record(account)
        guard existing == nil || existing?.link.phase == .on else { throw BackgroundFailure.leftover }
        // Another key’s vault can’t be updated or deleted with this one.
        if let existing, !owns(existing.link) { throw BackgroundFailure.leftover }
        let grant: OAuthGrant
        do { grant = try await connections.issue(attempt, callback: callback, for: account, now: now) } catch
        {
            throw Self.explain(error)
        }
        guard let secret = VaultSecret(grant) else {
            _ = await connections.release(grant)
            throw BackgroundFailure.signIn(.invalid)
        }
        // Disconnected while the browser was open: nothing is handed over.
        guard await connected(account) else {
            _ = await connections.release(grant)
            throw BackgroundFailure.disconnected
        }
        if var current = existing, let vault = current.link.vault, let credential = current.link.credential {
            if current.link.kind == secret.kind, current.link.refresher == secret.refresher {
                // Both stay revocable until OpenAI says which one it holds.
                let earlier = current.grants
                current.grants.append(grant)
                do { try await save(current) } catch {
                    _ = await connections.release(grant)
                    throw error
                }
                do {
                    try await api.updateCredential(vault: vault, credential: credential, secret: secret)
                } catch let failure as ComputerFailure where failure.definite {
                    _ = await connections.release(grant)
                    current.grants = earlier
                    try? await save(current)
                    throw Self.explain(failure)
                } catch { throw BackgroundFailure.unconfirmed }
                for old in earlier { _ = await connections.release(old) }
                current.grants = [grant]
                current.link.tools = names
                current.link.expires = secret.refresh == nil ? secret.expires : nil
                try await save(current)
                return try await settle(current.link)
            }
            // A different kind of sign-in can’t update the old credential.
            guard await remove(account).deleted else {
                _ = await connections.release(grant)
                throw BackgroundFailure.leftover
            }
            existing = nil
        }
        var fresh = Record(
            link: BackgroundLink(
                account: account, endpoint: grant.endpoint, label: grant.label, tools: names,
                kind: secret.kind, refresher: secret.refresher,
                expires: secret.refresh == nil ? secret.expires : nil, organization: organization,
                project: project, key: mark, added: now),
            grants: [grant])
        do { try await save(fresh) } catch {
            _ = await connections.release(grant)
            throw error
        }
        let host = String(fresh.link.host.prefix(120))
        do {
            fresh.link.vault = try await api.createVault(name: "Blot · " + host, marker: fresh.link.id)
        } catch let failure as ComputerFailure where failure.definite {
            // OpenAI refused, so no vault exists and nothing is left to remove.
            _ = await connections.release(grant)
            do { try await connections.dropBackground(account, scope: scope) } catch {
                throw BackgroundFailure.storage
            }
            throw Self.explain(failure)
        } catch {
            _ = await remove(account)
            throw Self.explain(error)
        }
        do {
            try await save(fresh)
            fresh.link.credential = try await api.createCredential(
                vault: fresh.link.vault ?? "", name: host, secret: secret)
            fresh.link.phase = .on
            try await save(fresh)
        } catch {
            // Nothing half-made stays in use. What can’t be confirmed gone stays listed.
            _ = await remove(account)
            throw Self.explain(error)
        }
        return try await settle(fresh.link)
    }

    private func connected(_ account: UUID) async -> Bool {
        // A locked Keychain is not a disconnect.
        do { return try await connections.account(account) != nil } catch { return true }
    }

    /// A disconnect that ran during setup found nothing to remove, so what
    /// was just stored is taken out again.
    private func settle(_ link: BackgroundLink) async throws -> BackgroundLink {
        guard await connected(link.account) else {
            _ = await remove(link.account)
            throw BackgroundFailure.disconnected
        }
        return link
    }

    /// On disconnect. Other local accounts’ keys made the vaults in their
    /// records, so this one can only revoke those sign-ins and leave each
    /// record listed where its key can delete the vault.
    @discardableResult func removeEverywhere(_ account: UUID) async -> Removal {
        let held: Bool
        do { held = try await record(account) != nil } catch { held = true }
        var complete = held ? await remove(account) : Removal(deleted: true, revoked: true)
        for other in (try? await connections.backgrounds()) ?? []
        where other.account == account && other.scope != scope {
            let theirs = BackgroundAccess(connections: connections, api: nil, scope: other.scope)
            if await !theirs.remove(account).deleted { complete.deleted = false }
        }
        return complete
    }

    /// Deletes the vault, then asks the server to revoke the sign-in Blot
    /// handed over. OpenAI may have refreshed it since, so the server’s
    /// answer covers only what Blot still holds.
    @discardableResult func remove(_ account: UUID) async -> Removal {
        guard var record = try? await record(account) else { return Removal(deleted: false, revoked: false) }
        var deleted = false
        if let api, api.reachesVault, owns(record.link) {
            do {
                var vaults = [record.link.vault].compactMap { $0 }
                // The create reply was lost, so look for the marker instead.
                if vaults.isEmpty { vaults = try await api.vaults(marker: record.link.id) }
                for vault in vaults {
                    do { try await api.deleteVault(vault) } catch ComputerFailure.missing {}
                }
                // The lookup lags behind, so finding nothing is not proof. The
                // record stays listed to try again later.
                deleted = !vaults.isEmpty
            } catch {}
        }
        var revoked = !record.grants.isEmpty
        var held = [OAuthGrant]()
        for grant in record.grants {
            if await connections.release(grant) { continue }
            revoked = false
            if grant.issuer.revocation != nil { held.append(grant) }
        }
        if deleted, (try? await connections.dropBackground(account, scope: scope)) != nil {
            return Removal(deleted: true, revoked: revoked)
        }
        record.link.phase = .leftover
        record.grants = held
        try? await save(record)
        return Removal(deleted: deleted, revoked: revoked)
    }

    /// Stops tracking a vault Blot could not delete. The person removes it
    /// in their OpenAI account.
    func forget(_ account: UUID) async throws {
        guard let record = try await record(account) else { return }
        for grant in record.grants { _ = await connections.release(grant) }
        do { try await connections.dropBackground(account, scope: scope) } catch {
            throw BackgroundFailure.storage
        }
    }

    /// Before the API key goes. Returns how many OpenAI may still hold.
    func removeAll() async -> Int {
        var left = 0
        // Another local account’s key made the rest, and they stay with it.
        guard let accounts = try? await connections.backgrounds(scope: scope) else { return 1 }
        for account in accounts {
            // A record Blot can’t read may still have a vault, so it counts as left.
            guard let link = try? await link(account) else {
                left += 1
                continue
            }
            if owns(link), await !remove(account).deleted { left += 1 }
        }
        return left
    }

    /// A tool the person no longer sees as read-only stops being offered.
    /// Nothing is ever added without a new consent.
    /// The read-only marks are device-wide, so every local account’s record narrows.
    func narrow(_ account: UUID, to current: [String]) async {
        for other in (try? await connections.backgrounds()) ?? []
        where other.account == account && other.scope != scope {
            var theirs = self
            theirs.scope = other.scope
            await theirs.trim(account, to: current)
        }
        await trim(account, to: current)
    }

    private func trim(_ account: UUID, to current: [String]) async {
        guard var record = try? await record(account) else { return }
        let kept = record.link.tools.filter(current.contains)
        guard kept != record.link.tools else { return }
        record.link.tools = kept
        try? await save(record)
    }
}

/// One consented connection as a hosted job sees it: a vault, a credential
/// in it and tool names. Never a token.
struct ComputerConnection: Codable, Equatable, Identifiable, Sendable {
    var account: UUID
    /// The label OpenAI uses for the server in tool calls.
    var name: String
    var host: String
    var label: String
    var url: String
    var vault: String
    var credential: String
    var tools: [String]

    var id: String { name }

    var payload: [String: Any] {
        [
            "type": "mcp", "server_label": name,
            "transport": ["type": "http", "server_url": url],
            "allowed_tools": tools, "connection_origin": "service", "credential_id": credential,
            // A server that can’t start fails the turn instead of a quiet answer without it.
            "required": true,
        ]
    }

    /// At most eight, each with its own label. Unusable links are left out.
    /// An expired sign-in OpenAI can’t refresh would fail the whole turn.
    static func list(_ links: [BackgroundLink], now: Date = .now) -> [ComputerConnection] {
        var names = Set<String>()
        let ready = links.filter { $0.usable && $0.expires.map { $0 > now } != false }
        return ready.prefix(8).compactMap { link in
            guard let vault = link.vault, let credential = link.credential,
                AgentsAPI.validSession(vault), AgentsAPI.validSession(credential),
                ConnectorEntry.safe(link.endpoint)
            else { return nil }
            let base = String(
                link.host.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }.prefix(
                    40))
            var name = base
            var count = 1
            while !names.insert(name).inserted {
                count += 1
                name = base + "_" + String(count)
            }
            return ComputerConnection(
                account: link.account, name: name, host: link.host, label: link.label,
                url: link.endpoint.absoluteString, vault: vault, credential: credential,
                tools: BackgroundLink.names(link.tools))
        }
    }
}
