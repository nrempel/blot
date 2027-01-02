import Foundation

struct ChannelChange: Identifiable, Equatable {
    let route: WorkerRoute
    let generation: UUID
    let phase: Worker.Phase
    let prompt: String
    let role: String
    let summary: String
    let updated: Date?
    var needsAttention: Bool { phase == .blocked || phase == .paused }
    var id: UUID { route.worker }

    func matches(_ channel: Channel) -> Bool {
        guard let current = route.resolve(in: channel) else { return false }
        return generation == current.generation && phase == current.phase
    }

    struct Group: Identifiable {
        let id: UUID
        let prompt: String
        var results: [ChannelChange]
    }

    static func grouped(_ changes: [Self]) -> [Group] {
        var groups = [Group]()
        var indices = [UUID: Int]()
        for change in changes {
            let turn = change.route.turn
            if let index = indices[turn] {
                groups[index].results.append(change)
            } else {
                indices[turn] = groups.count
                groups.append(Group(id: turn, prompt: change.prompt, results: [change]))
            }
        }
        return groups
    }
}

/// A compact summary belongs to exactly the updates and deadlines on screen.
/// A relative time ticking forward alone should not expand it again.
struct ReturnOverview: Equatable {
    let changes: [ChannelChange]
    private let due: [BriefItem]
    private let overdue: Int

    init(changes: [ChannelChange], window: FollowUpWindow) {
        self.changes = changes
        due = Array(window.due)
        overdue = window.overdue.count
    }

    var counts: String {
        var parts = [String]()
        if !changes.isEmpty {
            parts.append(changes.count == 1 ? "1 update" : "\(changes.count) updates")
        }
        if !due.isEmpty {
            parts.append(due.count == 1 ? "1 follow-up" : "\(due.count) follow-ups")
        }
        return parts.joined(separator: " · ")
    }

    var priority: String? {
        if changes.first?.phase == .blocked { return "Needs you" }
        if overdue > 0 { return "Overdue" }
        if changes.first?.phase == .paused { return "Interrupted" }
        if !due.isEmpty { return "Coming up" }
        return nil
    }
}

/// Freeze the list while someone reads it. Later arrivals keep their own
/// unread state, even when all of the displayed updates are acknowledged.
struct ReturnReview: Identifiable {
    let id = UUID()
    let channel: UUID
    let owner: UUID?
    let name: String
    let changes: [ChannelChange]
    let blocked: [ChannelChange.Group]
    let paused: [ChannelChange.Group]
    let results: [ChannelChange.Group]
    let window: FollowUpWindow

    init(channel: Channel, owner: UUID?, now: Date) {
        self.channel = channel.id
        self.owner = owner
        name = channel.name
        changes = channel.changes
        window = FollowUpWindow(channel, at: now)
        let groups = ChannelChange.grouped(changes)
        blocked = groups.filter { $0.results.first?.phase == .blocked }
        paused = groups.filter { $0.results.first?.phase == .paused }
        results = groups.filter { $0.results.first?.needsAttention == false }
    }

    enum Selection {
        case result(ChannelChange)
        case reminder(BriefItem)
        case read
    }

    func accepts(_ choice: Selection, in workspace: Workspace) -> Bool {
        guard workspace.owner == owner, workspace.selected == channel,
            let current = workspace.channels.first(where: { $0.id == channel })
        else { return false }
        switch choice {
        case .result(let change):
            return change.matches(current)
                && changes.contains {
                    $0.route == change.route && $0.generation == change.generation && $0.phase == change.phase
                }
        case .reminder(let entry):
            return window.due.contains(entry) && current.brief.contains(entry)
        case .read:
            return true
        }
    }
}

/// A local projection for the sidebar. Only identifiers survive navigation.
struct AttentionItem: Identifiable {
    enum Target: Hashable {
        case task(WorkerRoute, generation: UUID)
        case active(WorkerRoute, generation: UUID)
        case reading(channel: UUID, check: UUID, owner: UUID?)
        case rendering(channel: UUID, job: UUID, owner: UUID?)
        case catchUp(ResultLink)
        case found(ResultLink, owner: UUID?)
        case browser(channel: UUID, job: UUID)
        case reconnect(channel: UUID, job: UUID, stopping: Bool)
        case page(channel: UUID, job: UUID, confirmed: Date)
        case docs(channel: UUID, watch: UUID, attempted: Date)
        case repository(channel: UUID, check: UUID, stage: RepositoryCheck.Stage, permission: UUID?)
        case followUp(channel: UUID, item: UUID, due: Date)

