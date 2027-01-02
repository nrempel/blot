import SwiftUI

struct ChannelPage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var returningToConversation = false
    @State private var composerNotice: String?
    @EnvironmentObject private var sync: SyncController
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    let reminderItem: UUID?
    let close: () -> Void
    let open: (UUID) -> Void
    let reuse: (Revisit) -> Void
    let editFollowUp: (BriefItem) -> Void
    let reviewSource: () -> Void
    @State private var newEntry: BriefItem?
    @State private var addingPreference = false
    @State private var reference: ReferencePage?
    @State private var options = false
    @State private var pickingIcon = false
    @State private var confirmation: ChannelAction?
    @State private var rename = false
    @State private var newName = ""
    @State private var issue: String?

    private enum ChannelAction: String {
        case archive = "Archive channel"
        case clear = "Clear channel"
        case delete = "Delete channel"
    }

    private enum ReferencePage: Hashable {
        case calendar, reuseBrief
    }

    private enum RoutineRow: Identifiable {
        case followUp(BriefItem)
        case docs(DocsWatch)
        case returnCheck(String, ReturnCheck?)

        var id: String {
            switch self {
            case .followUp(let item): "follow-up-" + item.id.uuidString
            case .docs(let watch): "docs-" + watch.id.uuidString
            case .returnCheck: "return-check"
            }
        }

        var next: Date {
            switch self {
            case .followUp(let item): item.due ?? .distantFuture
            case .docs(let watch): watch.pending == nil ? watch.next : .distantFuture
            case .returnCheck(_, let check): check?.next ?? .distantFuture
            }
        }
    }

    private var channel: Channel { store.channel }
    private var home: Bool { channel.id == store.state.channels.first?.id }

    var body: some View {
        let entries = ChannelPageEntries(channel)
        ScrollViewReader { reader in
            List {
                #if DEBUG
                    if store.testServerMode {
                        Section {
                            TestServerBadge()
                            Text(store.label == nil ? "Signed out" : "No ChatGPT account is used.")
                                .foregroundStyle(.secondary)
                        }
                    }
                #endif
                if !home { channelIcon }
                role(entries.roles)
                lookingAfter(entries)
                #if DEBUG
                    if store.personalTour { RoutineReceiptsSection(channel: channel.id) }
                #endif
                remembers(entries.notes)
                canUse
                LivingDocumentRows()
                ChannelResultRows(latestOnly: true, reuse: reuse, open: open, close: close)
                HandoffEntry(done: close)
                Section {
                    DisclosureGroup("Channel options", isExpanded: $options) { channelOptions }
                }
                if let issue { Text(issue).font(.footnote).foregroundStyle(.secondary) }
            }
            .onChange(of: reminderItem, initial: true) { _, id in
                if let id { reader.scrollTo(id, anchor: .center) }
            }
        }
        .navigationTitle(channel.name).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Popping both pages at once can reveal the sidebar in a compact split view.
            if returningToConversation { dismiss() }
        }
        .onDisappear {
            // Presenting the draft notice during the pop can strand the user on this page.
            if let composerNotice, store.issue == nil { store.issue = composerNotice }
        }
        .toolbar {
            Menu("Add to channel", systemImage: "plus") {
                if entries.roles.isEmpty {
                    Button("About this channel") {
                        newEntry = BriefItem(kind: .remit, text: "", shared: true)
                    }
                }
                Button("Add note") { newEntry = BriefItem(kind: .fact, text: "") }
                if channel.preference.isEmpty {
                    Button("Add writing preference") { addingPreference = true }
                }
                if !store.tour && !store.sourceTour {
                    Button("From Calendar") { reference = .calendar }
                    Button("Reuse a brief") { reference = .reuseBrief }
                }
            }
        }
        .navigationDestination(item: $reference) { page in
            switch page {
            case .calendar: CalendarImport(channelID: channel.id)
            case .reuseBrief:
                ReuseBrief(channelID: channel.id, owner: store.state.owner, close: close)
                    .deferReminderNavigation(while: true)
            }
        }
        .deferReminderNavigation(
            while: reference == .reuseBrief || newEntry != nil || rename || confirmation != nil
        )
    }

    private var channelIcon: some View {
        let symbol =
            ChannelPresets.validatedIcon(channel.icon) ?? ChannelPresets.derive(from: channel.name).icon
        return Section {
            Button {
                pickingIcon.toggle()
            } label: {
                HStack(spacing: 12) {
                    ChannelSymbol(symbol: symbol, size: 44)
                    Text("Change icon").multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: pickingIcon ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold)).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(ChannelIconPicker.name(for: symbol))
            .accessibilityIdentifier("edit-channel-icon")
            if pickingIcon {
                ChannelIconPicker(selected: symbol) { icon in
                    if store.setChannelIcon(icon, in: channel.id) {
                        pickingIcon = false
                    } else {
                        issue = "Couldn’t change the icon. Try again."
                    }
                }
            }
        }
    }

    @ViewBuilder private func role(_ items: [BriefItem]) -> some View {
        if !items.isEmpty || newEntry?.kind == .remit {
            Section("About this channel") {
                ForEach(items) { item in
                    ChannelNoteRow(channel: channel.id, item: item, open: open)
                }
                if let newEntry, newEntry.kind == .remit { entryEditor(newEntry) }
            }
        }
        if items.isEmpty, newEntry?.kind != .remit, channel.turns.isEmpty {
            Button {
                newEntry = BriefItem(kind: .remit, text: "", shared: true)
            } label: {
                Label("Add a purpose", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("describe-channel")
        }
    }

    private func entryEditor(_ item: BriefItem) -> some View {
        ChannelNoteRow(channel: channel.id, item: item, isNew: true, open: open) { newEntry = nil }
            .id(item.id)
    }

    @ViewBuilder private func lookingAfter(_ entries: ChannelPageEntries) -> some View {
        let rows = routines(entries.followUps)
        if !rows.isEmpty || !entries.completed.isEmpty || !store.sourceTour {
            Section("Coming up") {
                ForEach(rows) { row in
                    switch row {
                    case .followUp(let item):
                        ChannelFollowUpRow(item: item, open: open, close: close, edit: editFollowUp)
                            .id(item.id)
                    case .docs(let watch):
                        NavigationLink {
                            DocsWatchDetails(id: watch.id, close: close)
                        } label: {
                            routineLabel(
                                "OpenAI Docs check", next: row.next, last: watch.attempted,
                                receipt: watch.notice
                                    ?? (watch.outcome == .matched ? "Text matches" : "Saved for comparison"))
                        }
                    case .returnCheck(let repo, let check):
                        NavigationLink {
                            ReturnCheckSettings(channel: channel.id, repo: repo)
                        } label: {
                            routineLabel(
                                "Check when I return", next: row.next, last: check?.attempted,
                                receipt: check == nil
                                    ? "Off"
                                    : channel.commitChecks?.first(where: { $0.repo == repo })?.result.record)
                        }
                    }
                }
                if !entries.completed.isEmpty {
                    DisclosureGroup("Completed · " + String(entries.completed.count)) {
                        ForEach(entries.completed) { item in
                            ChannelFollowUpRow(item: item, open: open, close: close, edit: editFollowUp)
                        }
                    }
                }
                if entries.followUps.count > 1 {
                    NavigationLink {
                        PlanFollowUps(channelID: channel.id, closeBrief: close)
                    } label: {
                        Label("Plan together", systemImage: "list.number")
                    }
                }
                if !store.tour && !store.sourceTour {
                    NavigationLink("Reminders") { ChannelReminders { returningToConversation = true } }
                }
                if !store.sourceTour {
                    NavigationLink("Saved requests") {
                        ChannelRoutines {
                            composerNotice = store.issue
                            store.issue = nil
                            returningToConversation = true
                        }
                    }.accessibilityIdentifier("routines")
                }
            }
        }
    }

    private func routines(_ followUps: [BriefItem]) -> [RoutineRow] {
        var rows = followUps.map(RoutineRow.followUp)
        if let watch = channel.docsWatch { rows.append(.docs(watch)) }
        if let repo = channel.repo,
            channel.onReturn != nil
                || (github.account(for: channel.id) == nil && channel.nextReview(for: repo, now: .now) != nil)
        {
            rows.append(.returnCheck(repo, channel.onReturn))
        }
        return rows.sorted { lhs, rhs in
            if lhs.next != rhs.next { return lhs.next < rhs.next }
            return lhs.id < rhs.id
        }
    }

    private func routineLabel(_ title: String, next: Date, last: Date?, receipt: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            if next != .distantFuture {
                Text("Next eligible: " + next.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let receipt { Text(receipt).font(.footnote).foregroundStyle(.secondary) }
            if let last {
                Text("Last recorded: " + last.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func remembers(_ notes: [BriefItem]) -> some View {
        if !notes.isEmpty || !channel.preference.isEmpty || newEntry?.kind == .fact || addingPreference {
            Section("Remembers") {
                ForEach(notes) { item in
                    ChannelNoteRow(channel: channel.id, item: item, open: open)
                }
                if let newEntry, newEntry.kind == .fact { entryEditor(newEntry) }
                if !channel.preference.isEmpty || addingPreference {
                    WritingPreferenceRow(open: open, adding: $addingPreference)
                }
            }
        }
    }

    @ViewBuilder private var canUse: some View {
        let deviceGrant = channel.connectionsDisabled == true ? nil : store.state.deviceData
        if channel.repo != nil || github.account(for: channel.id) != nil
            || deviceGrant != nil || channel.webPages != nil || !channel.files.isEmpty
        {
            Section("Can use") {
                if let repo = channel.repo {
                    Button(repo, systemImage: "point.3.connected.trianglepath.dotted", action: reviewSource)
                        .disabled(channel.target != nil || channel.parallelReview == true)
                }
                if let account = github.account(for: channel.id) {
                    Label("GitHub · @" + account.login, systemImage: "person.crop.circle")
                }
                if deviceGrant != nil {
                    Label("Calendar and Reminders", systemImage: "calendar")
                }
                if channel.webPages != nil {
                    Button(channel.webPages == true ? "Turn off public web pages" : "Allow public web pages")
                    {
                        store.allowWebPages(channel.webPages != true)
                    }.accessibilityIdentifier("web-pages-toggle")
                    Text(
                        "Read-only. No cookies, sign-in or forms. Page text goes to OpenAI as evidence."
                    ).font(.footnote).foregroundStyle(.secondary)
                }
                if !channel.files.isEmpty {
                    NavigationLink {
                        WorkHistory(reuse: reuse, open: open, close: close)
                    } label: {
                        Label("Find files in results", systemImage: "doc")
                    }
                }
            }
        }
    }

    @ViewBuilder private var channelOptions: some View {
        NavigationLink {
            ProactiveUpdatesSettings(channelID: channel.id)
        } label: {
            LabeledContent(
                "Alerts",
                value: store.channelAlerts(for: channel.id).label(muted: channel.muteResults == true))
        }
        .accessibilityIdentifier("proactive-updates-link")
        if !store.tour || github.fictional || store.deviceTour {
            NavigationLink("Connections") { ConnectionDirectory() }
                .accessibilityIdentifier("channel-connections")
        }
        if !store.tour && channel.archived != true {
            let disabled = channel.connectionsDisabled == true
            Button(disabled ? "Allow connections here" : "Pause connections here") {
                if !store.setConnectionsDisabled(!disabled, in: channel.id) {
                    issue = "Couldn’t save this channel’s connection choice."
                }
            }
            .accessibilityIdentifier("channel-connections-pause")
        }
        NavigationLink("Memory") {
            List { memory }.navigationTitle("Memory").navigationBarTitleDisplayMode(.inline)
        }
        NavigationLink("Manage") { manage }
    }

    @ViewBuilder private var memory: some View {
        Section {
            Toggle(
                "Use recent messages",
                isOn: Binding(
                    get: { channel.usesRecentMessages }, set: { store.setContext($0) })
            )
            if channel.usesRecentMessages && !channel.turns.isEmpty {
                NavigationLink("Review recent context") { ContextReview() }
            }
        } footer: {
            Text(
                "Up to six earlier requests and their answers can go to OpenAI, including what Blot has written so far."
            )
        }
        Section {
            Toggle(
                "Share answers with other channels",
                isOn: Binding(
                    get: { channel.sharingGrant != nil }, set: store.setSharing)
            )
        } footer: {
            Text("Nothing is sent until you select an answer and send a message.")
        }
    }

    private var manage: some View {
        List {
            if !home {
                Button("Rename channel") {
                    newName = channel.name
                    rename = true
                }
                if channel.archived == true {
                    Button("Restore to recent") {
                        store.channel.archived = false
                        store.save()
                    }
                } else {
                    Button(channel.pinned ? "Unpin channel" : "Pin channel") {
                        store.channel.pinned.toggle()
                        store.save()
                    }
                    Button("Archive channel") { confirmation = .archive }
                }
            }
            if !channel.turns.isEmpty && !store.tour && !store.sourceTour {
                ShareLink(
                    "Share transcript",
                    item: channel.turns.map { turn in
                        turn.prompt + "\n" + turn.workers.map(\.answer).joined(separator: "\n")
                    }.joined(separator: "\n\n"))
            }
            Button("Clear channel", role: .destructive) { confirmation = .clear }
            if !home { Button("Delete channel", role: .destructive) { confirmation = .delete } }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("Manage").navigationBarTitleDisplayMode(.inline)
        .alert("Rename channel", isPresented: $rename) {
            TextField("Name", text: $newName)
            Button("Save") {
                store.channel.name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                store.save()
            }.disabled(!store.state.availableName(newName, excluding: channel.id))
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            confirmation?.rawValue ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible, presenting: confirmation
        ) { action in
            Button(action.rawValue, role: .destructive) { perform(action) }
        } message: { action in
            Text(confirmationMessage(action))
        }
    }

    private func perform(_ action: ChannelAction) {
        switch action {
        case .archive:
            if let check = channel.repositoryCheck {
                if check.active { store.endRepositoryCheck(check.id) }
                ReminderDelegate.clearCheck(check.id)
            }
            if let watch = channel.docsWatch {
                do {
                    try store.changeDocsWatch(
                        .stop, channel: watch.channel, owner: store.state.owner, expected: watch)
                } catch {
                    issue = error.localizedDescription
                    return
                }
            }
            store.channel.onReturn = nil
            store.channel.archived = true
            store.channel.pinned = false
            store.open(store.state.channels[0].id)
            close()
        case .clear, .delete:
            if store.erase(action == .clear ? .clear : .delete, in: channel.id) { close() }
        }
    }

    private func confirmationMessage(_ action: ChannelAction) -> String {
        if action == .archive {
            return
                "This channel moves to Archive in the sidebar. Reminders keep working. You can bring it back any time."
        }
        let browserWarning =
            channel.snapshotJob != nil && channel.snapshotProgress?.preview == nil
            ? " The browser on your computer can still run. Stop it first or keep the job ID." : ""
        return
            "Stop local work and erase this channel’s messages, drafts, saved workers, saved requests, evidence, notes and preferences? Data already sent to other services remains."
            + sync.erasureNote + browserWarning
    }
}

private struct WritingPreferenceRow: View {
    @EnvironmentObject private var store: Store
    let open: (UUID) -> Void
    @Binding var adding: Bool
    @State private var draft: String?
    @State private var issue: String?
    @State private var forgetting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Writing preference").font(.footnote).foregroundStyle(.secondary)
            if draft != nil || adding {
                TextField(
                    "Writing preference for this channel",
                    text: Binding(get: { draft ?? "" }, set: { draft = $0 }), axis: .vertical)
                Text(WritingPreference.scope(store.channel.name) + " " + WritingPreference.limit)
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("Cancel") {
                        adding = false
                        draft = nil
                        issue = nil
                    }
                    Spacer()
                    Button("Save") { save(draft ?? "") }
                        .disabled((draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else if forgetting {
                Text("Forget this writing preference?")
                HStack {
                    Button("Cancel") { forgetting = false }
                    Spacer()
                    Button("Forget", role: .destructive) { save("") }
                }
            } else {
                HStack {
                    Text(store.channel.preference)
                    Spacer()
                    Menu {
                        Button("Edit", systemImage: "pencil") { draft = store.channel.preference }
                        Button("Forget", systemImage: "trash", role: .destructive) { forgetting = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel("Writing preference options")
                }
            }
            if let source = store.channel.preferenceSource {
                Button("View original correction", systemImage: "arrow.turn.up.left") { open(source) }
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.secondary) }
        }
        .buttonStyle(.borderless)
        .deferReminderNavigation(while: adding || draft != nil || forgetting)
    }

    private func save(_ value: String) {
        do {
            try store.setChannelPreference(value)
            adding = false
            draft = nil
            issue = nil
            forgetting = false
        } catch { issue = error.localizedDescription }
    }
}

private struct ContextReview: View {
    @EnvironmentObject private var store: Store
    private var window: [Turn] {
        store.channel.contextWindow().filter {
            !store.channel.contextWorkers(in: $0, includeWriting: true).isEmpty
        }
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
                Text("No available exchanges in the last six requests.").foregroundStyle(.secondary)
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
                    ForEach(store.channel.contextWorkers(in: turn, includeWriting: true)) { worker in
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

struct SavedDraftReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let item: SavedDraft
    let channel: UUID
    let owner: UUID?
    let close: () -> Void
    @State private var deleting = false
    @State private var issue: String?

    private var available: Bool {
        store.state.owner == owner && channel == store.channel.id && !store.identityMismatch
            && store.channel.savedDrafts?.contains(item) == true
    }

    var body: some View {
        List {
            if available {
                Section {
                    Text(item.text).textSelection(.enabled)
                    if item.followUps?.changed == true {
                        Label(
                            "Review changed follow-ups before sending.",
                            systemImage: "calendar.badge.exclamationmark"
                        )
                        .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Opening moves this draft to the composer. Nothing sends automatically.")
                }
                let saving = store.draftToSave(in: channel)
                if saving != nil || store.canRevisit {
                    Button(
                        saving == nil ? "Open draft" : "Set current draft aside and open",
                        systemImage: "pencil"
                    ) {
                        if apply(.open(item, saving: saving)) { close() }
                    }
                } else {
                    Text("Finish your reply or remove attachments and review options before opening a draft.")
                        .foregroundStyle(.secondary)
                }
                Button("Delete draft", systemImage: "trash", role: .destructive) { deleting = true }
            } else {
                ContentUnavailableView("Draft unavailable", systemImage: "tray")
            }
            if let issue { Text(issue).foregroundStyle(.secondary) }
        }
        .navigationTitle("Saved draft").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete saved draft?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                if apply(.delete(item)) { dismiss() }
            }
        }
    }

    private func apply(_ action: Store.DraftAction) -> Bool {
        do {
            try store.changeDraft(action, in: channel, owner: owner)
            return true
        } catch {
            issue = error.localizedDescription
            return false
        }
    }
}

struct SavedComparisonPage: View {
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
