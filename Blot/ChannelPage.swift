import SwiftUI

struct Details: View {
    @Binding var destination: UUID?
    @Binding var enablePlan: Bool
    @Binding var historyRequest: Revisit?
    @EnvironmentObject private var sync: SyncController
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @Environment(\.dismiss) private var dismiss
    @State private var source = false
    @State private var connectGitHub = false
    @State private var signOut = false
    @State private var erasureChannel: UUID?
    @State private var clear = false
    @State private var confirmationChannel: UUID?
    @State private var rename = false
    @State private var newName = ""
    @State private var archive = false
    @State private var remove = false
    @State private var preferenceDraft = ""
    @State private var preferenceIssue: String?
    private var home: Bool { store.channel.id == store.state.channels.first?.id }

    @ViewBuilder private var channelSettings: some View {
        if !home {
            Button("Rename channel") {
                confirmationChannel = store.channel.id
                newName = store.channel.name
                rename = true
            }
            if store.channel.archived == true {
                Button("Restore to recent") {
                    store.channel.archived = false
                    store.save()
                }
            } else {
                Toggle("Pin channel", isOn: $store.channel.pinned)
                Button("Archive channel") {
                    confirmationChannel = store.channel.id
                    archive = true
                }
            }
        }
    }

    @ViewBuilder private var notifications: some View {
        Toggle(
            "Mute result updates",
            isOn: Binding<Bool>(
                get: { store.channel.muteResults == true },
                set: { store.muteResults($0) })
        )
        .accessibilityHint(
            "Turns off change alerts. Decisions and scheduled reminders still appear."
        )
        if store.channel.muteResults == true {
            Text(
                "No new result badges, summaries or alerts. Unmuting leaves change alerts off. Decisions and scheduled reminders still appear."
            ).font(.footnote).foregroundStyle(.secondary)
        }
        NavigationLink {
            ProactiveUpdatesSettings(channelID: store.channel.id)
        } label: {
            LabeledContent(
                "Alerts",
                value: (store.channel.alerts ?? .inBlotOnly).label
            )
        }
        .accessibilityIdentifier("proactive-updates-link")
    }

