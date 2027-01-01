import Foundation

/// Per-channel opt-in local notification preferences.
/// All categories start off so Blot never requests notification permission until
/// the user turns on an update.
struct ChannelNotifications: Codable, Equatable {
    var workFinished: Bool = false
    var needsDecision: Bool = false
    var dueReminders: Bool = false

    var anyEnabled: Bool { workFinished || needsDecision || dueReminders }

    var activeCount: Int {
        [workFinished, needsDecision, dueReminders].filter { $0 }.count
    }

    var summaryLabel: String {
        switch activeCount {
        case 0: return "Off"
        case 3: return "All on"
        default: return "\(activeCount) on"
        }
    }
}

/// Workspace-wide quiet hours window.
/// Proactive updates triggered during quiet hours wait until quiet hours end.
struct QuietHours: Codable, Equatable {
    var enabled: Bool = false
    /// Minutes since midnight (0...1439) in `timeZone`.
    var startMinutes: Int = 22 * 60
    var endMinutes: Int = 7 * 60
    var timeZoneIdentifier: String?

    var timeZone: TimeZone {
        timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    static func clamp(_ minutes: Int) -> Int {
        let remainder = minutes % 1440
        return remainder < 0 ? remainder + 1440 : remainder
    }

    var normalizedStart: Int { Self.clamp(startMinutes) }
    var normalizedEnd: Int { Self.clamp(endMinutes) }

    var isValidWindow: Bool {
        enabled && normalizedStart != normalizedEnd
    }

    func calendar(using base: Calendar? = nil) -> Calendar {
        var value = base ?? Calendar(identifier: .gregorian)
        value.timeZone = timeZone
        return value
    }

    func isQuiet(at date: Date, calendar base: Calendar? = nil) -> Bool {
        guard isValidWindow else { return false }
        let cal = calendar(using: base)
        let components = cal.dateComponents([.hour, .minute], from: date)
        let current = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let start = normalizedStart
        let end = normalizedEnd
        if start < end {
            return current >= start && current < end
        } else {
            return current >= start || current < end
        }
    }

    /// Returns `date` when outside quiet hours, or the next moment quiet hours end.
    func nextDeliveryDate(after date: Date, calendar base: Calendar? = nil) -> Date {
        guard isQuiet(at: date, calendar: base) else { return date }
        let cal = calendar(using: base)
        let end = normalizedEnd
        let target = DateComponents(
            timeZone: cal.timeZone,
            hour: end / 60,
            minute: end % 60,
            second: 0
        )
        return cal.nextDate(
            after: date,
            matching: target,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) ?? date
    }

    func date(forMinutes minutes: Int, reference: Date = Date(), calendar base: Calendar? = nil) -> Date {
        let cal = calendar(using: base)
        let clamped = Self.clamp(minutes)
        var components = cal.dateComponents([.year, .month, .day], from: reference)
        components.hour = clamped / 60
        components.minute = clamped % 60
        components.second = 0
        return cal.date(from: components) ?? reference
    }

    static func minutes(from date: Date, timeZone: TimeZone = .current) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let components = cal.dateComponents([.hour, .minute], from: date)
        return clamp((components.hour ?? 0) * 60 + (components.minute ?? 0))
    }
}

/// A privacy-preserving local notification payload for a proactive update.
/// Identifiers and userInfo contain only opaque UUIDs; notification text never
/// includes secrets, prompts, answers, or channel names by default.
struct ProactiveNotification: Equatable, Hashable, Codable {
    enum Kind: String, Codable, Equatable, Hashable, Sendable {
        case workFinished = "work"
        case needsDecision = "decision"
        case dueReminder = "due"
    }

    let kind: Kind
    let channelID: UUID
    let itemID: UUID
    let attemptID: UUID?
    /// Nil means deliver immediately; non-nil schedules for that date (future due date or quiet-hours end).
    let deliverAt: Date?
    let deduplicationKey: String

    var identifier: String {
        "proactive.\(kind.rawValue).\(itemID.uuidString)"
    }

