import Foundation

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