        var channelID: UUID {
            switch self {
            case .task(let route, _), .active(let route, _): return route.channel
            case .catchUp(let link), .found(let link, _): return link.channel
            case .reading(let channel, _, _), .rendering(let channel, _, _): return channel
            case .browser(let channel, _), .reconnect(let channel, _, _): return channel
            case .page(let channel, _, _), .followUp(let channel, _, _): return channel
            case .repository(let channel, _, _, _), .docs(let channel, _, _): return channel
            }
        }

        func available(in workspace: Workspace, now: Date) -> Bool {
            guard let channel = workspace.channels.first(where: { $0.id == channelID }) else { return false }
            switch self {
            case .reading(_, let id, let owner):
                // A read may finish during dismissal. Keep the destination
                // bound to this attempt, even when a new read uses the same URL.
                return owner == workspace.owner && channel.archived != true
                    && channel.repositoryCheck?.id == id && channel.permitsReadDisplay(owner: owner)
            case .rendering(_, let id, let owner):
                guard owner == workspace.owner, channel.archived != true else { return false }
                if let job = channel.snapshotJob {
                    return job.id == id && job.owner == owner && job.channel == channel.id
                }
                return channel.browserIssue(owner: owner)?.job.id == id
            case .reconnect:
                return channel.browserRecovery(owner: workspace.owner, now: now)?.id == self
            case .browser(_, let id):
                return channel.browserIssue(owner: workspace.owner)?.job.id == id
                    || channel.pausedBrowser(owner: workspace.owner)?.id == id
            case .page:
                return channel.pageAttention(owner: workspace.owner)?.id == self
            case .docs:
                return channel.docsAttention(owner: workspace.owner)?.id == self
            case .repository:
                return channel.repositoryAttention(owner: workspace.owner)?.id == self
            case .found(let link, let owner):
                guard workspace.owner == owner, channel.allowsSidebarSearch,
                    channel.sharingGrant == link.grant
                else { return false }
                let route = WorkerRoute(channel: link.channel, turn: link.turn, worker: link.worker)
                guard let worker = route.resolve(in: channel) else { return false }
                return worker.generation == link.generation && worker.phase == .finished
                    && !worker.answer.isEmpty
            case .catchUp(let link):
                if link.grant == nil {
                    return workspace.selected == channel.id && channel.muteResults != true
                        && channel.archived != true && channel.updates?.contains(link.worker) == true
                        && workspace.reviewed(link, in: channel.id) != nil
                }
                return workspace.catchUp.contains { $0.link == link }
            case .active(let route, let generation):
                // A result can finish between the tap and the sheet dismissing.
                // Open that result, but never route to a replacement attempt.
                return route.resolve(in: channel)?.generation == generation
            case .task(let route, let generation):
                guard let worker = route.resolve(in: channel), worker.generation == generation else {
                    return false
                }
                return worker.phase == .blocked || worker.phase == .paused
            case .followUp(_, let id, let due):
                return due <= FollowUpWindow.horizon(from: now)
                    && channel.brief.contains {
                        $0.id == id && !$0.done && $0.due == due
                    }
            }
        }
    }

    // The same ordering drives both the channel preview and the filtered list.
    enum Kind: Int {
        case blocked, overdue, paused, partial, upcoming, ready

        var label: String {
            switch self {
            case .blocked: "Blocked"
            case .paused: "Interrupted"
            case .partial: "Partial results"
            case .ready: "Ready for review"
            case .overdue: "Overdue"
            case .upcoming: "Coming up"
            }
        }
    }
    let id: Target
    let channel: String
    let archived: Bool
    let title: String
    let detail: String
    let kind: Kind
    let date: Date
    var followUp: BriefItem? = nil

