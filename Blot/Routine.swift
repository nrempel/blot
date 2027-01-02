import Foundation

struct SavedReminder: Codable {
    let what: String
    let schedule: ReminderSchedule
    let version: String?
    var proposalID: UUID?
    var createdInReminders: Bool?
    var snoozedUntil: Date?

    @MainActor static func key(for store: Store) -> String {
        key(for: store, channel: store.channel.id)
    }

    @MainActor static func key(for store: Store, channel: UUID) -> String {
        "Blot.Reminders.\(store.account.slot.key).\(store.state.owner?.uuidString ?? "local").\(channel)"
    }

    static func load(_ key: String) -> [UUID: Self] {
        decode(UserDefaults.standard.data(forKey: key))
    }

    static func decode(_ data: Data?) -> [UUID: Self] {
        data
            .flatMap { try? JSONDecoder().decode([UUID: Self].self, from: $0) } ?? [:]
    }

    static func set(_ value: Self?, id: UUID, key: String) {
        var reminders = load(key)
        reminders[id] = value
        if let data = try? JSONEncoder().encode(reminders) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func successor(for item: BriefItem) -> Self? {
        guard createdInReminders == true, let due = item.due, let recurrence = item.recurrence,
            let zone = recurrence.zone, !item.done
        else { return nil }
        return Self(
            what: item.text,
            schedule: ReminderSchedule(date: due, frequency: schedule.frequency, zone: zone),
            version: version, proposalID: proposalID, createdInReminders: true)
    }

}

enum ReminderNotificationID {
    private static let snoozePrefix = "reminder.snooze."

    static func snooze(_ id: UUID) -> String { snoozePrefix + id.uuidString }

    static func isSnooze(_ identifier: String) -> Bool { identifier.hasPrefix(snoozePrefix) }

    static func target(_ identifier: String) -> UUID? {
        if isSnooze(identifier) { return UUID(uuidString: String(identifier.dropFirst(snoozePrefix.count))) }
        if identifier.hasPrefix("reminder.") { return UUID(uuidString: String(identifier.dropFirst(9))) }
        return UUID(uuidString: identifier)
    }
}

extension SavedReminder {
    func editSchedule(after now: Date) -> ReminderSchedule {
        ReminderSchedule(
            date: schedule.nextDate(after: now), frequency: schedule.frequency, zone: schedule.zone)
    }

    func applyingEdit(title: String, schedule edited: ReminderSchedule, from initial: ReminderSchedule)
        -> Self
    {
        let rescheduled = edited != initial
        return Self(
            what: title, schedule: rescheduled ? edited : schedule, version: version, proposalID: proposalID,
            createdInReminders: createdInReminders, snoozedUntil: rescheduled ? nil : snoozedUntil)
    }
}

extension ReminderSchedule {
    var nextDate: Date {
        nextDate(after: .now)
    }

    func nextDate(after now: Date) -> Date {
        guard frequency != .once, date <= now else { return date }
        return occurrence(from: now, direction: .forward) ?? date
    }

    func nextAfterCompletion(at now: Date) -> Date? {
        guard frequency != .once else { return nil }
        return occurrence(from: max(date, now), direction: .forward)
    }

    func canDeliverSnoozeSeparately(
        until date: Date, after now: Date, hours: QuietHours, calendar: Calendar = .current
    ) -> Bool {
        guard frequency != .once, let snoozed = hours.reminderDelivery(after: date, calendar: calendar),
            let next = hours.reminderDelivery(for: self, after: now, calendar: calendar)
        else { return false }
        return now < snoozed && snoozed < next.delivery
    }

    func applyToFollowUp(_ item: inout BriefItem) {
        item.due = date
        switch frequency {
        case .once:
            item.recurrence = nil
            item.alertOnRepeat = nil
        case .daily, .weekly:
            item.recurrence = FollowUpRecurrence(
                frequency == .daily ? .daily : .weekly, starting: date, in: zone)
            item.alertOnRepeat = true
        }
    }

