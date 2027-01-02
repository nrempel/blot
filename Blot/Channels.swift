import SwiftUI

struct Channels: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var creating = false
    @State private var planning = false
    @State private var showArchive = false
    @State private var completing: AttentionItem?
    @State private var actionError: String?
    @Binding var needs: Bool
    @Binding var selection: AttentionItem.Target?
    @Binding var pageDestination: PageReview?

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { time in
                let sidebar = store.state.sidebar(at: max(time.date, Date.now))
                let items = sidebar.attention
                let attention = AttentionList(items)
                let first = Dictionary(grouping: items, by: { $0.id.channelID }).compactMapValues { $0.first }
                let visible = store.state.channels.filter {
                    query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                }.sorted { left, right in
                    let lhs = first[left.id]?.kind.rawValue ?? Int.max
                    let rhs = first[right.id]?.kind.rawValue ?? Int.max
                    if lhs != rhs { return lhs < rhs }
                    if left.unread != right.unread { return left.unread }
                    return left.visited > right.visited
                }
                List {
                    if store.tour {
                        Text("FICTIONAL TOUR").font(.caption2.bold()).tracking(1.6).foregroundStyle(
                            .secondary)
                    }
                    if needs || !items.isEmpty {
                        attentionFilter(attention)
                    }
                    if query.isEmpty, !store.tour, !store.sourceTour, !store.identityMismatch {
                        planLink(at: time.date)
                    }
                    if needs {
                        attentionRows(query.isEmpty ? attention : AttentionList(items, matching: query))
                    } else {
                        if query.isEmpty {
                            let reads = store.identityMismatch ? [] : sidebar.reads
                            if !sidebar.active.isEmpty || !reads.isEmpty {
                                activeWork(sidebar.active, reads: reads)
                            }
                            if !store.identityMismatch {
                                scheduledWork(at: max(time.date, Date.now))
                            }
                        }
                        if query.isEmpty && !store.tour && !store.sourceTour {
                            if !store.identityMismatch,
                                store.state.channels.contains(where: {
                                    $0.archived != true && $0.specialists?.isEmpty == false
                                })
                            {
                                NavigationLink {
                                    SavedWorkers { target in
                                        selection = target
                                        dismiss()
                                    }
                                } label: {
                                    Label("Saved workers", systemImage: "person.2")
                                }.accessibilityIdentifier("saved-workers")
                            }
                            let count = store.state.catchUpCount
                            if count > 0 && !store.identityMismatch {
                                NavigationLink {
                                    TimelineView(.everyMinute) { clock in
                                        CatchUpReview(
                                            actions: store.state.catchUpActions(at: max(clock.date, Date.now))
                                        ) { target in
                                            selection = target
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    Label("Catch Up", systemImage: "text.quote")
                                }.badge(count)
                            }
                        }
                        let home = store.state.channels.first?.id
                        let normal = visible.filter { $0.archived != true && $0.id != home }
                        group("", visible.filter { $0.id == home }, first)
                        group("Pinned", normal.filter(\.pinned), first)
                        group("Recent", normal.filter { !$0.pinned }, first)
                        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            !store.identityMismatch
                        {
                            SidebarAnswers(
                                search: SidebarSearch(store.state, query: query),
                                hasChannelMatch: !visible.isEmpty
                            ) { target in
                                selection = target
                                dismiss()
                            }
                        }
                        let archived = visible.filter { $0.archived == true }
                        if !archived.isEmpty {
                            if !query.isEmpty || showArchive {
                                group("Archived", archived, first)
                            } else {
                                Button("Show archive", systemImage: "archivebox") { showArchive = true }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Channels").searchable(
                text: $query, prompt: needs ? "Find a task or status" : "Find a channel or answer"
            )
            .onChange(of: query) { _, value in
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Search reads only channels that allow it. Load those once, before typing continues.
                    store.ensureChannelsLoaded(where: \.allowsSidebarSearch)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("New channel", systemImage: "square.and.pencil") { creating = true }
                }
            }
            .alert(
                "Complete follow-up?",
                isPresented: Binding(
                    get: { completing != nil }, set: { if !$0 { completing = nil } }
                ), presenting: completing
            ) { row in
                Button(row.followUp?.recurrence == nil ? "Complete" : "Complete and repeat") {
                    apply(.complete, to: row)
                }
                Button("Cancel", role: .cancel) {}
            } message: { row in
                Text(completionMessage(for: row))
            }
            .alert(
                "Follow-up unchanged",
                isPresented: Binding(
                    get: { actionError != nil }, set: { if !$0 { actionError = nil } }
                )
            ) {
                Button("OK") {}
            } message: {
                Text(actionError ?? "")
            }
            .navigationDestination(isPresented: $planning) {
                PlanDay(finish: { dismiss() })
            }
            .navigationDestination(isPresented: $creating) {
                NewChannel { dismiss() }
            }
        }
    }

    private func completionMessage(for row: AttentionItem) -> String {
        let heading = "\(row.channel) · \(row.title)\n\n"
        guard let item = row.followUp, let date = item.nextOccurrence(now: .now)?.due else {
            return heading + "This moves it to Completed in the brief and removes its Blot alert."
        }
        let notice =
            item.alertOnRepeat == true
            ? "Blot will request an alert for that date." : "Its alert won’t repeat."
        return heading + "Blot will add the next follow-up for \(date.formatted()). \(notice)"
    }

    private func readRows(_ reads: [ActiveRead]) -> some View {
        ForEach(reads) { read in
            Button {
                selection = read.id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: read.channel).font(.subheadline.weight(.semibold)).foregroundStyle(
                            .secondary)
                        Text(verbatim: read.source).font(.body.weight(.medium))
                        Text(verbatim: read.status).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading).padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain).privacySensitive()
            .accessibilityHint("Open the original channel to check progress")
        }
    }

    @ViewBuilder private func scheduledWork(at now: Date) -> some View {
        let scheduled = store.state.scheduledReads(at: now)
        if !scheduled.isEmpty {
            DisclosureGroup {
                readRows(scheduled)
            } label: {
                Label("Scheduled reads · " + String(scheduled.count), systemImage: "clock")
            }.accessibilityIdentifier("scheduled-reads")
        }
    }

    private func activeWork(_ assignments: [ActiveAssignment], reads: [ActiveRead]) -> some View {
        let count = assignments.reduce(reads.count) { $0 + $1.tasks.count }
        return DisclosureGroup {
            readRows(reads)
            ForEach(assignments) { assignment in
                VStack(alignment: .leading, spacing: 5) {
                    Text(assignment.label)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text(assignment.prompt).font(.body.weight(.medium)).lineLimit(2)
                    ForEach(assignment.tasks) { task in
                        Button {
                            selection = task.id
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    if let name = task.name { Text(name).fontWeight(.medium) }
                                    Text(task.status).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(
                                    .secondary
                                ).accessibilityHidden(true)
                            }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(
                                [assignment.label, assignment.prompt, task.name, task.status]
                                    .compactMap { $0 }.joined(separator: ", ")
                            )
                            .accessibilityHint("Open this thread")
                    }
                }.multilineTextAlignment(.leading).padding(.vertical, 5)
            }
        } label: {
            HStack(spacing: 10) {
                WorkingInk()
                Text("Working · " + String(count))
            }
        }
    }

    @ViewBuilder private func planLink(at date: Date) -> some View {
        let available = DayPlan.available(in: store.state, at: date)
        let conflict = DayPlan.nextConflict(in: available, at: date)
        if !available.isEmpty && (needs || conflict != nil) {
            Button {
                planning = true
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Plan my day")
                        if let conflict {
                            Text(conflict.title(at: date))
                                .font(.subheadline).foregroundStyle(.secondary)
                                .privacySensitive()
                        }
                    }
                } icon: {
                    Image(systemName: conflict == nil ? "sun.max" : "calendar.badge.exclamationmark")
                }
            }.accessibilityIdentifier("plan-day")
        }
    }

    private func attentionFilter(_ list: AttentionList) -> some View {
        Toggle(isOn: $needs) {
            VStack(alignment: .leading, spacing: 3) {
                Text(list.heading)
                if let subtitle = list.subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("needs-you")
        .accessibilityHint("Show pending tasks and results for review")
    }

    @ViewBuilder private func attentionRows(_ matches: AttentionList) -> some View {
        if matches.isEmpty {
            Text(
                query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "You’re caught up." : "No matching tasks or results."
            )
            .foregroundStyle(.secondary)
        }
        attentionGroup(matches.pending)
        if !matches.ready.isEmpty {
            Section("Ready for review") {
                attentionGroup(matches.ready)
            }
        }
    }

    private func attentionGroup(_ items: [AttentionItem]) -> some View {
        ForEach(items) { item in
            HStack {
                attentionButton(item)
                if item.followUp != nil {
                    Menu {
                        let saving = store.draftToSave(in: item.id.channelID)
                        Button(
                            (saving == nil ? "Prepare in " : "Save draft and prepare in ") + item.channel,
                            systemImage: "text.badge.plus"
                        ) {
                            apply(.prepare, to: item, saving: saving)
                        }
                        Button("Complete…", systemImage: "checkmark.circle") { completing = item }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Follow-up actions for " + item.title + " in " + item.channel)
                    .accessibilityIdentifier("follow-up-actions-" + item.channel)
                }
            }
        }
    }

    private func apply(_ action: Store.FollowUpAction, to row: AttentionItem, saving: DraftToSave? = nil) {
        do {
            try store.actOnFollowUp(row, action: action, saving: saving)
            if action == .prepare { dismiss() }
        } catch {
            actionError = (error as? Problem)?.message ?? "Open the channel brief and try again."
        }
    }

    private func attentionButton(_ item: AttentionItem) -> some View {
        Button {
            selection = item.id
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    ChannelSeal(id: item.id.channelID, name: item.channel, size: 26)
                    Text(
                        item.channel + (item.archived ? " · Archived" : "")
                            + (item.kind == .ready ? "" : " · " + item.kind.label)
                    )
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                let foreground = item.displayText
                Text(foreground.primary).font(.body.weight(.medium))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                if !foreground.secondary.isEmpty {
                    Text(foreground.secondary).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
            }.multilineTextAlignment(.leading).padding(.vertical, 6).frame(
                maxWidth: .infinity, alignment: .leading
            ).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(
                [
                    item.channel, item.archived ? "Archived" : "", item.kind.label,
                    item.displayText.primary, item.displayText.secondary,
                ]
                .filter { !$0.isEmpty }.joined(separator: ", ")
            )
            .accessibilityIdentifier("attention-" + item.channel)
    }

    private func extraPage(in channel: Channel, beside lead: AttentionItem?) -> PageReview? {
        if case .page? = lead?.id { return nil }
        return store.pageReview(in: channel)
    }

    private func shortcut(_ item: AttentionItem) -> some View {
        let symbol: String
        switch item.kind {
        case .blocked: symbol = "exclamationmark.circle.fill"
        case .paused: symbol = "pause.circle"
        case .partial: symbol = "circle.lefthalf.filled"
        case .overdue: symbol = "clock.badge.exclamationmark"
        case .upcoming: symbol = "clock"
        case .ready: symbol = "tray.full"
        }
        return Button {
            selection = item.id
            dismiss()
        } label: {
            Image(systemName: symbol)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(item.shortcutLabel)
        .accessibilityIdentifier("open-update-" + item.channel)
    }

    @ViewBuilder private func group(_ title: String, _ channels: [Channel], _ first: [UUID: AttentionItem])
        -> some View
    {
        if !channels.isEmpty {
            Section(title) {
                ForEach(channels) { channel in
                    let lead = first[channel.id]
                    HStack(spacing: 4) {
                        Button {
                            store.open(channel.id)
                            if case .task(let route, _)? = lead?.id {
                                store.channel.anchor = route.turn
                            }
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                if channel.id == store.state.channels.first?.id {
                                    Ink().scaleEffect(1.45).frame(width: 36, height: 36)
                                } else {
                                    ChannelSeal(id: channel.id, name: channel.name)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(channel.name).font(.headline)
                                    Text(verbatim: lead?.channelPreview ?? store.sidebarPreview(for: channel))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                        .lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
                                }
                                Spacer()
                                if channel.unread {
                                    Circle().frame(width: 9, height: 9).accessibilityLabel("Unread")
                                } else if lead == nil, channel.id == store.state.selected {
                                    Image(systemName: "checkmark").accessibilityHidden(true)
                                }
                            }.padding(.vertical, 6).multilineTextAlignment(.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("channel-" + channel.name)
                            .accessibilityAddTraits(channel.id == store.state.selected ? .isSelected : [])
                        if let lead, !store.identityMismatch {
                            shortcut(lead)
                        }
                        if let page = extraPage(in: channel, beside: lead) {
                            Button {
                                pageDestination = page
                                dismiss()
                            } label: {
                                Image(systemName: "globe").frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.borderless)
                                .accessibilityLabel("Review saved page in " + channel.name)
                                .accessibilityIdentifier("saved-page-" + channel.name)
                        }
                    }
                }
            }
        }
    }
}

private struct SidebarAnswers: View {
    let search: SidebarSearch
    let hasChannelMatch: Bool
    let open: (AttentionItem.Target) -> Void

    @State private var completed: SidebarSearch?
    @State private var rows: [SidebarSearch.Match] = []
    private let limit = 30

    var body: some View {
        Section {
            if completed != search {
                ProgressView("Finding answers…")
            } else if rows.isEmpty && !hasChannelMatch {
                ContentUnavailableView.search(text: search.query)
            } else {
                ForEach(rows.prefix(limit)) { row in
                    Button {
                        open(row.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    source(row)
                                }.fixedSize(horizontal: true, vertical: false)
                                VStack(alignment: .leading, spacing: 2) {
                                    source(row)
                                }
                            }
                            Text(highlighted(row.title, matching: search.query))
                                .font(.body.weight(.medium)).lineLimit(2)
                            Text(highlighted(row.snippet, matching: search.query))
                                .foregroundStyle(.secondary).lineLimit(3)
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Open the original thread")
                    .accessibilityIdentifier("sidebar-answer")
                }
            }
        } header: {
            if completed == search && !rows.isEmpty { Text("Answers") }
        } footer: {
            if completed == search {
                if rows.count > limit { Text("Showing the latest 30 matches. Try a longer phrase.") }
                if !rows.isEmpty || !hasChannelMatch {
                    Text(
                        "Only channels with Allow result selection appear here. Muted and archived channels stay out."
                    )
                }
            }
        }
        .task(id: search) {
            let request = search
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            let count = limit + 1
            let task = Task.detached(priority: .userInitiated) { request.matches(limit: count) }
            let found = await withTaskCancellationHandler(
                operation: { await task.value }, onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            rows = found
            completed = request
        }
    }

    @ViewBuilder private func source(_ row: SidebarSearch.Match) -> some View {
        Text(verbatim: row.channel).font(.subheadline.weight(.semibold))
        Text(row.date, format: .relative(presentation: .named))
            .font(.caption).foregroundStyle(.secondary)
    }
}

private struct CheckFrequency: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channel: UUID
    let permission: ReturnCheck
    @State private var previewedAt = Date()
    @State private var weekly: Bool
    @State private var day: Int
    @State private var clock: Date
    @State private var zone: TimeZone
    @State private var issue: String?

    init(channel: UUID, permission: ReturnCheck) {
        self.channel = channel
        self.permission = permission
        let rule = permission.weekly
        _weekly = State(initialValue: rule != nil)
        _day = State(initialValue: rule?.weekday ?? 6)
        let minutes = (rule?.hour ?? 9) * 60 + (rule?.minute ?? 0)
        _clock = State(initialValue: Date(timeIntervalSinceReferenceDate: Double(minutes * 60)))
        _zone = State(initialValue: rule.flatMap { TimeZone(identifier: $0.zone) } ?? .current)
    }

    private var rule: WeeklyCheck? {
        guard weekly else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return WeeklyCheck(
            weekday: day, hour: calendar.component(.hour, from: clock),
            minute: calendar.component(.minute, from: clock), zone: zone, after: previewedAt)
    }

    private var changed: Bool {
        guard let old = permission.weekly, let rule else { return weekly != (permission.weekly != nil) }
        return old.weekday != rule.weekday || old.hour != rule.hour || old.minute != rule.minute
            || old.zone != rule.zone
    }

    private var next: Date? {
        var proposed = permission
        if changed { proposed.weekly = rule }
        return proposed.next
    }

    var body: some View {
        Form {
            Section {
                Picker("Frequency", selection: $weekly) {
                    Text("Daily").tag(false)
                    Text("Weekly").tag(true)
                }.pickerStyle(.segmented)
                if weekly {
                    Picker("Day", selection: $day) {
                        ForEach(1...7, id: \.self) { index in
                            Text(Calendar(identifier: .gregorian).weekdaySymbols[index - 1]).tag(index)
                        }
                    }
                    DatePicker("Time", selection: $clock, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, .gmt)
                    LabeledContent("Time zone", value: zone.identifier)
                    if zone.identifier != TimeZone.current.identifier {
                        Button("Use my current time zone") { zone = .current }
                    }
                }
            } header: {
                Text(permission.repo)
            } footer: {
                Text(
                    weekly
                        ? "The time stays in this zone when you travel. A late check keeps the next week on schedule."
                        : "Allow a check every 24 hours.")
            }
            Section {
                if let next, next > Date.now {
                    LabeledContent("Eligible from") {
                        Text(next, format: .dateTime.weekday().month().day().hour().minute().timeZone())
                    }
                } else {
                    Label("Next opportunity", systemImage: "clock")
                }
                Text(
                    permission.background == true
                        ? "Blot checks when you return or when iOS allows background work."
                        : (permission.onAppReturn == true
                            ? "Blot checks when you return to the app."
                            : "Blot checks when you visit this channel."))
            } footer: {
                Text(
                    "Checks stay at least 24 hours apart. Pauses and alerts stay the same. GitHub receives the public repository and dates. Nothing goes to ChatGPT."
                )
            }
            if let issue { Text(issue) }
        }
        .navigationTitle("Check frequency").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        try store.applyTiming(
                            CheckTiming(
                                channel: channel, permission: permission, action: .frequency(rule), draft: nil
                            ))
                        PublicRefresh.schedule(store)
                        dismiss()
                    } catch {
                        previewedAt = Date()
                        issue = error.localizedDescription
                    }
                }.disabled(!changed || (weekly && rule == nil))
            }
        }
    }
}

struct WeeklyStartReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let proposal: WeeklyStart
    let skip: () -> Void
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(proposal.repo, systemImage: "point.3.connected.trianglepath.dotted")
                    if let sample = proposal.sample, let worker = sample.options.first {
                        DisclosureGroup("Last answer") {
                            Text(verbatim: sample.text(for: worker))
                            Text(verbatim: worker.answer).textSelection(.enabled)
                        }
                        Text("Blot links this version so you can reuse its instructions when changes arrive.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Label(proposal.weekly.summary, systemImage: "calendar")
                    LabeledContent(
                        "First eligible",
                        value: proposal.weekly.first.formatted(
                            .dateTime.weekday().month().day().hour().minute().timeZone()))
                    LabeledContent("Destination", value: "Saved checks in " + proposal.name)
                    Text("Shows here only for new commits or a check that couldn’t finish.")
                        .font(.subheadline)
                } header: {
                    Text(verbatim: proposal.name).textCase(nil)
                } footer: {
                    Text(
                        "Your iPhone checks when you visit this channel after the scheduled time. A missed week catches up on your next visit."
                    )
                }
                Section {
                    LabeledContent(
                        "Continue from",
                        value: proposal.prior.through.formatted(
                            .dateTime.month().day().year().hour().minute().timeZone()))
                    if let end = proposal.prior.nextReviewedStart {
                        LabeledContent(
                            "Fill gap through",
                            value: end.formatted(
                                .dateTime.month().day().year().hour().minute().timeZone()))
                    }
                    Text(
                        "GitHub receives this public repository and dates for up to 40 default branch commits per check. Blot shows new commits and incomplete checks here. Unchanged results go quietly to Saved checks."
                    )
                } footer: {
                    Text(
                        "This checks commits only. No ChatGPT request, background access or notifications. Existing reminders stay separate."
                    )
                }
                Section {
                    Button("Start weekly checks") {
                        do {
                            try store.startWeekly(proposal)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }
                    Button(proposal.sample == nil ? "Use chat instead" : "Switch to reminder") {
                        skip()
                        dismiss()
                    }
                } footer: {
                    Text(
                        "Change or stop checks under the channel title. To edit the time now, cancel and change your message."
                    )
                }
                if let issue { Text(issue) }
            }
            .privacySensitive()
            .navigationTitle("Weekly changes").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

private struct ReturnCheckSettings: View {
    @EnvironmentObject private var store: Store
    let channel: UUID
    let repo: String

    var body: some View {
        Form {
            if store.channel.id == channel, store.channel.repo == repo {
                Section {
                    Label(repo, systemImage: "point.3.connected.trianglepath.dotted")
                    Toggle(
                        "Check when I return",
                        isOn: Binding(
                            get: { store.channel.onReturn != nil },
                            set: { store.setCheckOnReturn($0, repo: repo, in: channel) }
                        )
                    )
                    .disabled(store.identityMismatch || store.channel.archived == true)
                    if let permission = store.channel.onReturn {
                        if !store.identityMismatch, permission.owner == store.state.owner,
                            let instructions = permission.instructions(in: store.channel)
                        {
                            DisclosureGroup("Original instructions") {
                                Text(verbatim: instructions.text).privacySensitive().textSelection(.enabled)
                                Text("Available when you review changes. Nothing sends automatically.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        NavigationLink {
                            CheckFrequency(channel: channel, permission: permission)
                        } label: {
                            LabeledContent("Frequency", value: permission.weekly?.summary ?? "Daily")
                        }.disabled(
                            store.channel.repositoryCheck?.active == true || store.identityMismatch
                                || store.channel.archived == true)
                        Toggle(
                            "Also when another channel is open",
                            isOn: Binding(
                                get: { store.channel.onReturn?.onAppReturn == true },
                                set: { store.setWorkspaceReturn($0, permission: permission, in: channel) }
                            )
                        )
                        .disabled(store.identityMismatch || store.channel.archived == true)
                        .accessibilityIdentifier("workspace-return")
                    }
                } footer: {
                    Text(
                        store.channel.onReturn?.onAppReturn == true
                            ? "Opening this channel or bringing Blot to the foreground anywhere in this workspace can start a public check. Results stay here. At most once every 24 hours."
                            : "Check public commits when you open this channel or return to Blot here. At most once every 24 hours. Blot must be open."
                    )
                }
                if let permission = store.channel.onReturn, permission.onAppReturn == true {
                    CheckAlertSettings(channel: channel, permission: permission).id(permission.id)
                    Section {
                        Toggle(
                            "Check in the background",
                            isOn: Binding(
                                get: { store.channel.onReturn?.background == true },
                                set: { enabled in
                                    store.setBackgroundCheck(enabled, permission: permission, in: channel)
                                    PublicRefresh.schedule(store)
                                }
                            )
                        )
                        .disabled(store.identityMismatch || store.channel.archived == true)
                        .accessibilityIdentifier("background-public-check")
                        if UIApplication.shared.backgroundRefreshStatus != .available {
                            Text("Background App Refresh is unavailable. Check Settings and Low Power Mode.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text(
                            "Allow this iPhone to read public commits while you’re away. iOS chooses when, while unlocked. Checks use data and share the same daily limit. No ChatGPT usage."
                        )
                    }
                }
                Section {
                    if let permission = store.channel.onReturn {
                        if let date = permission.pausedUntil, date > Date.now {
                            LabeledContent("Paused until") {
                                Text(date, format: .dateTime.month().day().hour().minute().timeZone())
                            }
                            Button("Resume checks", systemImage: "play") {
                                PublicRefresh.apply(
                                    CheckTiming(
                                        channel: channel, permission: permission, action: .resume, draft: nil),
                                    to: store)
                            }
                        } else {
                            Menu("Pause checks", systemImage: "pause") {
                                ForEach([1, 7, 30], id: \.self) { days in
                                    if let end = Calendar.current.date(
                                        byAdding: .day, value: days, to: Date.now)
                                    {
                                        Button(days == 1 ? "For one day" : "For " + String(days) + " days") {
                                            PublicRefresh.apply(
                                                CheckTiming(
                                                    channel: channel, permission: permission,
                                                    action: .pause(end), draft: nil), to: store)
                                        }
                                    }
                                }
                            }
                        }
                        if let attempted = permission.attempted {
                            LabeledContent(
                                permission.lastInBackground == true
                                    ? "Last attempt in background" : "Last attempt"
                            ) { Text(attempted.formatted()) }
                        }
                        if let next = permission.next, next > Date.now {
                            LabeledContent(
                                permission.background == true ? "Eligible again" : "Next visit after"
                            ) { Text(next.formatted()) }
                        } else if (permission.pausedUntil ?? .distantPast) <= Date.now {
                            Label(
                                permission.background == true
                                    ? "At the next opportunity"
                                    : (permission.onAppReturn == true
                                        ? "When you reopen Blot" : "On your next visit"),
                                systemImage: "arrow.turn.down.left")
                        }
                    }
                    if let prior = store.channel.nextReview(
                        for: repo, now: .now, watching: store.channel.onReturn?.alert)
                    {
                        LabeledContent("Check since") { Text(prior.through.formatted()) }
                        if let next = prior.nextReviewedStart {
                            LabeledContent("Next reviewed period starts") { Text(next.formatted()) }
                        }
                    } else {
                        Text("Waiting for a complete review.")
                    }
                    if store.channel.repositoryCheck != nil || store.channel.includeSource {
                        Text("Finish the current review before the next check.")
                    }
                } footer: {
                    Text(
                        "GitHub receives the public repository name and dates. Blot reads up to 40 default branch commits. Quiet results go to Saved checks. You review changes in this channel. Nothing goes to ChatGPT automatically."
                    )
                }
            } else {
                Text("This source has changed.")
            }
        }
        .navigationTitle("Return checks").navigationBarTitleDisplayMode(.inline)
    }
}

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
            if !store.tour { MicrosoftConnection() }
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
                    "Stop all local work and sign out? Paused tasks and earlier answers stay on this iPhone. Clear a channel in its settings to remove them.",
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

struct AccountPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var hub: WorkspaceHub
    @Environment(\.dismiss) private var dismiss
    @StateObject private var login = Login()
    @State private var saved = [SavedAccount]()
    @State private var loading = true
    @State private var newAccount = AccountSlot(id: UUID())
    @State private var pending: AccountSlot?
    @State private var signingOut: SavedAccount?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List {
                if loading || login.busy { ProgressView("Checking accounts…") }
                if let problem { Text(problem).foregroundStyle(.secondary) }
                if !saved.isEmpty {
                    Section("On this iPhone") {
                        ForEach(saved) { profile in accountRow(profile) }
                    }
                    Section {
                        Button("Add ChatGPT account", systemImage: "person.badge.plus") {
                            pending = newAccount
                        }.disabled(login.busy || loading)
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
            .toolbar { Button("Done") { dismiss() }.disabled(login.busy || loading) }
            .interactiveDismissDisabled(login.busy || loading)
            .task {
                await reloadProfiles()
                loading = false
            }
            .sheet(item: $login.browser, onDismiss: login.dismissed) { $0.ignoresSafeArea() }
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
            .alert(
                "Switch after sign-in?",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                presenting: pending
            ) { slot in
                Button("Continue with ChatGPT") { start(slot) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(
                    "After authorization, this iPhone will pause current tasks and open a separate workspace. New requests use the selected ChatGPT plan. Nothing in this workspace will be sent to that account."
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
        guard !store.testServerMode else { return }
        do {
            saved = try await store.account.profiles()
            if saved.contains(where: { $0.id == newAccount }) {
                newAccount = AccountSlot(id: UUID())
            }
        } catch {
            // An exchange may have succeeded before Keychain became unavailable.
            // Never offer a potentially registered slot as a fresh account.
            saved = []
            problem = [problem, "Unlock this iPhone and reopen accounts to check which sign-ins were saved."]
                .compactMap { $0 }.joined(separator: " ")
        }
    }

    private func canClearInterrupted(_ profile: SavedAccount) -> Bool {
        profile.requiresSignIn && !store.loading && store.accountStatus == .signedOut
    }

    private func disconnect(_ profile: SavedAccount) {
        guard !store.testServerMode, !loading, !login.busy else { return }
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
        guard !store.testServerMode, !login.busy, !loading else { return }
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
                    try await hub.activate(candidate, afterSignIn: true)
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

struct ReturnSummary: View {
    let changes: [ChannelChange]
    let window: FollowUpWindow
    private var followUp: BriefItem? { window.first }
    let now: Date
    let writing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var minimized = false
    let open: (ChannelChange) -> Void
    let review: () -> Void
    let showBrief: (UUID) -> Void
    let dismiss: () -> Void

    var body: some View {
        let overview = ReturnOverview(changes: changes, window: window)
        VStack(spacing: 0) {
            if !writing && (!changes.isEmpty || followUp != nil) {
                if minimized {
                    Button {
                        minimize(false)
                    } label: {
                        HStack(spacing: 8) {
                            if changes.first?.needsAttention == true {
                                Image(systemName: "exclamationmark.circle")
                            } else if !window.overdue.isEmpty {
                                Image(systemName: "clock")
                            }
                            Text(overview.counts).font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.leading)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                    }
                    .buttonStyle(.glass).controlSize(.large)
                    .accessibilityLabel("Show details for " + overview.counts)
                    .accessibilityValue(overview.priority ?? "")
                    .accessibilityIdentifier("expand-updates")
                    .padding(.horizontal, 12).padding(.vertical, 4)
                } else {
                    expanded(overview)
                }
            }
        }
        .onChange(of: overview) { _, _ in minimized = false }
    }

    private func minimize(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) { minimized = value }
    }

    private func expanded(_ overview: ReturnOverview) -> some View {
        let single = changes.count == 1 && followUp == nil
        return HStack(spacing: 8) {
            if let first = changes.first {
                Button {
                    if single { open(first) } else { review() }
                } label: {
                    headline(first, overview: overview)
                }
                .accessibilityHint(single ? "Open this thread." : "Review updates and upcoming follow-ups.")
                .accessibilityIdentifier(single ? "open-channel-update" : "review-channel-updates")
            } else if let followUp, let due = followUp.due {
                Button {
                    if window.count > 1 { review() } else { showBrief(followUp.id) }
                } label: {
                    row(icon: "clock", title: dueTitle(due), detail: followUp.text, menu: window.count > 1)
                }.accessibilityIdentifier("due")
            }
            if single {
                Button(action: dismiss) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Dismiss summary")
                    .accessibilityHint("Keeps decisions in Needs you.")
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    minimize(true)
                } label: {
                    Image(systemName: "chevron.up").font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Minimize summary")
                    .accessibilityHint("Keeps updates unread and follow-ups scheduled.")
                    .accessibilityIdentifier("minimize-updates")
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain).padding(.leading, 20).padding(.trailing, 12).padding(.vertical, 6)
        .background(.regularMaterial)
    }

    private func dueTitle(_ due: Date) -> String {
        if window.count > 1 { return window.heading }
        return (due < now ? "Overdue" : "Coming up") + " · " + due.formatted(.relative(presentation: .named))
    }

    private func headline(_ first: ChannelChange, overview: ReturnOverview) -> some View {
        let detail = first.summary.isEmpty ? first.prompt : first.summary
        if let followUp {
            let dueFirst = window.leads(over: first)
            let prefix = overview.priority.map { $0 + " · " } ?? ""
            return row(
                icon: dueFirst ? "clock" : "exclamationmark.circle", title: overview.counts,
                detail: prefix + (dueFirst ? followUp.text : detail), menu: true)
        }
        let count = ChannelChange.grouped(changes).count
        let title = count > 1 ? "\(count) requests" : changes.count > 1 ? overview.counts : "Since you left"
        return row(
            icon: first.needsAttention ? "exclamationmark.circle" : "text.bubble",
            title: first.needsAttention ? first.phase.rawValue + " · " + title : title,
            detail: detail, menu: changes.count > 1)
    }

    private func row(icon: String, title: String, detail: String, menu: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: menu ? "list.bullet" : "chevron.right")
                .font(.caption.bold()).foregroundStyle(.secondary).accessibilityHidden(true)
        }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }
}

struct ReturnReviewSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let review: ReturnReview
    let choose: (ReturnReview.Selection) -> Void

    var body: some View {
        NavigationStack {
            List {
                groups(review.blocked)
                reminders(review.window.overdue, title: "Overdue")
                groups(review.paused)
                reminders(review.window.next, title: "Next 24 hours")
                if review.window.count > 1, !store.tour, !store.sourceTour, !store.identityMismatch,
                    store.channel.id == review.channel, store.state.owner == review.owner,
                    store.channel.muteResults != true, store.channel.archived != true
                {
                    Section {
                        NavigationLink {
                            PlanDay(local: review.channel, finish: { dismiss() })
                        } label: {
                            Label("Plan these follow-ups", systemImage: "sun.max")
                        }.accessibilityIdentifier("plan-channel-follow-ups")
                    }
                }
                groups(review.results)
                if !store.tour, !store.sourceTour, !store.identityMismatch,
                    store.state.localCatchUp(review).count > 1
                {
                    Section {
                        NavigationLink {
                            CatchUpReview(local: review, actions: []) { target in
                                if case .catchUp(let link) = target,
                                    let change = review.changes.first(where: {
                                        $0.route.worker == link.worker && $0.generation == link.generation
                                    })
                                {
                                    choose(.result(change))
                                } else if target == nil {
                                    dismiss()
                                }
                            }
                        } label: {
                            Label("Catch up on these answers", systemImage: "text.quote")
                        }
                        .accessibilityIdentifier("catch-up-in-channel")
                    }
                }
                if !review.changes.isEmpty {
                    Section {
                        Button("Mark these updates as read", systemImage: "checkmark") { choose(.read) }
                    } footer: {
                        Text("Decisions and follow-ups stay in Needs you. New updates stay unread.")
                    }
                }
            }
            .navigationTitle(review.changes.isEmpty ? "Follow-ups" : "Since you left")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        ChannelSeal(id: review.channel, name: review.name, size: 20)
                        Text(review.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func groups(_ items: [ChannelChange.Group]) -> some View {
        ForEach(items) { group in
            Section {
                ForEach(group.results) { update in
                    Button {
                        choose(.result(update))
                    } label: {
                        let layout =
                            typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                        layout {
                            if update.needsAttention {
                                Image(
                                    systemName: update.phase == .blocked
                                        ? "exclamationmark.circle" : "pause.circle"
                                )
                                .accessibilityHidden(true)
                            } else {
                                Ink()
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                if group.results.count > 1 || !group.prompt.hasPrefix(update.role) {
                                    Text(verbatim: update.role).font(.subheadline.weight(.semibold))
                                }
                                if !update.summary.isEmpty {
                                    Text(verbatim: update.summary).lineLimit(
                                        typeSize.isAccessibilitySize ? nil : 4)
                                }
                                ViewThatFits(in: .horizontal) {
                                    HStack { status(update) }
                                    VStack(alignment: .leading) { status(update) }
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                            if !typeSize.isAccessibilitySize {
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption.weight(.medium))
                                    .foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                        }.padding(.vertical, 5).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle()).multilineTextAlignment(.leading)
                    }.buttonStyle(.plain).accessibilityHint("Opens this task in its thread.")
                        .accessibilityIdentifier("return-update-" + update.phase.rawValue)
                }
            } header: {
                Text(verbatim: group.prompt).font(.headline).textCase(nil).foregroundStyle(.primary)
            }
        }
    }

    @ViewBuilder private func status(_ update: ChannelChange) -> some View {
        Text(update.phase.rawValue)
        if let date = update.updated { Text(date, format: .dateTime.month().day().hour().minute()) }
    }

    @ViewBuilder private func reminders(_ items: [BriefItem], title: String) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    Button {
                        choose(.reminder(item))
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: item.text)
                                if let due = item.due {
                                    Text(due, format: .dateTime.weekday().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: "clock")
                        }
                        .frame(minHeight: 44).multilineTextAlignment(.leading)
                    }.buttonStyle(.plain).accessibilityHint("Opens this follow-up in the channel brief.")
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

private struct NewChannel: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = NewChannelDraft()
    @State private var failed = false
    @FocusState private var naming: Bool
    let created: () -> Void

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ChannelSeal(id: draft.id, name: draft.title, size: 40)
                        .scaleEffect(draft.title.isEmpty ? 0.7 : 1)
                        .animation(
                            reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.4),
                            value: draft.title.isEmpty)
                    TextField("Channel name", text: $draft.name)
                        .focused($naming).submitLabel(.done)
                        .accessibilityIdentifier("new-channel-name")
                }
                if !draft.title.isEmpty && !store.state.availableName(draft.title) {
                    Text("A channel already uses this name.").font(.footnote)
                }
            }
            Section {
                TextField("What should Blot look after?", text: $draft.responsibility, axis: .vertical)
                    .lineLimit(2...6).accessibilityIdentifier("new-channel-role")
                if !draft.role.isEmpty {
                    Toggle("Use in replies", isOn: $draft.useInReplies)
                }
            } header: {
                Text("Role · Optional")
            } footer: {
                if draft.role.count > 600 {
                    Text("Use 600 characters or fewer. Current length is \(draft.role.count).")
                } else if !draft.role.isEmpty {
                    Text(
                        draft.useInReplies
                            ? "OpenAI receives this role with messages you send here. It grants no access and schedules no work."
                            : "This role stays on your iPhone. Turn on Use in replies to include it in messages to Blot."
                    )
                }
            }
            ChannelSuggestionSection(draft: $draft)
        }
        .onChange(of: draft.role.isEmpty) { _, empty in
            if empty { draft.useInReplies = false }
        }
        .navigationTitle("New channel").navigationBarTitleDisplayMode(.inline)
        .defaultFocus($naming, true)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    if store.createChannel(draft) { created() } else { failed = true }
                }.disabled(!store.state.availableName(draft.title) || draft.role.count > 600)
            }
        }
        .alert("Couldn’t create this channel", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Check your account and available storage. Your text is still here.")
        }
    }
}

struct ChannelFromDraft: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let draft: ChannelDraft
    @State private var name = ""
    @FocusState private var naming: Bool
    @State private var role = false
    @State private var shared = false
    @State private var failed = false

    private var tooLong: Bool {
        draft.text.trimmingCharacters(in: .whitespacesAndNewlines).count > 600
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Channel name", text: $name)
                        .focused($naming).submitLabel(.done)
                        .accessibilityIdentifier("new-channel-name")
                    if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && !store.state.availableName(name)
                    {
                        Text("A channel already uses this name.").font(.footnote)
                    }
                }
                Section {
                    Text(draft.text).textSelection(.enabled)
                } header: {
                    Text("Draft from " + store.channel.name)
                } footer: {
                    Text(
                        "Only this text moves. Conversations, connections and preferences stay here. Nothing is sent."
                    )
                }
                Section {
                    Toggle("Make this the channel role", isOn: $role).disabled(tooLong)
                    if role { Toggle("Use in replies", isOn: $shared) }
                } footer: {
                    if tooLong {
                        Text("To use this text as a role, shorten the draft to 600 characters or fewer.")
                    } else if role {
                        Text(
                            shared
                                ? "OpenAI receives this role with each request in the new channel until you turn it off or forget it."
                                : "This role stays in the channel brief on this iPhone. Turn on Use in replies to apply it to requests."
                        )
                    } else {
                        Text("You can edit the draft in the new channel before sending.")
                    }
                }
            }
            .navigationTitle("New channel").navigationBarTitleDisplayMode(.inline)
            .defaultFocus($naming, true)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        if store.createChannel(
                            named: name, moving: draft, asRole: role, shared: role && shared)
                        {
                            dismiss()
                        } else {
                            failed = true
                        }
                    }.disabled(!store.state.availableName(name))
                }
            }
            .alert("Couldn’t move this draft", isPresented: $failed) {
                Button("Close") { dismiss() }
            } message: {
                Text("Check the original draft and available storage. Nothing moved.")
            }
        }
    }
}

