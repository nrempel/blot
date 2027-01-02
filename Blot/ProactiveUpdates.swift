import Foundation

enum ChannelAlerts: String, Codable, CaseIterable, Equatable, Sendable {
    case inBlotOnly, whenItNeedsMe, whenSomethingChanges

    var label: String {
        switch self {
        case .inBlotOnly: "In Blot only"
        case .whenItNeedsMe: "When it needs me"
        case .whenSomethingChanges: "When something changes"
        }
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

    private static func notification(kind: ProactiveAlertKind, id: UUID) -> Self {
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

    case open(Destination)
    case resolved(title: String, detail: String)
    case unavailable
}
