import Foundation

/// A channel-local, unsent public read. Only a reviewed SourceSelection enters a request.
struct RepositoryCheck: Codable, Identifiable, Equatable {
    var permission: UUID?
    var alertID: UUID?
    var questionID: UUID?
    var remainingDates: Bool?
    enum Stage: String, Codable { case reading, linking, ready, paused, failed }
    let id: UUID
    let repo: String
    let window: DateInterval
    let range: String
    var stage: Stage = .reading
    var rows: [Evidence]?
    var incomplete = false
    var message: String?
    var active: Bool { stage == .reading || stage == .linking }
    var partial: Bool {
        incomplete || (stage == .ready && message != nil)
            || rows?.contains(where: { checkedPulls(for: $0)?.limited == true }) == true
    }
    // Only a manual investigation can resume its original five lookups.
    // A successful, capped page is still a result. Never refetch it here.
    var unfinishedPulls: [Evidence] {
        guard permission == nil, !incomplete, let rows,
            stage == .paused
                || (stage == .ready
                    && (message != nil
                        || rows.prefix(5).contains {
                            checkedPulls(for: $0)?.unavailable == true
                        }))
        else { return [] }
        return rows.prefix(5).filter {
            guard let lookup = checkedPulls(for: $0) else { return true }
            return lookup.unavailable == true
        }
    }

    // Keep the original source response intact for coverage, alerts and retries.
    // A local review changes only the proposed attachment.
    struct Review: Codable, Equatable {
        let selected: Set<String>
        let lookups: [String: PullReview]
        let removed: Set<String>
    }
    var review: Review?

    private func checkedPulls(for row: Evidence) -> PullReview? {
        let lookup = review?.lookups[row.id]
        if let lookup, lookup.unavailable != true { return lookup }
        return row.pulls ?? lookup
    }

    var reviewRows: [Evidence]? {
        guard let review else { return rows }
        return rows?.map { original in
            var row = original
            if review.removed.contains(row.id) {
                row.pulls = nil
            } else if let lookup = review.lookups[original.id] {
                row.pulls = lookup
            }
            return row
        }
    }

    func reviewSelection(focused: Set<String>? = nil) -> Set<String> {
        let available = Set(rows?.map(\.id) ?? [])
        let selected = review?.selected.intersection(available) ?? available
        return focused.map { selected.intersection($0) } ?? selected
    }

    func savingReview(_ proposed: [Evidence], selected: Set<String>) throws -> Self {
        guard stage == .ready || stage == .paused, let rows, !rows.isEmpty,
            rows.count <= 40, rows.count == proposed.count,
            Set(rows.map(\.id)).count == rows.count, selected.isSubset(of: Set(rows.map(\.id)))
        else { throw Problem.invalid }
        var lookups = [String: PullReview]()
        var removed = Set<String>()
        for (original, edited) in zip(rows, proposed) {
            var expected = original
            expected.pulls = edited.pulls
            guard edited == expected else { throw Problem.invalid }
            guard edited.pulls != original.pulls else { continue }
            if let pulls = edited.pulls {
                guard pulls.items.count <= 10, Set(pulls.items.map(\.id)).count == pulls.items.count,
                    pulls.items.allSatisfy({ item in
                        item.id > 0 && ["open", "closed", "merged"].contains(item.status)
                            && item.url.absoluteString == "https://github.com/\(repo)/pull/\(item.id)"
                    })
                else { throw Problem.invalid }
                lookups[original.id] = pulls
            } else {
                removed.insert(original.id)
            }
        }
        var updated = self
        updated.review = Review(selected: selected, lookups: lookups, removed: removed)
        if stage == .ready, permission == nil, !incomplete, updated.unfinishedPulls.isEmpty {
            updated.message = nil
        }
        return updated
    }

    var missingSecondPage: Bool?
    var canResumeCommits: Bool {
        guard permission == nil, missingSecondPage == true, incomplete,
            stage == .paused || stage == .ready, let rows, (1...20).contains(rows.count)
        else { return false }
        return rows.allSatisfy { $0.pulls == nil }
    }

