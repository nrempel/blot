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

struct Attention {
    let needsYou: [AttentionItem]
    let sinceYouLeft: [AttentionItem]

    struct Transcript {
        let needsYou: [UUID: [AttentionItem]]
        let sinceYouLeft: [UUID: [AttentionItem]]

        init(_ workspace: Workspace) {
            var needsYou: [UUID: [AttentionItem]] = [:]
            var sinceYouLeft: [UUID: [AttentionItem]] = [:]
            for channel in workspace.channels {
                needsYou[channel.id] = channel.liveTurns.flatMap { turn in
                    turn.workers.compactMap { channel.workerAttention($0, in: turn) }
                }
                if channel.muteResults != true && channel.archived != true {
                    sinceYouLeft[channel.id] = channel.unseenAnswers
                }
            }
            self.needsYou = needsYou
            self.sinceYouLeft = sinceYouLeft
        }
    }

    init(_ workspace: Workspace, at now: Date, transcript: Transcript? = nil) {
        let transcript = transcript ?? Transcript(workspace)
        var needsYou = [AttentionItem]()
        var sinceYouLeft = [AttentionItem]()
        for channel in workspace.channels {
            let showsUpdates = channel.muteResults != true && channel.archived != true
            for item in channel.sourceAttention(owner: workspace.owner, now: now, includingNotices: true) {
                if channel.isAttentionNotice(item) {
                    if showsUpdates, let receipt = AttentionNoticeReceipt(item),
                        channel.seenAttentionNotices?.contains(receipt) != true
                    {
                        sinceYouLeft.append(item)
                    }
                } else if item.date <= now {
                    needsYou.append(item)
                }
            }
            needsYou.append(contentsOf: (transcript.needsYou[channel.id] ?? []).filter { $0.date <= now })
            needsYou.append(contentsOf: channel.hostedAttention.filter { $0.date <= now })
            for proposal in channel.writes ?? []
            where proposal.channel == channel.id && proposal.needsDecision && proposal.created <= now {
                needsYou.append(
                    AttentionItem(
                        id: .write(channel: channel.id, proposal: proposal.id, revision: proposal.revision),
                        channel: channel.name, archived: channel.archived == true,
                        title: proposal.attentionTitle,
                        detail: "", kind: .blocked, date: proposal.created))
            }
            for entry in channel.brief where !entry.done {
                if let due = entry.due, due <= now {
                    needsYou.append(channel.followUpAttention(entry, due: due, kind: .overdue))
                }
            }
            sinceYouLeft.append(contentsOf: transcript.sinceYouLeft[channel.id] ?? [])
        }
        self.needsYou = needsYou.sorted { $0.date < $1.date }
        self.sinceYouLeft = sinceYouLeft.sorted { $0.date > $1.date }
    }

    private init(needsYou: [AttentionItem], sinceYouLeft: [AttentionItem]) {
        self.needsYou = needsYou
        self.sinceYouLeft = sinceYouLeft
    }

    var isEmpty: Bool { needsYou.isEmpty && sinceYouLeft.isEmpty }

    func inChannel(_ id: UUID) -> Self {
        Self(
            needsYou: needsYou.filter { $0.id.channelID == id },
            sinceYouLeft: sinceYouLeft.filter { $0.id.channelID == id })
    }

    func matching(_ query: String) -> Self {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(
            needsYou: needsYou.filter { $0.matches(term) },
            sinceYouLeft: sinceYouLeft.filter { $0.matches(term) })
    }

    func visibleInlineAnswers(in channel: Channel, visible: Set<AttentionItem.Target>) -> [ChannelChange] {
        guard !visible.isEmpty else { return [] }
        let targets = Set(sinceYouLeft.map(\.id)).intersection(visible)
        guard !targets.isEmpty else { return [] }
        return channel.changes.filter {
            !$0.needsAttention && targets.contains(.active($0.route, generation: $0.generation))
        }
    }
}

enum AttentionNoticeReceipt: Codable, Hashable {
    enum DocsOutcome: String, Codable { case changed, failed, missing }

    case browser(UUID, Date)
    case page(UUID, Date)
    case docs(UUID, Date, DocsOutcome?)
    case repository(UUID, RepositoryCheck.Stage, UUID?, Date)

    init?(_ item: AttentionItem) {
        switch item.id {
        case .browser(_, let id): self = .browser(id, item.date)
        case .page(_, let id, let confirmed): self = .page(id, confirmed)
        case .docs(_, let id, let attempted):
            guard let outcome = item.docsOutcome else { return nil }
            self = .docs(id, attempted, outcome)
        case .repository(_, let id, let stage, let permission):
            self = .repository(id, stage, permission, item.date)
        default: return nil
        }
    }
}

