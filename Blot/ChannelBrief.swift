import SwiftUI
import UniformTypeIdentifiers

struct ChannelFollowUpRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var store: Store
    let item: BriefItem
    let open: (UUID) -> Void
    let close: () -> Void
    let edit: (BriefItem) -> Void
    @State private var presentation: FollowUpPresentation?
    @State private var checking: BriefItem?
    @State private var busy = false
    @State private var failed = false
    private var channel: Channel { store.channel }

    private enum FollowUpPresentation: Identifiable {
        case reminder(BriefItem)
        case calendar(CalendarDraft)

        var id: UUID {
            switch self {
            case .reminder(let item): item.reminderID
            case .calendar(let draft): draft.id
            }
        }
    }

    var body: some View {
        Group {
            if item.done { entry(item) } else { followUp(item) }
        }
        .buttonStyle(.borderless)
        .id(item.id)
        .deferReminderNavigation(while: presentation != nil || checking != nil)
        .sheet(item: $presentation) { action in
            switch action {
            case .reminder(let item):
                ReminderSheet(
                    id: item.reminderID, prompt: item.text, channel: channel.name, previewOnly: store.tour,
                    initial: item.due)
            case .calendar(let draft):
                CalendarEventEditor(draft: draft) { outcome in
                    guard presentation?.id == draft.id else { return }
                    presentation = nil
                    if let outcome {
                        failed = !store.resolveCalendarDraft(
                            draft.id, item: draft.item.id, in: draft.channel, as: outcome)
                    }
                }.interactiveDismissDisabled()
            }
        }
        .alert("Finish your current draft first", isPresented: $busy) { Button("OK") {} }
        .alert("Couldn’t save the change", isPresented: $failed) { Button("OK") {} }
    }

    private func reconcile(_ item: BriefItem, as outcome: Store.CalendarOutcome) {
        checking = nil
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
                    close()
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
                            guard presentation == nil,
                                let draft = CalendarDraft(channel: channel.id, item: item),
                                store.beginCalendarDraft(draft)
                            else {
                                failed = true
                                return
                            }
                            presentation = .calendar(draft)
                        } label: {
                            Image(systemName: "calendar.badge.plus")
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Review in Calendar")
                        .accessibilityHint(
                            "Review the title, time and destination before adding an event.")
                    }
                    Button {
                        presentation = .reminder(item)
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
                edit(item)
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
                    if checking != nil {
                        Text("Check Calendar first to avoid a duplicate.").font(.footnote)
                        Button("I found it") { reconcile(item, as: .found) }
                        Button("I checked and it’s missing") { reconcile(item, as: .absent) }
                        Button("Later") { checking = nil }
                    } else {
                        Button(receipt.label, systemImage: "questionmark.circle") { checking = item }
                            .font(.subheadline).frame(minHeight: 44)
                    }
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
                    open(id)
                }.font(.caption).frame(minHeight: 44)
            }
            Menu {
                Button {
                    var updated = item
                    updated.shared.toggle()
                    failed = !store.reviseBrief(in: channel.id, replacing: item, with: updated)
                } label: {
                    Label("Use in replies", systemImage: item.shared ? "checkmark" : "bubble.left")
                }
                Button("Edit or forget follow-up", systemImage: "pencil") { edit(item) }
            } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel("Follow-up options")
        }
    }
}

struct ChannelNoteRow: View {
    @EnvironmentObject private var store: Store
    let channel: UUID
    let item: BriefItem
    var isNew = false
    let open: (UUID) -> Void
    var done: () -> Void = {}
    @State private var editing: BriefItem?
    @State private var text = ""
    @State private var excluded: [BriefExchange] = []
    @State private var forgetting = false
    @State private var failed = false