    /// Private by default: never includes secrets, credentials, channel names, or message content.
    var body: String {
        switch kind {
        case .workFinished:
            return "Assigned work finished in Blot."
        case .needsDecision:
            return "A decision is waiting in Blot."
        case .dueReminder:
            return "A reminder or routine is due in Blot."
        }
    }

    var userInfo: [String: String] {
        var info = ["channel": channelID.uuidString]
        if let attemptID { info["attempt"] = attemptID.uuidString }
        return info
    }

    func calendarComponents(in timeZone: TimeZone = .current) -> DateComponents? {
        guard let deliverAt else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var parts = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: deliverAt)
        parts.timeZone = timeZone
        return parts
    }

    func tap() -> ReminderTap? {
        ReminderTap(identifier: identifier, attempt: attemptID?.uuidString)
    }

    static func parse(identifier: String) -> (kind: Kind, id: UUID)? {
        guard identifier.hasPrefix("proactive.") else { return nil }
        let rest = identifier.dropFirst("proactive.".count)
        guard let dot = rest.firstIndex(of: ".") else { return nil }
        let kindRaw = String(rest[..<dot])
        let idRaw = String(rest[rest.index(after: dot)...])
        guard let kind = Kind(rawValue: kindRaw), let id = UUID(uuidString: idRaw) else {
            return nil
        }
        return (kind, id)
    }
}

/// Deep-link destination resolved from a proactive notification tap against
/// the current workspace. Never crosses accounts or reopens completed items.
enum ProactiveRoute: Equatable, Sendable {
    case workerThread(WorkerRoute)
    case turn(channel: UUID, turn: UUID)
    case followUp(channel: UUID, item: UUID)
    case routine(channel: UUID)
    case resolved(message: String)
    case unavailable
}

extension Workspace {
    func proactiveRoute(for tap: ReminderTap) -> ProactiveRoute {
        guard let kind = tap.proactiveKind else { return .unavailable }
        switch kind {
        case .workFinished:
            for channel in channels {
                guard let turn = channel.turns.first(where: { $0.id == tap.id }) else { continue }
                if let attempt = tap.attempt,
                    let worker = turn.workers.first(where: { $0.generation == attempt })
                {
                    return .workerThread(WorkerRoute(channel: channel.id, turn: turn.id, worker: worker.id))
                }
                return .turn(channel: channel.id, turn: turn.id)
            }
            return .unavailable

        case .needsDecision:
            for channel in channels {
                guard let turn = channel.turns.first(where: { $0.id == tap.id }) else { continue }
                if let attempt = tap.attempt,
                    let worker = turn.workers.first(where: {
                        $0.generation == attempt && [.blocked, .paused, .partial].contains($0.phase)
                    })
                {
                    return .workerThread(WorkerRoute(channel: channel.id, turn: turn.id, worker: worker.id))
                }
                if let blocking = turn.workers.first(where: {
                    [.blocked, .paused, .partial].contains($0.phase)
                }) {
                    return .workerThread(WorkerRoute(channel: channel.id, turn: turn.id, worker: blocking.id))
                }
                // Decision was resolved elsewhere; open the turn so the user sees current state.
                return .turn(channel: channel.id, turn: turn.id)
            }
            return .unavailable

        case .dueReminder:
            for channel in channels {
                if let item = channel.brief.first(where: { $0.reminderID == tap.id || $0.id == tap.id }) {
                    guard item.kind == .commitment else { return .unavailable }
                    if item.done {
                        return .resolved(message: "That follow-up is already complete.")
                    }
                    return .followUp(channel: channel.id, item: item.id)
                }
                if let rule = channel.onReturn, rule.id == tap.id {
                    return .routine(channel: channel.id)
                }
            }
            return .unavailable
        }
    }
}

/// Deterministic, portable planner for proactive local notifications.
/// Handles per-channel settings, quiet hours deferral, turn-level bundling,
/// deduplication, and cancellation of resolved or disabled items.
struct ProactiveScheduler {
    struct Plan: Equatable {
        var schedule: [ProactiveNotification] = []
        var cancel: [String] = []
    }

