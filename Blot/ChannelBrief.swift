import SwiftUI
import UniformTypeIdentifiers

private struct BriefContextPicker: View {
    @EnvironmentObject private var store: Store
    let item: BriefItem
    @Binding var excluded: [BriefExchange]
    @State private var expanded = false

    var body: some View {
        let recent = store.channel.briefExchanges(for: item, owner: store.state.owner)
        let stale = !excluded.allSatisfy(recent.contains)
        if !recent.isEmpty || stale {
            Section {
                DisclosureGroup(isExpanded: $expanded) {
                    ForEach(recent) { exchange in
                        Toggle(
                            isOn: Binding(
                                get: { excluded.contains(exchange) },
                                set: { enabled in
                                    excluded.removeAll { $0.id == exchange.id }
                                    if enabled { excluded.append(exchange) }
                                }
                            )
                        ) {
                            VStack(alignment: .leading, spacing: 4) {
                                if let hint = exchange.hint {
                                    Text(hint).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                }
                                Text(verbatim: exchange.prompt).lineLimit(3)
                            }
                        }
                        .accessibilityLabel("Exclude " + exchange.prompt)
                        .accessibilityHint("Turn on to leave this whole request out of recent context.")
                        DisclosureGroup("Review messages") {
                            ForEach(exchange.replies) { reply in
                                Text(verbatim: reply.request).font(.subheadline.weight(.medium))
                                Text(verbatim: reply.answer).font(.subheadline).textSelection(.enabled)
                            }
                        }.font(.footnote)
                    }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Exclude from recent context")
                            if !excluded.isEmpty {
                                Text("\(excluded.count) selected").font(.caption).foregroundStyle(.secondary)
                            } else if recent.contains(where: { $0.hint != nil }) {
                                Text("Review related messages").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "text.bubble")
                    }
                }
                .accessibilityIdentifier("brief-context")
                if stale {
                    Text("A selected exchange changed. Review the list again before saving.")
                    Button("Clear changed selections") { excluded.removeAll { !recent.contains($0) } }
                }
            } footer: {
                if expanded || !excluded.isEmpty {
                    Text(
                        "Saving or forgetting the entry excludes each selected request and all its answers from recent context. The messages stay here. Direct replies can still use them."
                    )
                }
            }
            .privacySensitive()
        }
    }
}