    private var role: Bool { item.kind == .remit }
    private var font: Font { role ? .inkRole : .body }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isNew || editing != nil {
                TextField(
                    role ? "What should this channel look after?" : "What should Blot remember?",
                    text: $text, axis: .vertical
                )
                .font(font).lineLimit(2...8)
                HStack {
                    Button("Cancel") {
                        editing = nil
                        excluded = []
                        failed = false
                        if isNew { done() }
                    }
                    Spacer()
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    Button("Save") {
                        var value = editing ?? item
                        value.text = trimmed
                        save(value, replacing: editing)
                    }.disabled(trimmed.isEmpty || trimmed.count > 600)
                }
                if let editing { BriefContextPicker(item: editing, excluded: $excluded) }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Button(action: edit) {
                        Text(item.text).font(font).multilineTextAlignment(.leading)
                    }.accessibilityHint("Edit")
                    Spacer()
                    Menu {
                        Button("Edit", systemImage: "pencil", action: edit)
                        Button {
                            var value = item
                            value.shared.toggle()
                            save(value, replacing: item)
                        } label: {
                            Label("Use in replies", systemImage: item.shared ? "checkmark" : "bubble.left")
                        }
                        Button("Forget", systemImage: "trash", role: .destructive) { forgetting = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel(role ? "Role options" : "Note options")
                }
            }
            Label(
                item.shared ? "Used in replies · This channel" : "Private · This channel",
                systemImage: item.shared ? "text.bubble" : "lock"
            )
            .font(.footnote).foregroundStyle(ReviewDetailStyle())
            if let source = item.source {
                Button("Original request", systemImage: "arrow.up.left") { open(source) }
                    .font(.footnote)
            } else if item.copiedBrief == true {
                Label("Copied from a brief", systemImage: "doc.on.doc")
                    .font(.footnote).foregroundStyle(ReviewDetailStyle())
            }
            if let due = item.due {
                Text(due, format: .dateTime.month().day().hour().minute())
                    .font(.footnote).foregroundStyle(ReviewDetailStyle())
            }
            if role || item.shared {
                DisclosureGroup("Details") {
                    if item.shared { Text("Included when you send a request to OpenAI in this channel.") }
                    if role { Text("A role grants no access, starts no work and schedules nothing.") }
                }
                .font(.footnote)
            }
            if failed {
                Text("Couldn’t save this change. Check the entry and the 12-entry sharing limit.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .deferReminderNavigation(while: isNew || editing != nil || forgetting)
        .confirmationDialog(
            "Forget this entry? Messages and previously shared data remain.",
            isPresented: $forgetting, titleVisibility: .visible
        ) {
            Button("Forget", role: .destructive) { save(nil, replacing: item) }
        }
    }

    private func edit() {
        editing = item
        text = item.text
    }

    private func save(_ value: BriefItem?, replacing original: BriefItem?) {
        failed = !store.reviseBrief(in: channel, replacing: original, with: value, excluding: excluded)
        if !failed {
            editing = nil
            excluded = []
            done()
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

struct ReuseBrief: View {
    @EnvironmentObject private var store: Store
    let channelID: UUID
    let owner: UUID?
    let close: () -> Void
    @State private var imported: (brief: BriefTransfer, filename: String)?
    @State private var choices = [UUID: BriefItem]()
    @State private var name = ""
    @State private var choosingFile = false
    @State private var saving = false
    @State private var file: BriefFile?
    @State private var reading: Task<Void, Never>?
    @State private var issue: String?

    private var items: [BriefItem] {
        imported?.brief.entries ?? store.channel.brief.filter(BriefTransfer.eligible)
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
                    DisclosureGroup("Details") {
                        if imported == nil {
                            Text("Follow-ups, Calendar copies and quoted answers don’t transfer.")
                        } else {
                            Text("Review each entry you copy. Other people can change files.")
                        }
                    }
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
                        Text(imported?.filename ?? store.channel.name)
                    }
                    Section {
                        Text("\(choices.count) of 12 selected · Private in the new channel")
                            .foregroundStyle(ReviewDetailStyle())
                        TextField("New channel name", text: $name).accessibilityIdentifier("brief-copy-name")
                        Button("Create channel", systemImage: "plus") {
                            do {
                                let selection = try BriefTransfer(choosing: choices, from: items)
                                guard current, store.createChannel(named: name, copying: selection)
                                else { throw Problem("Check the channel name and available storage.") }
                                close()
                            } catch { issue = error.localizedDescription }
                        }.disabled(choices.isEmpty || !store.state.availableName(name))
                        DisclosureGroup("Details") {
                            Text(
                                "Copies are independent. Turn on Use in replies to share one with OpenAI when you send."
                            )
                        }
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
                            Text("Plain-text file · Includes selected private entries")
                                .foregroundStyle(ReviewDetailStyle())
                            DisclosureGroup("Details") {
                                Text(
                                    "The JSON contains selected text and entry types. Choose a private location."
                                )
                            }
                        }
                    }
                } else {
                    Text("No entries available to copy.")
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
                        imported = (brief, url.lastPathComponent)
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
        _shared = State(initialValue: original?.shared ?? change.roles.isEmpty)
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
                    Label(
                        shared ? "Sent to OpenAI in this channel" : "Private · Not sent with requests",
                        systemImage: shared ? "text.bubble" : "lock"
                    )
                    .foregroundStyle(ReviewDetailStyle())
                    DisclosureGroup("Details") {
                        Text(
                            "A role changes how Blot answers here. It grants no access, starts no work and schedules nothing."
                        )
                    }
                } header: {
                    Text("New role")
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
