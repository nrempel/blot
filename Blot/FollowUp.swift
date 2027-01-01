import SwiftUI

extension DayPlan.Conflict {
    fileprivate func title(at now: Date) -> String {
        if date <= now { return "\(entries.count) items overlap now" }
        return "\(entries.count) items overlap · "
            + date.formatted(.dateTime.weekday().hour().minute().timeZone())
    }
}

private struct ScheduleReview: Identifiable {
    let id = UUID()
    let moves: [DayPlan.Move]
}

private struct ScheduleReviewSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var issue: String?
    let review: ScheduleReview
    let completed: (Set<UUID>) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(review.moves, id: \.entry.id) { move in
                        let id = move.entry.id
                        let checked = selected.contains(id)
                        Button {
                            if checked { selected.remove(id) } else { selected.insert(id) }
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                    .font(.title2).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(verbatim: move.entry.name).font(.subheadline.weight(.semibold))
                                    Text(verbatim: move.entry.item.text)
                                    Text("From " + formatted(move.entry.date)).foregroundStyle(.secondary)
                                    Text("To " + formatted(move.date)).fontWeight(.medium)
                                    if let next = move.nextOccurrence {
                                        Label(
                                            "This occurrence only · Next " + formatted(next),
                                            systemImage: "repeat"
                                        )
                                        .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }.privacySensitive()
                                Spacer(minLength: 0)
                            }.multilineTextAlignment(.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(checked ? .isSelected : [])
                    }
                } header: {
                    Text("Choose which deadlines to move")
                } footer: {
                    Text(
                        "Blot checked only the items in this planner. These times are suggestions. Calendar stays unchanged."
                    )
                }
            }
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 8) {
                    Text(
                        "Moving clears existing alerts for the selected items. Move items individually to set new alerts."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        do {
                            try store.moveFollowUps(review.moves.filter { selected.contains($0.entry.id) })
                            completed(selected)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    } label: {
                        Text("Move without alerts · " + String(selected.count)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).controlSize(.large).tint(.primary)
                    .disabled(selected.isEmpty)
                }.padding(.horizontal).padding(.vertical, 8)
            }
            .navigationTitle("Space out follow-ups").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert(
                "Nothing moved",
                isPresented: Binding(
                    get: { issue != nil }, set: { if !$0 { issue = nil } }
                )
            ) {
                Button("Return to planner") { dismiss() }
            } message: {
                Text(issue ?? "")
            }
        }
    }

    private func formatted(_ date: Date) -> String {
        date.formatted(.dateTime.weekday().month().day().hour().minute().timeZone())
    }
}

