import Foundation

enum ChannelAlerts: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case inBlotOnly, whenItNeedsMe, whenSomethingChanges

    var isEnabled: Bool { self != .inBlotOnly }
    var alertsForNeedsMe: Bool { allows(kind: .needsYou) }
    var alertsForChanges: Bool { allows(kind: .resultReady) }

    var label: String {
        switch self {
        case .inBlotOnly: "In Blot only"
        case .whenItNeedsMe: "When it needs me"
        case .whenSomethingChanges: "When something changes"
        }
    }

    func label(muted: Bool) -> String {
        guard muted else { return label }
        // The former switch muted finished results without changing the notification level.
        return isEnabled ? "Results muted" : "Muted"
    }

    func allows(kind: ProactiveAlertKind) -> Bool {
        switch self {
        case .inBlotOnly: false
        case .whenItNeedsMe: kind == .needsYou || kind == .checkFailed
        case .whenSomethingChanges: kind != .reminderDue
        }
    }

    static func migrate(muted: Bool, changeAlert: Bool, failureAlert: Bool) -> Self {
        if muted { return .inBlotOnly }
        if changeAlert { return .whenSomethingChanges }
        return failureAlert ? .whenItNeedsMe : .inBlotOnly
    }
}

struct QuietHours: Codable, Equatable, Sendable {
    static let settingsKey = "Blot.Routines.QuietHours"

    var enabled = false
    var startHour = 22
    var startMinute = 0
    var endHour = 7
    var endMinute = 0

    func isQuiet(at date: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, (0..<24).contains(startHour), (0..<24).contains(endHour),
            (0..<60).contains(startMinute), (0..<60).contains(endMinute)
        else { return false }
        let start = startHour * 60 + startMinute
        let end = endHour * 60 + endMinute
        let current = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        if start <= end { return current >= start && current < end }
        return current >= start || current < end
    }

    func reminderDelivery(after due: Date, calendar: Calendar = .current) -> Date? {
        guard isQuiet(at: due, calendar: calendar) else { return due }
        return calendar.nextDate(
            after: due, matching: DateComponents(hour: endHour, minute: endMinute, second: 0),
            matchingPolicy: .nextTime)
    }

    func reminderDelivery(
        for schedule: ReminderSchedule, after now: Date, pending: Date? = nil, calendar: Calendar = .current
    ) -> (due: Date, delivery: Date)? {
        func futureDelivery(_ due: Date) -> (due: Date, delivery: Date)? {
            guard let date = reminderDelivery(after: due, calendar: calendar), date > now else { return nil }
            return (due, date)
        }
        guard schedule.frequency != .once, schedule.date <= now else {
            return futureDelivery(schedule.date)
        }
        let next = schedule.occurrence(from: now, direction: .forward)
        if let pending, let next, pending < next,
            let previous = schedule.occurrence(from: now, direction: .backward),
            previous >= schedule.date, let delivery = futureDelivery(previous)
        {
            return delivery
        }
        return next.flatMap(futureDelivery)
    }
}

extension ReminderSchedule {
    func occurrence(from date: Date, direction: Calendar.SearchDirection) -> Date? {
        let parts = components
        return parts.calendar?.nextDate(
            after: date,
            matching: DateComponents(
                hour: parts.hour, minute: parts.minute, second: 0, weekday: parts.weekday),
            matchingPolicy: .nextTime, direction: direction)
    }
}

enum ProactiveAlertKind: String, Codable, Equatable, Sendable {
    case needsYou, resultReady, changeDetected, checkFailed, reminderDue
}

struct ProactiveNotification: Equatable, Sendable {
    enum InterruptionLevel: Equatable, Sendable { case active, passive }

    let identifier: String
    let title: String
    let body: String
    let interruptionLevel: InterruptionLevel

    static func plan(
        kind: ProactiveAlertKind, channelAlerts: ChannelAlerts, quietHours: QuietHours, at date: Date,
        assignmentID: UUID, causeKey: String? = nil, alreadyAlertedCauses: Set<String> = [],
        calendar: Calendar = .current
    ) -> Self? {
        guard channelAlerts.allows(kind: kind), !quietHours.isQuiet(at: date, calendar: calendar),
            kind != .checkFailed || causeKey.map({ !alreadyAlertedCauses.contains($0) }) == true
        else { return nil }
        return notification(kind: kind, id: assignmentID)
    }

    static func reminder(id: UUID, quietHours: QuietHours, at date: Date, calendar: Calendar = .current)
        -> Self?
    {
        guard !quietHours.isQuiet(at: date, calendar: calendar) else { return nil }
        return notification(kind: .reminderDue, id: id)
    }

    fileprivate static func notification(kind: ProactiveAlertKind, id: UUID) -> Self {
        let prefix: String
        let body: String
        let level: InterruptionLevel
        switch kind {
        case .needsYou: (prefix, body, level) = ("assignment", "A channel needs you.", .active)
        case .resultReady: (prefix, body, level) = ("assignment", "A result is ready in Blot.", .passive)
        case .changeDetected: (prefix, body, level) = ("routine", "Something changed in Blot.", .passive)
        case .checkFailed: (prefix, body, level) = ("routine", "A channel needs you.", .active)
        case .reminderDue: (prefix, body, level) = ("reminder", "A reminder is ready in Blot.", .active)
        }
        return Self(
            identifier: prefix + "." + id.uuidString, title: "Blot", body: body, interruptionLevel: level)
    }
}