    /// Appears only after the first inline request has been answered.
    @ViewBuilder private var webPages: some View {
        if store.channel.webPages != nil {
            Toggle(
                "Open public web pages",
                isOn: Binding<Bool>(
                    get: { store.channel.webPages == true },
                    set: { store.allowWebPages($0) })
            )
            .accessibilityIdentifier("web-pages-toggle")
            .accessibilityHint("Lets ChatGPT ask Blot to read public pages you mention in this channel.")
            Text(
                "Read-only. No cookies, sign-in or forms. Page text goes to ChatGPT as untrusted evidence and each page appears in Review activity."
            ).font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var preferenceSettings: some View {
        let trimmed = preferenceDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let blocked = !trimmed.isEmpty && WritingPreference.action(in: trimmed) != nil
        TextField("Writing preference for this channel", text: $preferenceDraft, axis: .vertical)
            .onChange(of: preferenceDraft) { _, _ in preferenceIssue = nil }
        Text(WritingPreference.scope(store.channel.name) + " " + WritingPreference.limit)
            .font(.footnote).foregroundStyle(.secondary)
        if blocked {
            Label(WritingPreference.rejected, systemImage: "hand.raised")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if let preferenceIssue {
            Label(preferenceIssue, systemImage: "exclamationmark.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if trimmed != store.channel.preference {
            Button(trimmed.isEmpty ? "Forget preference" : "Save preference") {
                do {
                    try store.setChannelPreference(trimmed)
                    preferenceIssue = nil
                } catch { preferenceIssue = error.localizedDescription }
            }
            .disabled(blocked)
        }
        if let source = store.channel.preferenceSource {
            Button("View original correction", systemImage: "arrow.turn.up.left") {
                destination = source
                dismiss()
            }
        }
        if !store.channel.preference.isEmpty && trimmed == store.channel.preference {
            Button("Forget preference") {
                do {
                    try store.setChannelPreference("")
                    preferenceDraft = ""
                    preferenceIssue = nil
                } catch { preferenceIssue = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private var contextSettings: some View {
        Section {
            Toggle(
                "Include recent messages",
                isOn: Binding(
                    get: { store.channel.usesRecentMessages }, set: { store.setContext($0) }))
            if store.channel.usesRecentMessages && !store.channel.turns.isEmpty {
                NavigationLink("Review recent context") { ContextReview() }
            }
        } footer: {
            Text(
                "Up to six earlier requests and their completed answers can go to OpenAI. Turning this off keeps your history on this iPhone. Direct replies still use their thread, and writing preferences, enabled brief entries and attachments still apply."
            )
        }
        Section {
            Toggle(
                "Allow result selection",
                isOn: Binding(
                    get: { store.channel.sharingGrant != nil }, set: store.setSharing))
        } footer: {
            Text(
                "Other channels can find finished answers here. Sidebar search and Catch Up include them unless muted or archived. Nothing is sent until you select an answer and send a message. Turning this off blocks old selections. Prior responses remain."
            )
        }
    }

    @ViewBuilder private var history: some View {
        if let watch = store.channel.docsWatch {
            Section {
                NavigationLink {
                    DocsWatchDetails(id: watch.id, close: { dismiss() })
                } label: {
                    Label("OpenAI Docs check", systemImage: "eye")
                }
            }
        }
        if let saved = store.channel.comparisonPage {
            Section {
                NavigationLink("Saved page for comparison") {
                    SavedComparisonPage(file: saved, channel: store.channel.id, owner: store.state.owner)
                }
            }
        }
        if store.channel.savedDrafts != nil {
            Section {
                NavigationLink("Saved drafts") {
                    SavedDraftList(channel: store.channel.id, owner: store.state.owner) { dismiss() }
                }
            }
        }
        if !store.sourceTour {
            Section { NavigationLink("Routines") { ChannelRoutines() }.accessibilityIdentifier("routines") }
        }
        LivingDocumentRows()
        if !store.channel.turns.isEmpty || !store.channel.upcoming.isEmpty {
            Section {
                if !store.channel.turns.isEmpty {
                    NavigationLink("Work and results") {
                        WorkHistory(reuse: { proposal in
                            historyRequest = proposal
                            dismiss()
                        }) { id in
                            destination = id
                            dismiss()
                        }
                    }.accessibilityIdentifier("work-history")
                    if store.channel.turns.contains(where: { turn in
                        turn.workers.contains { $0.passage != nil }
                    }) {
                        NavigationLink("Channel files") {
                            ChannelFiles { dismiss() }
                        }.accessibilityIdentifier("channel-files")
                    }
                }
                if !store.tour && !store.sourceTour {
                    NavigationLink("Reminders") { ChannelReminders() }
                }
            }
        }
    }

    @ViewBuilder private var savedChecks: some View {
        if let checks = store.channel.commitChecks, !checks.isEmpty {
            NavigationLink("Saved checks") {
                List {
                    ForEach(checks) { entry in
                        SavedCheckRow(entry: entry)
                    }
                    Text(
                        "Public default branch commits only. Partial and failed checks leave the next review open."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }.navigationTitle("Saved checks").navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    @ViewBuilder private var connections: some View {
        if store.tour {
            if store.channel.commitChecks?.isEmpty == false {
                Section { savedChecks }
            }
        } else {
            Section {
                Button(
                    store.channel.repo ?? "Review public commits",
                    systemImage: "point.3.connected.trianglepath.dotted"
                ) {
                    source = true
                }.disabled(store.channel.target != nil || store.channel.parallelReview == true)
                if let repo = store.channel.repo,
                    store.channel.onReturn != nil
                        || (github.account(for: store.channel.id) == nil
                            && store.channel.nextReview(for: repo, now: .now) != nil)
                {
                    NavigationLink {
                        ReturnCheckSettings(channel: store.channel.id, repo: repo)
                    } label: {
                        LabeledContent(
                            "Check when I return",
                            value: store.channel.onReturn == nil
                                ? "Off"
                                : ((store.channel.onReturn?.pausedUntil ?? .distantPast) > Date.now
                                    ? "Paused" : "On"))
                    }
                }
                savedChecks
                if store.channel.repo != nil {
                    Button("Disconnect GitHub", role: .destructive) { store.detachSource() }
                }
            } header: {
                Text("Connections · Public GitHub")
            } footer: {
                Text(
                    "Choose public commits before sending. Disconnect removes the draft selection and stops active GitHub reviews. Existing evidence remains in history."
                )
            }
            GitHubWriteSection()
            if !store.tour && !store.sourceTour {
                Section {
                    NavigationLink("Your servers") { ConnectionList() }.accessibilityIdentifier(
                        "your-servers")
                } header: {
                    Text("Connections · Remote servers")
                } footer: {
                    Text(
                        "Sign in to a remote MCP server from this iPhone. Read-only, and off until you add one."
                    )
                }
            }
            if !store.testServerMode, let identity = store.accountStatus.identity {
                Section("ChatGPT") {
                    Text(identity)
                    if case .planOff = store.accountStatus {
                        Text("Signed in · Plan usage off").foregroundStyle(.secondary)
                        Button("Enable ChatGPT plan") {
                            enablePlan = true
                            dismiss()
                        }.disabled(store.loading)
                    } else {
                        Link("Manage usage", destination: PlanPause.usage)
                    }
                    Button("Sign out", role: .destructive) { signOut = true }.disabled(store.loading)
                }
            }
        }
    }

    private var browserWarning: String {
        guard store.channel.snapshotJob != nil, store.channel.snapshotProgress?.preview == nil else {
            return ""
        }
        return
            " The browser on your computer can still run. Stop it first or keep the job ID to check it there."
    }

    @ViewBuilder private var localStorage: some View {
        Section("On this iPhone") {
            if !store.channel.turns.isEmpty && !store.tour && !store.sourceTour {
                ShareLink(
                    "Share transcript",
                    item: store.channel.turns.map { turn in
                        turn.prompt + "\n" + turn.workers.map(\.answer).joined(separator: "\n")
                    }.joined(separator: "\n\n"))
            }
            Button("Clear channel", role: .destructive) {
                erasureChannel = store.channel.id
                clear = true
            }
            if !home {
                Button("Delete channel", role: .destructive) {
                    erasureChannel = store.channel.id
                    remove = true
                }
            }
        }
    }

    private var deletionTitle: String {
        let name = store.channel.name
        let count = store.channel.runningCount
        return
            "Delete \(name)? This stops \(count) active local tasks and erases local history, drafts, saved workers, routines, brief entries and reminders. Data already sent to other services remains.\(sync.erasureNote)\(browserWarning)"
    }

    private var clearTitle: String {
        "Stop local work and erase this channel’s messages, drafts, saved workers, routines, evidence, brief and preferences? This won’t remove data already sent to services.\(sync.erasureNote)\(browserWarning)"
    }

    private var settingsForm: some View {
        Form {
            #if DEBUG
                if store.testServerMode {
                    Section {
                        TestServerBadge()
                        Text(store.label == nil ? "Signed out" : "No ChatGPT account is used.")
                            .foregroundStyle(.secondary)
                    }
                }
            #endif
            Section("Channel") {
                channelSettings
                notifications
                webPages
                preferenceSettings
            }
            if store.channel.archived != true { DeviceDataSettings() }
            history
            contextSettings
            connections
            if !store.tour {
                MicrosoftConnection()
                GoogleConnection()
                if store.gmailConfigured { GmailConnection() }
            }
            GitHubAccountsSection(connecting: $connectGitHub)
            SyncSettingsRow()
            localStorage
        }
        .navigationTitle(store.channel.name).navigationBarTitleDisplayMode(.inline)
        .onAppear { preferenceDraft = store.channel.preference }
        .onChange(of: store.channel.preference) { _, value in
            preferenceDraft = value
            preferenceIssue = nil
        }
        .toolbar { Button("Done") { dismiss() } }
        .sheet(isPresented: $source) { SourceReview(channel: store.channel, owner: store.state.owner) }
        .sheet(isPresented: $connectGitHub) { GitHubConnect(channel: nil, reconnecting: nil) }
        .alert("Rename channel", isPresented: $rename) {
            TextField("Name", text: $newName)
            Button("Save") {
                guard confirmationChannel == store.channel.id else { return }
                store.channel.name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                store.save()
            }.disabled(!store.state.availableName(newName, excluding: store.channel.id))
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Archive this channel? Return checks and Docs watches turn off. Local work continues while Blot is open. Pending requests and upcoming follow-ups stay in Needs you. Scheduled reminders continue.",
            isPresented: $archive, titleVisibility: .visible
        ) {
            Button("Archive") {
                guard confirmationChannel == store.channel.id else { return }
                if let check = store.channel.repositoryCheck, check.active {
                    store.endRepositoryCheck(check.id)
                }
                if let check = store.channel.repositoryCheck { ReminderDelegate.clearCheck(check.id) }
                if let watch = store.channel.docsWatch {
                    do {
                        try store.changeDocsWatch(
                            .stop, channel: watch.channel, owner: store.state.owner, expected: watch)
                    } catch {
                        store.issue = error.localizedDescription
                        return
                    }
                }
                store.channel.onReturn = nil
                store.channel.archived = true
                store.channel.pinned = false
                store.open(store.state.channels[0].id)
                dismiss()
            }
        }
    }

    var body: some View {
        NavigationStack {
            settingsForm
                .confirmationDialog(
                    deletionTitle,
                    isPresented: $remove, titleVisibility: .visible
                ) {
                    Button("Delete channel", role: .destructive) {
                        if let erasureChannel, store.erase(.delete, in: erasureChannel) { dismiss() }
                    }
                }
                .confirmationDialog(
                    "Stop all local work and sign out? Paused tasks and earlier answers stay on this iPhone. Clear a channel in its settings to remove them. Your OpenAI API key stays on this iPhone. Remove it under Use a computer.",
                    isPresented: $signOut,
                    titleVisibility: .visible
                ) {
                    Button("Sign out", role: .destructive) {
                        store.disconnect()
                        dismiss()
                    }
                }
                .confirmationDialog(
                    clearTitle,
                    isPresented: $clear, titleVisibility: .visible
                ) {
                    Button("Clear channel", role: .destructive) {
                        if let erasureChannel, store.erase(.clear, in: erasureChannel) { dismiss() }
                    }
                }
        }
    }
}

private struct ContextReview: View {
    @EnvironmentObject private var store: Store
    private var window: [Turn] {
        store.channel.contextWindow().filter { $0.workers.contains(where: \.isConversationContext) }
    }

    var body: some View {
        List {
            Section {
                Text(
                    "For a new question now, Blot can include the exchanges selected below. This list changes as tasks finish. Replies use the window before their original request."
                )
                Text(
                    "Excluding an exchange keeps its transcript and explicit sharing options. Later answers may quote it."
                )
            }.font(.subheadline).foregroundStyle(.secondary)
            if window.isEmpty {
                Text("No finished answers in the last six requests.").foregroundStyle(.secondary)
            }
            ForEach(window.reversed()) { turn in
                Section {
                    Toggle(
                        isOn: Binding(
                            get: { turn.omitFromContext != true },
                            set: { store.setContext($0, for: turn.id) })
                    ) {
                        Text(turn.prompt).lineLimit(3)
                    }
                    ForEach(turn.workers.filter(\.isConversationContext)) { worker in
                        DisclosureGroup(turn.workers.count == 1 ? "Review exchange" : worker.title) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(worker.contextRequest).textSelection(.enabled)
                                Divider()
                                Text(worker.contextAnswer).textSelection(.enabled)
                                if worker.answer != worker.contextAnswer {
                                    Text("Only the first 6,000 characters are included.").font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 8)
                        }
                    }
                } header: {
                    Text(turn.date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }.navigationTitle("Recent context").navigationBarTitleDisplayMode(.inline)
    }
}

struct SavedDraftList: View {
    @EnvironmentObject private var store: Store
    let channel: UUID
    let owner: UUID?
    let close: () -> Void
    @State private var deleting: SavedDraft?
    @State private var expanded: UUID?
    @State private var issue: String?

    private var drafts: [SavedDraft] {
        guard store.state.owner == owner, channel == store.channel.id, !store.identityMismatch else {
            return []
        }
        return store.channel.savedDrafts ?? []
    }

    var body: some View {
        List {
            if drafts.isEmpty {
                ContentUnavailableView(
                    "No saved drafts", systemImage: "tray",
                    description: Text("Use + while writing to set a draft aside.")
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(drafts) { item in
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { expanded == item.id },
                                set: { expanded = $0 ? item.id : nil }
                            )
                        ) {
                            VStack(alignment: .leading, spacing: 12) {
                                if item.followUps?.changed == true {
                                    Label(
                                        "Review changed follow-ups before sending.",
                                        systemImage: "calendar.badge.exclamationmark"
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                let saving = store.draftToSave(in: channel)
                                if saving != nil || store.canRevisit {
                                    Button(
                                        saving == nil ? "Open draft" : "Set current draft aside and open",
                                        systemImage: "pencil"
                                    ) {
                                        apply(.open(item, saving: saving), opening: true)
                                    }.frame(minHeight: 44)
                                } else {
                                    Text(
                                        "Finish your reply or remove attachments and review options before opening a draft."
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                Button("Delete draft", systemImage: "trash", role: .destructive) {
                                    deleting = item
                                }.frame(minHeight: 44)
                            }
                            .buttonStyle(.borderless).padding(.vertical, 6)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.text).lineLimit(expanded == item.id ? nil : 2)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(item.saved, format: .dateTime.month().day().hour().minute())
                                    .font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text(store.channel.name)
                } footer: {
                    Text(
                        "These drafts stay on this iPhone. Opening a draft moves it back to the composer. Nothing sends automatically."
                    )
                }
            }
        }
        .navigationTitle("Saved drafts").navigationBarTitleDisplayMode(.inline)
        .alert(
            "Delete saved draft?",
            isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { item in
            Button("Delete", role: .destructive) { apply(.delete(item), opening: false) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(String(item.text.prefix(160)))
        }
        .alert(
            "Couldn’t update drafts",
            isPresented: Binding(
                get: { issue != nil }, set: { if !$0 { issue = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(issue ?? "")
        }
    }

    private func apply(_ action: Store.DraftAction, opening: Bool) {
        do {
            try store.changeDraft(action, in: channel, owner: owner)
            if opening { close() }
        } catch { issue = error.localizedDescription }
    }
}

private struct SavedComparisonPage: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let file: Passage
    let channel: UUID
    let owner: UUID?
    @State private var deleting = false
    @State private var issue: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Only used to compare copies of this address in this channel.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Forget saved copy", role: .destructive) { deleting = true }
                    .confirmationDialog(
                        "Remove this comparison copy from your iPhone?",
                        isPresented: $deleting, titleVisibility: .visible
                    ) {
                        Button("Forget saved copy", role: .destructive) {
                            do {
                                try store.forgetComparison(file, in: channel, owner: owner)
                                dismiss()
                            } catch { issue = error.localizedDescription }
                        }
                    }
                if let issue { Text(issue) }
                AttachmentContent(file: file)
            }.padding()
        }
        .navigationTitle("Saved page").navigationBarTitleDisplayMode(.inline)
    }
}
