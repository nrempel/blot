import AuthenticationServices
import Security
import SwiftUI

/// Generic-password items that never leave this device or enter a backup
/// restored elsewhere. One item per account, holding that account only.
final class KeychainVault: OAuthVault {
    private let service: String

    /// Each provider keeps its own service, so one never lists another’s items.
    init(service: String = "com.nrempel.blot.connector") { self.service = service }

    private func query(_ key: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            // Stated, not assumed: never in iCloud Keychain.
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

extension OAuthConnections {
    /// The redirect scheme is this build’s bundle identifier, so a fork
    /// returns to itself. The metadata document address is empty until the
    /// maintainer hosts one. See docs/providers.md.
    static let scheme = (Bundle.main.bundleIdentifier ?? "com.nrempel.blot").lowercased()
    static let device = OAuthConnections(
        vault: KeychainVault(),
        document: OAuthClient.document(
            configured: Bundle.main.object(forInfoDictionaryKey: "BlotClientMetadataURL") as? String),
        redirect: OAuthRedirect.address(scheme: scheme))
}

extension MCPRegistry {
    static let device = MCPRegistry(
        file: URL.cachesDirectory.appending(path: "MCPRegistry/catalog-v1.json"),
        oauth: OAuthConnections.device)
}

extension Store {
    /// Sign-ins on remote servers. A reference to one that is gone
    /// is dropped, never reassigned.
    func serverAccounts() async throws -> [OAuthAccount] {
        let found = try await OAuthConnections.device.accounts()
        keepConnections(Set(found.map(\.id)))
        return found
    }
}

/// GitHub’s own accounts, this channel’s public project and publishing.
struct GitHubPage: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @State private var connecting = false

    var body: some View {
        List {
            if github.configured || github.unreadable || !github.accounts.isEmpty {
                GitHubAccountsSection(connecting: $connecting)
            }
            if let repo = store.channel.repo {
                Section("Public project") {
                    Text(repo)
                    Button("Stop using in this channel", role: .destructive) { store.detachSource() }
                        .accessibilityIdentifier("github-detach")
                }
            }
            GitHubWriteSection()
        }
        .navigationTitle("GitHub").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $connecting) {
            GitHubConnect(
                channel: (store.channel.id, store.channel.name), reconnecting: nil, embedded: true)
        }
    }
}

/// Servers the person names by address, which nobody reviewed, and any
/// background sign-in OpenAI did not confirm deleting.
struct CustomServers: View {
    @EnvironmentObject private var store: Store
    @State private var grants = [OAuthAccount]()
    @State private var leftovers = [BackgroundLink]()
    @State private var access: BackgroundAccess?
    @State private var adding = false
    @State private var problem: String?

    var body: some View {
        Section {
            ForEach(grants.filter { ServerDirectory.bundled.listing(at: $0.endpoint) == nil }, id: \.id) {
                grant in
                NavigationLink {
                    ConnectionDetail(id: grant.id, changed: reload)
                } label: {
                    LabeledContent {
                        Text(grant.connected ? grant.label : "Sign in again")
                    } label: {
                        Text(verbatim: grant.endpoint.host ?? "")
                    }
                }
            }
            Button("Add a server", systemImage: "plus") { adding = true }
                .accessibilityIdentifier("add-server")
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Your own connector")
                .sheet(isPresented: $adding, onDismiss: { Task { await reload() } }) {
                    ConnectionSetup(reconnecting: nil)
                }
                .task { await reload() }
        } footer: {
            Text(
                "Blot hasn’t reviewed these servers. This iPhone connects directly and uses only read-only tools. These servers aren’t available in chat."
            )
        }
        BackgroundLeftovers(links: leftovers, access: access, changed: reload)
    }

    private func reload() async {
        do {
            grants = try await store.serverAccounts()
            problem = nil
        } catch { problem = error.localizedDescription }
        // A vault whose account is gone has no other page to be shown on.
        let known = Set(grants.map(\.id))
        access = store.computers?.background()
        leftovers = (await access?.links() ?? []).filter { !known.contains($0.account) }
    }
}

/// Address, then the consent card, then the system sign-in sheet.
struct ConnectionSetup: View {
    @EnvironmentObject private var store: Store
    let reconnecting: OAuthAccount?
    /// The reviewed entry being connected, when the person chose one.
    var listing: ServerListing?
    var community: RegistryServer?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var browser
    @State private var address = ""
    @State private var label = ""
    @FocusState private var naming: Bool
    @State private var plan: OAuthPlan?
    @State private var busy = false
    @State private var problem: String?
    @State private var work: Task<Void, Never>?
    @State private var accepted = false

    private var endpoint: URL? {
        if let reconnecting { return reconnecting.endpoint }
        if let listing { return listing.endpoint }
        if let community, ConnectorEntry.safe(community.endpoint) { return community.endpoint }
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.absoluteString == text, ConnectorEntry.safe(url) else {
            return nil
        }
        return url
    }

