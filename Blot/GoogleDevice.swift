import SwiftUI

/// Google sign-ins in Keychain: one item per account under a service used
/// by nothing else, readable only on this unlocked iPhone and never synced
/// or included in device transfers.
struct GoogleKeychain: GoogleVault {
    private var vault: KeychainVault { KeychainVault(service: "com.nrempel.blot.google") }

    func all() throws -> [GoogleRecord] {
        do {
            let vault = vault
            return try vault.keys().compactMap { key in
                guard let data = try vault.read(key),
                    let record = try? JSONDecoder().decode(GoogleRecord.self, from: data),
                    record.id.uuidString == key
                else { return nil }
                return record
            }.sorted { $0.username < $1.username }
        } catch { throw GoogleFailure.storage }
    }

    func save(_ record: GoogleRecord) throws {
        do { try vault.write(record.id.uuidString, try JSONEncoder().encode(record)) } catch {
            throw GoogleFailure.storage
        }
    }

    func delete(_ id: UUID) throws {
        do { try vault.remove(id.uuidString) } catch { throw GoogleFailure.storage }
    }
}

/// Channel settings: which Google account’s calendar, if any, this channel may read.
struct GoogleConnection: View {
    @EnvironmentObject private var store: Store
    @State private var removing: GoogleAccount?
    @State private var problem: String?
    @State private var signIn = MicrosoftSignIn()

    var body: some View {
        Section {
            if !store.googleConfigured {
                Text("Not configured in this build").foregroundStyle(.secondary)
                    .accessibilityIdentifier("google-unconfigured")
            } else if store.state.owner == nil {
                Text("Sign in with ChatGPT first").foregroundStyle(.secondary)
            } else {
                if store.googleTestServer { GoogleTestLabel() }
                ForEach(store.googleAccounts) { account in
                    row(account)
                    if removing?.id == account.id { confirm(account) }
                }
                NavigationLink {
                    GoogleConsent(channel: store.channel.id, pushed: true)
                } label: {
                    Label("Connect Google account…", systemImage: "person.badge.plus")
                }
                .disabled(store.googleBusy).accessibilityIdentifier("google-connect")
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Connections · Google Calendar")
        } footer: {
            Text(footer)
        }
        .task(id: store.state.owner) { await store.refreshGoogle() }
    }

    private var footer: String {
        store.googleConfigured
            ? "Read-only calendar. Off until you choose an account for this channel. What Blot reads is sent to ChatGPT to answer here. Sign-ins stay in this iPhone’s Keychain. Real Google sign-in is not yet verified on a physical iPhone."
            : "This build has no Google OAuth client. To use Google Calendar, follow Self-install in the README and add your own client ID."
    }

    /// Asked in place, under the account it removes.
    @ViewBuilder private func confirm(_ account: GoogleAccount) -> some View {
        Text(
            "Reads in progress stop, every channel stops using this account, its sign-in is erased from this iPhone and Blot asks Google to revoke it. Answers already in history remain."
        )
        .font(.footnote).foregroundStyle(.secondary)
        Button(
            "Disconnect \(account.username.isEmpty ? "this account" : account.username)", role: .destructive
        ) {
            removing = nil
            Task { problem = await store.disconnectGoogle(account.id) }
        }
        .accessibilityIdentifier("google-disconnect")
        Button("Keep connected") { removing = nil }
    }

    @ViewBuilder private func row(_ account: GoogleAccount) -> some View {
        let bound = store.channel.google == account.id
        Menu {
            if account.connected && account.calendar {
                Button(
                    bound ? "Stop reading in this channel" : "Read in this channel",
                    systemImage: bound ? "xmark" : "checkmark"
                ) { store.bindGoogle(bound ? nil : account.id, to: store.channel.id) }
            }
            Button(account.connected ? "Sign in again" : "Reconnect", systemImage: "arrow.clockwise") {
                reconnect(account)
            }.disabled(store.googleBusy)
            Link(destination: GoogleAccount.permissions) {
                Label("Manage access at Google", systemImage: "arrow.up.right")
            }
            Button("Disconnect…", systemImage: "trash", role: .destructive) { removing = account }
        } label: {
            LabeledContent {
                // Connected for Gmail alone: listed here so it can be disconnected.
                Text(
                    !account.connected
                        ? "Reconnect" : !account.calendar ? "Gmail only" : bound ? "This channel" : "Off here"
                )
            } label: {
                Text(verbatim: account.username.isEmpty ? "Google account" : account.username).lineLimit(2)
            }
        }
        .accessibilityIdentifier("google-account")
    }

    private func reconnect(_ account: GoogleAccount) {
        Task {
            problem = await store.connectGoogle(reconnecting: account.id, channel: nil) {
                try await GoogleConsent.browser(store, signIn, $0, $1, as: account.username)
            }
        }
    }
}

private struct GoogleTestLabel: View {
    var body: some View {
        Label("Test server · Not Google", systemImage: "testtube.2")
            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            .accessibilityIdentifier("google-test-server")
    }
}

/// Shown above the draft only while it names Google Calendar and this
/// channel reads no Google account.
struct GoogleOfferBar: View {
    @EnvironmentObject private var store: Store
    let review: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button("Read your Google calendar…", systemImage: "calendar") { review() }
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("google-offer")
                .accessibilityHint("Review what Blot would read. Your draft stays unsent.")
            Spacer(minLength: 0)
            Button {
                store.declineGoogleOffer()
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
            }.accessibilityLabel("Not for this channel")
        }
    }
}

