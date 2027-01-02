import Foundation

enum HostedProvider: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case chatgptPlan, openai, claude, grok

    var displayName: String {
        switch self {
        case .chatgptPlan: "ChatGPT"
        case .openai: "OpenAI"
        case .claude: "Claude"
        case .grok: "Grok"
        }
    }

    var accountName: String {
        switch self {
        case .chatgptPlan: "your ChatGPT plan"
        case .openai: "your OpenAI account"
        case .claude: "your Anthropic account"
        case .grok: "your xAI account"
        }
    }

    var computerLabel: String {
        switch self {
        case .chatgptPlan: "ChatGPT"
        case .openai: "OpenAI’s computer"
        case .claude: "Anthropic’s computer"
        case .grok: "xAI’s computer"
        }
    }

    var fixtureLabel: String { "Test server on this Mac · not \(displayName)" }
    var runningLabel: String { "Working · on \(displayName) · your API key" }
    var cloudRunningNote: String { "Runs in \(displayName)’s cloud while Blot is closed." }
    var unreportedCost: String { "\(displayName) didn’t report the cost. Check \(accountName)." }
    var scheduleBilledLine: String { "Each run is billed to \(accountName)" }
    var scheduleCostNotReported: String { "Cost not reported by \(displayName)" }

    func perRunCapNote(dollars: String) -> String {
        if self == .claude {
            return "Anthropic pauses new work at $\(dollars) per run; requests already started can finish."
        }
        return "\(displayName) is asked to stop each run at about $\(dollars)."
    }

    var capabilities: ProviderCapabilities {
        let chat: ProviderCapabilities = [.chat, .functionTools, .webSearch]
        switch self {
        case .chatgptPlan:
            return chat
        case .openai:
            return chat.union([.hostedRun, .browser, .mcp, .background, .schedules])
        case .claude:
            return chat.union([.hostedRun, .mcp, .background, .schedules, .perRunSpendCap])
        case .grok:
            return chat.union(.mcp)
        }
    }
}

extension ProviderCapabilities {
    var schedulesWithSpendCap: Bool { contains([.schedules, .perRunSpendCap]) }

    func supports(_ capability: HostedCapability) -> Bool {
        switch capability {
        case .browser: contains(.browser)
        case .keepGoing: contains(.background)
        case .schedule: schedulesWithSpendCap
        }
    }
}

enum HostedCapability: String, Codable, Equatable, Sendable {
    case browser, keepGoing, schedule
}

enum HostedRoute: Equatable, Sendable {
    struct Alternative: Equatable, Sendable {
        let label: String
        let provider: HostedProvider?
    }

    case available(HostedProvider)
    case unavailable(reason: String, alternative: Alternative?)
}

enum HostedRouting {
    static func route(_ capability: HostedCapability, selected: HostedProvider, available: [HostedProvider])
        -> HostedRoute
    {
        let supported = selected.capabilities.supports(capability)
        if supported && available.contains(selected) { return .available(selected) }
        let reason: String
        switch (selected, capability) {
        case (let provider, _) where supported:
            reason = "\(provider.displayName) isn’t connected for hosted work."
        case (.chatgptPlan, .browser), (.chatgptPlan, .keepGoing):
            reason = "Your ChatGPT plan doesn’t include hosted computers."
        case (.openai, .schedule):
            reason = ComputerFailure.unsupportedScheduleLimit.message
        case (_, .browser):
            reason = "\(selected.displayName) doesn’t support hosted browser clicks."
        case (_, .keepGoing):
            reason = "\(selected.displayName) doesn’t support background runs."
        case (_, .schedule):
            reason = "\(selected.displayName) doesn’t support capped schedules."
        }
        let alternative: HostedRoute.Alternative?
        if let other = available.first(where: { $0 != selected && $0.capabilities.supports(capability) }) {
            alternative = .init(label: "Use \(other.displayName)", provider: other)
        } else if capability == .schedule {
            alternative = .init(label: "Remind me to run this", provider: nil)
        } else {
            alternative = nil
        }
        return .unavailable(reason: reason, alternative: alternative)
    }
}
