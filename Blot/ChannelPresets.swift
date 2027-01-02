import Foundation

struct ChannelPreset: Identifiable {
    let name: String
    let icon: String
    let purpose: String

    var id: String { icon }
}

enum ChannelPresets {
    static let suggestions: [ChannelPreset] = [
        .init(name: "Trip", icon: "airplane", purpose: "Bookings, packing, and plans"),
        .init(name: "Home", icon: "house.fill", purpose: "Chores, repairs, and deliveries"),
        .init(name: "Health", icon: "heart.fill", purpose: "Appointments and healthy habits"),
        .init(name: "Money", icon: "creditcard.fill", purpose: "Budgets, bills, and errands"),
        .init(name: "Family", icon: "person.2.fill", purpose: "Schedules, gifts, and shared plans"),
        .init(name: "Work", icon: "briefcase.fill", purpose: "Meetings, projects, and follow-ups"),
        .init(name: "Learning", icon: "book.fill", purpose: "Books, courses, and notes"),
        .init(name: "Routines", icon: "checklist", purpose: "Habits and reminders"),
    ]

    static let fallbackIcon = "sparkles"

    static let icons: [(name: String, symbol: String)] =
        suggestions.map { ($0.name, $0.icon) } + [
            ("Sparkles", fallbackIcon), ("Food", "fork.knife"), ("Car", "car.fill"),
            ("Pets", "pawprint.fill"),
            ("Music", "music.note"), ("Calendar", "calendar"), ("Outdoors", "leaf.fill"),
            ("Fitness", "figure.walk"), ("Shopping", "cart.fill"), ("Mail", "envelope.fill"),
            ("Ideas", "lightbulb.fill"), ("Arts", "paintpalette.fill"), ("Photos", "camera.fill"),
            ("Coffee", "cup.and.saucer.fill"), ("Notes", "note.text"), ("Chat", "bubble.left.fill"),
        ]

    private static let keywords: [(symbol: String, words: Set<String>)] = [
        ("airplane", ["trip", "travel", "flight", "flights", "vacation", "holiday", "packing"]),
        ("house.fill", ["home", "house", "rent", "repair", "repairs", "chore", "chores"]),
        ("heart.fill", ["health", "doctor", "gym", "run", "sleep", "med", "wellness"]),
        ("creditcard.fill", ["money", "budget", "bills", "bill", "tax", "bank", "finance"]),
        ("person.2.fill", ["family", "kid", "kids", "parent", "mom", "dad", "gift", "birthday"]),
        ("briefcase.fill", ["work", "job", "meeting", "meetings", "project", "office", "client"]),
        ("book.fill", ["learning", "learn", "study", "book", "books", "read", "course", "class"]),
        ("checklist", ["routines", "routine", "habit", "habits", "checklist", "reminders"]),
        ("fork.knife", ["food", "cook", "recipe", "recipes", "grocery", "dinner", "meal"]),
        ("car.fill", ["car", "auto", "drive", "driving"]),
        ("pawprint.fill", ["pets", "pet", "dog", "cat", "puppy"]),
        ("music.note", ["music", "guitar", "piano", "sing", "songs"]),
        ("calendar", ["calendar", "schedule", "schedules", "dates"]),
        ("envelope.fill", ["email", "mail", "letters", "inbox"]),
    ]

    static func derive(from description: String) -> (name: String, icon: String) {
        let edges = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        var words = description.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: edges) }.filter { !$0.isEmpty }
        let terms = description.lowercased().split { !$0.isLetter && !$0.isNumber }
        let icon =
            terms.lazy.compactMap { term in
                keywords.first { $0.words.contains(String(term)) }?.symbol
            }.first ?? fallbackIcon
        for prefix in ["help me plan a", "plan a", "help me", "i want to", "i need to", "please"] {
            let parts = prefix.split(separator: " ")
            if words.count > parts.count,
                words.prefix(parts.count).map({ $0.lowercased() }) == parts.map(String.init)
            {
                words.removeFirst(parts.count)
                break
            }
        }
        let title = String(words.prefix(4).joined(separator: " ").prefix(40)).trimmingCharacters(in: edges)
        return (
            String((title.prefix(1).uppercased() + title.dropFirst()).prefix(40)).trimmingCharacters(
                in: edges), icon
        )
    }

    static func validatedIcon(_ icon: String?) -> String? {
        guard let icon, icons.contains(where: { $0.symbol == icon }) else { return nil }
        return icon
    }
}