    // The channel preview and its shortcut must describe the same destination.
    var channelPreview: String {
        switch id {
        case .task:
            return detail.isEmpty ? title : detail
        case .followUp:
            return date.formatted(.relative(presentation: .named)) + " · " + title
        default:
            return title
        }
    }

    var shortcutLabel: String {
        let action: String
        switch id {
        case .task: action = "Open thread"
        case .followUp: action = "Open follow-up"
        case .docs: action = "Review changed excerpt"
        case .repository: action = "Review public check"
        case .page: action = "Review saved page"
        case .browser, .reconnect: action = "Open browser status"
        default: action = "Open update"
        }
        return [action + " in " + channel, kind.label, title].joined(separator: ", ")
    }

    var displayText: (primary: String, secondary: String) {
        // Worker detail explains the decision. For sources it may just be a URL.
        if case .task = id, kind == .blocked, !detail.isEmpty { return (detail, title) }
        return (title, detail)
    }
}

struct AttentionList {
    var pending: [AttentionItem] = []
    var ready: [AttentionItem] = []

    init(_ items: [AttentionItem], matching query: String = "") {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        for item in items {
            guard
                term.isEmpty || item.channel.localizedCaseInsensitiveContains(term)
                    || item.title.localizedCaseInsensitiveContains(term)
                    || item.detail.localizedCaseInsensitiveContains(term)
                    || item.kind.label.localizedCaseInsensitiveContains(term)
                    || (item.archived && "Archived".localizedCaseInsensitiveContains(term))
            else { continue }
            if item.kind == .ready {
                ready.append(item)
            } else {
                pending.append(item)
            }
        }
    }

    var isEmpty: Bool { pending.isEmpty && ready.isEmpty }
    var heading: String {
        if isEmpty { return "Needs you" }
        if pending.isEmpty { return "Ready for review · " + String(ready.count) }
        return "Needs you · " + String(pending.count)
    }

    var subtitle: String? {
        guard !pending.isEmpty, !ready.isEmpty else { return nil }
        return "Ready for review · " + String(ready.count)
    }
}

/// Reads have no chat turn. Never display draft text, page paths or the
/// name of the paired computer in the cross-channel activity list.
struct ActiveRead: Identifiable {
    let id: AttentionItem.Target
    let channel: String
    let source: String
    let status: String
}

extension Channel {
    fileprivate func permitsReadDisplay(owner: UUID?) -> Bool {
        guard let check = repositoryCheck else { return false }
        guard let permission = check.permission else { return true }
        return onReturn?.id == permission && onReturn?.owner == owner
            && onReturn?.repo == check.repo && repo == check.repo && muteResults != true
    }

    fileprivate func appendReads(to reads: inout [ActiveRead], owner: UUID?, now: Date) {
        guard archived != true else { return }
        if let check = repositoryCheck, check.active, permitsReadDisplay(owner: owner) {
            reads.append(
                ActiveRead(
                    id: .reading(channel: id, check: check.id, owner: owner), channel: name,
                    source: check.repo,
                    status: check.stage == .linking ? "Checking pull requests" : "Checking commits"))
        }
        guard let job = snapshotJob, job.channel == id, job.owner == owner,
            snapshotStopPending == nil, let progress = snapshotProgress,
            progress.step == .running || progress.step == .handedBack,
            progress.confirmed <= now, now.timeIntervalSince(progress.confirmed) < 90,
            let host = URL(string: job.address)?.host
        else { return }
        reads.append(
            ActiveRead(
                id: .rendering(channel: id, job: job.id, owner: owner), channel: name,
                source: host,
                status: "Browser running · Confirmed "
                    + progress.confirmed.formatted(date: .omitted, time: .standard)))
    }
}

struct ActiveAssignment: Identifiable {
    struct TaskRow: Identifiable {
        let id: AttentionItem.Target
        let name: String?
        let status: String
    }
    let id: UUID
    let channel: String
    let archived: Bool
    let number: Int
    let prompt: String
    let date: Date
    let tasks: [TaskRow]

