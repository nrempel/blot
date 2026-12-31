import Foundation

struct BriefItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case remit = "Responsibility"
        case decision = "Decision"
        case procedure = "Procedure"
        case fact = "Note"
        case commitment = "Follow-up"
    }
    var id = UUID()
    var kind: Kind
    var text: String
    var source: UUID?
    var shared = false
    var due: Date?
    var done = false

    var description: String {
        guard let due else { return text }
        return text + " · " + due.formatted(date: .abbreviated, time: .shortened)
    }

    var preparation: String {
        "Help me prepare for this follow-up. What needs my attention, and what can we do now?\n" + description
            + " (" + TimeZone.current.identifier + ")"
    }
}

extension Channel {
    var brief: [BriefItem] { savedItems ?? [] }
    var upcoming: [BriefItem] {
        brief.filter { !$0.done && $0.due != nil }.sorted {
            ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture)
        }
    }
    func attention(at now: Date) -> BriefItem? {
        guard let item = upcoming.first, let due = item.due, due <= now.addingTimeInterval(86400) else {
            return nil
        }
        return item
    }

    var sharedBrief: [BriefItem] { brief.filter { $0.shared && !$0.done } }

    var capture: BriefItem? {
        guard target == nil, !includeSource, reference == nil, passage == nil, parallelReview != true else {
            return nil
        }
        let line = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        for (prefix, kind) in [
            ("remember that ", BriefItem.Kind.fact), ("remember ", .fact), ("we decided ", .decision),
            ("remind me to ", .commitment), ("keep track of ", .commitment), ("look after ", .remit),
        ] where line.lowercased().hasPrefix(prefix) {
            let text = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return BriefItem(kind: kind, text: text)
        }
        return nil
    }

    mutating func keep(_ item: BriefItem) -> Bool {
        var next = brief.filter { $0.id != item.id }
        guard !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, item.text.count <= 600,
            (item.kind == .commitment) == (item.due != nil),
            item.kind == .commitment || !item.done,
            item.source.map({ key in turns.contains { $0.id == key } }) ?? true,
            !item.shared || item.done || next.filter({ $0.shared && !$0.done }).count < 12
        else { return false }
        next.insert(item, at: 0)
        savedItems = next
        return true
    }
}

extension BriefItem {
    #if os(iOS)
        static func dates(in text: String) -> [Date] {
            guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
            else { return [] }
            let matches = detector.matches(
                in: text, options: [], range: NSRange(text.startIndex..., in: text))
            guard matches.count == 1, let match = matches.first, match.duration == 0, let date = match.date
            else { return [] }
            return [date]
        }
    #endif

    var background: String {
        guard let due else { return kind.rawValue + " · " + text }
        return kind.rawValue + " · " + text + " · " + ISO8601DateFormatter().string(from: due)
    }
}

extension Channel {
    /// Consider only the user's new request. Never scan answers, files or retrieved content.
    mutating func suggestFollowUp(now: Date, detect: (String) -> [Date]) {
        guard let last = turns.last, last.prompt.count <= 600, last.omitFromContext != true,
            let worker = last.workers.first, worker.reference == nil, worker.passage == nil,
            worker.repo == nil,
            worker.instructions.count == 1, last.suggestedDate == nil,
            !brief.contains(where: { $0.source == last.id || $0.text == last.prompt })
        else { return }
        let words = Set(last.prompt.lowercased().split { !$0.isLetter }.map(String.init))
        let cues: Set<String> = [
            "due", "renew", "renews", "renewal", "expires", "deadline", "meeting", "review", "critique",
            "appointment", "interview", "release", "launch", "submit", "pay", "remind", "follow",
            "presentation",
        ]
        guard !words.isDisjoint(with: cues),
            words.isDisjoint(with: [
                "cancelled", "canceled", "ignore", "hypothetical", "example", "fictional", "already", "never",
                "not",
            ])
        else { return }
        let dates = detect(last.prompt)
        guard dates.count == 1, let date = dates.first, date > now,
            !upcoming.contains(where: { $0.due == date })
        else { return }
        turns[turns.count - 1].suggestedDate = date
    }
}
