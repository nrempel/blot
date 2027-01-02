import Foundation

#if os(iOS) && canImport(ActivityKit)
    import ActivityKit
#endif

enum BlotLink: Equatable, Hashable {
    case needsYou
    case channel(UUID)
    case repository(channel: UUID)
    case turn(channel: UUID, turn: UUID)
    case worker(channel: UUID, turn: UUID, worker: UUID)
    case followUp(channel: UUID, item: UUID)

    var url: URL {
        let destination: String
        switch self {
        case .needsYou: destination = "needs-you"
        case .channel(let channel): destination = "channel/\(channel)"
        case .repository(let channel): destination = "channel/\(channel)/repository"
        case .turn(let channel, let turn): destination = "turn/\(channel)/\(turn)"
        case .worker(let channel, let turn, let worker): destination = "worker/\(channel)/\(turn)/\(worker)"
        case .followUp(let channel, let item): destination = "follow-up/\(channel)/\(item)"
        }
        return URL(string: "blot://\(destination)")!
    }

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme == "blot"
        else { return nil }
        let path = components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        let repository = components.host == "channel" && path.last == "repository"
        let parts = repository ? path.dropFirst().dropLast() : path.dropFirst()
        let ids = parts.compactMap { UUID(uuidString: String($0)) }
        guard ids.count == parts.count else { return nil }
        switch (components.host, ids.count) {
        case ("needs-you", 0): self = .needsYou
        case ("channel", 1): self = repository ? .repository(channel: ids[0]) : .channel(ids[0])
        case ("turn", 2): self = .turn(channel: ids[0], turn: ids[1])
        case ("worker", 3): self = .worker(channel: ids[0], turn: ids[1], worker: ids[2])
        case ("follow-up", 2): self = .followUp(channel: ids[0], item: ids[1])
        default: return nil
        }
        guard url.absoluteString.lowercased() == self.url.absoluteString.lowercased() else { return nil }
    }
}

struct LiveAssignmentState: Codable, Hashable {
    let assignmentID: UUID
    let channelID: UUID
    let channelName: String
    let title: String
    let status: String
    let workerCount: Int
    let updatedAt: Date
    let deepLink: URL
}

struct WidgetSnapshot: Codable, Equatable {
    struct UpcomingFollowUp: Codable, Equatable {
        let activationDate: Date
        let title: String
        let channel: String
        let link: URL
    }

    struct LastAnswer: Codable, Equatable {
        let channelID: UUID
        let channelName: String
        let turnID: UUID
        let workerID: UUID
        let prompt: String
        let excerpt: String
        let date: Date
        let deepLink: URL
    }

    let needsYouCount: Int
    let needsYouHeadline: String?
    let needsYouChannel: String?
    let needsYouLink: URL
    let lastAnswer: LastAnswer?
    private let upcomingFollowUp: UpcomingFollowUp?
    private let upcomingFollowUps: [UpcomingFollowUp]?
    let updatedAt: Date

    var followUps: [UpcomingFollowUp] {
        upcomingFollowUps ?? upcomingFollowUp.map { [$0] } ?? []
    }

    func includingDueFollowUps(at date: Date) -> Self {
        let scheduled = followUps
        let due = scheduled.prefix { $0.activationDate <= date }
        guard let first = due.first else { return self }
        return Self(
            needsYouCount: needsYouCount + due.count,
            needsYouHeadline: needsYouCount == 0 ? first.title : needsYouHeadline,
            needsYouChannel: needsYouCount == 0 ? first.channel : needsYouChannel,
            needsYouLink: needsYouCount == 0 ? first.link : needsYouLink,
            lastAnswer: lastAnswer, upcomingFollowUp: nil,
            upcomingFollowUps: Array(scheduled.dropFirst(due.count)), updatedAt: updatedAt)
    }
}