/// Only identifiers survive navigation.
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
        case write(channel: UUID, proposal: UUID, revision: UUID)
        case hosted(channel: UUID, work: UUID, schedule: Bool)

        var cardID: UUID {
            switch self {
            case .task(let route, _), .active(let route, _): route.turn
            case .catchUp(let link), .found(let link, _): link.turn
            case .reading(_, let id, _), .rendering(_, let id, _), .browser(_, let id),
                .reconnect(_, let id, _),
                .page(_, let id, _), .docs(_, let id, _), .repository(_, let id, _, _),
                .followUp(_, let id, _),
                .write(_, let id, _), .hosted(_, let id, _):
                id
            }
        }

        var needsInlineCard: Bool {
            switch self {
            case .task, .active, .catchUp, .found, .write, .hosted: false
            default: true
            }
        }

        func isVisible(cards: Set<UUID>, answers: Set<Self>) -> Bool {
            if case .active = self { return answers.contains(self) }
            return cards.contains(cardID)
        }

        var channelID: UUID {
            switch self {
            case .task(let route, _), .active(let route, _): return route.channel
            case .catchUp(let link), .found(let link, _): return link.channel
            case .reading(let channel, _, _), .rendering(let channel, _, _): return channel
            case .browser(let channel, _), .reconnect(let channel, _, _): return channel
            case .page(let channel, _, _), .followUp(let channel, _, _): return channel
            case .repository(let channel, _, _, _), .docs(let channel, _, _): return channel
            case .write(let channel, _, _), .hosted(let channel, _, _): return channel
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
                return channel.docsAttention(owner: workspace.owner, includingNotices: true)?.id == self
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
            case .write(_, let id, let revision):
                return channel.writes?.contains {
                    $0.id == id && $0.channel == channel.id && $0.revision == revision && $0.needsDecision
                } == true
            case .hosted:
                return channel.hostedAttention.contains { $0.id == self && $0.date <= now }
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
    var docsOutcome: AttentionNoticeReceipt.DocsOutcome? = nil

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
        case .write: action = "Open decision"
        default: action = "Open update"
        }
        return [action + " in " + channel, kind.label, title].joined(separator: ", ")
    }

    var displayText: (primary: String, secondary: String) {
        // Worker detail explains the decision. For sources it may just be a URL.
        if case .task = id, kind == .blocked, !detail.isEmpty { return (detail, title) }
        return (title, detail)
    }

    fileprivate func matches(_ term: String) -> Bool {
        term.isEmpty || channel.localizedCaseInsensitiveContains(term)
            || title.localizedCaseInsensitiveContains(term)
            || detail.localizedCaseInsensitiveContains(term)
            || kind.label.localizedCaseInsensitiveContains(term)
            || (archived && "Archived".localizedCaseInsensitiveContains(term))
    }
}

struct AttentionList {
    var pending: [AttentionItem] = []
    var ready: [AttentionItem] = []