    var summary: String {
        let style = Date.FormatStyle(timeZone: zone).weekday().month().day().hour().minute()
        let local = zone == .current ? style : style.timeZone()
        return nextDate.formatted(local) + " · " + frequency.rawValue
    }

    var substitutionTitle: String {
        switch frequency {
        case .weekly: "Set weekly reminder instead"
        case .daily: "Set daily reminder instead"
        case .once: "Set one-time reminder instead"
        }
    }
}

extension ReminderSchedule: Codable, Equatable {
    private enum CodingKeys: String, CodingKey { case date, frequency, zone }

    static func == (lhs: ReminderSchedule, rhs: ReminderSchedule) -> Bool {
        lhs.date == rhs.date && lhs.frequency == rhs.frequency && lhs.zone == rhs.zone
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        date = try fields.decode(Date.self, forKey: .date)
        let label = try fields.decode(String.self, forKey: .frequency)
        guard let frequency = Frequency(rawValue: label) else {
            throw DecodingError.dataCorruptedError(
                forKey: .frequency, in: fields, debugDescription: "Unknown reminder frequency.")
        }
        self.frequency = frequency
        zone = try fields.decode(TimeZone.self, forKey: .zone)
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(date, forKey: .date)
        try fields.encode(frequency.rawValue, forKey: .frequency)
        try fields.encode(zone, forKey: .zone)
    }
}

struct Routine: Codable, Identifiable, Equatable, Sendable {
    struct Schedule: Codable, Equatable, Sendable {
        let weekday: Int
        let hour: Int
        let minute: Int
        let zone: String
        let first: Date

        init(_ weekly: WeeklyCheck) {
            weekday = weekly.weekday
            hour = weekly.hour
            minute = weekly.minute
            zone = weekly.zone
            first = weekly.first
        }

        func weekly(after now: Date) -> WeeklyCheck? {
            guard first > now, let zone = TimeZone(identifier: zone),
                let weekly = WeeklyCheck(startingAt: first, zone: zone), Schedule(weekly) == self
            else { return nil }
            return weekly
        }
    }

    enum Trigger: Codable, Equatable, Sendable {
        case onReturn, backgroundRefresh
        case schedule(Schedule)
        case manualReminder(ReminderSchedule)
        case shortcut(identifier: String?)
        case remoteSchedule(jobID: String?)
    }

    enum Runner: Codable, Equatable, Sendable {
        case publicGitHub(repo: String, owner: UUID?)
        case docsWatch
        case reminder(draft: String, turnID: UUID?)
        case shortcut(identifier: String?)
        case openAIAgent(jobID: String?)
    }

    var id = UUID()
    let channelID: UUID
    let title: String
    var paused = false
    var alerts: ChannelAlerts = .inBlotOnly
    var trigger: Trigger
    let runner: Runner
    var receipts: [RoutineReceipt] = []
    var onAppReturn = false
    var backgroundRefresh = false
    var returnPermission: ReturnCheck?
    var pinnedSample: ReturnCheck.Sample?

    var honestCaption: String {
        switch runner {
        case .publicGitHub:
            backgroundRefresh || trigger == .backgroundRefresh
                ? "Checks when you return, and sometimes before" : "Checks when you return"
        case .docsWatch: "Checks when you return"
        case .reminder: "Opens Blot. Doesn't run by itself."
        case .shortcut: "Runs when you start the shortcut."
        case .openAIAgent:
            if case .remoteSchedule = trigger {
                "Scheduled work isn't confirmed."
            } else {
                "Runs while Blot is open"
            }
        }
    }

    static func migrating(returnCheck rule: ReturnCheck, channelID: UUID, muted: Bool) -> Self {
        let trigger: Trigger =
            rule.weekly.map { .schedule(Schedule($0)) }
            ?? (rule.background == true ? .backgroundRefresh : .onReturn)
        return Self(
            id: rule.id, channelID: channelID, title: "Public GitHub check",
            alerts: .migrate(
                muted: muted || (rule.onAppReturn != true && rule.alert?.notifyChanges == nil),
                changeAlert: rule.alert != nil && rule.alert?.notifyChanges != false,
                failureAlert: rule.alert?.includeProblems == true),
            trigger: trigger, runner: .publicGitHub(repo: rule.repo, owner: rule.owner),
            onAppReturn: rule.onAppReturn == true, backgroundRefresh: rule.background == true,
            returnPermission: rule, pinnedSample: rule.sample)
    }

