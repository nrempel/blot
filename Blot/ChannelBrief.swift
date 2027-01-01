import SwiftUI
import UniformTypeIdentifiers

struct ChannelBrief: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var destination: UUID?
    let reminderItem: UUID?
    @State private var editing: BriefItem?
    @State private var alert: BriefItem?
    @State private var calendarDraft: CalendarDraft?
    @State private var checking: BriefItem?
    @State private var busy = false
    @State private var failed = false
    @State private var query = ""
    @State private var pendingReview: BriefSharingReview?
    private var channel: Channel { store.channel }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { timeline in
                let window = FollowUpWindow(channel, at: timeline.date)
                ScrollViewReader { reader in
                    List {
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            overview(window)
                        } else {
                            let results = channel.searchBrief(query)
                            if results.isEmpty {
                                ContentUnavailableView.search(text: query)
                            }
                            ForEach(results) { item in
                                VStack(alignment: .leading) {
                                    if item.done {
                                        Text("Completed").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if item.due != nil && !item.done { followUp(item) } else { entry(item) }
                                }
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                    .onChange(of: reminderItem, initial: true) { _, id in
                        if let id { reader.scrollTo(id, anchor: .center) }
                    }
                }
            }
            .searchable(text: $query, prompt: "Find in brief")
            .navigationTitle(channel.name + (store.tour ? " · Tour" : " brief"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        sharingReview
                    } label: {
                        Label("Brief sharing", systemImage: "hand.raised")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { item in
                BriefEditor(channelID: channel.id, item: item, editing: channel.brief.contains(item))
            }
            .sheet(item: $calendarDraft) { draft in
                CalendarEventEditor(draft: draft) { outcome in
                    guard calendarDraft?.id == draft.id else { return }
                    calendarDraft = nil
                    if let outcome {
                        failed = !store.resolveCalendarDraft(
                            draft.id, item: draft.item.id, in: draft.channel, as: outcome)
                    }
                }.interactiveDismissDisabled()
            }
            .confirmationDialog(
                "Did you find the event in Calendar?",
                isPresented: Binding(get: { checking != nil }, set: { if !$0 { checking = nil } }),
                titleVisibility: .visible, presenting: checking
            ) { item in
                Button("I found it") { reconcile(item, as: .found) }
                Button("I checked and it’s missing") { reconcile(item, as: .absent) }
                Button("Later", role: .cancel) {}
            } message: { item in
                Text(
                    item.description
                        + "\nCheck Calendar first to avoid a duplicate. This only updates the brief.")
            }
            .sheet(item: $alert) { item in
                ReminderSheet(
                    id: item.reminderID, prompt: item.text, channel: channel.name, previewOnly: store.tour,
                    initial: item.due)
            }
            .alert("Finish your current draft first", isPresented: $busy) { Button("OK") {} }
            .alert("Couldn’t save the change", isPresented: $failed) { Button("OK") {} }
        }
    }

    @ViewBuilder private func overview(_ window: FollowUpWindow) -> some View {
        let focus = channel.brief.filter { $0.kind == .remit }
        Section {
            if focus.isEmpty {
                Button("What should Blot look after?", systemImage: "plus") {
                    editing = BriefItem(kind: .remit, text: "")
                }
            }
            ForEach(focus) { item in entry(item) }
        }
        if window.all.count > 1 {
            NavigationLink {
                PlanFollowUps(channelID: channel.id) { dismiss() }
            } label: {
                Label("Plan together", systemImage: "list.number")
            }
        }
        ForEach(FollowUpWindow.Period.allCases) { period in
            let items = window[period]
            if !items.isEmpty {
                Section(period.rawValue) {
                    ForEach(items) { item in followUp(item) }
                }
            }
        }
        let notes = channel.brief.filter {
            $0.kind == .decision || $0.kind == .procedure || $0.kind == .fact
        }
        if !notes.isEmpty {
            Section("Worth remembering") { ForEach(notes) { item in entry(item) } }
        }
        let finished = channel.brief.filter(\.done)
        if !finished.isEmpty {
            DisclosureGroup("Completed · " + String(finished.count)) {
                ForEach(finished) { item in entry(item) }
            }
        }
        Section {
            if !store.tour && !store.sourceTour {
                NavigationLink {
                    ReuseBrief(channelID: channel.id, owner: store.state.owner) { dismiss() }
                } label: {
                    Label("Reuse a brief", systemImage: "doc.on.doc")
                }
                NavigationLink {
                    CalendarImport(channelID: channel.id)
                } label: {
                    Label("From Calendar", systemImage: "calendar")
                }
            }
            Button("Add to brief", systemImage: "plus") {
                editing = BriefItem(kind: .fact, text: "")
            }
        } footer: {
            Text(
                "Prepare puts a question in your draft. Only entries marked for replies are included automatically when you send."
            )
        }

    }

    private var sharingReview: some View {
        let review = BriefSharingReview(channel, owner: store.state.owner)
        let dormant = review.entries.filter(\.done)
        return List {
            Section {
                if channel.sharedBrief.isEmpty {
                    Label("No brief entries included", systemImage: "lock")
                }
                ForEach(channel.sharedBrief) { item in entry(item) }
            } header: {
                Text("In replies")
            } footer: {
                Text(
                    "Blot includes these entries with ordinary messages to OpenAI in this channel. Saved specialists have separate instructions."
                )
            }
            if !dormant.isEmpty {
                Section("Only if reopened") {
                    ForEach(dormant) { item in entry(item) }
                }
            }
            if !review.entries.isEmpty {
                Section {
                    Button("Turn off for all entries", role: .destructive) { pendingReview = review }
                } footer: {
                    Text(
                        "Keeps your notes, dates and alerts. Check drafts and conversation history separately for copies."
                    )
                }
            }
        }
        .buttonStyle(.borderless)
        .navigationTitle("Brief sharing")
        .confirmationDialog(
            "Stop including this brief in replies?",
            isPresented: Binding(
                get: { pendingReview != nil }, set: { if !$0 { pendingReview = nil } }),
            titleVisibility: .visible, presenting: pendingReview
        ) { snapshot in
            Button("Turn off for all entries", role: .destructive) {
                failed = !store.stopSharingBrief(snapshot)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "This turns off Use in replies for the whole brief, including completed follow-ups. Messages already sent stay unchanged."
            )
        }
    }

    private func reconcile(_ item: BriefItem, as outcome: Store.CalendarOutcome) {
        guard let receipt = item.calendarReceipt else { return }
        failed = !store.resolveCalendarDraft(receipt.id, item: item.id, in: channel.id, as: outcome)
    }

    private func followUp(_ item: BriefItem) -> some View {
        let saving = store.draftToSave(in: channel.id)
        let actions =
            typeSize.isAccessibilitySize || saving != nil
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 6))
        return VStack(alignment: .leading, spacing: 10) {
            entry(item)
            actions {
                Button {
                    guard store.prepare(item, saving: saving) else {
                        if !store.channel.emptyComposer || store.readingFile {
                            busy = true
                        } else {
                            failed = true
                        }
                        return
                    }
                    dismiss()
                } label: {
                    Label(
                        saving == nil ? "Prepare" : "Save draft and prepare",
                        systemImage: "text.badge.plus"
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("prepare")
                HStack(spacing: 6) {
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if !store.tour && !store.sourceTour, item.calendarCopy != true,
                        item.calendarReceipt == nil, let due = item.due, due > .now
                    {
                        Button {
                            guard calendarDraft == nil,
                                let draft = CalendarDraft(channel: channel.id, item: item),
                                store.beginCalendarDraft(draft)
                            else {
                                failed = true
                                return
                            }
                            calendarDraft = draft
                        } label: {
                            Image(systemName: "calendar.badge.plus")
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Review in Calendar")
                        .accessibilityHint(
                            "Review the title, time and destination before adding an event.")
                    }
                    Button {
                        alert = item
                    } label: {
                        Image(systemName: "bell")
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Set alert")
                    Button {
                        var updated = item
                        updated.done = true
                        failed = !store.reviseBrief(
                            in: channel.id, replacing: item, with: updated)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel(item.recurrence == nil ? "Complete" : "Complete and repeat")
                }
            }.font(.subheadline.weight(.medium))
        }.padding(.vertical, 4).id(item.id)
    }

    private func entry(_ item: BriefItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                editing = item
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if let date = item.due {
                            if let end = item.calendarEnd {
                                EventTiming(start: date, end: end)
                            } else {
                                Text(
                                    date.formatted(.relative(presentation: .named)) + " · "
                                        + date.formatted(date: .abbreviated, time: .shortened))
                            }
                        } else {
                            Text(item.kind.rawValue)
                        }
                        Spacer()
                        if item.shared && !item.done && !typeSize.isAccessibilitySize {
                            Label("In replies", systemImage: "bubble.left")
                        }
                        Image(systemName: "chevron.right").font(.caption2.bold()).accessibilityHidden(true)
                    }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    if typeSize.isAccessibilitySize && item.shared && !item.done {
                        Label("In replies", systemImage: "bubble.left")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(item.text).multilineTextAlignment(.leading).fixedSize(
                        horizontal: false, vertical: true)
                }.padding(.vertical, 4).contentShape(Rectangle())
            }
            if let repeatRule = item.recurrence, let due = item.due,
                let next = repeatRule.next(after: due, now: .now)
            {
                Label(
                    repeatRule.frequency.rawValue + " · Next "
                        + next.formatted(.dateTime.weekday().month().day()),
                    systemImage: "repeat"
                )
                .font(.caption).foregroundStyle(.secondary)
                if item.alertOnRepeat == true {
                    Label("Alert on future dates", systemImage: "bell")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let receipt = item.calendarReceipt {
                if receipt.status == .unconfirmed {
                    Button(receipt.label, systemImage: "questionmark.circle") { checking = item }
                        .font(.subheadline).frame(minHeight: 44)
                } else {
                    Label(receipt.label, systemImage: "calendar.badge.checkmark")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if item.calendarCopy == true {
                Label("Calendar copy · No sync", systemImage: "calendar").font(.caption).foregroundStyle(
                    .secondary)
            }
            if item.copiedBrief == true {
                Label("Copied brief", systemImage: "doc.on.doc").font(.caption).foregroundStyle(.secondary)
            }
            if item.answerCopy == true {
                Label("From an answer", systemImage: "text.quote").font(.caption).foregroundStyle(.secondary)
            }
            if let id = item.source {
                Button("Original request", systemImage: "arrow.up.left") {
                    destination = id
                    dismiss()
                }.font(.caption).frame(minHeight: 44)
            }
        }
    }
}

private struct BriefFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(_ selection: BriefTransfer) throws { data = try selection.fileData() }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try self.init(BriefTransfer(data: bytes))
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct ReuseBrief: View {
    @EnvironmentObject private var store: Store
    let channelID: UUID
    let owner: UUID?
    let close: () -> Void
    @State private var imported: BriefTransfer?
    @State private var choices = [UUID: BriefItem]()
    @State private var name = ""
    @State private var choosingFile = false
    @State private var saving = false
    @State private var file: BriefFile?
    @State private var reading: Task<Void, Never>?
    @State private var issue: String?

    private var items: [BriefItem] {
        imported?.entries ?? store.channel.brief.filter(BriefTransfer.eligible)
    }

    private var current: Bool {
        store.channel.id == channelID && store.state.owner == owner && !store.identityMismatch
    }

    var body: some View {
        List {
            if current {
                Section {
                    if reading != nil {
                        ProgressView("Opening brief…")
                    } else if imported == nil {
                        Button("Open from Files", systemImage: "folder") { choosingFile = true }
                    } else {
                        Button("Back to this channel’s brief", systemImage: "arrow.uturn.backward") {
                            imported = nil
                            choices = [:]
                        }
                    }
                } footer: {
                    Text(
                        imported == nil
                            ? "Choose a Blot brief or reuse entries below. Follow-ups, Calendar copies and quoted answers stay behind."
                            : "Check every entry before copying. Files can be changed by other people.")
                }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { item in
                            let selected = choices[item.id] == item
                            Button {
                                choices[item.id] = selected ? nil : item
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.kind.rawValue).font(.caption.weight(.medium))
                                            .foregroundStyle(.secondary)
                                        Text(verbatim: item.text).fixedSize(horizontal: false, vertical: true)
                                    }
                                }.multilineTextAlignment(.leading).padding(.vertical, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!selected && choices.count >= 12)
                            .accessibilityValue(selected ? "Selected" : "Not selected")
                        }
                    } header: {
                        Text(imported == nil ? store.channel.name : "From Files")
                    } footer: {
                        Text(
                            "Choose up to 12 entries. Copies are independent and private until you turn on Use in replies."
                        )
                    }
                    Section {
                        TextField("New channel name", text: $name).accessibilityIdentifier("brief-copy-name")
                        Button("Create channel", systemImage: "plus") {
                            do {
                                let selection = try BriefTransfer(choosing: choices, from: items)
                                guard current, store.createChannel(named: name, copying: selection)
                                else { throw Problem("Check the channel name and available storage.") }
                                close()
                            } catch { issue = error.localizedDescription }
                        }.disabled(choices.isEmpty || !store.state.availableName(name))
                    }
                    if imported == nil {
                        Section {
                            Button("Save selection to Files", systemImage: "square.and.arrow.down") {
                                do {
                                    guard current else { throw Problem.invalid }
                                    file = try BriefFile(BriefTransfer(choosing: choices, from: items))
                                    saving = true
                                } catch { issue = error.localizedDescription }
                            }.disabled(choices.isEmpty)
                        } footer: {
                            Text(
                                "The JSON file contains the selected text and entry types in plain text, including private entries you choose. Pick a private location."
                            )
                        }
                    }
                }
            } else {
                Text("Reopen the brief in its original channel.")
            }
        }
        .navigationTitle("Reuse a brief").navigationBarTitleDisplayMode(.inline)
        .disabled(reading != nil)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { issue = "Couldn’t open the file." }
            case .success(let url):
                reading = Task { @MainActor in
                    defer { reading = nil }
                    do {
                        let brief = try await BriefTransfer.read(url)
                        guard !Task.isCancelled, current else { return }
                        choices = [:]
                        imported = brief
                    } catch {
                        if !Task.isCancelled {
                            issue = (error as? Problem)?.message ?? "Couldn’t read that brief."
                        }
                    }
                }
            }
        }
        .fileExporter(isPresented: $saving, document: file, contentType: .json, defaultFilename: "Blot brief")
        { result in
            file = nil
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                issue = "Couldn’t save the file."
            }
        }
        .alert(
            "Brief unchanged", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(issue ?? "")
        }
        .onDisappear { reading?.cancel() }
    }
}