    init(_ items: [AttentionItem], matching query: String = "") {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        for item in items {
            guard item.matches(term) else { continue }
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

    func docsAttention(owner: UUID?, includingNotices: Bool = false) -> AttentionItem? {
        guard muteResults != true, archived != true, let watch = docsWatch,
            watch.owner == owner, watch.channel == id,
            let link = watch.baseline.documentation?.link
        else { return nil }
        let title: String
        let outcome: AttentionNoticeReceipt.DocsOutcome
        switch watch.outcome {
        case .changed(let pending) where pending.documentation?.link == link:
            title = "OpenAI Docs excerpt changed"
            outcome = .changed
        case .failed, .missing:
            guard includingNotices, let notice = watch.notice else { return nil }
            title = notice
            outcome = watch.outcome == .failed ? .failed : .missing
        default: return nil
        }
        return AttentionItem(
            id: .docs(channel: id, watch: watch.id, attempted: watch.attempted),
            channel: name, archived: false, title: title,
            detail: watch.baseline.name, kind: .ready, date: watch.attempted, docsOutcome: outcome)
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

    fileprivate func sourceAttention(owner: UUID?, now: Date, includingNotices: Bool = false)
        -> [AttentionItem]
    {
        var items = [AttentionItem]()
        if let recovery = browserRecovery(owner: owner, now: now) { items.append(recovery) }
        if let job = pausedBrowser(owner: owner), let progress = snapshotProgress,
            let screen = progress.screen
        {
            items.append(
                AttentionItem(
                    id: .browser(channel: id, job: job.id), channel: name, archived: archived == true,
                    title: screen.allows(.finish, now: now)
                        ? "Choose a browser screen" : "Check browser status",
                    detail: job.address, kind: .blocked, date: progress.confirmed))
        }
        if let failure = browserIssue(owner: owner) {
            items.append(
                AttentionItem(
                    id: .browser(channel: id, job: failure.job.id), channel: name, archived: archived == true,
                    title: failure.reason.message, detail: failure.job.address, kind: .blocked,
                    date: failure.confirmed ?? failure.job.scheduledDate ?? .distantPast))
        }
        if let docs = docsAttention(owner: owner, includingNotices: includingNotices) { items.append(docs) }
        if let page = pageAttention(owner: owner) { items.append(page) }
        if let review = repositoryAttention(owner: owner) {
            if includingNotices {
                guard let check = repositoryCheck,
                    check.permission == nil || permitsReadDisplay(owner: owner),
                    review.kind != .ready || check.rows?.isEmpty == false
                else { return items }
            }
            items.append(review)
        }
        return items
    }

    fileprivate func isAttentionNotice(_ item: AttentionItem) -> Bool {
        switch item.id {
        case .browser:
            guard let failure = snapshotFailure, snapshotJob == nil else { return false }
            return savedDrafts?.contains { $0.id == failure.questionID } != true
        case .repository:
            return item.kind == .ready || repositoryCheck?.permission != nil
        default:
            return item.kind == .ready
        }
    }

    func attentionNoticeReceipts(owner: UUID?, at now: Date) -> Set<AttentionNoticeReceipt> {
        Set(
            sourceAttention(owner: owner, now: now, includingNotices: true).filter(isAttentionNotice)
                .compactMap(AttentionNoticeReceipt.init))
    }

    var hostedAttention: [AttentionItem] {
        guard archived != true else { return [] }
        let tasks = (computerTasks ?? []).filter { $0.state == .needsYou }
        let runs = tasks.map {
            AttentionItem(
                id: .hosted(channel: id, work: $0.id, schedule: false), channel: name, archived: false,
                title: String($0.prompt.prefix(160)), detail: $0.sourceLabel, kind: .blocked, date: $0.updated
            )
        }
        let jobs = (computerSchedules ?? []).filter { job in
            job.status.word == .needsYou && !tasks.contains { $0.schedule == job.id }
        }.map {
            AttentionItem(
                id: .hosted(channel: id, work: $0.id, schedule: true), channel: name, archived: false,
                title: String($0.prompt.prefix(160)), detail: $0.sourceLabel, kind: .blocked,
                date: $0.checked ?? $0.created)
        }
        return runs + jobs
    }

    fileprivate func workerAttention(_ worker: Worker, in turn: Turn) -> AttentionItem? {
        guard worker.phase == .blocked || worker.phase == .paused else { return nil }
        let route = WorkerRoute(channel: id, turn: turn.id, worker: worker.id)
        let title = turn.workers.count == 1 ? turn.prompt : worker.title + " · " + turn.prompt
        return AttentionItem(
            id: .task(route, generation: worker.generation), channel: name,
            archived: archived == true, title: String(title.prefix(160)),
            detail: worker.note, kind: worker.phase == .blocked ? .blocked : .paused,
            date: worker.updated ?? turn.date)
    }

    fileprivate func followUpAttention(
        _ entry: BriefItem, due: Date, kind: AttentionItem.Kind
    ) -> AttentionItem {
        AttentionItem(
            id: .followUp(channel: id, item: entry.id, due: due), channel: name,
            archived: archived == true, title: entry.text,
            detail: due.formatted(date: .abbreviated, time: .shortened),
            kind: kind, date: due, followUp: entry)
    }

    fileprivate var unseenAnswers: [AttentionItem] {
        guard updates?.isEmpty == false else { return [] }
        let dates = Dictionary(turns.map { ($0.id, $0.date) }, uniquingKeysWith: { first, _ in first })
        return changes.compactMap { change in
            guard change.phase == .finished || change.phase == .partial else { return nil }
            return AttentionItem(
                id: .active(change.route, generation: change.generation), channel: name,
                archived: false, title: change.prompt, detail: change.summary, kind: .ready,
                date: change.updated ?? dates[change.route.turn] ?? .distantPast)
        }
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
            result.append(contentsOf: channel.sourceAttention(owner: owner, now: now))
            for (index, turn) in channel.liveTurns.enumerated() {
                var tasks: [ActiveAssignment.TaskRow] = []
                for worker in turn.workers {
                    if worker.phase == .running {
                        let route = WorkerRoute(channel: channel.id, turn: turn.id, worker: worker.id)
                        tasks.append(
                            .init(
                                id: .active(route, generation: worker.generation),
                                name: turn.workers.count > 1 ? worker.title : nil, status: worker.note))
                    } else if let item = channel.workerAttention(worker, in: turn) {
                        result.append(item)
                    }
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
                    channel.followUpAttention(item, due: due, kind: due < now ? .overdue : .upcoming))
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