    private var account: String { reconnecting?.label ?? OAuthConnections.label(label) }

    var body: some View {
        NavigationStack {
            Form {
                if listing == nil, community == nil, reconnecting == nil {
                    Section {
                        Text("Connect to see which read-only tools this server offers.")
                        if store.computers?.connected == true {
                            Text("Computer tasks need your separate approval to use these tools.")
                        }
                    } footer: {
                        Text(
                            "Blot hasn’t reviewed servers outside the list. This server isn’t available in chat."
                        )
                    }
                }
                if let listing, reconnecting == nil { reviewed(listing) }
                if let plan {
                    consent(plan)
                } else if (listing == nil && community == nil) || reconnecting != nil {
                    entry
                }
                if busy {
                    ProgressView(plan == nil ? "Asking the server how it signs in…" : "Waiting for sign-in…")
                }
                if let problem {
                    Text(problem).foregroundStyle(.secondary).accessibilityIdentifier("connection-problem")
                }
            }
            .navigationTitle(
                reconnecting != nil
                    ? "Sign in again" : listing?.name ?? community?.displayName ?? "Add a server"
            )
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        work?.cancel()
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(busy)
            // One tap: the unauthenticated check starts as the card opens.
            .task { if listing != nil || community != nil, reconnecting == nil, plan == nil { discover() } }
        }
    }

    @ViewBuilder private func reviewed(_ listing: ServerListing) -> some View {
        Section {
            LabeledContent("Publisher", value: listing.publisher)
            LabeledContent("Reads", value: listing.reads.joined(separator: ". "))
            LabeledContent("Sign-in", value: listing.auth.label)
            Link("Publisher’s documentation", destination: listing.docs)
            accountName
        } header: {
            Text("Reviewed \(listing.reviewed)")
        } footer: {
            Text(
                listing.boundary
                    + " Blot checked this entry against the publisher’s documentation, not the publisher’s service itself."
            )
        }.accessibilityIdentifier("connection-listing")
    }