    var label: String {
        let time = date.formatted(
            date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated,
            time: .shortened)
        return channel + (archived ? " · Archived" : "") + " · #" + String(number) + " · " + time
    }
}

extension Channel {
    // Compare only the captured title and text. A stale or partial read
    // cannot establish that the scheduled check matched the saved copy.
    var quietPageMatch: Bool {
        guard let job = snapshotJob, job.quietIfMatching == true, let due = job.scheduledDate,
            job.channel == id, let saved = comparisonPage, let old = saved.source,
            let incoming = snapshotProgress?.preview, let new = incoming.source,
            job.address == new.address, old.address == new.address, new.link != nil,
            new.fetched >= due, new.fetched > old.fetched, old.canCompareQuietly, new.canCompareQuietly
        else { return false }
        return old.title == new.title && saved.text == incoming.text
    }

    var snapshotQuestion: SavedDraft? {
        guard snapshotJob != nil, let snapshotQuestionID else { return nil }
        return savedDrafts?.first { $0.id == snapshotQuestionID }
    }

    // Only completed remote jobs need a prompt. Local imports already went
    // through the picker and stay available from the original channel.
    func pageAttention(owner: UUID?) -> AttentionItem? {
        guard muteResults != true, archived != true, let job = snapshotJob,
            job.owner == owner, job.channel == id, let progress = snapshotProgress,
            let file = progress.preview, let source = file.source,
            source.address == job.address, source.link != nil, !quietPageMatch
        else { return nil }
        let comparison = PageComparison(saved: comparisonPage, incoming: file)
        return AttentionItem(
            id: .page(channel: id, job: job.id, confirmed: progress.confirmed),
            channel: name, archived: false,
            title: comparison?.summary
                ?? (job.scheduledDate == nil ? "Review page" : "Review scheduled read"),
            detail: snapshotQuestion?.text ?? job.address, kind: .ready, date: progress.confirmed)
    }

    func docsAttention(owner: UUID?) -> AttentionItem? {
        guard muteResults != true, archived != true, let watch = docsWatch,
            watch.owner == owner, watch.channel == id, let pending = watch.pending,
            let link = watch.baseline.documentation?.link, pending.documentation?.link == link
        else { return nil }
        return AttentionItem(
            id: .docs(channel: id, watch: watch.id, attempted: watch.attempted),
            channel: name, archived: false, title: "OpenAI Docs excerpt changed",
            detail: watch.baseline.name, kind: .ready, date: watch.attempted)
    }

    func repositoryAttention(owner: UUID?) -> AttentionItem? {
        guard let check = repositoryCheck, selection == nil else { return nil }
        let kind: AttentionItem.Kind
        if let issue = check.attentionKind {
            kind = issue
        } else {
            guard check.stage == .ready, muteResults != true, archived != true else { return nil }
            if check.remainingDates == true {
                guard check.rows != nil else { return nil }
            } else if check.permission == nil {
                guard let question = check.questionID,
                    savedDrafts?.contains(where: { $0.id == question }) == true,
                    check.rows != nil
                else { return nil }
            } else {
                guard let rule = onReturn, rule.owner == owner, rule.id == check.permission,
                    rule.repo == repo, rule.repo == check.repo,
                    check.rows?.contains(where: { $0.reviewedBefore != true }) == true
                else { return nil }
            }
            kind = .ready
        }
        return AttentionItem(
            id: .repository(
                channel: id, check: check.id, stage: check.stage,
                permission: kind == .ready ? check.permission : nil),
            channel: name, archived: archived == true, title: check.summary,
            detail: kind == .ready ? check.repo + " · " + check.range : check.message ?? check.range,
            kind: kind, date: check.window.end)
    }
}

extension Workspace {
    func attention(at now: Date) -> [AttentionItem] { sidebar(at: now).attention }