    var canRepeatWindow: Bool { (stage == .failed || stage == .paused) && rows == nil }
    var attentionKind: AttentionItem.Kind? {
        switch stage {
        case .reading, .linking: nil
        case .failed: .blocked
        case .paused: .paused
        case .ready: partial ? .partial : nil
        }
    }
    var summary: String {
        switch stage {
        case .reading: return "Checking " + repo
        case .linking: return "Checking pull requests · " + repo
        case .failed: return "Couldn’t check " + repo
        case .paused: return "Check interrupted · " + repo
        case .ready:
            if partial {
                return "Review partial results · " + repo
            }
            if permission != nil, let rows {
                let count = rows.filter { $0.reviewedBefore != true }.count
                if count > 0 {
                    return "Review " + String(count) + (count == 1 ? " new commit" : " new commits")
                }
            }
            return "Review " + String(rows?.count ?? 0) + " commits · " + repo
        }
    }
}

/// A local proposal from a reminder or a specific answer in history.
struct Revisit: Identifiable, Equatable {
    struct Choice: Equatable {
        let route: WorkerRoute
        let version: SavedAnswer.Key
    }
    var choice: Choice? = nil
    let owner: UUID?
    let channel: UUID
    let name: String
    let turn: Turn
    var id: UUID { turn.id }

    // Instruction text can repeat. Resolve the saved generation and its
    // recorded position, never search for a matching sentence.
    var selectedVersion: (worker: Worker, answer: SavedAnswer, number: Int)? {
        guard let choice, choice.route.channel == channel, choice.route.turn == turn.id,
            let worker = turn.workers.first(where: { $0.id == choice.route.worker })
        else { return nil }
        let versions = worker.savedAnswers
        guard let index = versions.firstIndex(where: { $0.id == choice.version }),
            versions[index].phase == .finished, versions[index].instruction != nil
        else { return nil }
        return (worker, versions[index], versions.count - index)
    }

    var sampleLink: ResultLink? {
        guard let selectedVersion, case .generation(let generation) = selectedVersion.answer.id else {
            return nil
        }
        return ResultLink(
            channel: channel, turn: turn.id, worker: selectedVersion.worker.id,
            generation: generation, grant: nil, formatSample: true)
    }

    var options: [Worker] {
        if choice != nil { return selectedVersion.map { [$0.worker] } ?? [] }
        return turn.workers.filter { $0.phase == .finished && !$0.instructions.isEmpty }
    }

    func text(for worker: Worker) -> String {
        if choice != nil {
            guard let selectedVersion, selectedVersion.worker == worker else { return "" }
            return worker.reusableInstructions(through: selectedVersion.answer.instructionIndex)
                .joined(separator: "\n\n")
        }
        return worker.reusableInstructions.joined(separator: "\n\n")
    }
}

/// An explicit local reminder proposal. Its sample never enters the notification.
struct RecurringRevisit: Identifiable, Equatable {
    var requiresSubstitution: Bool { RoutineSummary.onlyOnChange(draft) }
    var frequency: ReminderSchedule.Frequency { weekday == nil ? .daily : .weekly }
    let sample: Revisit
    let draft: String
    let weekday: Int?
    let hour: Int
    let minute: Int
    let timeZone: TimeZone?
    var id: UUID { sample.id }

    static func mightMatch(_ draft: String) -> Bool {
        guard !draft.isEmpty, draft.utf8.count <= 120 else { return false }
        let phrase = draft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return phrase.hasPrefix("do this ") || phrase.hasPrefix("remind me to do this ")
            || phrase.hasPrefix("run this ")
    }

    init?(sample: Revisit, draft: String) {
        guard draft.utf8.count <= 120, sample.turn.workers.count == 1,
            let worker = sample.options.first, worker.specialist == nil, !worker.answer.isEmpty
        else { return nil }
        var phrase = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!")).lowercased()
        phrase = RoutineSummary.stripChangeQualifier(from: phrase)
        guard
            let prefix = ["do this ", "remind me to do this ", "run this "]
                .first(where: { phrase.hasPrefix($0) }),
            let parsed = RecurringTime(String(phrase.dropFirst(prefix.count)))
        else { return nil }
        self.sample = sample
        self.draft = draft
        weekday = parsed.weekday
        hour = parsed.hour
        minute = parsed.minute
        timeZone = parsed.timeZone
    }