struct BriefEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channelID: UUID
    let original: BriefItem?
    let draft: String?
    let answer: AnswerCapture?
    @State private var item: BriefItem
    @State private var date: Date
    @State private var frequency: FollowUpRecurrence.Frequency?
    @State private var failed = false
    @State private var forgetting = false
    @State private var excluded: [BriefExchange] = []
    @State private var alertAtDue = false
    @State private var alertOnRepeat: Bool
    @State private var scheduling = false
    @State private var alertFailure: String?

    private var canOfferAlert: Bool {
        original == nil && item.kind == .commitment && !item.done && !store.tour && !store.sourceTour
    }

    private var alertIsLate: Bool {
        canOfferAlert && alertAtDue
            && Calendar.current.compare(date, to: .now, toGranularity: .minute) != .orderedDescending
    }

    init(
        channelID: UUID, item: BriefItem, editing: Bool = false, draft: String? = nil,
        answer: AnswerCapture? = nil
    ) {
        self.channelID = channelID
        original = editing ? item : nil
        self.draft = draft
        self.answer = answer
        _item = State(initialValue: item)
        _frequency = State(initialValue: item.recurrence?.frequency)
        _alertOnRepeat = State(initialValue: item.alertOnRepeat == true)
        let dates = item.answerCopy == true ? [] : BriefItem.dates(in: item.text)
        let detected = dates.count == 1 ? dates.first : nil
        _date = State(initialValue: item.due ?? detected ?? Date.now.addingTimeInterval(86400))
    }

    private var recurrence: FollowUpRecurrence? {
        guard item.kind == .commitment, item.calendarCopy != true, let frequency else { return nil }
        if date == original?.due, let existing = original?.recurrence, frequency == existing.frequency {
            return existing
        }
        return FollowUpRecurrence(frequency, starting: date)
    }

    @ViewBuilder private var repeatSettings: some View {
        if item.kind == .commitment, item.calendarCopy != true, original?.done != true {
            Section {
                Picker("Repeat", selection: $frequency) {
                    Text("Never").tag(nil as FollowUpRecurrence.Frequency?)
                    ForEach(FollowUpRecurrence.Frequency.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(Optional(choice))
                    }
                }
                if let recurrence, let zone = recurrence.zone,
                    let next = recurrence.next(after: date, now: .now)
                {
                    if !store.tour && !store.sourceTour {
                        Toggle("Alert on future dates", isOn: $alertOnRepeat)
                            .accessibilityIdentifier("alert-on-repeat")
                    }
                    LabeledContent("After completion") {
                        Text(
                            next.formatted(
                                Date.FormatStyle(timeZone: zone).month().day().hour().minute().timeZone()))
                    }
                }
            } footer: {
                if frequency != nil {
                    Text(
                        alertOnRepeat
                            ? "Each time you complete this, Blot asks iOS for one alert at the next due time. This leaves the current alert unchanged. No task runs."
                            : "Complete this to add the next future date. Alerts and Calendar events don’t carry over. Blot won’t run a task."
                    )
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Keep as", selection: $item.kind) {
                        ForEach(
                            BriefItem.Kind.allCases.filter { item.answerCopy != true || $0 != .remit },
                            id: \.self
                        ) { kind in Text(kind.rawValue).tag(kind) }
                    }
                    TextField(
                        item.kind == .remit ? "What should Blot look after?" : "What matters?",
                        text: $item.text, axis: .vertical
                    )
                    .lineLimit(3...10).accessibilityIdentifier("brief-text")
                    if item.text.count > 600 { Text("Use up to 600 characters.").font(.caption) }
                    if item.kind == .commitment {
                        DatePicker("Due", selection: $date)
                        if let end = item.calendarEnd {
                            if date == item.due {
                                LabeledContent("Ends") {
                                    Text(end, format: .dateTime.month().day().hour().minute().timeZone())
                                }
                            } else {
                                Text(
                                    "Changing the start removes the copied end time. Calendar stays unchanged."
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Toggle("Completed", isOn: $item.done)
                        if canOfferAlert {
                            Toggle("Alert me when due", isOn: $alertAtDue)
                                .accessibilityIdentifier("alert-at-due")
                        }
                    }
                } footer: {
                    if item.kind == .remit {
                        Text(
                            "Describe the role in your own words. What matters, what should Blot watch for, and when should it ask you?"
                        )
                    } else if item.kind == .commitment {
                        if alertIsLate {
                            Text("Choose a future minute or turn off the alert.")
                        } else if canOfferAlert && alertAtDue {
                            Text(
                                "One alert on this iPhone. The notification says “Open Blot to revisit a request.” Blot saves the follow-up even if notifications are off."
                            )
                        } else {
                            Text(
                                "Blot highlights this a day ahead. Changing the date or completing this removes its alert."
                            )
                        }
                    }
                }
                repeatSettings
                if item.copiedBrief == true {
                    Label(
                        "Copied brief · Check the text before using it in replies.", systemImage: "doc.on.doc"
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                if item.answerCopy == true {
                    Label(
                        "From an answer · Check the wording and any dates before saving.",
                        systemImage: "text.quote"
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Use in replies", isOn: $item.shared)
                } footer: {
                    if item.shared && recurrence != nil {
                        Text(
                            "OpenAI receives the current follow-up with messages here. This includes future occurrences until you switch off Use in replies or stop repeating and complete it."
                        )
                    } else {
                        Text(
                            item.shared
                                ? "OpenAI receives this with requests in this channel until you turn it off, complete it or forget it. Up to 12 active items."
                                : (item.kind == .remit
                                    ? "Turn on Use in replies for Blot to take this role when you send a message. Otherwise this is a private note."
                                    : "This entry stays on this iPhone. Earlier messages have separate history settings.")
                        )
                    }
                }
                if let original {
                    BriefContextPicker(item: original, excluded: $excluded)
                }
                if item.calendarReceipt != nil {
                    Text("Editing or forgetting this entry won’t change events in Calendar.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if original != nil {
                    Button("Forget", role: .destructive) { forgetting = true }
                }
            }
            .disabled(scheduling || alertFailure != nil)
            .interactiveDismissDisabled(scheduling)
            .navigationTitle(store.channel.name + " brief").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(scheduling)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = item
                        saved.text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        saved.due = item.kind == .commitment ? date : nil
                        saved.done = saved.due != nil && item.done
                        saved.recurrence = recurrence
                        saved.alertOnRepeat = recurrence != nil && alertOnRepeat ? true : nil
                        commit(saved)
                    }.disabled(
                        scheduling || alertFailure != nil || alertIsLate
                            || item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || item.text.count > 600)
                }
            }
            .confirmationDialog(
                excluded.isEmpty
                    ? "Forget this entry and remove its alerts? Messages and previously shared data remain."
                    : "Forget this entry, remove its alerts and exclude the selected exchanges from recent context? Messages stay in the channel.",
                isPresented: $forgetting, titleVisibility: .visible
            ) {
                Button("Forget", role: .destructive) { commit(nil) }
            }
            .alert(
                "Follow-up saved without an alert",
                isPresented: Binding(
                    get: { alertFailure != nil }, set: { if !$0 { alertFailure = nil } }
                )
            ) {
                Button("OK") { dismiss() }
            } message: {
                Text(alertFailure ?? "")
            }
            .alert("Couldn’t update the brief", isPresented: $failed) {
                Button("OK") {}
            } message: {
                Text(
                    "Check the original entry and available storage. Up to 12 entries can be used in replies."
                )
            }
        }
    }

    private func commit(_ value: BriefItem?) {
        guard
            store.reviseBrief(
                in: channelID, replacing: original, with: value, consuming: draft, answer: answer,
                excluding: excluded)
        else {
            failed = true
            return
        }
        guard canOfferAlert, alertAtDue, let value else {
            dismiss()
            return
        }
        scheduling = true
        let owner = store.state.owner
        Task {
            defer { scheduling = false }
            do {
                try await store.scheduleDueAlert(
                    value, in: channelID, owner: owner,
                    authorize: store.authorizeDueAlert,
                    add: store.addDueAlert, clear: store.clearDueAlert)
                dismiss()
            } catch {
                alertFailure =
                    (error as? Problem)?.message
                    ?? "Check notification settings and try again from the brief."
            }
        }
    }
}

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

private struct PlanFollowUps: View {
    @EnvironmentObject private var store: Store
    let channelID: UUID
    let closeBrief: () -> Void
    @State private var choices = [UUID: BriefItem]()
    @State private var failed = false

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let window = FollowUpWindow(store.channel, at: timeline.date)
            List {
                Section {
                    if window.count > 1 {
                        let selected = window.includesDue(in: choices)
                        Button {
                            window.toggleDue(in: &choices)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(selected ? "Deselect due follow-ups" : "Select due follow-ups")
                                    Text(window.heading).font(.subheadline).foregroundStyle(.secondary)
                                }.multilineTextAlignment(.leading)
                            } icon: {
                                Image(systemName: selected ? "minus.circle" : "checklist")
                            }
                        }.accessibilityIdentifier("select-due")
                    }
                    ForEach(window.all) { item in
                        Button {
                            if choices[item.id] == item {
                                choices[item.id] = nil
                            } else {
                                choices[item.id] = item
                            }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Image(
                                    systemName: choices[item.id] == item ? "checkmark.circle.fill" : "circle"
                                )
                                .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.text)
                                    if let due = item.due {
                                        Text(due, format: .dateTime.year().month().day().hour().minute())
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    if item.calendarCopy == true {
                                        Label("Calendar copy", systemImage: "calendar").font(.caption)
                                    }
                                }
                            }.multilineTextAlignment(.leading).padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.accessibilityAddTraits(choices[item.id] == item ? .isSelected : [])
                    }
                } header: {
                    Text(store.channel.name)
                } footer: {
                    Text(
                        "Choose at least two. Blot copies their text and dates into your draft, even when Use in replies is off. Review before sending."
                    )
                }
            }
        }
        .navigationTitle("Plan together")
        .safeAreaBar(edge: .bottom) {
            let saving = store.draftToSave(in: channelID)
            Button {
                guard choices.count >= 2, store.prepare(Array(choices.values), in: channelID, saving: saving)
                else {
                    failed = true
                    return
                }
                closeBrief()
            } label: {
                Text(
                    saving != nil
                        ? "Save draft and prepare"
                        : (choices.isEmpty ? "Prepare draft" : "Prepare draft · " + String(choices.count))
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).controlSize(.large).tint(.primary)
            .disabled(
                choices.count < 2 || (!store.channel.emptyComposer && saving == nil) || store.readingFile
            )
            .padding(.horizontal).padding(.vertical, 8)
        }
        .safeAreaInset(edge: .top) {
            if store.draftToSave(in: channelID) != nil {
                Text("Your current draft will move to Saved drafts in this channel.")
                    .font(.subheadline).padding(.vertical, 8)
            } else if !store.channel.emptyComposer || store.readingFile {
                Text("Finish your current draft first.").font(.subheadline).padding(.vertical, 8)
            }
        }
        .alert("Couldn’t prepare this draft", isPresented: $failed) {
            Button("OK") { choices = [:] }
        } message: {
            Text("Check the follow-ups and your drafts, then choose again.")
        }
    }
}

