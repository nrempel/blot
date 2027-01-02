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
                ConnectionDirectory()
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
                    Section("On this iPhone") {
                        Text("ChatGPT and GitHub credentials stay in Keychain.")
                    }
                    Section("Sent to OpenAI when you send") {
                        Text("Your message, relevant conversation context and selected evidence.")
                    }
                    DisclosureGroup("Details") {
                        Text(ConsentProposal.everythingSent(includesWebSearch: store.searchEnabled))
                        Text(
                            "Blot doesn’t store credentials on a server. OpenAI is Blot’s only model provider."
                        )
                    }
                    .accessibilityIdentifier("privacy-details")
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

/// Behind one row in Connections: a server by address and the optional key.
struct AdvancedConnections: View {
    @EnvironmentObject private var store: Store
    @State private var addingKey = false

    private var computers: ComputerCenter? {
        guard let computers = store.computers,
            !store.usesFictionalIntentWorkspace || computers.testServer
        else { return nil }
        return computers
    }

    var body: some View {
        List {
            if !store.tour && !store.sourceTour { CustomServers() }
            if let computers {
                APIKeySettings(computers: computers, adding: $addingKey)
            } else {
                Section("OpenAI API key (optional)") { Text("API key management isn’t available here.") }
            }
        }
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $addingKey) {
            if let computers {
                Form {
                    Section {
                        Text(
                            "This optional key lets Blot browse the web or finish a task after you close the app. Ordinary chat doesn’t need it."
                        )
                        Text("The key stays in this iPhone’s Keychain.").font(.footnote)
                    }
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
                        "When you leave Blot during a long task, let OpenAI finish it using your key. You pay through your OpenAI account, with a limit per task."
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
            Text(ConsentProposal.twoAccounts + " Background tasks also use this key.")
            if !computers.connected {
                Link(
                    "ChatGPT Pro or Business? Your plan may include monthly credits for this.",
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
                        "Switching or signing out pauses local work; history and your optional API key stay."
                    )
                    .foregroundStyle(ReviewDetailStyle())
                }
                Section {
                    DisclosureGroup("Details") {
                        Text("Each account has its own channels, drafts and ChatGPT plan.")
                        Text("To remove your API key, go to Settings → Connections → Advanced.")
                        Text(
                            "To revoke newer access after an interrupted sign-in, disconnect Blot in ChatGPT Settings."
                        )
                    }
                }
            } else if !loading && problem == nil {
                Text("Sign in from your conversation to add accounts here.")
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
            "Sign out of ChatGPT?",
            isPresented: $signingOutCurrent, titleVisibility: .visible
        ) {
            Button("Sign out", role: .destructive) {
                store.disconnect()
                dismiss()
            }
        } message: {
            Text("Local work pauses; history and your optional API key stay on this iPhone.")
        }
        .confirmationDialog(
            "Sign out of this saved account?",
            isPresented: Binding(get: { signingOut != nil }, set: { if !$0 { signingOut = nil } }),
            titleVisibility: .visible, presenting: signingOut
        ) { profile in
            Button("Sign out of Account \(profile.number)", role: .destructive) { disconnect(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            let consequence =
                profile.requiresSignIn
                ? "History stays. This only revokes the last saved session."
                : "History stays and work in your current account continues."
            Text(profile.label + " · Account " + String(profile.number) + "\n" + consequence)
        }
        .navigationDestination(
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
        ) {
            if let slot = pending {
                ConsentSheet(
                    proposal: .chatGPTPlan(includesWebSearch: store.searchEnabled),
                    extra: slot == store.account.slot
                        ? "Authorize plan use for this same ChatGPT account. Your draft stays in this workspace."
                        : "Local work pauses; history and your optional API key stay on this iPhone.",
                    extraDetails: slot == store.account.slot
                        ? nil : "A separate workspace opens. Nothing here is sent to the other account.",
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
