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
