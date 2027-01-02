import Foundation

enum HostedProvider: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case chatgptPlan, openai, claude, grok

    init?(route: ProviderRoute) {
        guard let provider = Self.allCases.first(where: { $0.route.hasSameProviderAccount(as: route) })
        else { return nil }
        self = provider
    }

    var route: ProviderRoute {
        let chat: ProviderCapabilities = [.chat, .functionTools, .webSearch]
        switch self {
        case .chatgptPlan:
            return .init(
                providerID: "openai", providerName: "ChatGPT", accountType: .chatGPTPlan,
                payerLabel: "your ChatGPT plan", capabilities: chat.union(.mcp))
        case .openai:
            return .init(
                providerID: rawValue, providerName: "OpenAI", accountType: .apiKey,
                payerLabel: "your OpenAI account",
                capabilities: chat.union([.hostedRun, .browser, .hostedMCP, .background, .schedules]))
        case .claude:
            return .init(
                providerID: rawValue, providerName: "Claude", accountType: .apiKey,
                payerLabel: "your Anthropic account",
                capabilities: chat.union([.hostedRun, .hostedMCP, .background, .schedules, .perRunSpendCap]))
        case .grok:
            return .init(
                providerID: rawValue, providerName: "Grok", accountType: .apiKey,
                payerLabel: "your xAI account", capabilities: chat.union(.hostedMCP))
        }
    }

    var displayName: String { route.providerName }
    var accountName: String { route.payerLabel }
    var capabilities: ProviderCapabilities { route.capabilities }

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

}

extension ProviderRoute {
    func hasSameProviderAccount(as other: Self) -> Bool {
        providerID == other.providerID && accountType == other.accountType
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
        let provider: ProviderRoute?
    }

    case available(ProviderRoute)
    case unavailable(reason: String, alternative: Alternative?)
}

enum HostedRouting {
    static func route(_ capability: HostedCapability, selected: ProviderRoute, available: [ProviderRoute])
        -> HostedRoute
    {
        let connected = available.first { $0.hasSameProviderAccount(as: selected) }
        let supported = (connected ?? selected).capabilities.supports(capability)
        if supported, let connected { return .available(connected) }
        let reason: String
        switch (capability, selected.accountType) {
        case _ where supported:
            reason = "\(selected.providerName) isn’t connected for hosted work."
        case (.browser, .chatGPTPlan), (.keepGoing, .chatGPTPlan):
            reason = "Your ChatGPT plan doesn’t include hosted computers."
        case (.schedule, _) where selected.hasSameProviderAccount(as: HostedProvider.openai.route):
            reason = ComputerFailure.unsupportedScheduleLimit.message
        case (.browser, _):
            reason = "\(selected.providerName) doesn’t support hosted browser clicks."
        case (.keepGoing, _):
            reason = "\(selected.providerName) doesn’t support background runs."
        case (.schedule, _):
            reason = "\(selected.providerName) doesn’t support capped schedules."
        }
        let alternative: HostedRoute.Alternative?
        if let other = available.first(where: {
            !$0.hasSameProviderAccount(as: selected) && $0.capabilities.supports(capability)
        }) {
            alternative = .init(label: "Use \(other.providerName)", provider: other)
        } else if capability == .schedule {
            alternative = .init(label: "Remind me to run this", provider: nil)
        } else {
            alternative = nil
        }
        return .unavailable(reason: reason, alternative: alternative)
    }
}