struct RoleChangeSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let change: RoleChange
    let useChat: () -> Void
    @State private var target: UUID?
    @State private var text: String
    @State private var shared: Bool
    @State private var excluded: [BriefExchange] = []
    @State private var issue: String?

    init(change: RoleChange, useChat: @escaping () -> Void) {
        self.change = change
        self.useChat = useChat
        let original = change.roles.count == 1 ? change.roles.first : nil
        _target = State(initialValue: original?.id)
        _shared = State(initialValue: original?.shared == true)
        _text = State(initialValue: change.text)
    }

    var body: some View {
        NavigationStack {
            Form {
                if change.roles.count == 1, let current = change.roles.first {
                    Section("Current role") {
                        Text(verbatim: current.text)
                        Label(
                            current.shared ? "Used in replies" : "Private",
                            systemImage: current.shared ? "text.bubble" : "lock"
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                } else if !change.roles.isEmpty {
                    Section {
                        ForEach(change.roles) { role in
                            Button {
                                if target != role.id {
                                    excluded = []
                                    target = role.id
                                    shared = role.shared
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(verbatim: role.text)
                                        Text(role.shared ? "Used in replies" : "Private")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if target == role.id {
                                        Image(systemName: "checkmark").accessibilityHidden(true)
                                    }
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.foregroundStyle(.primary)
                                .accessibilityAddTraits(target == role.id ? .isSelected : [])
                        }
                    } header: {
                        Text("Choose one responsibility to replace")
                    }
                }
                Section {
                    TextField("What should Blot look after?", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                    if text.count > 600 { Text("Use up to 600 characters.").font(.footnote) }
                    Toggle("Use in replies", isOn: $shared)
                        .disabled(!change.roles.isEmpty && target == nil)
                } header: {
                    Text("New role")
                } footer: {
                    Text(
                        shared
                            ? "Blot will include this role in ordinary requests to OpenAI here. Saving grants no access and starts no work."
                            : "This role stays on your iPhone. Turn on Use in replies to have Blot follow it in this channel."
                    )
                }
                if let original = change.roles.first(where: { $0.id == target }) {
                    BriefContextPicker(item: original, excluded: $excluded)
                }
                if let issue { Text(issue).foregroundStyle(.secondary) }
                Button("Use chat instead") {
                    useChat()
                    dismiss()
                }
            }
            .navigationTitle(change.channel).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(change.roles.isEmpty ? "Save" : "Replace") {
                        do {
                            try store.applyRole(
                                change, replacing: target, text: text, shared: shared, excluding: excluded)
                            dismiss()
                        } catch {
                            issue = error.localizedDescription
                        }
                    }.disabled(
                        (!change.roles.isEmpty && target == nil) || text.count > 600
                            || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