    static func migrating(docsWatch watch: DocsWatch, channelID: UUID, muted: Bool) -> Self {
        let receipt: RoutineReceipt?
        switch watch.outcome {
        case .saved: receipt = nil
        case .matched:
            receipt = .init(id: watch.id, date: watch.attempted, outcome: .unchanged, summary: "No changes")
        case .failed:
            receipt = .init(id: watch.id, date: watch.attempted, outcome: .failed, summary: "Couldn't check")
        case .missing:
            receipt = .init(
                id: watch.id, date: watch.attempted, outcome: .failed, summary: "Docs excerpt unavailable")
        case .changed:
            receipt = .init(
                id: watch.id, date: watch.attempted, outcome: .succeeded, summary: "Docs text changed")
        }
        return Self(
            id: watch.id, channelID: channelID, title: "Docs check", trigger: .onReturn,
            runner: .docsWatch, receipts: receipt.map { [$0] } ?? [], onAppReturn: watch.onAppReturn == true)
    }

    static func migrating(
        reminder: ReminderSchedule, channelID: UUID, title: String, draft: String, turnID: UUID?,
        id: UUID? = nil
    ) -> Self {
        Self(
            id: id ?? turnID ?? UUID(), channelID: channelID, title: title,
            trigger: .manualReminder(reminder), runner: .reminder(draft: draft, turnID: turnID))
    }
}

struct RoutineReceipt: Codable, Identifiable, Equatable, Sendable {
    enum Outcome: String, Codable, Equatable, Sendable {
        case reviewed, unchanged, filtered, incomplete, failed, reminded, succeeded
    }

    var id = UUID()
    let date: Date
    let outcome: Outcome
    let summary: String
    var detail: String? = nil
    var causeKey: String? = nil

    var isUnchanged: Bool { outcome == .unchanged }

    var label: String {
        let time = date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        switch outcome {
        case .unchanged: return "Checked \(time). No changes."
        case .failed: return "Couldn't check · \(time)"
        default: return "\(summary) · \(time)"
        }
    }
}

struct RoutineProposal: Identifiable, Equatable, Sendable {
    enum Action: String, CaseIterable, Sendable {
        case start = "Start"
        case changeTime = "Change time"
        case tryOnce = "Try once"
    }

    var id: UUID { routine.id }
    var routine: Routine
    let instruction: String
    let onlyOnChange: Bool

    var actions: [Action] { Action.allCases }

