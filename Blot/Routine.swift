import Foundation

/// A writing preference only shapes how answers read. Saving it must never
/// carry an instruction to act, so action requests are kept out of it.
enum WritingPreference {
    private static let verbs: Set<String> = [
        "send", "email", "e-mail", "emails", "publish", "delete", "merge", "deploy", "buy", "pay",
        "purchase", "notify", "invite", "approve", "forward", "submit", "upload", "transfer", "tweet",
        "dm", "ping", "remind", "cancel", "unsubscribe",
    ]
    private static let phrases = [
        "post to ", "post it", "post this", "post on ", "book a ", "book the ", "open a pull request",
        "open a pr",
        "file an issue", "create an issue", "on my behalf", "without asking", "message them", "text them",
        "tell them", "let them know", "go ahead and", "automatically",
    ]

    /// The first word or phrase that asks Blot to act rather than to write.
    static func action(in text: String) -> String? {
        let lower = text.lowercased()
        if let phrase = phrases.first(where: { lower.contains($0) }) {
            return phrase.trimmingCharacters(in: .whitespaces)
        }
        // Any of these words asks for an action unless a determiner makes it
        // a noun, as in “the email subject line” or “each merge request”.
        for clause in lower.split(whereSeparator: { ".!;:,\n".contains($0) }) {
            var previous: String?
            for word in clause.split(whereSeparator: { !$0.isLetter && $0 != "-" }).map(String.init) {
                if verbs.contains(word), !(previous.map(determiners.contains) ?? false) { return word }
                previous = word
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

    static func onlyOnChange(_ draft: String) -> Bool {
        let lower = draft.lowercased()
        return [
            "only bother me", "only if something changed", "if something changed",
            "only when something changes",
        ]
        .contains(where: lower.contains)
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