    func suggestion(after now: Date, zone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone ?? zone
        // The picker derives the repeating reminder’s wall time from this date. A nonexistent
        // spring-forward time must never shift all future reminders to 3 AM.
        return calendar.nextDate(
            after: now, matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday),
            matchingPolicy: .strict)
    }
}

private struct RecurringTime {
    let weekday: Int?
    let hour: Int
    let minute: Int
    let timeZone: TimeZone?

    init?(_ phrase: String) {
        let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let suffix: Substring
        if phrase == "daily" || phrase.hasPrefix("daily at ") {
            weekday = nil
            suffix = phrase.dropFirst("daily".count)
        } else {
            guard phrase.hasPrefix("every ") else { return nil }
            let rest = phrase.dropFirst("every ".count)
            guard let day = rest.split(separator: " ").first, rest.hasPrefix(day) else { return nil }
            if day == "day" {
                weekday = nil
            } else if let index = days.firstIndex(of: String(day)) {
                weekday = index + 1
            } else {
                return nil
            }
            suffix = rest.dropFirst(day.count)
        }
        var clock = (9, 0)
        var zone: TimeZone?
        if !suffix.isEmpty {
            guard suffix.hasPrefix(" at ") else { return nil }
            let parts = suffix.dropFirst(4).components(separatedBy: " in ")
            guard parts.count <= 2, let parsed = Self.parseClock(parts[0]) else { return nil }
            clock = parsed
            if parts.count == 2 {
                // Short zone names like CST have different meanings around the world.
                let name = parts[1]
                if name == "utc" {
                    zone = TimeZone(secondsFromGMT: 0)
                } else {
                    guard name.contains("/"),
                        let identifier = TimeZone.knownTimeZoneIdentifiers.first(where: {
                            $0.lowercased() == name
                        }), let region = TimeZone(identifier: identifier)
                    else { return nil }
                    zone = region
                }
            }
        }
        (hour, minute) = clock
        timeZone = zone
    }

    private static func parseClock(_ text: String) -> (Int, Int)? {
        if text == "noon" { return (12, 0) }
        if text == "midnight" { return (0, 0) }
        let suffix = ["am", "pm"].first { text.hasSuffix($0) }
        var digits = text.dropLast(suffix == nil ? 0 : 2)
        if suffix != nil, digits.last == " " { digits.removeLast() }
        let fields = digits.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count <= 2, fields[0].count <= 2,
            fields.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
            let hour = Int(fields[0])
        else { return nil }
        var minute = 0
        if fields.count == 2 {
            guard fields[1].count == 2, let value = Int(fields[1]), value < 60 else { return nil }
            minute = value
        }
        if let suffix {
            guard (1...12).contains(hour) else { return nil }
            return (hour % 12 + (suffix == "pm" ? 12 : 0), minute)
        }
        guard fields.count == 2, fields[0].count == 2, hour < 24 else { return nil }
        return (hour, minute)
    }

}

/// Keep the original wall clock even when iOS grants a late background opportunity.
struct WeeklyCheck: Codable, Equatable {
    let weekday: Int
    let hour: Int
    let minute: Int
    let zone: String
    let first: Date

    init?(weekday: Int, hour: Int, minute: Int, zone: TimeZone, after now: Date) {
        guard (1...7).contains(weekday), (0...23).contains(hour), (0...59).contains(minute),
            let date = Self.occurrence(weekday, hour, minute, zone, after: now)
        else { return nil }
        self.weekday = weekday
        self.hour = hour
        self.minute = minute
        self.zone = zone.identifier
        first = date
    }

    private static func occurrence(
        _ weekday: Int, _ hour: Int, _ minute: Int, _ zone: TimeZone, after now: Date
    ) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.nextDate(
            after: now,
            matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday),
            matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    init?(startingAt date: Date, zone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let start = calendar.dateInterval(of: .minute, for: date)?.start,
            let weekday = parts.weekday, let hour = parts.hour, let minute = parts.minute
        else { return nil }
        self.weekday = weekday
        self.hour = hour
        self.minute = minute
        self.zone = zone.identifier
        first = start
    }

    func next(after attempt: Date?) -> Date {
        guard let zone = TimeZone(identifier: zone), (1...7).contains(weekday),
            (0...23).contains(hour), (0...59).contains(minute)
        else { return .distantFuture }
        guard let attempt, attempt >= first else { return first }
        return Self.occurrence(weekday, hour, minute, zone, after: attempt) ?? .distantFuture
    }
}