enum ProactiveRoute: Equatable, Sendable {
    enum Destination: Equatable, Sendable {
        case channel(UUID)
        case assignment(channelID: UUID, turnID: UUID)
        case routine(channelID: UUID, routineID: UUID)
        case check(channelID: UUID, checkID: UUID)
        case followUp(channelID: UUID, itemID: UUID)
    }

    case workerThread(WorkerRoute)
    case open(Destination)
    case resolved(title: String, detail: String)
    case unavailable
}

/// A privacy-preserving local notification payload for a proactive update.
/// Identifiers and userInfo contain only opaque UUIDs; notification text is fixed
/// and never includes secrets, prompts, answers, or channel names.
struct ScheduledProactiveNotification: Equatable, Hashable, Codable {
    enum Kind: String, Codable, Equatable, Hashable, Sendable {
        case workFinished = "work"
        case needsDecision = "decision"
        case dueReminder = "due"
    }

    let kind: Kind
    let channelID: UUID
    let itemID: UUID
    let attemptID: UUID?
    /// Nil means deliver immediately; non-nil schedules for that future due date.
    let deliverAt: Date?
    let deduplicationKey: String

    var identifier: String {
        kind == .dueReminder ? "proactive.due.\(itemID.uuidString)" : payload.identifier
    }

    var payload: ProactiveNotification {
        ProactiveNotification.notification(kind: kind == .workFinished ? .resultReady : .needsYou, id: itemID)
    }

    var body: String { payload.body }
    var isPassive: Bool { payload.interruptionLevel == .passive }

    var userInfo: [String: String] {
        var info = ["channel": channelID.uuidString, "kind": kind.rawValue]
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
        ReminderTap(identifier: identifier, attempt: attemptID?.uuidString, proactiveKind: kind.rawValue)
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
                return .open(.assignment(channelID: channel.id, turnID: turn.id))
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
                return .resolved(
                    title: "Decision resolved", detail: "This assignment no longer needs a decision.")
            }
            return .unavailable

        case .dueReminder:
            for channel in channels {
                if let item = channel.brief.first(where: { $0.reminderID == tap.id || $0.id == tap.id }) {
                    guard item.kind == .commitment else { return .unavailable }
                    if item.done {
                        return .resolved(title: "Completed", detail: "That follow-up is already complete.")
                    }
                    return .open(.followUp(channelID: channel.id, itemID: item.id))
                }
                if let rule = channel.onReturn, rule.id == tap.id {
                    return .open(.routine(channelID: channel.id, routineID: rule.id))
                }
            }
            return .unavailable
        }
    }
}

/// Deterministic, portable planner for proactive local notifications.
/// Handles per-channel alert levels, turn-level bundling, deduplication,
/// and cancellation of resolved or disabled items without loading deferred history.
struct ProactiveScheduler {
    struct Plan: Equatable {
        var schedule: [ScheduledProactiveNotification] = []
        var cancel: [String] = []
    }

    private(set) var deliveredKeys = Set<String>()
    private(set) var scheduled = [String: ScheduledProactiveNotification]()
    private var suppressedManualDue = [String: Date]()

    mutating func reset() {
        deliveredKeys.removeAll()
        scheduled.removeAll()
        suppressedManualDue.removeAll()
    }

    mutating func claimAssignmentAlert(channelID: UUID, turn: Turn, now: Date) -> Bool {
        let key = Self.assignmentKey(channelID: channelID, turn: turn)
        if let notice = scheduled["assignment.\(turn.id.uuidString)"],
            notice.deduplicationKey == key, let delivery = notice.deliverAt, delivery <= now
        {
            deliveredKeys.insert(key)
        }
        return deliveredKeys.insert(key).inserted
    }

