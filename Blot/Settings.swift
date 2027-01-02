import SwiftUI

enum BlotAppearance: String, CaseIterable {
    static let key = "blot.appearance"
    case system, light, dark

    var title: String { rawValue.capitalized }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum WorkNotifications {
    static let key = "blot.notifications.enabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sync: SyncController
    @AppStorage(BlotAppearance.key) private var appearance = BlotAppearance.system
    @AppStorage(WorkNotifications.key) private var notifications = true
    @AppStorage(InkHaptics.key) private var haptics = true
    @AppStorage(AssistantAvatar.nameKey) private var assistantName = AssistantAvatar.defaultName

    var body: some View {
        List {
            you
            general
            Section("Apps") {
                NavigationLink {
                    ConnectionDirectory()
                } label: {
                    row("Connections", subtitle: "Calendars, reminders, and apps")
                }
            }
            assistant
            Section("Computer") {
                NavigationLink("Blot’s computer") { AdvancedConnections() }
            }
            support
            footer
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var you: some View {
        Section("You") {
            NavigationLink {
                AccountPicker(embedded: true)
            } label: {
                HStack(spacing: 12) {
                    AccountInitials(name: store.label)
                    row("ChatGPT account", subtitle: store.label ?? store.accountStatus.summary)
                        .privacySensitive()
                }
            }
            Link(destination: PlanPause.usage) {
                row(
                    "Usage",
                    subtitle: store.label != nil && !store.testServerMode
                        ? "Using ChatGPT plan · Manage usage" : "Manage usage")
            }
            NavigationLink {
                List {
                    PlanModelMenu()
                    NavigationLink("ChatGPT account") { AccountPicker(embedded: true) }
                }
                .navigationTitle("Accounts")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                row("Accounts", subtitle: "Models and providers")
            }
        }
    }

    private var general: some View {
        Section("General") {
            SettingsToggleRow("Notifications", isOn: $notifications, subtitle: "Work updates")
            NavigationLink {
                Form {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(BlotAppearance.allCases, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                }
                .navigationTitle("Appearance")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                row("Appearance", subtitle: appearance.title)
            }
            SettingsToggleRow("Haptics", isOn: $haptics)
            NavigationLink("Data and privacy") { dataAndPrivacy }
        }
    }

    private var assistant: some View {
        Section("Assistant") {
            NavigationLink {
                AvatarPickerView()
            } label: {
                HStack(spacing: 12) {
                    AssistantAvatarView(size: 34)
                    row(
                        "Name and avatar",
                        subtitle: assistantName.isEmpty ? AssistantAvatar.defaultName : assistantName
                    )
                }
            }
            NavigationLink("Memory") {
                List {
                    Text("Review saved context in each channel’s details.")
                    Text("Blot doesn’t import your ChatGPT memory.")
                }
                .navigationTitle("Memory")
            }
            NavigationLink("Permissions") {
                List {
                    NavigationLink("Connections") { ConnectionDirectory() }
                    if let systemSettings = URL(string: UIApplication.openSettingsURLString) {
                        Link("iPhone permissions", destination: systemSettings)
                    }
                }
                .navigationTitle("Permissions")
            }
            row("Time zone", subtitle: TimeZone.current.identifier)
        }
    }

    private var support: some View {
        Section("Support") {
            Link("What’s new", destination: Self.repository.appendingPathComponent("releases"))
            Link("Help", destination: Self.repository.appendingPathComponent("blob/main/README.md"))
            Link("Feedback", destination: Self.repository.appendingPathComponent("issues"))
            NavigationLink("Legal") {
                List {
                    Text("Blot is free and open source.")
                    Link(
                        "MIT license",
                        destination: Self.repository.appendingPathComponent("blob/main/LICENSE"))
                    Link("Source code", destination: Self.repository)
                }
                .navigationTitle("Legal")
            }
        }
    }

    private var dataAndPrivacy: some View {
        List {
            NavigationLink {
                SyncSettings()
            } label: {
                row("iCloud sync", subtitle: sync.summary)
            }
            .accessibilityIdentifier("sync-settings")
            Section("Privacy") {
                Text("Credentials stay in this iPhone’s Keychain.")
                Text(ConsentProposal.everythingSent(includesWebSearch: store.searchEnabled))
            }
        }
        .navigationTitle("Data and privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var footer: some View {
        Section {
            VStack(spacing: 5) {
                AssistantAvatarView(size: 42)
                Text("Blot").font(.headline)
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                    as? String
                {
                    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                    Text(build.map { "\(version) (\($0))" } ?? version)
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.clear)
        }
    }

    private func row(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(minHeight: 44, alignment: .leading)
    }

    private static let repository = URL(string: "https://github.com/nrempel/blot")!
}

struct AccountInitials: View {
    let name: String?

    var body: some View {
        Group {
            if let name, let first = name.split(whereSeparator: \.isWhitespace).first {
                let parts = name.split(whereSeparator: \.isWhitespace)
                let last = parts.count > 1 ? parts.last?.prefix(1) ?? "" : ""
                Text((String(first.prefix(1)) + String(last)).uppercased())
            } else {
                Image(systemName: "person.fill")
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .frame(width: 34, height: 34)
        .background(.primary.opacity(0.08), in: Circle())
        .accessibilityHidden(true)
    }
}

private struct SettingsToggleRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    @Binding var isOn: Bool
    var subtitle: String? = nil

    init(_ title: String, isOn: Binding<Bool>, subtitle: String? = nil) {
        self.title = title
        self._isOn = isOn
        self.subtitle = subtitle
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .tint(colorScheme == .dark ? Color(uiColor: .systemGray) : .primary)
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
                    SettingsToggleRow(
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
            "Stop local work and sign out? Paused tasks and earlier answers stay on this iPhone. Your OpenAI API key stays here too. To remove it, open Settings → Blot’s computer before signing out.",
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