    private var accountName: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Account name (optional)").font(.headline)
            TextField("", text: $label)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Account name (optional)")
                .accessibilityIdentifier("server-account-name")
                .focused($naming)
                .submitLabel(.done)
                .onSubmit { naming = false }
            Text("Example: Work").font(.subheadline)
        }
    }

    @ViewBuilder private var entry: some View {
        Section {
            if let reconnecting {
                Text(reconnecting.endpoint.absoluteString).textSelection(.enabled)
            } else {
                // Keep both fields in one row so Next can focus the name even when it’s offscreen.
                VStack(alignment: .leading, spacing: 6) {
                    Text("Server address").font(.headline)
                    TextField("", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityLabel("Server address")
                        .accessibilityIdentifier("server-address")
                        .submitLabel(.next)
                        .onSubmit { naming = true }
                    Text(verbatim: "Example: https://example.com/mcp").font(.subheadline)
                    Divider().padding(.vertical, 4)
                    accountName
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            if reconnecting != nil { Text("Server address") }
        } footer: {
            Text(
                "An HTTPS address of a remote MCP server. Blot first asks it, without any credentials, how it signs people in. Nothing is saved until you approve."
            )
        }
        Section {
            Button("Continue") { discover() }.disabled(endpoint == nil || busy)
        }
    }

    @ViewBuilder private func consent(_ plan: OAuthPlan) -> some View {
        Section("Before the browser opens") {
            MarketplaceConsent(
                summary: "Sign in to use read-only tools. This server isn’t available in chat.",
                sent: "No data goes to OpenAI at sign-in. " + plan.permits
                    + (plan.registration == .dynamic
                        ? " Blot registers as a public app without a secret." : ""),
                recipient: plan.endpoint.absoluteString + " · Sign-in: " + plan.signIn
                    + (plan.others.isEmpty ? "" : " · Also contacts: " + plan.others.joined(separator: ", ")),
                retention:
                    "Access stays in this iPhone’s Keychain. Disconnect to stop reads; existing answers remain."
            )
        }.accessibilityIdentifier("connection-consent")
        Section {
            if plan.scopes.isEmpty {
                Text(
                    "Blot asks for none by name. The server decides, and Blot refuses anything beyond reading."
                )
                .foregroundStyle(.secondary)
            }
            ForEach(plan.scopes.filter { !plan.unconfirmed.contains($0) }, id: \.self) { scope in
                LabeledContent {
                    Text(OAuthScope.meaning(scope) ?? "")
                } label: {
                    Text(scope).font(.body.monospaced())
                }
            }
        } header: {
            Text("Permissions Blot will ask for")
        } footer: {
            Text(
                "The names are the server’s own. Blot picks the ones that read, and can’t check what the server does with them."
            )
        }
        if let warning = plan.warning {
            Section {
                Text(warning).font(.headline).accessibilityIdentifier("connection-write-warning")
                ForEach(plan.unconfirmed, id: \.self) { Text($0).font(.body.monospaced()) }
                Toggle("Allow access that can make changes", isOn: $accepted)
                    .accessibilityIdentifier("connection-accept-scopes")
            } header: {
                Text("Can make changes")
            } footer: {
                Text(
                    "Blot will only use read-only tools, but the sign-in itself would permit more. Anything holding it could change or delete things in your account on this server. Blot can’t narrow it."
                )
            }.accessibilityIdentifier("connection-write-scopes")
        }
        if reconnecting != nil {
            Section {
                Text(
                    "Blot can’t check that you sign in to the same account as before. Choose the same one, or disconnect and add the other separately."
                )
            }
        }
        Section {
            Button("Continue in browser") { signIn(plan) }
                .disabled(busy || (!plan.unconfirmed.isEmpty && !accepted))
                .accessibilityIdentifier("connection-continue")
        }
    }

    private func discover() {
        guard let endpoint, !busy else { return }
        busy = true
        problem = nil
        Task {
            accepted = false
            do {
                let found = try await OAuthConnections.device.plan(
                    for: endpoint, reconnecting: reconnecting?.id)
                // A reviewed address is only ever asked for its reviewed read-only
                // permissions, however the person reached it.
                plan =
                    try (listing ?? ServerDirectory.bundled.listing(at: endpoint)).map {
                        try $0.narrow(found)
                    }
                    ?? found
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    private func signIn(_ plan: OAuthPlan) {
        guard !busy, plan.unconfirmed.isEmpty || accepted else { return }
        busy = true
        problem = nil
        work = Task {
            do {
                let attempt = try await OAuthConnections.device.begin(plan, accepting: accepted)
                let callback = try await browser.reply(to: attempt)
                _ = try await OAuthConnections.device.finish(
                    attempt, callback: callback, label: account, reconnecting: reconnecting?.id)
                dismiss()
            } catch is CancellationError {
            } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

/// One account on one server: its read-only tools, reconnect and disconnect.
struct ConnectionDetail: View {
    private enum Setup: String, Identifiable {
        case again, another
        var id: String { rawValue }
    }

    let id: UUID
    let changed: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: Store
    @State private var access: BackgroundAccess?
    @State private var link: BackgroundLink?
    @State private var grant: OAuthAccount?
    @State private var tools = [String]()
    @State private var unannotated = [String]()
    @State private var prints = [String: String]()
    @State private var withheld = 0
    @State private var partial = false
    @State private var checking = false
    @State private var problem: String?
    @State private var setup: Setup?
    @State private var confirming = false
    @State private var notice: String?

    var body: some View {
        List {
            if let grant {
                Section {
                    LabeledContent("Server", value: grant.endpoint.absoluteString)
                    LabeledContent("Account", value: grant.label)
                    LabeledContent("Signs in at", value: grant.signIn)
                    LabeledContent(
                        "Permissions",
                        value: grant.scopes.isEmpty ? "Server default" : grant.scopes.joined(separator: " "))
                    if !grant.connected {
                        Button("Sign in again") { setup = .again }.accessibilityIdentifier(
                            "connection-reconnect")
                    }
                } footer: {
                    Text(
                        grant.connected
                            ? "Sign-in is kept in this iPhone’s Keychain and sent only to this server."
                            : "The server no longer accepts this sign-in. Blot removed its tokens from this iPhone."
                    )
                }
                Section {
                    let used = store.state.reads(from: id)
                    Button(used ? "Stop using in Blot" : "Use in Blot") {
                        if used {
                            store.unbindConnection(id)
                        } else {
                            store.bindConnection(id, at: grant.endpoint)
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("connection-bound")
                } header: {
                    Text("Connection")
                } footer: {
                    Text("Blot saves this app-wide choice. This account isn’t available in chat yet.")
                }
                if let access, store.computers?.connected == true || link != nil {
                    BackgroundSection(
                        account: grant, tools: tools, access: access,
                        keyed: store.computers?.connected == true, link: link, changed: load)
                }
                if grant.connected { toolSections(grant) }
                Section {
                    if ServerDirectory.bundled.listing(at: grant.endpoint) != nil {
                        Button("Connect another account") { setup = .another }
                    }
                    Button("Disconnect", role: .destructive) { confirming = true }
                } footer: {
                    Text(
                        (!grant.revocable
                            ? "Removes the sign-in from this iPhone. This server doesn’t offer a way to revoke it, so also remove Blot in your account settings there."
                            : "Removes the sign-in from this iPhone and asks the server to revoke it.")
                            + (link == nil ? "" : " It is deleted from OpenAI’s vault too."))
                }
            }
            if checking { ProgressView("Asking the server for its tools…") }
            if let problem { Text(problem).foregroundStyle(.secondary) }
            if let notice { Text(notice).foregroundStyle(.secondary) }
        }
        .navigationTitle(
            grant.map { ServerDirectory.bundled.listing(at: $0.endpoint)?.name ?? $0.endpoint.host ?? "" }
                ?? "Server"
        ).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $setup, onDismiss: refresh) { setup in
            if let grant {
                ConnectionSetup(
                    reconnecting: setup == .again ? grant : nil,
                    listing: setup == .again ? nil : ServerDirectory.bundled.listing(at: grant.endpoint))
            }
        }
        .confirmationDialog("Disconnect this account?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { disconnect() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Blot stops reading from this server. Anything already in your conversations stays.")
        }
    }

    @ViewBuilder private func toolSections(_ grant: OAuthAccount) -> some View {
        Section {
            if tools.isEmpty, !checking { Text("None yet.").foregroundStyle(.secondary) }
            ForEach(tools, id: \.self) { name in
                if grant.marked[name] != nil {
                    Toggle(name, isOn: mark(name))
                } else {
                    Text(name)
                }
            }
        } header: {
            Text("Read-only tools")
        } footer: {
            Text(
                "Tools the server marks read-only, and ones you marked."
                    + (partial ? " The list may be incomplete." : "")
            )
        }
        if !unannotated.isEmpty || withheld > 0 {
            Section {
                ForEach(unannotated, id: \.self) { Toggle($0, isOn: mark($0)) }
            } header: {
                Text("Not marked by the server")
            } footer: {
                Text(
                    "The server doesn’t say whether these only read. Turn one on only if you know it changes nothing. Blot can’t check."
                        + (withheld > 0
                            ? " \(withheld) more can make changes or need input Blot can’t check, and stay hidden."
                            : "")
                )
            }
        }
    }

    private func mark(_ name: String) -> Binding<Bool> {
        Binding(
            get: { grant?.marked[name].map { $0 == prints[name] } ?? false },
            set: { value in
                Task {
                    do {
                        try await OAuthConnections.device.mark(
                            id, tool: name, print: value ? prints[name] : nil)
                    } catch { problem = error.localizedDescription }
                    await load()
                }
            })
    }

    private func refresh() { Task { await load() } }

    private func load() async {
        do {
            grant = try await OAuthConnections.device.account(id)
        } catch { problem = error.localizedDescription }
        access = store.computers?.background()
        link = try? await access?.link(id)
        guard let grant, grant.connected, !checking,
            let entry = ConnectorEntry(custom: grant.endpoint, account: id)
        else { return }
        checking = true
        defer { checking = false }
        let marked = grant.marked
        let connector = Connector(
            entry: entry, authorizer: GrantAuthorizer(.device, account: id), marked: { marked },
            allowed: { true })
        do {
            tools = try await connector.tools(for: .custom).map(\.remote)
            unannotated = connector.unannotated
            prints = connector.fingerprints
            withheld = connector.withheld
            partial = !connector.discoveryComplete
            problem = nil
            // A tool no longer listed as read-only here stops reaching jobs too,
            // also when the list is cut short. Sign in again to add one back.
            if link != nil {
                await access?.narrow(id, to: tools)
                link = try? await access?.link(id)
            }
        } catch {
            tools = []
            unannotated = []
            problem = error.localizedDescription
            // The server refused even a renewed token, so offer sign-in again.
            if case ConnectorFailure.unauthorized = error { try? await OAuthConnections.device.expire(id) }
        }
        await connector.disconnect()
        self.grant = try? await OAuthConnections.device.account(id)
        await changed()
    }

    private func disconnect() {
        Task {
            do {
                let revocable = grant?.revocable == true
                // OpenAI’s copy goes first. What can’t be confirmed gone stays listed under Advanced.
                var removal: BackgroundAccess.Removal?
                // Read again: a setup still running may have stored one since.
                let stored = await access?.stored(id) ?? false
                if link != nil || stored { removal = await access?.removeEverywhere(id) }
                let confirmed = try await OAuthConnections.device.disconnect(id)
                store.unbindConnection(id)
                await changed()
                if let removal, !removal.deleted {
                    grant = nil
                    link = nil
                    notice =
                        "Removed from this iPhone. OpenAI didn’t confirm deleting the background sign-in from its vault, so it is listed under Settings → Connections → Advanced to try again."
                } else if revocable, !confirmed {
                    grant = nil
                    notice =
                        "Removed from this iPhone. The server didn’t confirm it revoked the sign-in, so also remove Blot in your account settings there."
                } else {
                    dismiss()
                }
            } catch { problem = error.localizedDescription }
        }
    }
}