/// A first schedule grants only a public read on a visit to this channel.
/// The exact reviewed boundary and optional sample are checked again on save.
struct WeeklyStart: Identifiable, Equatable {
    let id: UUID
    let name: String
    let draft: DraftToSave
    let repo: String
    let prior: Channel.ReviewContinuation
    let weekly: WeeklyCheck
    let sample: Revisit?

    init?(_ channel: Channel, owner: UUID?, sample: RecurringRevisit?, now: Date, calendar: Calendar) {
        guard channel.onReturn == nil, channel.repositoryCheck == nil, channel.archived != true,
            channel.draft.utf8.count <= 120, let repo = channel.repo,
            let draft = channel.draftToSave(owner: owner), draft.followUps == nil
        else { return nil }
        var text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!")).lowercased()
        let instruction = RoutineSummary.stripChangeQualifier(from: text)
        let conditional = instruction != text
        text = instruction
        if text.hasPrefix("check every ") {
            text.removeFirst("check ".count)
            self.sample = nil
        } else {
            guard conditional, let sample, sample.draft == draft.text,
                let worker = sample.sample.options.first, worker.repo == repo,
                worker.limitedCoverage == false, !worker.coverage.isEmpty,
                let window = worker.sourceWindow, window.duration > 0, window.end <= now,
                let prefix = ["do this ", "run this "].first(where: { text.hasPrefix($0) })
            else { return nil }
            text.removeFirst(prefix.count)
            self.sample = sample.sample
        }
        guard let time = RecurringTime(text), let day = time.weekday,
            let weekly = WeeklyCheck(
                weekday: day, hour: time.hour, minute: time.minute,
                zone: time.timeZone ?? calendar.timeZone, after: now),
            let prior = channel.nextReview(for: repo, now: now),
            (try? prior.history(repo, now: now)) != nil
        else { return nil }
        id = channel.id
        name = channel.name
        self.draft = draft
        self.repo = repo
        self.prior = prior
        self.weekly = weekly
    }
}

struct ReturnCheck: Codable, Equatable {
    var id = UUID()
    let repo: String
    let owner: UUID?
    var attempted: Date?
    var onAppReturn: Bool?
    var background: Bool?
    var lastInBackground: Bool?
    var alert: CheckAlert?
    var pausedUntil: Date?
    var weekly: WeeklyCheck?
    var sample: Sample?

    /// Persist identifiers only. Corrections made after the approved version
    /// must not silently become part of a future investigation.
    struct Sample: Codable, Equatable {
        let channel: UUID
        let turn: UUID
        let worker: UUID
        let generation: UUID

        init?(_ review: Revisit?) {
            guard let review, let original = review.options.first else { return nil }
            channel = review.channel
            turn = review.id
            worker = original.id
            generation = original.generation
        }
    }

    struct Instructions: Equatable {
        let sample: Sample
        let text: String
    }

    func instructions(in channel: Channel) -> Instructions? {
        guard let sample, sample.channel == channel.id, repo == channel.repo,
            channel.archived != true, channel.onReturn == self,
            let turn = channel.turns.first(where: { $0.id == sample.turn }),
            turn.workers.count == 1, let worker = turn.workers.first,
            worker.id == sample.worker, worker.repo == repo
        else { return nil }
        let versions = worker.savedAnswers.filter { $0.id == .generation(sample.generation) }
        guard versions.count == 1, let version = versions.first, version.phase == .finished,
            version.instruction != nil
        else { return nil }
        let text = worker.reusableInstructions(through: version.instructionIndex).joined(separator: "\n\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Instructions(sample: sample, text: text)
    }

    var next: Date? {
        [attempted?.addingTimeInterval(86400), pausedUntil, weekly?.next(after: attempted)]
            .compactMap { $0 }.max()
    }
}

/// A title filter is evaluated on the phone. Neither the filter nor the
/// matching title belongs in a provider request or notification payload.
struct CheckAlert: Codable, Equatable {
    let id: UUID
    let phrase: String
    // Missing on existing rules. Permission for a matching title never
    // implies permission to interrupt for an unsuccessful check.
    private(set) var includeProblems: Bool?
    let fileUnmatched: Bool?
    private(set) var notifyChanges: Bool?

