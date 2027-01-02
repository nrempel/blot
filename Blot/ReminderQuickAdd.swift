import Foundation

enum ReminderWhen: String, CaseIterable, Identifiable {
    case tonight
    case tomorrow
    case weekend
    case friday

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tonight: "Tonight"
        case .tomorrow: "Tomorrow 9am"
        case .weekend: "This weekend"
        case .friday: "Every Friday"
        }
    }

    func schedule(after now: Date, calendar: Calendar) -> ReminderSchedule? {
        let date: Date?
        switch self {
        case .tonight:
            date = [19, 21, 23].compactMap {
                calendar.date(bySettingHour: $0, minute: 0, second: 0, of: now)
            }.first { $0 > now }
        case .tomorrow:
            date = calendar.date(byAdding: .day, value: 1, to: now).flatMap {
                calendar.date(bySettingHour: 9, minute: 0, second: 0, of: $0)
            }
        case .weekend:
            date = calendar.nextDate(
                after: now, matching: DateComponents(hour: 9, minute: 0), matchingPolicy: .nextTime
            )
            .flatMap { morning in
                (0...6).compactMap { calendar.date(byAdding: .day, value: $0, to: morning) }
                    .first { calendar.isDateInWeekend($0) }
            }
        case .friday:
            date = calendar.nextDate(
                after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 6),
                matchingPolicy: .nextTime)
        }
        return date.map {
            ReminderSchedule(date: $0, frequency: self == .friday ? .weekly : .once, zone: calendar.timeZone)
        }
    }
}

enum ReminderQuickParser {
    struct Draft {
        let title: String
        let schedule: ReminderSchedule?
        var hasDate = true
    }

    private static let words =
        #/(?i)\b(?:(every\s+)?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)|tonight|tomorrow|this weekend|daily|weekly)\b(?:\s+(?:at\s+)?(?:(\d{1,2})(?::(\d{2}))?\s*(am|pm)|(\d{1,2}):(\d{2}))\b)?/#
    #if canImport(Darwin)
        private static let detector = try? NSDataDetector(
            types: NSTextCheckingResult.CheckingType.date.rawValue)
    #endif

    static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> Draft {
        if let match = text.firstMatch(of: words) {
            let (_, every, weekday, hour, minute, meridiem, twentyFourHour, twentyFourMinute) = match.output
            let phrase = text[match.range].lowercased()
            let time = (hour ?? twentyFourHour).flatMap { Int($0) }
            let minutes = (minute ?? twentyFourMinute).flatMap { Int($0) } ?? 0
            let frequency: ReminderSchedule.Frequency =
                every != nil || phrase.hasPrefix("weekly")
                ? .weekly : phrase.hasPrefix("daily") ? .daily : .once
            let localHour = time.map { hour in
                meridiem.map { hour % 12 + ($0.lowercased() == "pm" ? 12 : 0) } ?? hour
            }
            let day = weekday.flatMap {
                ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
                    .firstIndex(of: $0.lowercased())
            }.map { $0 + 1 }
            let date: Date?
            let validHours = meridiem == nil ? 0...23 : 1...12
            if time.map({ !validHours.contains($0) }) == true || !(0...59).contains(minutes) {
                date = nil
            } else if phrase.hasPrefix("tomorrow") {
                date = ReminderWhen.tomorrow.schedule(after: now, calendar: calendar).flatMap {
                    calendar.date(bySettingHour: localHour ?? 9, minute: minutes, second: 0, of: $0.date)
                }
            } else if phrase.hasPrefix("this weekend") {
                date = ReminderWhen.weekend.schedule(after: now, calendar: calendar).flatMap {
                    calendar.date(bySettingHour: localHour ?? 9, minute: minutes, second: 0, of: $0.date)
                }
            } else if phrase.hasPrefix("tonight") {
                if let localHour {
                    date = calendar.date(bySettingHour: localHour, minute: minutes, second: 0, of: now)
                } else {
                    date = ReminderWhen.tonight.schedule(after: now, calendar: calendar)?.date
                }
            } else {
                date = calendar.nextDate(
                    after: now,
                    matching: DateComponents(
                        hour: localHour ?? 9,
                        minute: minutes,
                        weekday: day ?? (frequency == .weekly ? calendar.component(.weekday, from: now) : nil)
                    ),
                    matchingPolicy: .nextTime)
            }
            return Draft(
                title: removing(match.range, from: text),
                schedule: date.map {
                    ReminderSchedule(date: $0, frequency: frequency, zone: calendar.timeZone)
                })
        }
        #if canImport(Darwin)
            if let match = detector?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                let range = Range(match.range, in: text), let date = match.date
            {
                return Draft(
                    title: removing(range, from: text),
                    schedule: ReminderSchedule(
                        date: date, frequency: .once, zone: match.timeZone ?? calendar.timeZone))
            }
        #endif
        return Draft(
            title: text.trimmingCharacters(in: .whitespacesAndNewlines), schedule: nil, hasDate: false)
    }

    private static func removing(_ range: Range<String.Index>, from text: String) -> String {
        let before = text[..<range.lowerBound].replacing(#/(?i)\s+(?:on|at|by|for)\s*$/#, with: "")
        let after = text[range.upperBound...]
        return [String(before), String(after)].map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;–—")))
        }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

enum ReminderGroup: String, CaseIterable, Identifiable {
    case today = "Today"
    case upcoming = "Upcoming"
    case repeating = "Repeating"

    var id: String { rawValue }

    init(schedule: ReminderSchedule, now: Date, calendar: Calendar = .current) {
        if schedule.frequency != .once {
            self = .repeating
        } else {
            self =
                schedule.date < (calendar.dateInterval(of: .day, for: now)?.end ?? now) ? .today : .upcoming
        }
    }
}

struct ReminderSuggestion: Identifiable {
    let title: String
    let schedule: ReminderSchedule
    var source: UUID?

    var id: String { source?.uuidString ?? title }

    static func recent(
        in channel: Channel, rows: [ChannelReminder], now: Date, calendar: Calendar = .current
    ) -> [Self] {
        var seen = Set((channel.brief.map(\.text) + rows.map(\.prompt)).map { $0.lowercased() })
        let sources = Set(channel.brief.compactMap(\.source)).union(rows.map(\.id))
        let recent = channel.turns.suffix(12).reversed().compactMap { turn -> Self? in
            guard turn.omitFromContext != true, !sources.contains(turn.id),
                let date = turn.suggestedDate, date > now, turn.prompt.count <= 100
            else { return nil }
            let title = ReminderQuickParser.parse(turn.prompt, now: now, calendar: calendar).title
            guard !title.isEmpty, seen.insert(title.lowercased()).inserted else { return nil }
            return Self(
                title: title,
                schedule: ReminderSchedule(date: date, frequency: .once, zone: calendar.timeZone),
                source: turn.id)
        }
        if !recent.isEmpty || !rows.isEmpty { return Array(recent.prefix(3)) }
        let starters: [(String, ReminderWhen)] = [
            ("Call the plumber", .tomorrow), ("Review the week", .weekend), ("Check in", .friday),
        ]
        return starters.compactMap { title, when in
            guard !seen.contains(title.lowercased()),
                let schedule = when.schedule(after: now, calendar: calendar)
            else { return nil }
            return Self(title: title, schedule: schedule)
        }
    }
}