    // A schedule confirms a time, never that execution has started.
    // When the receipt goes stale, Needs you takes over the same job.
    func scheduledReads(at now: Date) -> [ActiveRead] {
        var upcoming: [(Date, ActiveRead)] = []
        for channel in channels {
            guard channel.archived != true, let job = channel.snapshotJob,
                job.owner == owner, job.channel == channel.id,
                let due = job.scheduledDate, let progress = channel.snapshotProgress,
                progress.step == .scheduled, progress.preview == nil,
                channel.browserRecovery(owner: owner, now: now) == nil,
                let host = URL(string: job.address)?.host
            else { continue }
            let time = due.formatted(.dateTime.month().day().hour().minute().timeZone())
            let status = due > now ? time : "Due " + time + " · Awaiting confirmation"
            let read = ActiveRead(
                id: .rendering(channel: channel.id, job: job.id, owner: owner),
                channel: channel.name, source: host, status: status)
            upcoming.append((due, read))
        }
        return upcoming.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    func sidebar(at now: Date) -> (
        attention: [AttentionItem], active: [ActiveAssignment], reads: [ActiveRead]
    ) {
        var reads = [ActiveRead]()
        var result: [AttentionItem] = []
        var active: [ActiveAssignment] = []
        for channel in channels {
            channel.appendReads(to: &reads, owner: owner, now: now)
            if let recovery = channel.browserRecovery(owner: owner, now: now) {
                result.append(recovery)
            }
            if let job = channel.pausedBrowser(owner: owner), let progress = channel.snapshotProgress,
                let screen = progress.screen
            {
                result.append(
                    AttentionItem(
                        id: .browser(channel: channel.id, job: job.id),
                        channel: channel.name, archived: channel.archived == true,
                        title: screen.allows(.finish, now: now)
                            ? "Choose a browser screen" : "Check browser status",
                        detail: job.address, kind: .blocked, date: progress.confirmed))
            }
            if let failure = channel.browserIssue(owner: owner) {
                result.append(
                    AttentionItem(
                        id: .browser(channel: channel.id, job: failure.job.id),
                        channel: channel.name, archived: channel.archived == true,
                        title: failure.reason.message, detail: failure.job.address,
                        kind: .blocked, date: failure.confirmed ?? failure.job.scheduledDate ?? .distantPast))
            }
            if let docs = channel.docsAttention(owner: owner) { result.append(docs) }
            if let page = channel.pageAttention(owner: owner) { result.append(page) }
            if let review = channel.repositoryAttention(owner: owner) { result.append(review) }
            for (index, turn) in channel.liveTurns.enumerated() {
                var tasks: [ActiveAssignment.TaskRow] = []
                for worker in turn.workers {
                    guard worker.phase == .running || worker.phase == .blocked || worker.phase == .paused
                    else { continue }
                    let route = WorkerRoute(channel: channel.id, turn: turn.id, worker: worker.id)
                    if worker.phase == .running {
                        tasks.append(
                            .init(
                                id: .active(route, generation: worker.generation),
                                name: turn.workers.count > 1 ? worker.title : nil, status: worker.note))
                        continue
                    }
                    let title = turn.workers.count == 1 ? turn.prompt : worker.title + " · " + turn.prompt
                    result.append(
                        AttentionItem(
                            id: .task(route, generation: worker.generation), channel: channel.name,
                            archived: channel.archived == true, title: String(title.prefix(160)),
                            detail: worker.note, kind: worker.phase == .blocked ? .blocked : .paused,
                            date: worker.updated ?? turn.date))
                }
                if !tasks.isEmpty {
                    active.append(
                        ActiveAssignment(
                            id: turn.id, channel: channel.name,
                            archived: channel.archived == true, number: index + 1,
                            prompt: String(turn.prompt.prefix(160)),
                            date: turn.date, tasks: tasks))
                }
            }
            for item in channel.brief where !item.done {
                guard let due = item.due, due <= FollowUpWindow.horizon(from: now) else { continue }
                result.append(
                    AttentionItem(
                        id: .followUp(channel: channel.id, item: item.id, due: due), channel: channel.name,
                        archived: channel.archived == true, title: item.text,
                        detail: due.formatted(date: .abbreviated, time: .shortened),
                        kind: due < now ? .overdue : .upcoming, date: due, followUp: item))
            }
        }
        result.sort {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            if $0.kind == .ready { return $0.date > $1.date }
            return $0.date < $1.date
        }
        active.sort { $0.date > $1.date }
        return (result, active, reads)
    }
}