    init?(
        _ input: String, includeProblems: Bool = false, fileUnmatched: Bool = false,
        notifyChanges: Bool? = nil
    ) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 80, !text.contains(where: { $0.isNewline }),
            input.isEmpty || !text.isEmpty, !fileUnmatched || !text.isEmpty
        else { return nil }
        id = UUID()
        phrase = text
        self.includeProblems = includeProblems ? true : nil
        self.fileUnmatched = fileUnmatched ? true : nil
        self.notifyChanges = notifyChanges
    }

    static func forChannel(_ alerts: ChannelAlerts, preserving old: CheckAlert? = nil) -> CheckAlert? {
        let changes = alerts.allows(kind: .changeDetected)
        let problems = alerts.allows(kind: .checkFailed)
        guard var rule = old else {
            return problems ? CheckAlert("", includeProblems: true, notifyChanges: changes) : nil
        }
        rule.includeProblems = problems ? true : nil
        rule.notifyChanges = changes
        return rule
    }

    struct Notice: Equatable {
        let check: UUID
        let rule: UUID
        var identifier: String { "check." + check.uuidString }
        enum Outcome: Equatable { case changes, failed, partial }
        var outcome: Outcome = .changes
        var message: String {
            switch outcome {
            case .changes: "New changes are ready to review in Blot."
            case .failed: "Blot couldn’t complete a check. Open to review."
            case .partial: "Blot could only check part of a source. Open to review."
            }
        }
    }

    func matches(_ row: Evidence) -> Bool {
        row.reviewedBefore != true && (phrase.isEmpty || row.title.localizedCaseInsensitiveContains(phrase))
    }
}

extension Channel {
    func alertSelection(for tap: ReminderTap, owner: UUID?) -> Set<String>? {
        guard tap.publicCheck, selection == nil, let notice = publicNotice(owner: owner),
            notice.check == tap.id, notice.rule == tap.attempt, notice.outcome == .changes,
            let alert = onReturn?.alert, let rows = repositoryCheck?.rows
        else { return nil }
        return Set(rows.filter(alert.matches).map(\.id))
    }

    func publicNotice(owner: UUID?) -> CheckAlert.Notice? {
        guard muteResults != true, archived != true, let permission = onReturn,
            permission.owner == owner, permission.repo == repo, let alert = permission.alert,
            permission.onAppReturn == true || alert.notifyChanges != nil,
            let check = repositoryCheck,
            check.permission == permission.id, check.alertID == alert.id, check.repo == permission.repo
        else { return nil }
        let outcome: CheckAlert.Notice.Outcome
        switch check.stage {
        case .failed where alert.includeProblems == true: outcome = .failed
        case .ready where check.partial:
            guard alert.includeProblems == true else { return nil }
            outcome = .partial
        case .ready where alert.notifyChanges != false && check.rows?.contains(where: alert.matches) == true:
            outcome = .changes
        default: return nil
        }
        return CheckAlert.Notice(check: check.id, rule: alert.id, outcome: outcome)
    }
}

extension Workspace {
    func publicDestination(for tap: ReminderTap) -> UUID? {
        guard tap.publicCheck, let rule = tap.attempt else { return nil }
        return channels.first { channel in
            guard let notice = channel.publicNotice(owner: owner) else { return false }
            return notice.check == tap.id && notice.rule == rule
        }?.id
    }
}

struct CheckTiming: Equatable {
    enum Action: Equatable {
        case once(Channel.ReviewContinuation)
        case frequency(WeeklyCheck?)
        case pause(Date)
        case resume, stop
    }
    let channel: UUID
    let permission: ReturnCheck
    let action: Action
    let draft: String?
}