    func changingTime(to date: Date, now: Date = .now, calendar: Calendar = .current) -> Self? {
        guard date > now else { return nil }
        var proposal = self
        switch routine.trigger {
        case .schedule(let timing):
            guard let zone = TimeZone(identifier: timing.zone) else { return nil }
            guard let weekly = WeeklyCheck(startingAt: date, zone: zone), weekly.first > now
            else { return nil }
            proposal.routine.trigger = .schedule(.init(weekly))
        case .manualReminder(let reminder):
            proposal.routine.trigger = .manualReminder(
                .init(date: date, frequency: reminder.frequency, zone: reminder.zone))
        default: return nil
        }
        return proposal
    }
}

extension BriefItem {
    func repeatAlert(for updated: FollowUpRecurrence?) -> Bool? {
        guard let recurrence, let updated,
            recurrence.frequency == updated.frequency, recurrence.zoneID == updated.zoneID
        else { return nil }
        return alertOnRepeat
    }
}

/// A writing preference only shapes how answers read. Saving it must never
/// carry an instruction to act, so action requests are kept out of it.
enum WritingPreference {
    private static let verbs: Set<String> = [
        "send", "email", "e-mail", "emails", "publish", "delete", "merge", "deploy", "buy", "pay",
        "purchase", "notify", "invite", "approve", "forward", "submit", "upload", "transfer", "tweet",
        "dm", "ping", "remind", "cancel", "unsubscribe",
    ]
    /// Multi-word action phrases matched only on whole-word token sequences.
    /// Verb-headed phrases are ignored when preceded by a determiner (e.g.
    /// “keep the reply to one paragraph”).
    private static let verbPhrases: [[String]] = [
        ["post", "to"], ["post", "it"], ["post", "this"], ["post", "on"], ["post", "the"],
        ["book", "a"], ["book", "the"],
        ["open", "a", "pull", "request"], ["open", "a", "pr"],
        ["create", "a", "pull", "request"], ["create", "a", "pr"],
        ["file", "an", "issue"], ["create", "an", "issue"],
        ["close", "the", "issue"], ["close", "an", "issue"],
        ["close", "the", "pr"], ["close", "the", "pull", "request"],
        ["push", "to"], ["push", "the"], ["push", "it"], ["push", "this"], ["commit", "and", "push"],
        ["reply", "to"],
        ["slack", "it"], ["slack", "this"], ["slack", "them"],
        ["message", "them"], ["text", "them"], ["tell", "them"], ["let", "them", "know"],
    ]
    private static let unconditionalPhrases: [[String]] = [
        ["on", "my", "behalf"], ["without", "asking"], ["go", "ahead", "and"], ["automatically"],
    ]
    private static let actionCompoundVerbs: Set<String> = verbs.union(["post", "reply", "push"])
    private static let actionPrefixes: Set<String> = ["auto", "bulk", "batch", "mass", "force", "re"]
    private static let transitionPrepositions: Set<String> = [
        "after", "before", "beyond", "despite", "besides", "with", "from",
    ]
    private static let nounCompounds: [String: Set<String>] = [
        "email": [
            "subject", "subjects", "line", "lines", "header", "headers", "body", "format", "template",
            "draft", "drafts", "style", "address", "addresses", "thread", "threads", "preview",
        ],
        "e-mail": [
            "subject", "subjects", "line", "lines", "header", "headers", "body", "format", "template",
            "draft", "drafts", "style", "address", "addresses", "thread", "threads", "preview",
        ],
        "merge": ["request", "requests", "commit", "commits", "conflict", "conflicts", "title", "titles"],
        "deploy": ["log", "logs", "note", "notes", "status", "date", "time", "summary"],
        "publish": ["date", "time"],
    ]

    /// The first word or phrase that asks Blot to act rather than to write.
    static func action(in text: String) -> String? {
        // Scan whole-word token sequences across every clause (including
        // subordinate clauses and parentheticals, without matching across
        // punctuation boundaries). Any action verb or verb phrase counts
        // unless a determiner or noun compound makes it a noun, as in “the
        // email subject line”, “keep the reply to one paragraph”, or “put
        // pre-merge checks first”.
        let lower = text.lowercased()
        for clause in lower.split(whereSeparator: { ".!;:,\n()[]{}".contains($0) }) {
            let words = clause.split(whereSeparator: { !$0.isLetter && $0 != "-" })
                .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
                .filter { !$0.isEmpty }
            for (index, word) in words.enumerated() {
                let previous = index > 0 ? words[index - 1] : nil
                let beforePrevious = index > 1 ? words[index - 2] : nil
                let next = index + 1 < words.count ? words[index + 1] : nil
                let transition =
                    (previous == "that" || previous == "this")
                    && (beforePrevious.map(transitionPrepositions.contains) ?? false)
                let afterDeterminer = !transition && (previous.map(determiners.contains) ?? false)
                if let match = matchPhrase(unconditionalPhrases, in: words, at: index) {
                    return match
                }
                if !afterDeterminer, let match = matchPhrase(verbPhrases, in: words, at: index) {
                    return match
                }
                if word.contains("-"), word != "e-mail" {
                    let parts = word.split(separator: "-").map(String.init)
                    if parts.count >= 2, parts[0] == "auto",
                        parts.dropFirst().contains(where: actionCompoundVerbs.contains)
                    {
                        return word
                    }
                    if parts.count == 2, actionPrefixes.contains(parts[0]),
                        actionCompoundVerbs.contains(parts[1]), !afterDeterminer,
                        !(next.map({ nounCompounds[parts[1]]?.contains($0) ?? false }) ?? false)
                    {
                        return word
                    }
                    continue
                }
                if verbs.contains(word), !afterDeterminer,
                    !(next.map({ nounCompounds[word]?.contains($0) ?? false }) ?? false)
                {
                    return word
                }
            }
        }
        return nil
    }

