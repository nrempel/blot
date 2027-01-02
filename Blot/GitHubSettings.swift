import SwiftUI

extension GitHubConnections {
    static func app() -> GitHubConnections {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if Store.isTourLaunch(arguments) || arguments.contains("--source-tour") { return tour() }
        #endif
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return GitHubConnections(
            clientID: GitHubRegistration.clientID(), vault: KeychainGitHubVault(),
            file: folder.appending(path: "GitHub").appending(path: "accounts.json"))
    }

    /// What decides which accounts and bindings apply: the workspace, its owner and its channels.
    static func scope(_ store: Store) -> [String] {
        [store.account.slot.key, store.state.owner?.uuidString ?? ""]
            + store.state.channels.map(\.id.uuidString)
    }

    /// Follow the open workspace. Its bound channels never read anonymously.
    func follow(_ store: Store) {
        store.usesPrivateGitHub = { [weak self] id in self?.blocksAnonymous(id) ?? true }
        guard store.historyAvailable else { return }
        use(owner: store.state.owner, workspace: store.account.slot.key)
        guard !store.state.channels.isEmpty else { return }
        let channels = Set(store.state.channels.map(\.id))
        adopt(channels: channels)
        prune(keeping: channels)
    }

    #if DEBUG
        /// Fictional state for the simulator tour. Never touches the network or Keychain.
        private static func tour() -> GitHubConnections {
            let read: GitHubDeviceFlow.Read = { request in
                let url = request.url ?? GitHubRegistration.deviceCode
                let body: [String: Any] =
                    url == GitHubRegistration.deviceCode
                    ? [
                        "device_code": String(repeating: "f", count: 40), "user_code": "TOUR-0000",
                        "verification_uri": GitHubRegistration.verification.absoluteString,
                        "expires_in": 900, "interval": 5,
                    ] : ["error": "authorization_pending"]
                let response = HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (try JSONSerialization.data(withJSONObject: body), response)
            }
            let account = GitHubAccount(
                id: UUID(), userID: 1, login: "fictional-reviewer",
                connected: Date(timeIntervalSince1970: 1_790_000_000))
            return GitHubConnections(
                clientID: "fictional-tour", vault: MemoryGitHubVault(), file: nil, read: read,
                fictional: true,
                stored: .init(accounts: [account]))
        }
    #endif
}

/// Consent, then the device code. Dismissing cancels the pending grant.
struct GitHubConnect: View {
    @EnvironmentObject private var github: GitHubConnections
    @Environment(\.dismiss) private var dismiss
    let channel: (id: UUID, name: String)?
    let reconnecting: GitHubAccount?
    var embedded = false
    var done: (GitHubAccount) -> Void = { _ in }
    @State private var attempt: UUID?
    @State private var problem: String?
    @State private var copied = false

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }

    @ViewBuilder private var content: some View {
        Group {
            if attempt == nil {
                ConsentSheet(
                    proposal: .github(channelName: channel?.name, reconnecting: reconnecting?.login),
                    canContinue: github.configured,
                    primaryIdentifier: "github-continue",
                    extra: problem
                        ?? (github.configured
                            ? "GitHub access stays in this iPhone’s Keychain. Disconnect anytime."
                            : GitHubFailure.notConfigured.localizedDescription),
                    relatedLink: GitHubRegistration.installation().map {
                        ("Choose repositories on GitHub", $0)
                    },
                    proceed: {
                        problem = nil
                        attempt = UUID()
                    },
                    cancel: { dismiss() }
                )
            } else {
                deviceCode
            }
        }
        .task(id: attempt) {
            guard let current = attempt else { return }
            do {
                let account = try await github.connect(
                    reconnecting: reconnecting?.id, channel: channel?.id)
                guard attempt == current else { return }
                done(account)
                dismiss()
            } catch {
                guard attempt == current, !(error is CancellationError) else { return }
                problem = error.localizedDescription
                attempt = nil
            }
        }
        .onDisappear { if attempt != nil { github.cancelPending() } }
    }

    private var deviceCode: some View {
        List {
            if let code = github.pending?.code, attempt != nil {
                Section {
                    Text(code.user)
                        .font(.largeTitle.monospaced().weight(.semibold))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Code " + code.user.map(String.init).joined(separator: " "))
                    Button(copied ? "Copied" : "Copy code", systemImage: "doc.on.doc") {
                        let copy = code.pasteboard
                        UIPasteboard.general.setItems(
                            [["public.utf8-plain-text": copy.text]],
                            options: [.localOnly: copy.localOnly, .expirationDate: copy.expires])
                        copied = true
                    }
                    Link(destination: GitHubRegistration.verification) {
                        Label("Open GitHub", systemImage: "arrow.up.right.square")
                    }
                    HStack {
                        ProgressView()
                        Text("Waiting for approval…")
                    }
                } header: {
                    Text(github.fictional ? "Fictional tour · Code" : "Enter this code on GitHub")
                } footer: {
                    Text(codeFooter(code))
                }
            } else {
                ProgressView("Requesting a code from GitHub…")
            }
        }
        .navigationTitle(reconnecting == nil ? "Connect GitHub" : "Reconnect GitHub")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    github.cancelPending()
                    attempt = nil
                    dismiss()
                }
            }
        }
    }

    private func codeFooter(_ code: GitHubDeviceFlow.Code) -> String {
        let signedIn = reconnecting.map { " while signed in as @" + $0.login } ?? ""
        let time = code.expires.formatted(date: .omitted, time: .shortened)
        return "Enter the code at github.com/login/device" + signedIn + ". It expires at " + time
            + ". Cancel to discard it."
    }

}