struct AnswerCaptureSheet: View {
    @EnvironmentObject private var store: Store
    @State private var selecting = false
    @State private var selected = Set<Int>()
    @State private var plan: AnswerFollowUps?
    @State private var editing = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss
    let capture: AnswerCapture
    private let excerpts: [String]
    @State private var entry: BriefItem?

    @State private var query: String

    init(capture: AnswerCapture, search: String = "") {
        self.capture = capture
        let excerpts = capture.excerpts
        self.excerpts = excerpts
        _query = State(initialValue: excerpts.contains { $0.localizedStandardContains(search) } ? search : "")
        _entry = State(initialValue: excerpts.count == 1 ? capture.entry(excerpts[0]) : nil)
    }

    var body: some View {
        if let entry {
            BriefEditor(channelID: capture.route.channel, item: entry, answer: capture)
        } else {
            NavigationStack {
                let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
                let matches = AnswerCapture.matching(search, in: excerpts)
                List {
                    Section {
                        ForEach(matches, id: \.self) { index in
                            let included = selected.contains(index)
                            Button {
                                if !selecting {
                                    entry = capture.entry(excerpts[index])
                                } else if included {
                                    selected.remove(index)
                                } else {
                                    selected.insert(index)
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    if selecting {
                                        Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                            .font(.title2).accessibilityHidden(true)
                                    }
                                    Text(highlighted(excerpts[index], matching: search))
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityAddTraits(selecting && included ? .isSelected : [])
                                .disabled(selecting && !included && selected.count >= DayPlan.limit)
                        }
                    } header: {
                        Text(selecting ? "Choose 2 to 8 passages" : "Choose a passage to edit before saving.")
                    }
                }
                .searchable(text: $query, prompt: "Find a passage")
                .overlay {
                    if matches.isEmpty { ContentUnavailableView.search(text: search) }
                }
                .navigationTitle(selecting ? "Choose passages" : "Make a follow-up")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        Button(selecting ? "Select one" : "Select several") { selecting.toggle() }
                    }
                }
                .safeAreaBar(edge: .bottom) {
                    if selecting {
                        Button(action: reviewSelection) {
                            Text("Review follow-ups · " + String(selected.count)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent).controlSize(.large).tint(.primary)
                        .disabled(selected.count < 2).padding(.horizontal).padding(.vertical, 8)
                    }
                }
                .navigationDestination(isPresented: $editing) {
                    if let binding = Binding($plan) {
                        AnswerFollowUpEditor(plan: binding) { dismiss() }
                    }
                }
                .alert(
                    "Check your selection",
                    isPresented: Binding(
                        get: { issue != nil }, set: { if !$0 { issue = nil } }
                    )
                ) {
                    Button("OK") { issue = nil }
                } message: {
                    Text(issue ?? "")
                }
            }
        }
    }

    private func reviewSelection() {
        do {
            if plan.map({ Set($0.rows.map(\.passage)) }) != selected {
                var updated = try AnswerFollowUps(capture, selecting: selected, in: store.state, now: .now)
                if let plan { updated.preserveEdits(from: plan) }
                plan = updated
            }
            editing = true
        } catch { issue = error.localizedDescription }
    }
}

private struct AnswerFollowUpEditor: View {
    @EnvironmentObject private var store: Store
    @Binding var plan: AnswerFollowUps
    let finish: () -> Void
    @State private var issue: String?