    private static func matchPhrase(_ phrases: [[String]], in words: [String], at index: Int) -> String? {
        for phrase in phrases where index + phrase.count <= words.count {
            if zip(phrase, words[index..<(index + phrase.count)]).allSatisfy(==) {
                return phrase.joined(separator: " ")
            }
        }
        return nil
    }
    private static let determiners: Set<String> = [
        "the", "a", "an", "this", "that", "these", "those", "each", "every", "any", "my", "your", "our",
        "their", "its", "his", "her", "per",
    ]

    static func scope(_ channel: String) -> String {
        "Future answers in \(channel). Other channels and earlier answers stay as they are."
    }

    static let limit = "Changes how answers are written. Grants no access or permission to act."
    static let rejected =
        "A writing preference can’t ask Blot to act. Keep only how answers should read, and ask for actions in a message."
}

/// What a recurring request would do. Blot can’t run model work while the
/// person is away, so every routine is a reminder that still needs a tap.
struct RoutineSummary: Equatable {
    let source: String
    let scope: String
    let destination: String
    let interruption: String
    let tap: String

    static let unattended = "Blot can’t run this on its own yet. It can remind you to run it."

    init(channel: String, repo: String?, draft: String, frequency: ReminderSchedule.Frequency) {
        source =
            repo.map { "Public GitHub · \($0). Nothing is read until you send the request." }
            ?? "Only what you add when you run it. No accounts are read in the meantime."
        scope = "The instructions and corrections from this answer. No access or permission to act."
        destination = "A new request in \(channel), ready for your review."
        let every: String
        switch frequency {
        case .once: every = "One notification"
        case .daily: every = "A notification every day"
        case .weekly: every = "A notification every week"
        }
        interruption =
            Self.onlyOnChange(draft)
            ? every + ", even if nothing changed. Blot can’t tell whether something changed until you run it."
            : every + ", even if nothing changed."
        tap = "Tap the notification, check the request in \(channel) and send it. Nothing runs until you do."
    }

    private static let changeQualifiers = [
        "only bother me if something changed",
        "only bother me when something changes",
        "only if something changed",
        "only when something changes",
        "if something changed",
    ]

    static func stripChangeQualifier(from phrase: String) -> String {
        for qualifier in changeQualifiers {
            for separator in [". ", ", ", " "] {
                let suffix = separator + qualifier
                if phrase.hasSuffix(suffix) {
                    return String(phrase.dropLast(suffix.count))
                }
            }
        }
        return phrase
    }

    static func onlyOnChange(_ draft: String) -> Bool {
        let lower = draft.lowercased()
        return changeQualifiers.contains(where: lower.contains) || lower.contains("only bother me")
    }

    static func nextRun(_ date: Date, in zone: TimeZone) -> String {
        let time = date.formatted(
            Date.FormatStyle(timeZone: zone).weekday().month().day().hour().minute().timeZone())
        return "When you tap the reminder after \(time)"
    }
}

extension CommitCheck.Result {
    /// Labels for the quiet per-channel record. A completed check and a
    /// check that couldn’t run must never read alike.
    var record: String {
        switch self {
        case .reviewed: "Reviewed by you"
        case .unchanged: "Checked, no changes"
        case .filtered: "Checked, no matching titles"
        case .incomplete: "Partly checked"
        case .failed: "Couldn’t check"
        }
    }

    var checked: Bool { self != .failed && self != .incomplete }

    var recordDetail: String? {
        switch self {
        case .failed: "Nothing was read. These dates stay open for the next check."
        case .incomplete: "Dates that weren’t read stay open for the next check."
        default: nil
        }
    }
}
