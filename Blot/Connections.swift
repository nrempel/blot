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

/// Accounts on remote servers, the short reviewed list and, behind
/// Advanced, a server by address. Reached from Settings. Never part of
/// first launch.
struct ConnectionList: View {
    @EnvironmentObject private var store: Store
    @State private var leftovers = [BackgroundLink]()
    @State private var access: BackgroundAccess?
    @State private var grants = [OAuthAccount]()
    @State private var problem: String?
    /// A reviewed entry, or nil inside for a server named by address.
    @State private var setup: Setup?

    private struct Setup: Identifiable {
        let listing: ServerListing?
        var id: String { listing?.id ?? "" }
    }

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(.secondary) }
            if !grants.isEmpty {
                Section("Signed in") {
                    ForEach(grants, id: \.id) { grant in
                        NavigationLink {
                            ConnectionDetail(id: grant.id, changed: reload)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(
                                    ServerDirectory.bundled.listing(at: grant.endpoint)?.name
                                        ?? grant.endpoint.host ?? ""
                                ).font(.headline)
                                Text(
                                    grant.label + " · "
                                        + (grant.connected ? "Connected · Read-only" : "Sign in again")
                                        + (store.state.channels.contains { $0.reads(from: grant.id) }
                                            ? " · In use" : "")
                                )
                                .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            BackgroundLeftovers(links: leftovers, access: access, changed: reload)
            Section {
                ForEach(ServerDirectory.bundled.listings) { listing in
                    Button {
                        setup = Setup(listing: listing)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(listing.name).font(.headline).foregroundStyle(.primary)
                                Text(listing.reads.joined(separator: ". "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Connect")
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("connect-" + listing.id)
                    .accessibilityHint("Shows what Blot will ask for before any sign-in")
                }
            } header: {
                Text("Reviewed servers")
            } footer: {
                Text(
                    "A short list checked against each publisher’s documentation. Read-only. Blot connects from this iPhone straight to the server and you review the request before the browser opens. Blot doesn’t use these servers in conversations yet. A computer task on OpenAI reads from one only after you turn on Use in background jobs for it."
                )
            }
            Section {
                NavigationLink("Advanced") { CustomServers { setup = Setup(listing: nil) } }
                    .accessibilityIdentifier("connections-advanced")
            }
        }
        .navigationTitle("Your servers").navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .sheet(item: $setup, onDismiss: refresh) { setup in
            ConnectionSetup(reconnecting: nil, listing: setup.listing)
        }
    }

    private func refresh() { Task { await reload() } }

    private func reload() async {
        do {
            grants = try await OAuthConnections.device.accounts()
            problem = nil
            // A reference to a sign-in that is gone is dropped, never reassigned.
            store.keepConnections(Set(grants.map(\.id)))
        } catch { problem = error.localizedDescription }
        // A vault whose account is gone has no other page to be shown on.
        let known = Set(grants.map(\.id))
        access = store.computers?.background()
        leftovers = (await access?.links() ?? []).filter {
            !known.contains($0.account)
        }
    }
}

/// A server the person names by address. Nobody reviewed it.
struct CustomServers: View {
    /// Opens the address form on the Connections screen.
    let add: () -> Void

    var body: some View {
        List {
            Section {
                Button("Add a server", systemImage: "plus", action: add)
                    .accessibilityIdentifier("add-server")
            } footer: {
                Text(
                    "For a remote MCP server that isn’t on the reviewed list. Nobody checked it for you. Blot connects from this iPhone straight to the server, using sign-in the server publishes, and uses read-only tools only."
                )
            }
        }
        .navigationTitle("Advanced").navigationBarTitleDisplayMode(.inline)
    }
}

/// Address, then the consent card, then the system sign-in sheet.
struct ConnectionSetup: View {
    let reconnecting: OAuthAccount?
    /// The reviewed entry being connected, when the person chose one.
    var listing: ServerListing?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var browser
    @State private var address = ""
    @State private var label = ""
    @State private var plan: OAuthPlan?
    @State private var busy = false
    @State private var problem: String?
    @State private var work: Task<Void, Never>?
    @State private var accepted = false

    private var endpoint: URL? {
        if let reconnecting { return reconnecting.endpoint }
        if let listing { return listing.endpoint }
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
                if let listing, reconnecting == nil { reviewed(listing) }
                if let plan { consent(plan) } else if listing == nil || reconnecting != nil { entry }
                if busy {
                    ProgressView(plan == nil ? "Asking the server how it signs in…" : "Waiting for sign-in…")
                }
                if let problem {
                    Text(problem).foregroundStyle(.secondary).accessibilityIdentifier("connection-problem")
                }
            }
            .navigationTitle(reconnecting != nil ? "Sign in again" : listing?.name ?? "Add a server")
            .navigationBarTitleDisplayMode(.inline)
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
            .task { if listing != nil, reconnecting == nil, plan == nil { discover() } }
        }
    }

    @ViewBuilder private func reviewed(_ listing: ServerListing) -> some View {
        Section {
            LabeledContent("Publisher", value: listing.publisher)
            LabeledContent("Reads", value: listing.reads.joined(separator: ". "))
            LabeledContent("Sign-in", value: listing.auth.label)
            Link("Publisher’s documentation", destination: listing.docs)
            TextField("Name for this account, such as Work", text: $label)
        } header: {
            Text("Reviewed \(listing.reviewed)")
        } footer: {
            Text(
                listing.boundary
                    + " Blot checked this entry against the publisher’s documentation, not the publisher’s service itself."
            )
        }.accessibilityIdentifier("connection-listing")
    }

    @ViewBuilder private var entry: some View {
        Section {
            if let reconnecting {
                Text(reconnecting.endpoint.absoluteString).textSelection(.enabled)
            } else {
                TextField("https://example.com/mcp", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("server-address")
                TextField("Name for this account, such as Work", text: $label)
            }
        } header: {
            Text("Server address")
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
            LabeledContent("Server", value: plan.endpoint.absoluteString)
            LabeledContent("Signs in at", value: plan.signIn)
            if !plan.others.isEmpty {
                LabeledContent("Also contacts", value: plan.others.joined(separator: ", "))
            }
            LabeledContent("Account", value: account)
            LabeledContent("Blot will use", value: plan.calls)
            LabeledContent("The sign-in permits", value: plan.permits)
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
            Text(
                "Nothing during sign-in. Blot doesn’t use this server in conversations yet. When it does, only replies to reads you ask for will go to OpenAI with your request. Sign-in tokens never do."
            )
        } header: {
            Text("What goes to OpenAI")
        }
        Section {
            Text(
                "You choose the account in the browser. Blot keeps its sign-in in this iPhone’s Keychain as “\(account)” and sends it only to \(plan.server)."
                    + (plan.registration == .dynamic
                        ? " Blot first registers itself with \(plan.signIn) as a public app with no secret."
                        : "")
                    + " Tools that can change anything stay hidden."
            )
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
    @State private var reconnect = false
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
                        Button("Sign in again") { reconnect = true }.accessibilityIdentifier(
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
                    ForEach(store.state.channels.filter { $0.archived != true || $0.reads(from: id) }) {
                        channel in
                        let used = channel.reads(from: id)
                        Button {
                            if used {
                                store.unbindConnection(id, from: channel.id)
                            } else {
                                store.bindConnection(id, at: grant.endpoint, to: channel.id)
                            }
                        } label: {
                            HStack {
                                Text(channel.name).foregroundStyle(.primary)
                                Spacer()
                                if used { Image(systemName: "checkmark").accessibilityHidden(true) }
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(used ? .isSelected : [])
                        .accessibilityIdentifier("connection-bound")
                    }
                } header: {
                    Text("Channels")
                } footer: {
                    Text(
                        "Only channels you choose here may read from this account. Blot doesn’t read from servers in conversations yet."
                    )
                }
                if grant.connected { toolSections(grant) }
                if let access, store.computers?.connected == true || link != nil {
                    BackgroundSection(
                        account: grant, tools: tools, access: access,
                        keyed: store.computers?.connected == true, link: link, changed: load)
                }
                Section {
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
        .sheet(isPresented: $reconnect, onDismiss: refresh) {
            if let grant { ConnectionSetup(reconnecting: grant) }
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
                // OpenAI’s copy goes first. What can’t be confirmed gone stays listed under Your servers.
                var removal: BackgroundAccess.Removal?
                // Read again: a setup still running may have stored one since.
                let stored = await access?.stored(id) ?? false
                if link != nil || stored { removal = await access?.removeEverywhere(id) }
                let confirmed = try await OAuthConnections.device.disconnect(id)
                store.unbindConnection(id, from: nil)
                await changed()
                if let removal, !removal.deleted {
                    grant = nil
                    link = nil
                    notice =
                        "Removed from this iPhone. OpenAI didn’t confirm deleting the background sign-in from its vault, so it is listed under Your servers to try again."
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
