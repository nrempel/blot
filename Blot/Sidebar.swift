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
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }.accessibilityIdentifier("settings")
                }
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