    /// Record existing live turns as already seen so turning on alerts
    /// or reopening the app never replays stale work.
    mutating func markExistingWorkSeen(in workspace: Workspace, channelID: UUID? = nil) {
        for channel in workspace.channels {
            if let channelID, channel.id != channelID { continue }
            for turn in channel.liveTurns {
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
        suppressedTurns: Set<UUID> = [],
        suppressedReminders: Set<UUID> = [],
        existingPendingIdentifiers: Set<String> = [],
        quietHours: QuietHours = QuietHours(),
        calendar: Calendar = .current
    ) -> Plan {
        func delivery(_ due: Date) -> Date? {
            quietHours.reminderDelivery(after: max(due, now), calendar: calendar).flatMap {
                $0 > now ? $0 : nil
            }
        }

        // Any previously scheduled timed notification whose delivery time has passed
        // has already been delivered by the OS; record it so it never fires again.
        for (identifier, previous) in scheduled {
            if let deliverAt = previous.deliverAt, deliverAt <= now {
                deliveredKeys.insert(previous.deduplicationKey)
                scheduled.removeValue(forKey: identifier)
            }
        }
        for (key, dueDate) in suppressedManualDue where dueDate <= now {
            deliveredKeys.insert(key)
            suppressedManualDue.removeValue(forKey: key)
        }

        var desired = [String: ScheduledProactiveNotification]()

        for channel in workspace.channels where channel.archived != true {
            let alerts = channel.alerts ?? .inBlotOnly
            guard alerts.isEnabled else { continue }

            // 1. Due reminders and routines (part of "Needs you" items).
            if alerts.alertsForNeedsMe {
                for item in channel.upcoming {
                    guard let dueDate = item.due else { continue }
                    let key =
                        "due.\(channel.id.uuidString).\(item.reminderID.uuidString).\(Int(dueDate.timeIntervalSince1970))"
                    if suppressedReminders.contains(item.reminderID) {
                        if dueDate <= now {
                            deliveredKeys.insert(key)
                            suppressedManualDue.removeValue(forKey: key)
                        } else {
                            suppressedManualDue[key] = dueDate
                        }
                        continue
                    }
                    suppressedManualDue.removeValue(forKey: key)
                    let deliverAt = delivery(dueDate)
                    if deliverAt == nil, !inBackground, workspace.selected == channel.id {
                        deliveredKeys.insert(key)
                        continue
                    }
                    let notice = ScheduledProactiveNotification(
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
                    let deliverAt = delivery(effectiveDue)
                    if deliverAt == nil, !inBackground, workspace.selected == channel.id {
                        deliveredKeys.insert(key)
                    } else {
                        let notice = ScheduledProactiveNotification(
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
            // Scan only liveTurns so lazy history is never loaded from disk.
            let viewingInForeground = !inBackground && workspace.selected == channel.id
            if viewingInForeground {
                for turn in channel.liveTurns {
                    if let info = Self.decisionKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                    if let info = Self.workFinishedKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                }
                continue
            }

            for turn in channel.liveTurns {
                if suppressedTurns.contains(turn.id) {
                    if let info = Self.decisionKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                    if let info = Self.workFinishedKey(channelID: channel.id, turn: turn) {
                        deliveredKeys.insert(info.key)
                    }
                    continue
                }

                if alerts.alertsForNeedsMe, let info = Self.decisionKey(channelID: channel.id, turn: turn) {
                    let notice = ScheduledProactiveNotification(
                        kind: .needsDecision,
                        channelID: channel.id,
                        itemID: turn.id,
                        attemptID: info.attempt,
                        deliverAt: delivery(now),
                        deduplicationKey: info.key
                    )
                    desired[notice.identifier] = notice
                }

                if alerts.alertsForChanges, channel.muteResults != true,
                    let info = Self.workFinishedKey(channelID: channel.id, turn: turn)
                {
                    let notice = ScheduledProactiveNotification(
                        kind: .workFinished,
                        channelID: channel.id,
                        itemID: turn.id,
                        attemptID: info.attempt,
                        deliverAt: delivery(now),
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
        for identifier in tracked.sorted()
        where desired[identifier].map({ deliveredKeys.contains($0.deduplicationKey) }) ?? true {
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
            key: assignmentKey(channelID: channelID, turn: turn)
        )
    }

    private static func workFinishedKey(channelID: UUID, turn: Turn) -> (attempt: UUID, key: String)? {
        guard !turn.workers.isEmpty, turn.workers.allSatisfy({ $0.phase == .finished }),
            let lead = turn.workers.first
        else { return nil }
        return (
            attempt: lead.generation,
            key: assignmentKey(channelID: channelID, turn: turn)
        )
    }

    private static func assignmentKey(channelID: UUID, turn: Turn) -> String {
        let generations = turn.workers.map(\.generation.uuidString).sorted().joined(separator: ",")
        return "assignment.\(channelID.uuidString).\(turn.id.uuidString).\(generations)"
    }
}

/// The notification hooks proactive updates use. Checks replace them.
struct ProactiveDesk {
    var fictionalQuietHours = QuietHours()
    var scheduler = ProactiveScheduler()
    var reconcile: Task<Void, Never>?
    var post: (ScheduledProactiveNotification, UUID?) async throws -> Void = { notice, owner in
        #if os(iOS)
            try await ReminderDelegate.postProactive(notice, owner: owner)
        #endif
    }
    var cancel: ([String]) -> Void = { identifiers in
        #if os(iOS)
            ReminderDelegate.cancelProactive(identifiers)
        #endif
    }
    var pending: (UUID?, Set<UUID>) async -> Set<String> = { owner, channels in
        #if os(iOS)
            await ReminderDelegate.pendingProactiveIdentifiers(for: owner, channels: channels)
        #else
            []
        #endif
    }
    var manualReminders: () async -> Set<UUID> = {
        #if os(iOS)
            await ReminderDelegate.pendingManualReminderIDs()
        #else
            []
        #endif
    }
    var authorized: () async -> Bool = {
        #if os(iOS)
            await ReminderDelegate.canPostCheck()
        #else
            true
        #endif
    }
    var now: () -> Date = { Date() }
}
