import Foundation

/// Per-channel opt-in alert level (docs/design.md D7).
/// Defaults to `.inBlotOnly` so Blot never requests notification permission until
/// the user turns on alerts for a channel.
enum ChannelAlerts: String, Codable, Equatable, CaseIterable, Hashable, Sendable {
    case inBlotOnly
    case whenItNeedsMe
    case whenSomethingChanges

    var isEnabled: Bool { self != .inBlotOnly }
    var alertsForNeedsMe: Bool { self != .inBlotOnly }
    var alertsForChanges: Bool { self == .whenSomethingChanges }

    var label: String {
        switch self {
        case .inBlotOnly: return "In Blot only"
        case .whenItNeedsMe: return "When it needs me"
        case .whenSomethingChanges: return "When something changes"
        }
    }

    var detail: String {
        switch self {
        case .inBlotOnly: return "No notifications. Updates stay inside Blot."
        case .whenItNeedsMe: return "Decisions, blockers, and due reminders."
        case .whenSomethingChanges: return "Needs you items, finished results, and changes."
        }
    }
}

/// A privacy-preserving local notification payload for a proactive update.
/// Identifiers and userInfo contain only opaque UUIDs; notification text is fixed
/// and never includes secrets, prompts, answers, or channel names.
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
    /// Nil means deliver immediately; non-nil schedules for that future due date.
    let deliverAt: Date?
    let deduplicationKey: String

    var identifier: String {
        "proactive.\(kind.rawValue).\(itemID.uuidString)"
    }

    /// Fixed and private: never includes secrets, credentials, channel names, or message content.
    var body: String {
        switch kind {
        case .workFinished:
            return "Something changed in Blot."
        case .needsDecision, .dueReminder:
            return "A channel needs you."
        }
    }

    /// Passive for finished results; active for decisions and due items. Never time-sensitive.
    var isPassive: Bool {
        kind == .workFinished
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
/// Handles per-channel alert levels, turn-level bundling, deduplication,
/// and cancellation of resolved or disabled items without loading deferred history.
struct ProactiveScheduler {
    struct Plan: Equatable {
        var schedule: [ProactiveNotification] = []
        var cancel: [String] = []
    }

    private(set) var deliveredKeys = Set<String>()
    private(set) var scheduled = [String: ProactiveNotification]()
    private var suppressedManualDue = [String: Date]()

    mutating func reset() {
        deliveredKeys.removeAll()
        scheduled.removeAll()
        suppressedManualDue.removeAll()
    }

    /// Record existing live turns as already seen so turning on alerts
    /// or reopening the app never replays stale work.
    mutating func markExistingWorkSeen(in workspace: Workspace, channelID: UUID? = nil, turnID: UUID? = nil) {
        for channel in workspace.channels {
            if let channelID, channel.id != channelID { continue }
            for turn in channel.liveTurns where turnID == nil || turn.id == turnID {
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
        existingPendingIdentifiers: Set<String> = []
    ) -> Plan {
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

        var desired = [String: ProactiveNotification]()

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
                    let deliverAt: Date?
                    if dueDate <= now {
                        if !inBackground && workspace.selected == channel.id {
                            deliveredKeys.insert(key)
                            continue
                        }
                        deliverAt = nil
                    } else {
                        deliverAt = dueDate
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
                    if effectiveDue <= now {
                        if !inBackground && workspace.selected == channel.id {
                            deliveredKeys.insert(key)
                        } else {
                            let notice = ProactiveNotification(
                                kind: .dueReminder,
                                channelID: channel.id,
                                itemID: rule.id,
                                attemptID: nil,
                                deliverAt: nil,
                                deduplicationKey: key
                            )
                            desired[notice.identifier] = notice
                        }
                    } else {
                        let notice = ProactiveNotification(
                            kind: .dueReminder,
                            channelID: channel.id,
                            itemID: rule.id,
                            attemptID: nil,
                            deliverAt: effectiveDue,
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
                    let notice = ProactiveNotification(
                        kind: .needsDecision,
                        channelID: channel.id,
                        itemID: turn.id,
                        attemptID: info.attempt,
                        deliverAt: nil,
                        deduplicationKey: info.key
                    )
                    desired[notice.identifier] = notice
                }

                if alerts.alertsForChanges, channel.muteResults != true,
                    let info = Self.workFinishedKey(channelID: channel.id, turn: turn)
                {
                    let notice = ProactiveNotification(
                        kind: .workFinished,
                        channelID: channel.id,
                        itemID: turn.id,
                        attemptID: info.attempt,
                        deliverAt: nil,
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

/// The notification hooks proactive updates use. Checks replace them.
struct ProactiveDesk {
    var scheduler = ProactiveScheduler()
    var reconcile: Task<Void, Never>?
    var post: (ProactiveNotification, UUID?) async throws -> Void = { notice, owner in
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
