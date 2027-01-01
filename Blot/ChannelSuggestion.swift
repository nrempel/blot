import Foundation

/// A name and one-line role for a new channel, proposed by a model on this device.
/// Either part is missing when the model's text was unusable.
struct ChannelSuggestion: Equatable, Sendable {
    var name: String?
    var summary: String?
}

/// Text generation that never leaves the device. `ready` is false wherever no such model exists.
protocol ChannelSuggesting: Sendable {
    var ready: Bool { get }
    func suggest(role: String) async throws -> ChannelSuggestion
}

enum ChannelSuggestions {
    static let roleLimit = 600
    static let nameLimit = 40
    static let summaryLimit = 160

    /// Whether to offer a suggestion at all. Without a ready on-device model the form stays manual.
    static func offered(role: String, using suggester: (any ChannelSuggesting)?) -> Bool {
        let text = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let suggester, !text.isEmpty, text.count <= roleLimit else { return false }
        return suggester.ready
    }

    /// Nil means nothing usable: no model, a refusal, an error or empty output. Never a failure to show.
    static func suggest(
        role: String, using suggester: (any ChannelSuggesting)?, available: (String) -> Bool
    ) async -> ChannelSuggestion? {
        guard offered(role: role, using: suggester), let suggester else { return nil }
        let text = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = try? await suggester.suggest(role: text), !Task.isCancelled else { return nil }
        return clean(raw, role: text, available: available)
    }

    /// Model output is untrusted text. Keep one plain line of each part or drop the part.
    static func clean(_ raw: ChannelSuggestion, role: String, available: (String) -> Bool)
        -> ChannelSuggestion?
    {
        var name = raw.name.flatMap(line)
        while let last = name?.last, ".,;:!?".contains(last) { name?.removeLast() }
        if let text = name, text.isEmpty || text.count > nameLimit || !available(text) { name = nil }

        var summary = raw.summary.flatMap(line)
        let source = line(role) ?? ""
        if let text = summary,
            text.count > summaryLimit || text.count >= source.count
                || text.caseInsensitiveCompare(source) == .orderedSame
        {
            summary = nil
        }
        guard name != nil || summary != nil else { return nil }
        return ChannelSuggestion(name: name, summary: summary)
    }

    private static func line(_ text: String) -> String? {
        let quotes = CharacterSet(charactersIn: "\"'“”‘’`*_#")
        let words = text.unicodeScalars
            .map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: quotes).trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? nil : words
    }
}