    var body: some View {
        Form {
            Section {
                Label("Private in " + plan.channelName, systemImage: "lock")
                    .font(.subheadline.weight(.medium))
                Text(
                    "Check the suggested times against your calendar. Blot only checked items in Plan my day. Saving won’t set alerts, edit Calendar or send a message."
                )
                .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach($plan.rows) { $row in
                Section("Passage " + String(row.passage + 1)) {
                    TextField("Follow-up", text: $row.text, axis: .vertical)
                        .lineLimit(2...8)
                    if !row.valid { Text("Use 1 to 600 characters.").font(.footnote) }
                    DatePicker("Due", selection: $row.due)
                    if plan.rows.contains(where: {
                        $0.id != row.id
                            && Calendar.current.isDate($0.due, equalTo: row.due, toGranularity: .minute)
                    }) {
                        Label("Another follow-up at this time", systemImage: "clock.badge.exclamationmark")
                            .font(.footnote)
                    }
                }
            }
        }
        .privacySensitive().scrollDismissesKeyboard(.interactively)
        .navigationTitle("Review follow-ups").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        try store.saveAnswerFollowUps(plan)
                        finish()
                    } catch { issue = error.localizedDescription }
                }.disabled(!plan.rows.allSatisfy(\.valid))
            }
        }
        .alert(
            "Nothing saved",
            isPresented: Binding(
                get: { issue != nil }, set: { if !$0 { issue = nil } }
            )
        ) {
            Button("OK") { issue = nil }
        } message: {
            Text(issue ?? "")
        }
    }
}