struct PlanDay: View {
    var request: HomeRequest? = nil
    var local: UUID? = nil
    private var scope: UUID? { request?.channelOnly == true ? request?.id : local }
    var addFollowUp: (() -> Void)? = nil
    @EnvironmentObject private var store: Store
    @State private var chosen = [DayPlan.Entry]()
    @State private var timeOnly = Set<UUID>()
    @State private var review: DayPlan?
    @State private var schedule: ScheduleReview?
    @State private var moving: DayPlan.Move?
    @State private var moveStatus: String?
    @State private var scheduling = false
    @State private var alertUnconfirmed = false
    @State private var problem: String?
    let finish: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { clock in
            let available = DayPlan.available(in: store.state, at: clock.date, only: scope)
            let conflict = DayPlan.nextConflict(in: available, at: clock.date)
            let pinned = Set(conflict?.entries.map(\.id) ?? [])
            let remaining = available.filter { !pinned.contains($0.id) }
            let stale = !chosen.allSatisfy(available.contains)
            let simultaneous = DayPlan.simultaneous(available)
            let overlaps = DayPlan.overlaps(available)
            let moves = DayPlan.moves(among: available, owner: store.state.owner, at: clock.date, only: scope)
            List {
                if let review {
                    Section("Question in " + review.name) {
                        Text(review.prompt)
                    }
                    Section {
                        AttachmentContent(file: review.file).privacySensitive()
                    } header: {
                        Text("Copy to " + review.name)
                    } footer: {
                        Text(
                            review.file.timeOnlyPlan == true
                                ? "Sending shares this copy, your message and anything you add with OpenAI. Blot leaves out the channel’s brief, writing preference and recent messages. This conversation stays out of future replies by default."
                                : "Only this copy goes into the draft. Sending shares it with OpenAI alongside the usual context in "
                                    + review.name + ". The original follow-ups and alerts stay as they are.")
                    }
                    Button("Change selection") { self.review = nil }
                } else {
                    Section {
                        HStack(spacing: 14) {
                            Ink(finished: !chosen.isEmpty)
                            Text(
                                scope == nil
                                    ? "Choose up to eight follow-ups. Calendar items start with Time only."
                                    : "Only follow-ups in " + store.channel.name
                                        + ". Other channels aren’t checked for conflicts. Calendar items start with Time only."
                            )
                            .font(.subheadline)
                        }
                        if moves.count > 1 {
                            Button("Space out follow-ups…", systemImage: "clock.arrow.circlepath") {
                                schedule = ScheduleReview(moves: moves)
                            }
                            .accessibilityHint("Review suggested times on this iPhone.")
                        }
                        if scheduling {
                            ProgressView("Updating reminder…")
                        } else if let moveStatus {
                            Label(moveStatus, systemImage: "checkmark.circle")
                                .font(.subheadline).privacySensitive()
                        }
                        if stale {
                            Button("Remove changed selections") {
                                chosen.removeAll { !available.contains($0) }
                                timeOnly.formIntersection(chosen.map(\.id))
                            }
                        }
                    }
                    if let conflict {
                        rows(
                            conflict.title(at: clock.date), entries: conflict.entries,
                            simultaneous: [], overlaps: [],
                            moves: moves)
                    }
                    rows(
                        "In progress",
                        entries: remaining.filter {
                            $0.date < clock.date && ($0.item.calendarEnd ?? .distantPast) > clock.date
                        },
                        simultaneous: simultaneous, overlaps: overlaps)
                    rows(
                        "Overdue",
                        entries: remaining.filter {
                            $0.date < clock.date && ($0.item.calendarEnd ?? .distantPast) <= clock.date
                        },
                        simultaneous: simultaneous, overlaps: overlaps,
                        moves: moves)
                    rows(
                        "Next 24 hours", entries: remaining.filter { $0.date >= clock.date },
                        simultaneous: simultaneous, overlaps: overlaps, moves: moves)
                    Section {
                        if let addFollowUp, store.channel.muteResults != true {
                            Button("Add follow-up", systemImage: "plus", action: addFollowUp)
                        }
                        Text(
                            scope == nil
                                ? "Muted and archived channels stay out. Selecting a title lets you copy it even when Use in replies is off."
                                : "Choose up to eight. You can copy a selected title even when Use in replies is off."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if let home = store.state.channels.first(where: { scope == nil || $0.id == scope }) {
                    let saving = request == nil ? store.draftToSave(in: home.id) : nil
                    if request == nil && !home.emptyComposer && saving == nil {
                        Text("Finish the draft in " + home.name + " first.")
                            .font(.subheadline).padding()
                    } else {
                        Button {
                            do {
                                if let review {
                                    try store.prepareDay(review, saving: saving, replacing: request)
                                    finish()
                                } else {
                                    review = try DayPlan(
                                        chosen, in: store.state, now: .now, timeOnly: timeOnly, only: scope)
                                }
                            } catch { problem = error.localizedDescription }
                        } label: {
                            Text(
                                review.map {
                                    (saving == nil ? "Copy to draft in " : "Save draft and prepare in ")
                                        + $0.name
                                } ?? "Review selection · "
                                    + String(chosen.count)
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent).controlSize(.large).tint(.primary)
                        .disabled(stale || chosen.isEmpty)
                        .padding(.horizontal).padding(.vertical, 8)
                    }
                }
            }
        }
        .disabled(scheduling)
        .interactiveDismissDisabled(scheduling)
        .navigationBarBackButtonHidden(scheduling)
        .navigationTitle(scope == nil ? "Plan my day" : "Plan here").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $schedule) { proposal in
            ScheduleReviewSheet(review: proposal) { ids in
                chosen.removeAll { ids.contains($0.id) }
                timeOnly.subtract(ids)
                moveStatus =
                    ids.count == 1 ? "Moved one follow-up" : "Moved " + String(ids.count) + " follow-ups"
            }
        }
        .alert(
            moving?.nextOccurrence == nil ? "Move this follow-up?" : "Move this occurrence only?",
            isPresented: Binding(
                get: { moving != nil }, set: { if !$0 { moving = nil } }
            ), presenting: moving
        ) { move in
            Button("Move and alert me") { commit(move, alert: true) }
            Button("Move without alert") { commit(move, alert: false) }
            Button("Cancel", role: .cancel) {}
        } message: { move in
            Text(verbatim: moveMessage(move))
        }
        .alert("New alert unconfirmed", isPresented: $alertUnconfirmed) {
            Button("OK") { alertUnconfirmed = false }
        } message: {
            Text(
                "Blot saved the move but couldn’t confirm the new reminder. Check Reminders in the original channel."
            )
        }
        .alert(
            "Nothing changed",
            isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func moveMessage(_ move: DayPlan.Move) -> String {
        var message = move.entry.name + " · " + move.entry.item.text + "\n"
        message += formatted(move.entry.date) + " → " + formatted(move.date)
        if let next = move.nextOccurrence {
            message +=
                "\n\nThe repeat schedule stays the same. Next due " + formatted(next)
                + " if completed before then."
        }
        return message + "\n\nBlot checked only the items listed here. Moving clears the current reminder."
    }

    private func commit(_ move: DayPlan.Move, alert: Bool) {
        guard !scheduling else { return }
        scheduling = true
        Task {
            defer { scheduling = false }
            do {
                if alert {
                    let result = try await store.moveAndAlert(move)
                    alertUnconfirmed = result == .unconfirmed
                    moveStatus = result == .scheduled ? "Alert set for " + formatted(move.date) : nil
                } else {
                    try store.moveFollowUp(move)
                    moveStatus = "Moved to " + formatted(move.date)
                }
                chosen.removeAll { $0.id == move.entry.id }
                timeOnly.remove(move.entry.id)
            } catch { problem = error.localizedDescription }
        }
    }

    private func formatted(_ date: Date) -> String {
        date.formatted(.dateTime.weekday().month().day().hour().minute().timeZone())
    }

    @ViewBuilder private func rows(
        _ title: String, entries: [DayPlan.Entry], simultaneous: Set<UUID>, overlaps: Set<UUID>,
        moves: [DayPlan.Move] = []
    )
        -> some View
    {
        if !entries.isEmpty {
            let byItem = Dictionary(moves.map { ($0.entry.id, $0) }, uniquingKeysWith: { first, _ in first })
            Section(title) {
                ForEach(entries) { entry in
                    let selected = chosen.contains(entry)
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            if selected {
                                chosen.removeAll { $0 == entry }
                                timeOnly.remove(entry.id)
                            } else if chosen.count < DayPlan.limit {
                                chosen.append(entry)
                                if entry.item.calendarCopy == true { timeOnly.insert(entry.id) }
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.title2).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    if scope == nil {
                                        Text(verbatim: entry.name).font(.subheadline.weight(.semibold))
                                    }
                                    Text(verbatim: entry.item.text)
                                    EventTiming(start: entry.date, end: entry.item.calendarEnd)
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    if overlaps.contains(entry.id) {
                                        Label(
                                            "Overlapping times", systemImage: "calendar.badge.exclamationmark"
                                        )
                                        .font(.footnote.weight(.medium))
                                    } else if simultaneous.contains(entry.id) {
                                        Label(
                                            "Another follow-up at this time",
                                            systemImage: "clock.badge.exclamationmark"
                                        )
                                        .font(.footnote.weight(.medium))
                                    }
                                }.privacySensitive()
                                Spacer(minLength: 0)
                            }.multilineTextAlignment(.leading).padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .disabled(!selected && chosen.count >= DayPlan.limit)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        if let move = byItem[entry.id], move.entry == entry {
                            Button {
                                moving = move
                            } label: {
                                Label(
                                    (move.nextOccurrence == nil ? "Move to " : "Move this one to ")
                                        + formatted(move.date) + "…",
                                    systemImage: "clock.arrow.circlepath"
                                )
                                .font(.subheadline).multilineTextAlignment(.leading)
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityHint(Text("Review a new time for " + entry.item.text))
                            .privacySensitive()
                        }
                        if selected {
                            Toggle(
                                "Time only",
                                isOn: Binding(
                                    get: { timeOnly.contains(entry.id) },
                                    set: { enabled in
                                        if enabled {
                                            timeOnly.insert(entry.id)
                                        } else {
                                            timeOnly.remove(entry.id)
                                        }
                                    })
                            )
                            .font(.subheadline)
                            .accessibilityLabel(Text("Time only for " + entry.item.text))
                            .accessibilityHint("Leaves the title and source out of the copy.")
                            .privacySensitive()
                        }
                    }
                }
            }
        }
    }
}

struct BriefContextPicker: View {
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

struct PlanFollowUps: View {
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
