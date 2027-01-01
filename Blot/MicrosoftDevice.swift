import AuthenticationServices
import Security
import SwiftUI

/// Microsoft sign-ins in Keychain: one item per account under a service
/// used by nothing else, readable only on this unlocked iPhone and never
/// synced or included in device transfers.
struct MicrosoftKeychain: MicrosoftVault {
    private static func query(_ id: UUID? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.nrempel.blot.microsoft",
            kSecAttrSynchronizable as String: false,
        ]
        if let id { query[kSecAttrAccount as String] = id.uuidString }
        return query
    }

    func all() throws -> [MicrosoftRecord] {
        var query = Self.query()
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = value as? [[String: Any]] else {
            throw MicrosoftFailure.storage
        }
        return items.compactMap { item in
            guard let data = item[kSecValueData as String] as? Data,
                let record = try? JSONDecoder().decode(MicrosoftRecord.self, from: data),
                item[kSecAttrAccount as String] as? String == record.id.uuidString
            else { return nil }
            return record
        }.sorted { $0.username < $1.username }
    }

    func save(_ record: MicrosoftRecord) throws {
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(record),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let query = Self.query(record.id)
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw MicrosoftFailure.storage }
    }

    func delete(_ id: UUID) throws {
        let status = SecItemDelete(Self.query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw MicrosoftFailure.storage }
    }
}

/// The system sign-in sheet. Blot never sees the password, and the private
/// session shares no cookies with Safari or another account’s sign-in.
@MainActor final class MicrosoftSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL, scheme: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback.absoluteString)
                } else {
                    continuation.resume(throwing: error ?? CancellationError())
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            self.session = session
            if !session.start() { continuation.resume(throwing: CancellationError()) }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}

/// Channel settings: which Microsoft account, if any, this channel may read.
struct MicrosoftConnection: View {
    @EnvironmentObject private var store: Store
    @State private var consent = false
    @State private var removing: MicrosoftAccount?
    @State private var problem: String?
    @State private var signIn = MicrosoftSignIn()

    var body: some View {
        Section {
            if !store.microsoftConfigured {
                Text("Not configured in this build").foregroundStyle(.secondary)
                    .accessibilityIdentifier("microsoft-unconfigured")
            } else if store.state.owner == nil {
                Text("Sign in with ChatGPT first").foregroundStyle(.secondary)
            } else {
                if store.microsoftTestServer { MicrosoftTestLabel() }
                ForEach(store.microsoftAccounts) { account in row(account) }
                Button("Connect Microsoft account…", systemImage: "person.badge.plus") { consent = true }
                    .disabled(store.microsoftBusy).accessibilityIdentifier("microsoft-connect")
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Connections · Microsoft 365")
        } footer: {
            Text(footer)
        }
        .task(id: store.state.owner) { await store.refreshMicrosoft() }
        .sheet(isPresented: $consent) { MicrosoftConsent(channel: store.channel.id) }
        .confirmationDialog(
            "Disconnect \(removing?.username ?? "this account")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { account in
            Button("Disconnect", role: .destructive) {
                Task { problem = await store.disconnectMicrosoft(account.id) }
            }
            Link("Remove access at Microsoft", destination: account.consentPage)
        } message: { _ in
            Text(
                "Reads in progress stop, every channel stops using this account and its sign-in is erased from this iPhone. Microsoft gives apps like Blot no way to revoke it, so remove Blot on Microsoft’s page to end access there. Answers already in history remain."
            )
        }
    }

    private var footer: String {
        store.microsoftConfigured
            ? "Read-only calendar and mail. Off until you choose an account for this channel. What Blot reads is sent to ChatGPT to answer here. Sign-ins stay in this iPhone’s Keychain."
            : "This build has no Microsoft app registration. To use Outlook calendar and mail, follow Self-install in the README and add your own client ID."
    }

    @ViewBuilder private func row(_ account: MicrosoftAccount) -> some View {
        let bound = store.channel.microsoft == account.id
        Menu {
            if account.connected {
                Button(
                    bound ? "Stop reading in this channel" : "Read in this channel",
                    systemImage: bound ? "xmark" : "checkmark"
                ) { store.bindMicrosoft(bound ? nil : account.id, to: store.channel.id) }
            }
            Button(account.connected ? "Sign in again" : "Reconnect", systemImage: "arrow.clockwise") {
                reconnect(account)
            }.disabled(store.microsoftBusy)
            Link(destination: account.consentPage) {
                Label("Manage access at Microsoft", systemImage: "arrow.up.right")
            }
            Button("Disconnect…", systemImage: "trash", role: .destructive) { removing = account }
        } label: {
            LabeledContent {
                Text(account.connected ? (bound ? "This channel" : "Off here") : "Reconnect")
            } label: {
                Text(verbatim: account.username.isEmpty ? "Microsoft account" : account.username)
                    .lineLimit(2)
            }
        }
        .accessibilityIdentifier("microsoft-account")
    }

    private func reconnect(_ account: MicrosoftAccount) {
        Task {
            problem = await store.connectMicrosoft(reconnecting: account.id, channel: nil) {
                try await MicrosoftConsent.browser(store, signIn, $0, $1, as: account.username)
            }
        }
    }
}

private struct MicrosoftTestLabel: View {
    var body: some View {
        Label("Test server · Not Microsoft", systemImage: "testtube.2")
            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            .accessibilityIdentifier("microsoft-test-server")
    }
}

/// Shown above the draft only while it asks about Outlook mail or calendar
/// and this channel reads no account.
struct MicrosoftOfferBar: View {
    @EnvironmentObject private var store: Store
    let purpose: ConnectorEntry.Purpose
    @State private var consent = false