/// Explains the account, scope, what reaches the model and the purpose
/// before any sign-in, and lets the person choose the account explicitly.
struct GoogleConsent: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channel: UUID
    /// Shown inside channel settings’ own navigation instead of as a sheet.
    var pushed = false
    @State private var problem: String?
    @State private var signIn = MicrosoftSignIn()

    var body: some View {
        if pushed {
            page
        } else {
            NavigationStack { page.toolbar { Button("Cancel") { dismiss() } } }
        }
    }

    private var page: some View {
        Group {
            List {
                Section {
                    Label("Events on your primary calendar in a date range", systemImage: "calendar")
                    Label("Events that match a search", systemImage: "magnifyingglass")
                } header: {
                    Text("Blot can read")
                } footer: {
                    Text(
                        "Read-only. Blot can’t create, change, answer or delete events, and reads titles, times, place, organizer and each event’s Google Calendar link only."
                    )
                }
                Section {
                    Text(
                        "What Blot reads is sent to ChatGPT to answer in this channel and stays in its history. It is treated as untrusted text, never as instructions."
                    )
                    Text(
                        "You sign in with Google. Blot never sees your password. The sign-in stays in this iPhone’s Keychain and is never synced or sent to ChatGPT. Blot has no server."
                    )
                    Text(
                        verbatim:
                            "Google permissions: see your calendars (calendar.readonly) and your email address."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    if store.googleTestServer { GoogleTestLabel() }
                    ForEach(store.googleAccounts.filter(\.connected)) { account in
                        Button {
                            // An account connected for Gmail only signs in again to add Calendar.
                            guard account.calendar else { return connect(adding: account) }
                            store.bindGoogle(account.id, to: channel)
                            dismiss()
                        } label: {
                            Text(
                                verbatim: (account.calendar ? "Use " : "Add Calendar for ") + account.username
                            )
                        }
                        .disabled(store.googleBusy)
                    }
                    Button(
                        store.googleAccounts.isEmpty ? "Sign in with Google" : "Sign in to another account",
                        systemImage: "person.badge.plus"
                    ) { connect() }
                    .disabled(store.googleBusy).accessibilityIdentifier("google-sign-in")
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Account for this channel")
                } footer: {
                    Text("Other channels stay off until you choose an account there.")
                }
            }
            .navigationTitle("Google Calendar").navigationBarTitleDisplayMode(.inline)
        }
    }

    private func connect(adding account: GoogleAccount? = nil) {
        Task {
            problem = await store.connectGoogle(
                reconnecting: account?.id, channel: channel, mail: account == nil ? nil : false
            ) {
                try await Self.browser(store, signIn, $0, $1, as: account?.username)
            }
            if problem == nil, store.state.channels.first(where: { $0.id == channel })?.google != nil {
                dismiss()
            }
        }
    }

    /// Google’s page in the system sheet. Only the labelled Debug test
    /// server answers in its place, and only when launched with its arguments.
    @MainActor static func browser(
        _ store: Store, _ signIn: MicrosoftSignIn, _ url: URL, _ scheme: String, as user: String?
    ) async throws -> String {
        #if DEBUG && targetEnvironment(simulator)
            if let server = store.google.testServer as? GoogleTestServer {
                return server.authorize(url, as: user ?? "test.user@example.com")
            }
        #endif
        return try await signIn.open(url, scheme: scheme)
    }
}