extension Channel {
    // Only complete, unambiguous phrases in a plain channel draft get a local review.
    func timingProposal(now: Date = .now, calendar: Calendar = .current) -> CheckTiming? {
        guard let permission = onReturn, permission.repo == repo, archived != true,
            target == nil, reference == nil, passage == nil, !includeSource, parallelReview != true,
            preparedFollowUps == nil, draft.utf8.count <= 80
        else { return nil }
        let phrase = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!")).lowercased()
        let action: CheckTiming.Action
        switch phrase {
        case "check daily", "check every day":
            guard permission.weekly != nil, repositoryCheck?.active != true else { return nil }
            action = .frequency(nil)
        case let text where text.hasPrefix("check every "):
            guard repositoryCheck?.active != true,
                let parsed = RecurringTime(String(text.dropFirst("check ".count))),
                let weekday = parsed.weekday,
                let schedule = WeeklyCheck(
                    weekday: weekday, hour: parsed.hour, minute: parsed.minute,
                    zone: parsed.timeZone ?? calendar.timeZone, after: now)
            else { return nil }
            action = .frequency(schedule)
        case "run it now", "check now", "check this repository now":
            guard repositoryCheck == nil, additionalReferences?.isEmpty != false,
                let previous = nextReview(for: permission.repo, now: now),
                let source = try? previous.history(permission.repo, now: now),
                source.window.end > previous.through
            else { return nil }
            action = .once(previous)
        case "stop these reports", "stop automatic checks", "stop checking this repository": action = .stop
        case "resume checks", "resume automatic checks":
            guard let until = permission.pausedUntil, until > now else { return nil }
            action = .resume
        default:
            guard
                let prefix = ["pause until ", "pause checks until ", "pause automatic checks until "]
                    .first(where: { phrase.hasPrefix($0) })
            else { return nil }
            let day = String(phrase.dropFirst(prefix.count))
            let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
            let offset: Int
            if day == "tomorrow" {
                offset = 1
            } else if let index = days.firstIndex(of: day) {
                offset = (index + 7 - calendar.component(.weekday, from: now)) % 7 + 1
            } else {
                return nil
            }
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
            action = .pause(calendar.startOfDay(for: date))
        }
        return CheckTiming(channel: id, permission: permission, action: action, draft: draft)
    }
}

struct CommitCheck: Codable, Equatable, Identifiable {
    enum Result: String, Codable {
        case reviewed = "Reviewed by you"
        case unchanged = "No new commits"
        case filtered = "No matching titles"
        case incomplete = "Partial check"
        case failed = "Couldn’t check"
    }

    let id: UUID
    let repo: String
    let window: DateInterval
    let result: Result
    let date: Date
    var commits: [Evidence]?
    var filterID: UUID?

    var receipt: RoutineReceipt {
        let outcome: RoutineReceipt.Outcome
        switch result {
        case .reviewed: outcome = .reviewed
        case .unchanged: outcome = .unchanged
        case .filtered: outcome = .filtered
        case .incomplete: outcome = .incomplete
        case .failed: outcome = .failed
        }
        return RoutineReceipt(
            id: id, date: date, outcome: outcome, summary: result.record, detail: result.recordDetail)
    }
}

extension Channel {
    /// Only a fresh read extending this exact checkpoint can advance it.
    /// Comparing full IDs includes any known one-second boundary overlap.
    func commitCheckResult(
        _ history: PublicHistory, from previous: ReviewContinuation,
        response: PublicHistory.Result?, now: Date, watching alert: CheckAlert? = nil
    ) -> CommitCheck.Result? {
        let window = history.window
        guard nextReview(for: history.repo, now: now, watching: alert) == previous,
            window.start == previous.through.addingTimeInterval(-1),
            window.end > previous.through, window.end <= now,
            previous.nextReviewedStart.map({ window.end <= $0.addingTimeInterval(1) }) ?? true
        else { return nil }
        let result: CommitCheck.Result
        if let response {
            if response.incomplete {
                result = .incomplete
            } else {
                let compared = comparingCommits(response.rows, for: history.repo, now: now)
                let fresh = compared.filter { $0.reviewedBefore != true }
                if fresh.isEmpty {
                    result = .unchanged
                } else {
                    // GitHub previews redact sensitive-looking titles and cap
                    // them at 160 characters. Don't infer a negative from either.
                    guard let alert, alert.fileUnmatched == true, !alert.phrase.isEmpty,
                        onReturn?.alert == alert, onReturn?.onAppReturn == true, muteResults != true,
                        fresh.allSatisfy({ row in
                            row.title.count < 160 && !row.title.contains("[redacted]")
                                && !row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                && !alert.matches(row)
                        })
                    else { return nil }
                    result = .filtered
                }
            }
        } else {
            result = .failed
        }
        return result
    }
}
