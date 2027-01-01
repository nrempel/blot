import Foundation

enum InkStatus: CaseIterable {
    case working, needsYou, paused, ready, stopped

    enum Phase {
        case running, blocked, paused, finished, partial, stopped, closed
    }

    var label: String {
        switch self {
        case .working: "Working"
        case .needsYou: "Needs you"
        case .paused: "Paused"
        case .ready: "Ready"
        case .stopped: "Stopped"
        }
    }

    var symbolName: String {
        switch self {
        case .working: "drop.fill"
        case .needsYou: "exclamationmark.bubble"
        case .paused: "pause.circle"
        case .ready: "checkmark.circle"
        case .stopped: "stop.circle"
        }
    }

    static func resolve(phase: Phase, hasEvidence: Bool, needsChoice: Bool = false, failed: Bool = false)
        -> Self
    {
        if needsChoice { return .needsYou }
        if failed { return .stopped }
        switch phase {
        case .running: return .working
        case .blocked: return .needsYou
        case .paused: return .paused
        case .finished, .partial: return hasEvidence ? .ready : .stopped
        case .stopped, .closed: return .stopped
        }
    }
}

enum InkWetness: Equatable {
    static let dryingTime: TimeInterval = 60

    case wet
    case dry(age: TimeInterval?)

    static func evaluate(lastConfirmed: Date?, now: Date, dryAfter: TimeInterval = dryingTime) -> Self {
        guard let lastConfirmed else { return .dry(age: nil) }
        let age = now.timeIntervalSince(lastConfirmed)
        guard age.isFinite, age >= 0 else { return .dry(age: nil) }
        return age < dryAfter ? .wet : .dry(age: age)
    }

    static func ageLabel(_ age: TimeInterval?) -> String {
        guard let age, age.isFinite, age >= 0 else { return "Not confirmed" }
        if age < 60 { return "just now" }
        if age < 3_600 { return "\(Int(age / 60))m ago" }
        if age < 86_400 { return "\(Int(age / 3_600))h ago" }
        return "\((age / 86_400).rounded(.down).formatted(.number.precision(.fractionLength(0))))d ago"
    }
}
