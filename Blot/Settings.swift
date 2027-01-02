import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sync: SyncController

    var body: some View {
        List {
            NavigationLink {
                AccountPicker(embedded: true)
            } label: {
                LabeledContent {
                    Text(store.label ?? store.accountStatus.summary).privacySensitive()
                } label: {
                    Label("ChatGPT account", systemImage: "person.crop.circle")
                }
            }
            PlanModelMenu()
            if store.label != nil && !store.testServerMode {
                Link(destination: PlanPause.usage) {
                    Label("Using ChatGPT plan · Manage usage", systemImage: "chart.bar")
                }
            } else {
                Link(destination: PlanPause.usage) {
                    Label("Manage usage", systemImage: "chart.bar")
                }
            }
            NavigationLink {
                ConnectionsSettingsView()
            } label: {
                Label("Connections", systemImage: "point.3.connected.trianglepath.dotted")
            }
            NavigationLink {
                SyncSettings()
            } label: {
                LabeledContent {
                    Text(sync.summary)
                } label: {
                    Label("iCloud sync", systemImage: "icloud")
                }
            }
            .accessibilityIdentifier("sync-settings")
            NavigationLink {
                List {
                    Text(
                        "ChatGPT and GitHub credentials stay in this iPhone’s Keychain. Blot doesn’t store them on a server."
                    )
                    Text(ConsentProposal.chatGPTPlan(includesWebSearch: store.searchEnabled).whatIsSent)
                    Text("OpenAI is Blot’s only model provider.")
                }.navigationTitle("Privacy")
            } label: {
                Label("Privacy", systemImage: "lock")
            }
            NavigationLink {
                List {
                    Text("Blot is free and open source under the MIT license.")
                    if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                        LabeledContent("Version", value: version)
                    }
                    Link("Source code", destination: URL(string: "https://github.com/nrempel/blot")!)
                }.navigationTitle("About Blot")
            } label: {
                Label("About", systemImage: "info.circle")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ConnectionsSettingsView: View {
    @EnvironmentObject private var store: Store
    @State private var connecting = false
    @State private var addingKey = false

    private var computers: ComputerCenter? {
        guard let computers = store.computers,
            !store.usesFictionalIntentWorkspace || computers.testServer
        else { return nil }
        return computers
    }

    var body: some View {
        List {
            GitHubAccountsSection(connecting: $connecting, showsChannelBinding: false)
            Section {
                if store.tour {
                    Text("Real server connections aren’t available in the fictional tour.")
                } else {
                    NavigationLink("Your servers") { ConnectionList() }
                        .accessibilityIdentifier("your-servers")
                }
            } header: {
                Text("Connectors")
            } footer: {
                Text("Connector accounts and permissions are separate from your ChatGPT plan.")
            }
            if let computers {
                APIKeySettings(computers: computers, adding: $addingKey)
            } else {
                Section("OpenAI API key (optional)") { Text("API key management isn’t available here.") }
            }
        }
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $connecting) {
            GitHubConnect(channel: nil, reconnecting: nil, embedded: true)
        }
        .navigationDestination(isPresented: $addingKey) {
            if let computers {
                Form {
                    ComputerKeyEntry(computers: computers) { addingKey = false }
                }
                .navigationTitle("Add API key")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

private struct APIKeySettings: View {
    @EnvironmentObject private var store: Store
    @ObservedObject var computers: ComputerCenter
    @Binding var adding: Bool

    var body: some View {
        Section {
            if computers.connected {
                Text("Saved on this iPhone")
                LabeledContent("Use a computer", value: "In the composer’s add menu")
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        "Always keep going",
                        isOn: Binding(
                            get: { store.state.keepGoingAutomatically },
                            set: { store.setAlwaysKeepGoing($0) }
                        )
                    )
                    .accessibilityIdentifier("always-keep-going")
                    Text(
                        "When iOS is about to stop a task you left running, finish it on OpenAI with your API key. Billed to your key, capped per run."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                ComputerKeyRemoval(computers: computers, title: "Remove key")
            } else {
                Button("Add API key") { adding = true }
            }
        } header: {
            Text("OpenAI API key (optional)")
        } footer: {
            Text(
                "Unlocks hosted computer and browser tasks, billed to your OpenAI API project. Ordinary chat never uses this key."
            )
            if !computers.connected {
                Link(
                    "ChatGPT Pro or Business? Your plan may include monthly API credits.",
                    destination: URL(
                        string: "https://developers.openai.com/api/docs/guides/chatgpt-api-credits")!)
            }
        }
        .task { computers.load() }
    }
}

struct PlanModelMenu: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Menu {
            if store.needsModelChoice {
                Text("Your saved model isn’t listed for this account.")
            }
            Button {
                store.chooseModel(nil)
            } label: {
                if store.channel.selectedModel == nil {
                    Label("Auto", systemImage: "checkmark")
                } else {
                    Text("Auto")
                }
            }
            ForEach(store.models) { choice in
                Button {
                    store.chooseModel(choice.slug)
                } label: {
                    if choice.slug == store.channel.selectedModel {
                        Label(choice.displayName, systemImage: "checkmark")
                    } else {
                        Text(choice.displayName)
                    }
                }
            }
        } label: {
            if store.needsModelChoice {
                Label("Choose another model", systemImage: "arrow.triangle.2.circlepath")
                    .frame(minHeight: 44)
            } else {
                let name =
                    store.models.first { $0.slug == store.channel.selectedModel }?.displayName ?? "Auto"
                Label("Model · " + name, systemImage: "cpu")
            }
        }
        .disabled(store.loading || store.suspended || store.models.isEmpty)
        .accessibilityIdentifier("plan-model")
    }
}

struct AccountPicker: View {
    var embedded = false
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var hub: WorkspaceHub
    @Environment(\.dismiss) private var dismiss
    @StateObject private var login = Login()
    @State private var saved = [SavedAccount]()
    @State private var loading = true
    @State private var newAccount = AccountSlot(id: UUID())
    @State private var pending: AccountSlot?
    @State private var signingOut: SavedAccount?
    @State private var signingOutCurrent = false
    @State private var problem: String?
    @State private var profilesUnavailable = false

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }

    @ViewBuilder private var content: some View {
        if store.tour {
            List {
                Text("Real ChatGPT accounts aren’t available in the fictional tour.")
            }
            .navigationTitle("ChatGPT accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { Button("Done") { dismiss() } }
            }
        } else {
            profiles
        }
    }

    private var profiles: some View {
        List {
            if loading || login.busy { ProgressView("Checking accounts…") }
            if let problem { Text(problem).foregroundStyle(.secondary) }
            if profilesUnavailable && !loading && !login.busy {
                Button("Try again") {
                    loading = true
                    problem = nil
                    Task {
                        await reloadProfiles()
                        loading = false
                    }
                }
            }
            if case .planOff = store.accountStatus {
                Button("Enable ChatGPT plan") { pending = store.account.slot }
                    .disabled(login.busy || loading || store.loading || profilesUnavailable)
            }
            if !saved.isEmpty {
                Section("On this iPhone") {
                    ForEach(saved) { profile in accountRow(profile) }
                }
                Section {
                    Button("Add ChatGPT account", systemImage: "person.badge.plus") {
                        pending = newAccount
                    }.disabled(login.busy || loading)
                    if store.accountStatus.identity != nil {
                        Button("Sign out", role: .destructive) { signingOutCurrent = true }
                            .disabled(login.busy || loading || store.loading)
                    }
                } footer: {
                    Text(
                        "Each registration has its own channels, drafts and ChatGPT plan. To use a saved workspace, select it above. Switching interrupts local work."
                    )
                }
            } else if !loading && problem == nil {
                Text(
                    "Continue with ChatGPT in your conversation first. You can then add another account here."
                )
            }
        }
        .navigationTitle("ChatGPT accounts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embedded { Button("Done") { dismiss() }.disabled(login.busy || loading) }
        }
        .interactiveDismissDisabled(login.busy || loading)
        .task {
            await reloadProfiles()
            loading = false
        }
        .confirmationDialog(
            "Stop local work and sign out? Paused tasks and earlier answers stay on this iPhone. Your OpenAI API key stays here too. To remove it, open Settings → Connections before signing out.",
            isPresented: $signingOutCurrent, titleVisibility: .visible
        ) {
            Button("Sign out", role: .destructive) {
                store.disconnect()
                dismiss()
            }
        }
        .confirmationDialog(
            "Sign out of this saved account?",
            isPresented: Binding(get: { signingOut != nil }, set: { if !$0 { signingOut = nil } }),
            titleVisibility: .visible, presenting: signingOut
        ) { profile in
            Button("Sign out of Account \(profile.number)", role: .destructive) { disconnect(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            if profile.requiresSignIn {
                Text(
                    profile.label + " · Account " + String(profile.number)
                        + "\nHistory stays on this iPhone. Blot can only revoke the last saved session. Disconnect Blot in ChatGPT Settings to remove any newer access."
                )
            } else {
                Text(
                    profile.label + " · Account " + String(profile.number)
                        + "\nHistory stays on this iPhone. Your current account and its tasks stay open.")
            }
        }
        .navigationDestination(
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
        ) {
            if let slot = pending {
                ConsentSheet(
                    proposal: .chatGPTPlan(includesWebSearch: store.searchEnabled),
                    extra: slot == store.account.slot
                        ? "Authorize plan use for this same ChatGPT account. Your draft stays in this workspace."
                        : "Switching accounts pauses local tasks and opens a separate workspace. Nothing in this workspace will be sent to the other account.",
                    proceed: {
                        pending = nil
                        start(slot)
                    },
                    cancel: { pending = nil }
                )
            }
        }
    }

    private func accountRow(_ profile: SavedAccount) -> some View {
        let current = profile.id == store.account.slot
        return HStack(spacing: 8) {
            Button {
                pending = profile.id
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(profile.label).font(.headline)
                    Text(
                        "Account \(profile.number) · "
                            + (profile.cleanupPending
                                ? "Sign-out pending"
                                : (profile.requiresSignIn ? "Sign in again" : profile.status.summary))
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                }.multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(current)
                .accessibilityAddTraits(current ? .isSelected : [])
            if current {
                Image(systemName: "checkmark").accessibilityLabel("Current account")
            }
            if current
                ? canClearInterrupted(profile)
                : (profile.status != .signedOut || profile.cleanupPending || profile.requiresSignIn)
            {
                Button {
                    signingOut = profile
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.borderless).accessibilityLabel("Sign out of Account \(profile.number)")
            }
        }.disabled(login.busy || loading)
    }

    private func reloadProfiles() async {
        guard !store.tour, !store.testServerMode else { return }
        do {
            saved = try await store.account.profiles()
            profilesUnavailable = false
            if saved.contains(where: { $0.id == newAccount }) {
                newAccount = AccountSlot(id: UUID())
            }
        } catch {
            // An exchange may have succeeded before Keychain became unavailable.
            // Never offer a potentially registered slot as a fresh account.
            saved = []
            profilesUnavailable = true
            let prompt = "Unlock this iPhone and try again to check which sign-ins were saved."
            problem = [problem, prompt]
                .compactMap { $0 }.joined(separator: " ")
        }
    }

    private func canClearInterrupted(_ profile: SavedAccount) -> Bool {
        profile.requiresSignIn && !store.loading && store.accountStatus == .signedOut
    }

    private func disconnect(_ profile: SavedAccount) {
        guard !store.tour, !store.testServerMode, !loading, !login.busy else { return }
        if profile.id == store.account.slot {
            guard canClearInterrupted(profile), store.interrupt() else { return }
        }
        loading = true
        problem = nil
        Task {
            defer { loading = false }
            do {
                try await store.account.disconnectSaved(profile)
            } catch {
                problem = (error as? Problem)?.message ?? "Check Keychain access and try signing out again."
            }
            await reloadProfiles()
        }
    }

    private func start(_ slot: AccountSlot) {
        guard !store.tour, !store.testServerMode, !login.busy, !loading, !store.loading else { return }
        if slot == store.account.slot {
            guard case .planOff = store.accountStatus else { return }
        }
        problem = nil
        guard store.save() else {
            problem = "Couldn’t save the workspace before sign-in. Check available storage."
            return
        }
        let candidate = Account(slot: slot)
        login.start(candidate) { result in
            loading = true
            Task {
                defer { loading = false }
                do {
                    _ = try result.get()
                    if slot == store.account.slot {
                        guard hub.current === store else { return }
                        await store.loadAccount(afterSignIn: true)
                        await reloadProfiles()
                    } else {
                        try await hub.activate(candidate, afterSignIn: true)
                    }
                } catch {
                    if !(error is CancellationError) {
                        problem =
                            (error as? Problem)?.message
                            ?? "Couldn’t switch accounts. Your workspace is unchanged."
                    }
                    await reloadProfiles()
                }
            }
        }
    }
}