struct HomeReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let request: HomeRequest
    let skip: () -> Void
    let open: (AttentionItem.Target) -> Void

    @State private var newFollowUp: BriefItem?

    private func empty(_ title: String, detail: String, canAdd: Bool = false) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                InkCompanion(writing: false, upcoming: canAdd)
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(detail).foregroundStyle(.secondary)
                if canAdd {
                    Button("Add follow-up", systemImage: "plus") {
                        newFollowUp = BriefItem(
                            kind: .commitment, text: "", due: Date.now.addingTimeInterval(3600))
                    }.buttonStyle(.glass).controlSize(.large)
                }
            }
            .multilineTextAlignment(.center).frame(maxWidth: 360).padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private var planning: some View {
        let count = DayPlan.available(in: store.state, at: .now, only: request.channelOnly ? request.id : nil)
            .count
        if count == 0 {
            empty(
                "No follow-ups due",
                detail: request.channelOnly
                    ? (store.channel.muteResults == true
                        ? "Updates are muted in this channel."
                        : "Nothing is overdue or due in the next 24 hours in " + store.channel.name + ".")
                    : "Blot checks overdue items and the next 24 hours in active, unmuted channels.",
                canAdd: store.channel.muteResults != true)
        } else {
            PlanDay(
                request: request,
                addFollowUp: {
                    newFollowUp = BriefItem(
                        kind: .commitment, text: "", due: Date.now.addingTimeInterval(3600))
                },
                finish: { dismiss() }
            )
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.homeRequest != request {
                    ContentUnavailableView(
                        "Message changed", systemImage: "pencil",
                        description: Text("Return to the conversation to review your draft."))
                } else if request.kind == .catchUp {
                    TimelineView(.everyMinute) { clock in
                        let local =
                            request.channelOnly
                            ? ReturnReview(channel: store.channel, owner: store.state.owner, now: clock.date)
                            : nil
                        let actions = store.state.catchUpActions(at: max(clock.date, Date.now)).filter {
                            !request.channelOnly || $0.id.channelID == request.id
                        }
                        let count =
                            local.map { store.state.localCatchUp($0).count } ?? store.state.catchUpCount
                        if count == 0 && actions.isEmpty {
                            empty(
                                "Nothing waiting for review",
                                detail: request.channelOnly
                                    ? (store.channel.muteResults == true
                                        ? "Updates are muted in this channel."
                                        : "You’re caught up in " + store.channel.name
                                            + ". Earlier answers are in Work and results.")
                                    : "No shared answers are waiting. To include a channel, tap its title and turn on Allow result selection. Muted and archived channels stay out."
                            )
                        } else {
                            CatchUpReview(request: request, local: local, actions: actions) { target in
                                if let target { open(target) }
                                dismiss()
                            }
                        }
                    }
                } else {
                    planning
                }
            }
            .sheet(item: $newFollowUp) { item in
                BriefEditor(channelID: request.id, item: item)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Use chat") {
                        skip()
                        dismiss()
                    }
                    .disabled(store.homeRequest != request)
                    .accessibilityHint(
                        "Return to your original message without selecting anything or sending.")
                }
            }
        }
    }
}