#if !BLOT_WIDGET_EXTENSION
    extension BlotLink {
        static func forTarget(_ target: AttentionItem.Target) -> BlotLink {
            switch target {
            case .task(let route, _), .active(let route, _):
                return .worker(channel: route.channel, turn: route.turn, worker: route.worker)
            case .followUp(let channel, let item, _):
                return .followUp(channel: channel, item: item)
            case .repository(let channel, _, _, _):
                return .repository(channel: channel)
            case .catchUp(let link), .found(let link, _):
                return .worker(channel: link.channel, turn: link.turn, worker: link.worker)
            default:
                return .channel(target.channelID)
            }
        }
    }

    extension LiveAssignmentState {
        init?(workspace: Workspace, now: Date = .now) {
            let active = workspace.sidebar(at: now).active
            guard !active.isEmpty else { return nil }
            var dates: [UUID: Date] = [:]
            for channel in workspace.channels {
                for turn in channel.liveTurns {
                    dates[turn.id] = turn.workers.lazy.filter { $0.phase == .running }
                        .map { $0.updated ?? turn.date }.max()
                }
            }
            guard
                let assignment = active.max(by: {
                    (dates[$0.id] ?? $0.date, $0.date) < (dates[$1.id] ?? $1.date, $1.date)
                }), let lead = assignment.tasks.first
            else { return nil }
            assignmentID = assignment.id
            channelID = lead.id.channelID
            channelName = assignment.channel
            title = String(assignment.prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
            workerCount = assignment.tasks.count
            status = workerCount == 1 ? lead.status : "\(lead.status) · \(workerCount) running"
            updatedAt = dates[assignment.id] ?? assignment.date
            deepLink = BlotLink.forTarget(lead.id).url
        }
    }

    extension WidgetSnapshot {
        init(workspace: Workspace, now: Date = .now) {
            let needsYou = Attention(workspace, at: now).needsYou
            let lead = needsYou.first
            needsYouCount = needsYou.count
            needsYouHeadline = lead?.title
            needsYouChannel = lead?.channel
            needsYouLink = lead.map { BlotLink.forTarget($0.id) }?.url ?? BlotLink.needsYou.url
            lastAnswer = Self.latestAnswer(in: workspace)
            upcomingFollowUp = nil
            upcomingFollowUps = Self.scheduledFollowUps(in: workspace, now: now)
            updatedAt = now
        }

        private static func scheduledFollowUps(in workspace: Workspace, now: Date) -> [UpcomingFollowUp] {
            var scheduled = [UpcomingFollowUp]()
            for channel in workspace.channels {
                for item in channel.brief where !item.done {
                    guard let due = item.due, due > now else { continue }
                    scheduled.append(
                        UpcomingFollowUp(
                            activationDate: due, title: item.text, channel: channel.name,
                            link: BlotLink.followUp(channel: channel.id, item: item.id).url))
                }
            }
            return scheduled.sorted { $0.activationDate < $1.activationDate }
        }

        private static func latestAnswer(in workspace: Workspace) -> LastAnswer? {
            var latest: LastAnswer?
            for channel in workspace.channels where channel.archived != true {
                for turn in channel.loadedTurns {
                    for worker in turn.workers {
                        let current =
                            worker.phase == .finished
                            ? worker.answer.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                        let saved =
                            current.isEmpty
                            ? worker.savedAnswers.first {
                                ($0.phase == .finished || ($0.phase == nil && worker.phase == .finished))
                                    && $0.text.contains { !$0.isWhitespace }
                            } : nil
                        let date = saved == nil ? worker.updated ?? turn.date : saved?.date ?? turn.date
                        if let latest, latest.date >= date { continue }
                        let text = saved?.text ?? current
                        guard !text.isEmpty else { continue }
                        let excerpt = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                        latest = LastAnswer(
                            channelID: channel.id, channelName: channel.name, turnID: turn.id,
                            workerID: worker.id,
                            prompt: turn.prompt, excerpt: String(excerpt.prefix(160)), date: date,
                            deepLink: BlotLink.worker(channel: channel.id, turn: turn.id, worker: worker.id)
                                .url)
                    }
                }
            }
            return latest
        }
    }
#endif

private enum SurfacePreview {
    static let channel = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    static let assignment = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    static let answer = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    static let worker = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    static let date = Date(timeIntervalSince1970: 1_800_000_000)
}

extension LiveAssignmentState {
    static var preview: Self {
        Self(
            assignmentID: SurfacePreview.assignment, channelID: SurfacePreview.channel, channelName: "Studio",
            title: "Check the launch notes", status: "Reading notes", workerCount: 1,
            updatedAt: SurfacePreview.date,
            deepLink: BlotLink.turn(channel: SurfacePreview.channel, turn: SurfacePreview.assignment).url)
    }
}

extension WidgetSnapshot {
    static var preview: Self {
        Self(
            needsYouCount: 1, needsYouHeadline: "Review the launch checklist", needsYouChannel: "Studio",
            needsYouLink: BlotLink.channel(SurfacePreview.channel).url,
            lastAnswer: LastAnswer(
                channelID: SurfacePreview.channel, channelName: "Studio", turnID: SurfacePreview.answer,
                workerID: SurfacePreview.worker, prompt: "Summarize the design review",
                excerpt: "The layout is ready. Two labels need a final read.", date: SurfacePreview.date,
                deepLink: BlotLink.worker(
                    channel: SurfacePreview.channel, turn: SurfacePreview.answer,
                    worker: SurfacePreview.worker
                ).url),
            upcomingFollowUp: nil, upcomingFollowUps: nil, updatedAt: SurfacePreview.date)
    }
}

struct SurfaceStorage {
    let directory: URL
    private var file: URL { directory.appendingPathComponent("snapshot.json") }

    init(directory: URL = Self.resolvedDirectory()) { self.directory = directory }

    static func appGroupIdentifier(bundle: Bundle = .main) -> String? {
        if let value = bundle.object(forInfoDictionaryKey: "BLOT_APP_GROUP") as? String {
            let group = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !group.isEmpty && !group.contains("$(") && !group.contains("${") { return group }
        }
        guard var host = bundle.bundleIdentifier else { return nil }
        if bundle.bundleURL.pathExtension == "appex",
            let suffix = [".widgets", ".share"].first(where: { host.hasSuffix($0) })
        {
            host.removeLast(suffix.count)
        }
        return "group." + host
    }

    static func resolvedDirectory(
        appGroup: String? = appGroupIdentifier(), fileManager: FileManager = .default,
        fallbackBase: URL? = nil
    ) -> URL {
        #if canImport(Darwin)
            if let appGroup,
                let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            {
                return container.appendingPathComponent("BlotSurface", isDirectory: true)
            }
        #endif
        let base =
            fallbackBase ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("BlotSurface", isDirectory: true)
    }

    func write(_ snapshot: WidgetSnapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
            var folder = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
            let options: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(snapshot).write(to: file, options: options)
        #if os(iOS)
            var snapshotFile = file
            try snapshotFile.setResourceValues(values)
        #endif
    }

    func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

#if os(iOS) && canImport(ActivityKit)
    struct BlotAssignmentAttributes: ActivityAttributes {
        struct ContentState: Codable, Hashable {
            let channelName: String
            let title: String
            let status: String
            let workerCount: Int
            let deepLink: URL
            let updatedAt: Date
        }

        let assignmentID: UUID
        let channelID: UUID
    }
#endif