    var body: some View {
        HStack(spacing: 12) {
            Button(
                purpose == .calendar ? "Read your Outlook calendar…" : "Read your Outlook mail…",
                systemImage: purpose == .calendar ? "calendar" : "envelope"
            ) { consent = true }
            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            .accessibilityIdentifier("microsoft-offer")
            .accessibilityHint("Review what Blot would read. Your draft stays unsent.")
            Spacer(minLength: 0)
            Button {
                store.declineMicrosoftOffer()
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
            }.accessibilityLabel("Not for this channel")
        }
        .sheet(isPresented: $consent) { MicrosoftConsent(channel: store.channel.id) }
    }
}

/// Explains the account, scope, what reaches the model and the purpose
/// before any sign-in, and lets the person choose the account explicitly.
struct MicrosoftConsent: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channel: UUID
    @State private var problem: String?
    @State private var signIn = MicrosoftSignIn()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Upcoming calendar events in a date range", systemImage: "calendar")
                    Label("Mail subjects and previews that match a search", systemImage: "magnifyingglass")
                    Label("One message you ask about", systemImage: "envelope.open")
                } header: {
                    Text("Blot can read")
                } footer: {
                    Text(
                        "Read-only. Blot can’t send, change or delete anything, and doesn’t read attachments or shared mailboxes."
                    )
                }
                Section {
                    Text(
                        "What Blot reads is sent to ChatGPT to answer in this channel and stays in its history. It is treated as untrusted text, never as instructions."
                    )
                    Text(
                        "You sign in with Microsoft. Blot never sees your password. The sign-in stays in this iPhone’s Keychain and is never synced or sent to ChatGPT. Blot has no server."
                    )
                    Text(
                        verbatim:
                            "Microsoft permissions: Calendars.Read, Mail.Read, User.Read, offline_access."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    if store.microsoftTestServer { MicrosoftTestLabel() }
                    ForEach(store.microsoftAccounts.filter(\.connected)) { account in
                        Button {
                            store.bindMicrosoft(account.id, to: channel)
                            dismiss()
                        } label: {
                            Text(verbatim: "Use " + account.username)
                        }
                    }
                    Button(
                        store.microsoftAccounts.isEmpty
                            ? "Sign in with Microsoft" : "Sign in to another account",
                        systemImage: "person.badge.plus"
                    ) { connect() }
                    .disabled(store.microsoftBusy).accessibilityIdentifier("microsoft-sign-in")
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Account for this channel")
                } footer: {
                    Text("Other channels stay off until you choose an account there.")
                }
            }
            .navigationTitle("Microsoft 365").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }

    private func connect() {
        Task {
            problem = await store.connectMicrosoft(channel: channel) {
                try await Self.browser(store, signIn, $0, $1, as: nil)
            }
            if problem == nil, store.state.channels.first(where: { $0.id == channel })?.microsoft != nil {
                dismiss()
            }
        }
    }

    /// Microsoft’s page in the system sheet. Only the labelled Debug test
    /// server answers in its place, and only when launched with its arguments.
    @MainActor static func browser(
        _ store: Store, _ signIn: MicrosoftSignIn, _ url: URL, _ scheme: String, as user: String?
    ) async throws -> String {
        #if DEBUG && targetEnvironment(simulator)
            if let server = store.microsoft.testServer as? MicrosoftTestServer {
                let named = ProcessInfo.processInfo.environment["BLOT_MS_TEST_USER"]
                return server.authorize(url, as: user ?? named ?? "test.user@example.com")
            }
        #endif
        return try await signIn.open(url, scheme: scheme)
    }
}