/// Channel settings: accounts, the explicit binding and per-account actions.
struct GitHubAccountsSection: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    var connecting: Binding<Bool>? = nil
    var showsChannelBinding = true
    @State private var problem: String?
    @State private var confirmingReset = false

    private func status(_ account: GitHubAccount) -> String {
        if account.removing == true { return "Not removed yet" }
        if account.needsReconnect == true { return "Reconnect" }
        let count = github.channels(using: account.id).count
        return count == 1 ? "1 channel" : String(count) + " channels"
    }

    var body: some View {
        let channel = store.channel
        Section {
            if github.unreadable {
                Text(
                    "Blot couldn’t read its saved GitHub connections, so private and public GitHub reads are paused in every channel. Nothing was changed or deleted."
                )
                if !showsChannelBinding {
                    Button("Try again", systemImage: "arrow.clockwise") { github.reload() }
                    Button("Remove saved GitHub access", role: .destructive) { confirmingReset = true }
                        .confirmationDialog(
                            "Remove every GitHub account from this iPhone? Blot deletes their access from Keychain and forgets which channels used them. Evidence already in conversations stays.",
                            isPresented: $confirmingReset, titleVisibility: .visible
                        ) {
                            Button("Remove saved GitHub access", role: .destructive) {
                                do {
                                    try github.reset()
                                    problem = nil
                                } catch { problem = error.localizedDescription }
                            }
                        }
                }
            } else if github.accounts.isEmpty {
                Text("No GitHub accounts connected.").foregroundStyle(.secondary)
            } else {
                if showsChannelBinding {
                    Picker(
                        "Use in this channel",
                        selection: Binding(
                            get: { github.bindings[channel.id] },
                            set: { choice in
                                do {
                                    try github.bind(channel.id, to: choice)
                                    problem = nil
                                } catch { problem = error.localizedDescription }
                            })
                    ) {
                        Text("None").tag(UUID?.none)
                        ForEach(github.accounts.filter { $0.removing != true }) { account in
                            Text("@" + account.login).tag(Optional(account.id))
                        }
                    }
                    .accessibilityIdentifier("github-binding")
                }
                if !showsChannelBinding {
                    ForEach(github.accounts) { account in
                        NavigationLink {
                            GitHubAccountDetail(id: account.id)
                        } label: {
                            LabeledContent("@" + account.login, value: status(account))
                        }
                    }
                }
            }
            if let problem = problem ?? github.storageProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .accessibilityIdentifier("github-storage-problem")
            }
            if let connecting {
                Button("Connect GitHub", systemImage: "lock.open") { connecting.wrappedValue = true }
                    .disabled(github.unreadable)
                    .accessibilityIdentifier("connect-github")
            }
        } header: {
            Text(github.fictional ? "Fictional tour · GitHub" : "GitHub")
        } footer: {
            Text(
                "Read-only. An account is used only in channels you choose. Access stays in Keychain and is never sent to OpenAI."
            )
        }
    }
}

private struct GitHubAccountDetail: View {
    private func disconnectTitle(_ account: GitHubAccount, channels count: Int) -> String {
        let channels = count == 1 ? "1 channel" : String(count) + " channels"
        return "Disconnect @" + account.login
            + "? Reads in progress stop and its access is removed from this iPhone and " + channels
            + ". Evidence already in conversations remains in history."
    }

    @EnvironmentObject private var github: GitHubConnections
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var reconnecting = false
    @State private var confirming = false
    @State private var problem: String?

    var body: some View {
        if let account = github.accounts.first(where: { $0.id == id }) {
            let count = github.channels(using: id).count
            Form {
                Section {
                    LabeledContent("Account", value: "@" + account.login)
                    LabeledContent(
                        "Connected", value: account.connected.formatted(date: .abbreviated, time: .omitted))
                    LabeledContent("Channels", value: String(count))
                    if account.removing == true {
                        Text(
                            "Blot stopped using this account but couldn’t delete its access from Keychain. Unlock this iPhone and disconnect again."
                        )
                    } else if account.needsReconnect == true {
                        Text("GitHub access expired or was revoked. Reconnect to read private commits again.")
                    }
                } footer: {
                    Text(
                        github.fictional
                            ? "Fictional tour. No GitHub account is connected." : "Read-only access.")
                }
                Section {
                    Button("Reconnect", systemImage: "arrow.clockwise") { reconnecting = true }
                    Button("Disconnect", role: .destructive) { confirming = true }
                } footer: {
                    Text(
                        "GitHub keeps Blot’s authorization until you revoke it there. Disconnecting removes access from this iPhone."
                    )
                }
                Section {
                    Link("Review on GitHub", destination: GitHubRegistration.authorizations)
                } footer: {
                    Text("Revoke Blot on GitHub to invalidate tokens everywhere.")
                }
                if let problem { Section { Text(problem) } }
            }
            .navigationTitle("@" + account.login).navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $reconnecting) {
                GitHubConnect(channel: nil, reconnecting: account, embedded: true)
            }
            .confirmationDialog(
                disconnectTitle(account, channels: count), isPresented: $confirming, titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    do {
                        try github.disconnect(id)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
            }
        } else {
            ContentUnavailableView("Disconnected", systemImage: "lock")
        }
    }
}