struct FollowUpDraftSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let review: FollowUpReview
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(verbatim: review.draft).textSelection(.enabled)
                    Button("Keep my wording") { resolve(.keep) }
                } header: {
                    Text("Your draft")
                } footer: {
                    Text(
                        "Keep this text as an independent draft. Future changes to these follow-ups won’t flag it again."
                    )
                }
                Section {
                    if let replacement = review.replacement {
                        Text(verbatim: replacement).textSelection(.enabled)
                        Button("Replace draft with this text") { resolve(.replace) }
                    } else {
                        Text("None of the selected follow-ups are still open.")
                    }
                } header: {
                    Text("Current follow-ups")
                } footer: {
                    if review.removed > 0, review.replacement != nil {
                        Text("This version leaves out completed or removed follow-ups.")
                    }
                    Text("Nothing is sent until you tap Send in the conversation.")
                }
            }
            .navigationTitle("Review draft").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("Couldn’t update the draft", isPresented: $failed) {
                Button("OK") { dismiss() }
            } message: {
                Text("Your draft is unchanged. Check the latest follow-ups and try again.")
            }
        }
    }

    private func resolve(_ choice: FollowUpReview.Choice) {
        if store.resolveFollowUpDraft(review, choice: choice) { dismiss() } else { failed = true }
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