    private(set) var deliveredKeys = Set<String>()
    private(set) var scheduled = [String: ProactiveNotification]()

    mutating func reset() {
        deliveredKeys.removeAll()
        scheduled.removeAll()
    }

    /// Record existing completed/blocked turns as already seen so turning on
    /// notifications or reopening the app never replays stale work.
    mutating func markExistingWorkSeen(in workspace: Workspace, channelID: UUID? = nil) {
        for channel in workspace.channels {
            if let channelID, channel.id != channelID { continue }
            for turn in channel.turns {
                if let decisionKey = Self.decisionKey(channelID: channel.id, turn: turn) {
                    deliveredKeys.insert(decisionKey.key)
                }
                if let workKey = Self.workFinishedKey(channelID: channel.id, turn: turn) {
                    deliveredKeys.insert(workKey.key)
                }
            }
        }
    }

    mutating func evaluate(
        workspace: Workspace,
        now: Date,
        inBackground: Bool = false,
        calendar: Calendar? = nil,
        suppressedTurns: Set<UUID> = [],
        existingPendingIdentifiers: Set<String> = []
    ) -> Plan {
        let quiet = workspace.quietHours ?? QuietHours()

        // Any previously scheduled timed notification whose delivery time has passed
        // has already been delivered by the OS; record it so it never fires again.
        for (identifier, previous) in scheduled {
            if let deliverAt = previous.deliverAt, deliverAt <= now {
                deliveredKeys.insert(previous.deduplicationKey)
                scheduled.removeValue(forKey: identifier)
            }
        }

        var desired = [String: ProactiveNotification]()

        for channel in workspace.channels where channel.archived != true {
            guard let prefs = channel.notifications, prefs.anyEnabled else { continue }

            // 1. Due reminders and routines (always scheduled even if channel is currently open,
            //    unless already due right now while viewing the channel in foreground).
            if prefs.dueReminders {
                for item in channel.upcoming {
                    guard let dueDate = item.due else { continue }
                    let key =
                        "due.\(channel.id.uuidString).\(item.reminderID.uuidString).\(Int(dueDate.timeIntervalSince1970))"
                    let deliverAt: Date?
                    if dueDate <= now {
                        if !inBackground && workspace.selected == channel.id
                            && !quiet.isQuiet(at: now, calendar: calendar)
                        {
                            deliveredKeys.insert(key)
                            continue
                        }
                        deliverAt =
                            quiet.isQuiet(at: now, calendar: calendar)
                            ? quiet.nextDeliveryDate(after: now, calendar: calendar)
                            : nil
                    } else {
                        deliverAt = quiet.nextDeliveryDate(after: dueDate, calendar: calendar)
                    }
                    let notice = ProactiveNotification(
                        kind: .dueReminder,
                        channelID: channel.id,
                        itemID: item.reminderID,
                        attemptID: nil,
                        deliverAt: deliverAt,
                        deduplicationKey: key
                    )
                    desired[notice.identifier] = notice
                }

                if let rule = channel.onReturn, let nextRun = rule.next {
                    let effectiveDue = max(nextRun, rule.pausedUntil ?? .distantPast)
                    let key =
                        "due.routine.\(channel.id.uuidString).\(rule.id.uuidString).\(Int(effectiveDue.timeIntervalSince1970))"
                    let deliverAt: Date?
                    if effectiveDue <= now {
                        if !inBackground && workspace.selected == channel.id
                            && !quiet.isQuiet(at: now, calendar: calendar)
                        {
                            // User is already looking at this channel in foreground.
                            deliveredKeys.insert(key)
                            deliverAt = nil
                        } else {
                            deliverAt =
                                quiet.isQuiet(at: now, calendar: calendar)
                                ? quiet.nextDeliveryDate(after: now, calendar: calendar)
                                : nil
                            let notice = ProactiveNotification(
                                kind: .dueReminder,
                                channelID: channel.id,
                                itemID: rule.id,
                                attemptID: nil,
                                deliverAt: deliverAt,
                                deduplicationKey: key
                            )
                            desired[notice.identifier] = notice
                        }
                    } else {
                        deliverAt = quiet.nextDeliveryDate(after: effectiveDue, calendar: calendar)
                        let notice = ProactiveNotification(
                            kind: .dueReminder,
                            channelID: channel.id,
                            itemID: rule.id,
                            attemptID: nil,
                            deliverAt: deliverAt,
                            deduplicationKey: key
                        )
                        desired[notice.identifier] = notice
                    }
                }
            }

            // 2. Assigned work finished & needs decision.
            // When the user is actively viewing this channel in foreground, mark finished/decision
            // work as already seen so switching away later does not alert for work they saw,
            // and any pending deferred notification for this channel is cancelled.
            let viewingInForeground = !inBackground && workspace.selected == channel.id
            if viewingInForeground {
                for turn in channel.turns {
                    if let info = Self.decisionKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                    if let info = Self.workFinishedKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                }
                continue
            }

            let deferred =
                quiet.isQuiet(at: now, calendar: calendar)
                ? quiet.nextDeliveryDate(after: now, calendar: calendar)
                : nil

            for turn in channel.turns {
                if suppressedTurns.contains(turn.id) {
                    if let info = Self.decisionKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                    if let info = Self.workFinishedKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                    continue
                }

                if prefs.needsDecision, let info = Self.decisionKey(channelID: channel.id, turn: turn) {
                    let notice = ProactiveNotification(
                        kind: .needsDecision,
                        channelID: channel.id,
                        itemID: turn.id,
                        attemptID: info.attempt,
                        deliverAt: deferred,
                        deduplicationKey: info.key
                    )
                    desired[notice.identifier] = notice
                }

                if prefs.workFinished, channel.muteResults != true,
                    let info = Self.workFinishedKey(channelID: channel.id, turn: turn)
                {
                    let notice = ProactiveNotification(
                        kind: .workFinished,
                        channelID: channel.id,
                        itemID: turn.id,
                        attemptID: info.attempt,
                        deliverAt: deferred,
                        deduplicationKey: info.key
                    )
                    desired[notice.identifier] = notice
                }
            }
        }

        var plan = Plan()

        // Cancel previously scheduled (or persisted across relaunch) notifications
        // that are no longer desired.
        let tracked = Set(scheduled.keys).union(existingPendingIdentifiers)
        for identifier in tracked.sorted() where desired[identifier] == nil {
            plan.cancel.append(identifier)
            scheduled.removeValue(forKey: identifier)
        }

        // Schedule new or updated notifications, skipping duplicates.
        for identifier in desired.keys.sorted() {
            guard let notice = desired[identifier] else { continue }
            if deliveredKeys.contains(notice.deduplicationKey) { continue }
            if scheduled[identifier] == notice { continue }
            plan.schedule.append(notice)
            if notice.deliverAt == nil {
                deliveredKeys.insert(notice.deduplicationKey)
                scheduled.removeValue(forKey: identifier)
            } else {
                scheduled[identifier] = notice
            }
        }

        return plan
    }

    private static func decisionKey(channelID: UUID, turn: Turn) -> (attempt: UUID, key: String)? {
        guard
            let lead = turn.workers.first(where: { $0.phase == .blocked })
                ?? turn.workers.first(where: { $0.phase == .paused })
                ?? turn.workers.first(where: { $0.phase == .partial })
        else { return nil }
        return (
            attempt: lead.generation,
            key: "decision.\(channelID.uuidString).\(turn.id.uuidString).\(lead.generation.uuidString)"
        )
    }

    private static func workFinishedKey(channelID: UUID, turn: Turn) -> (attempt: UUID, key: String)? {
        guard !turn.workers.isEmpty, turn.workers.allSatisfy({ $0.phase == .finished }),
            let lead = turn.workers.first
        else { return nil }
        let generations = turn.workers.map(\.generation.uuidString).sorted().joined(separator: ",")
        return (
            attempt: lead.generation,
            key: "work.\(channelID.uuidString).\(turn.id.uuidString).\(generations)"
        )
    }
}