private struct CatchUpReview: View {
    var request: HomeRequest? = nil
    var local: ReturnReview? = nil
    @EnvironmentObject private var store: Store
    @State private var chosen: [ResultSummary] = []
    @State private var problem: String?
    @State private var expanded = false
    let actions: [AttentionItem]
    let finish: (AttentionItem.Target?) -> Void

    private func shortcut(_ item: AttentionItem) -> some View {
        Button {
            finish(item.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.channel + " · " + item.kind.label)
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: item.displayText.primary).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Open in the original channel")
    }

    var body: some View {
        let results = local.map { store.state.localCatchUp($0) } ?? store.state.catchUp
        let home = local == nil ? store.state.channels[0] : store.channel
        let stale = !chosen.allSatisfy(results.contains)
        List {
            if !actions.isEmpty {
                Section {
                    ForEach(actions.prefix(expanded ? actions.count : 3)) { item in
                        shortcut(item)
                    }
                    if actions.count > 3 {
                        Button(expanded ? "Show fewer" : "Show all " + String(actions.count)) {
                            expanded.toggle()
                        }
                    }
                } header: {
                    Text("Waiting for you")
                } footer: {
                    Text("Open an item in its channel. These items stay out of the summary.")
                }
            }
            if !results.isEmpty || stale {
                Section {
                    ForEach(results) { result in
                        row(result)
                    }
                } header: {
                    Text("Finished while you were away")
                } footer: {
                    Text(
                        local == nil
                            ? "From channels with result selection enabled. Muted and archived channels stay out."
                            : "Only answers from this channel. Preparing a draft keeps your updates unread.")
                }
                if stale {
                    Button("Remove unavailable selections") { chosen.removeAll { !results.contains($0) } }
                }
            }
        }
        .navigationTitle(local?.name ?? "Catch Up")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !results.isEmpty {
                VStack(spacing: 10) {
                    let saving = request == nil ? store.draftToSave(in: home.id) : nil
                    if request == nil && !home.emptyComposer && saving == nil {
                        Text(
                            "There’s already a draft in " + home.name
                                + ". Finish it first to prepare a summary."
                        )
                        .font(.subheadline)
                    } else {
                        Text("Pick up to four answers. Review the draft before sending to OpenAI.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button {
                            do {
                                try store.prepareCatchUp(
                                    chosen, in: home.id, saving: saving, replacing: request, from: local)
                                finish(nil)
                            } catch { problem = error.localizedDescription }
                        } label: {
                            Text((saving == nil ? "Draft in " : "Save draft and prepare in ") + home.name)
                                .font(
                                    .headline
                                )
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.glassProminent)
                            .disabled(chosen.isEmpty || stale)
                    }
                }.padding().background(.bar)
            }
        }
        .alert(
            "Draft unchanged",
            isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func row(_ result: ResultSummary) -> some View {
        let number = chosen.firstIndex(of: result).map { $0 + 1 }
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if chosen.contains(result) {
                    chosen.removeAll { $0 == result }
                } else if chosen.count < ResultLink.limit {
                    chosen.append(result)
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: number.map { String($0) + ".circle.fill" } ?? "circle")
                        .font(.title2).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        if local == nil {
                            Text(result.channelName).font(.subheadline.weight(.semibold))
                        }
                        Text(result.date, format: .relative(presentation: .named)).font(.caption)
                            .foregroundStyle(.secondary)
                        Text(verbatim: result.title).lineLimit(2).foregroundStyle(.secondary)
                        Text(verbatim: result.excerpt).lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(number == nil && chosen.count >= ResultLink.limit)
            .accessibilityValue(number.map { "Answer " + String($0) } ?? "Not selected")
            .accessibilityAddTraits(number == nil ? [] : .isSelected)
            DisclosureGroup(result.truncated ? "Review excerpt" : "Review answer") {
                Text(verbatim: result.excerpt).textSelection(.enabled).padding(.vertical, 6)
            }
            Button("Open thread", systemImage: "arrow.up.right") { finish(.catchUp(result.link)) }
                .buttonStyle(.borderless).frame(minHeight: 44)
        }.multilineTextAlignment(.leading).padding(.top, 6)
    }
}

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

private struct PlanDay: View {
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

private struct SavedCheckRow: View {
    let entry: CommitCheck

    var body: some View {
        if let rows = entry.commits, !rows.isEmpty {
            NavigationLink {
                List(rows) { CommitLinks(item: $0) }
                    .navigationTitle(entry.repo)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                summary
            }
        } else {
            summary
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(
                entry.result.record,
                systemImage: entry.result == .filtered
                    ? "tray"
                    : entry.result == .unchanged || entry.result == .reviewed
                        ? "checkmark.circle" : "exclamationmark.circle"
            )
            .font(.headline)
            Text(entry.repo)
            Text(
                entry.window.start.formatted() + " – " + entry.window.end.formatted()
            )
            .font(.subheadline).foregroundStyle(.secondary)
            if let detail = entry.result.recordDetail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Saved " + entry.date.formatted())
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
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
