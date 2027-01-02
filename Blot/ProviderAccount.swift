import Foundation

/// First-class model and hosted-agent providers on the user's own account, mapped onto `ModelProvider` routes.
enum ProviderID: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case chatgpt
    case openai
    case claude
    case grok

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chatgpt: "ChatGPT"
        case .openai: "OpenAI"
        case .claude: "Claude"
        case .grok: "Grok"
        }
    }

    var usesAPIKey: Bool { self != .chatgpt }

    var capabilities: [ProviderCapability] {
        switch self {
        case .chatgpt: [.chatOnPlan]
        case .openai: [.chat, .browser, .background, .schedules]
        case .claude: [.chat, .researchComputer, .background]
        case .grok: [.chat, .browser, .background]
        }
    }

    var payerLabel: String {
        switch self {
        case .chatgpt: "ChatGPT plan"
        case .openai: "OpenAI API"
        case .claude: "Claude API"
        case .grok: "Grok API"
        }
    }

    var accountType: ProviderAccountType {
        self == .chatgpt ? .chatGPTPlan : .apiKey
    }

    var providerCapabilities: ProviderCapabilities {
        switch self {
        case .chatgpt: [.chat, .functionTools, .webSearch, .mcp]
        case .openai:
            [.chat, .functionTools, .hostedRun, .browser, .mcp, .hostedMCP, .background, .schedules]
        case .claude: [.chat, .functionTools, .hostedRun, .mcp, .hostedMCP, .background]
        case .grok: [.chat, .functionTools, .hostedRun, .browser, .mcp, .background]
        }
    }

    var route: ProviderRoute {
        ProviderRoute(
            providerID: rawValue,
            providerName: displayName,
            accountType: accountType,
            payerLabel: payerLabel,
            capabilities: providerCapabilities
        )
    }

    func supports(_ capability: ProviderCapability) -> Bool {
        capabilities.contains(capability)
    }

    /// Providers that can run a hosted browser task (reused in inline browser prompts).
    static var browserProviders: [ProviderID] {
        allCases.filter { $0.supports(.browser) }
    }

    static var apiKeyProviders: [ProviderID] {
        allCases.filter(\.usesAPIKey)
    }
}

enum ProviderCapability: String, CaseIterable, Hashable, Sendable, Identifiable {
    case chatOnPlan
    case chat
    case browser
    case researchComputer
    case background
    case schedules

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chatOnPlan: "Chat on your plan"
        case .chat: "Chat"
        case .browser: "Browser"
        case .researchComputer: "Research computer"
        case .background: "Background"
        case .schedules: "Schedules"
        }
    }
}

/// Static key-entry metadata, permissions guidance and consent disclosures per API-key provider.
struct ProviderKeySpec: Equatable, Sendable {
    let provider: ProviderID
    let keyPrefix: String
    let placeholder: String
    let whoPaysLine: String
    let permissionsTitle: String
    let permissionsGuidance: String
    let permissionsCopyText: String?
    let portalTitle: String
    let portalURL: URL
    let limitsTitle: String?
    let limitsURL: URL?
    let detailsWhy: String
    let detailsWhatIsSent: String
    let detailsToWhom: String
    let detailsWhoPays: String
    let detailsRetention: String

    static func spec(for provider: ProviderID) -> ProviderKeySpec? {
        switch provider {
        case .chatgpt:
            return nil
        case .openai:
            return ProviderKeySpec(
                provider: .openai,
                keyPrefix: "sk-",
                placeholder: "sk-…",
                whoPaysLine: "Billed to your OpenAI API account. ChatGPT plan stays separate.",
                permissionsTitle: "Restricted key permissions",
                permissionsGuidance:
                    "Turn on only Agents and Responses access, and set a monthly spend limit.",
                permissionsCopyText: "api.agents.read\napi.agents.write\napi.responses.write",
                portalTitle: "Open OpenAI keys",
                portalURL: URL(string: "https://platform.openai.com/api-keys")!,
                limitsTitle: "Set monthly limit",
                limitsURL: URL(string: "https://platform.openai.com/settings/organization/limits")!,
                detailsWhy: "Unlocks OpenAI API chat models, hosted browser, background tasks and schedules.",
                detailsWhatIsSent:
                    "Only prompts and context for messages or tasks you explicitly run with OpenAI.",
                detailsToWhom: "OpenAI directly from this iPhone. Blot runs no server.",
                detailsWhoPays:
                    "Your own OpenAI API organization. Never used as a silent fallback for ChatGPT.",
                detailsRetention:
                    "Key stays in this iPhone’s Keychain only — never synced, logged, exported or sent to a model."
            )
        case .claude:
            return ProviderKeySpec(
                provider: .claude,
                keyPrefix: "sk-ant-",
                placeholder: "sk-ant-…",
                whoPaysLine: "Billed to your Anthropic Console account. Used only when you pick Claude.",
                permissionsTitle: "Workspace API key",
                permissionsGuidance:
                    "Create a workspace key in Claude Console and set a monthly spend limit.",
                permissionsCopyText: nil,
                portalTitle: "Open Claude Console",
                portalURL: URL(string: "https://console.anthropic.com/settings/keys")!,
                limitsTitle: "Set spend limit",
                limitsURL: URL(string: "https://console.anthropic.com/settings/limits")!,
                detailsWhy:
                    "Unlocks Claude chat models and Claude Managed Agents for research computer and background tasks.",
                detailsWhatIsSent:
                    "Only prompts and context for messages or tasks you explicitly run with Claude.",
                detailsToWhom: "Anthropic directly from this iPhone. Blot runs no server.",
                detailsWhoPays:
                    "Your own Anthropic Console account. Never used as a silent fallback for another provider.",
                detailsRetention:
                    "Key stays in this iPhone’s Keychain only — never synced, logged, exported or sent to a model."
            )
        case .grok:
            return ProviderKeySpec(
                provider: .grok,
                keyPrefix: "xai-",
                placeholder: "xai-…",
                whoPaysLine: "Billed to your xAI account. Used only when you pick Grok.",
                permissionsTitle: "Grok API key",
                permissionsGuidance:
                    "Create a key in the xAI Console (Grok Dashboard) and set a spending limit.",
                permissionsCopyText: nil,
                portalTitle: "Open xAI Console",
                portalURL: URL(string: "https://console.x.ai")!,
                limitsTitle: nil,
                limitsURL: nil,
                detailsWhy:
                    "Unlocks Grok chat models and Grok Build Cloud Agents for hosted browser and background tasks.",
                detailsWhatIsSent:
                    "Only prompts and context for messages or tasks you explicitly run with Grok.",
                detailsToWhom: "xAI directly from this iPhone. Blot runs no server.",
                detailsWhoPays: "Your own xAI account. Never used as a silent fallback for another provider.",
                detailsRetention:
                    "Key stays in this iPhone’s Keychain only — never synced, logged, exported or sent to a model."
            )
        }
    }

    /// Fast, local format check before hitting any network or test server.
    func formatError(for rawKey: String) -> String? {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count >= keyPrefix.count + 8,
            trimmed.hasPrefix(keyPrefix),
            trimmed.allSatisfy({ $0.isASCII && !$0.isWhitespace })
        else {
            if provider == .openai {
                return
                    "That doesn’t look like an OpenAI API key. Keys start with sk-. Never paste a ChatGPT password or token."
            }
            return "Keys for \(provider.displayName) start with \(keyPrefix) and contain no spaces."
        }
        return nil
    }
}

struct ProviderCredentialRecord: Codable, Equatable, Sendable {
    let provider: ProviderID
    let key: String
    var accountLabel: String
    var isFixture: Bool
}

struct ProviderAccountSummary: Equatable, Sendable {
    let provider: ProviderID
    let accountLabel: String
    let isFixture: Bool
}

enum ProviderKeyValidationState: Equatable, Sendable {
    case idle
    case checking
    case valid(accountLabel: String, isFixture: Bool)
    case invalid(String)

    var isValid: Bool {
        if case .valid = self { true } else { false }
    }
}

struct ProviderModelOption: Equatable, Hashable, Identifiable, Sendable {
    let provider: ProviderID
    let slug: String
    let displayName: String
    let payerLine: String
    let isFixture: Bool

    var id: String { provider.rawValue + ":" + slug }
}

/// Fixture catalogs for simulator / test-server mode. Never presented as live provider catalogs.
enum ProviderFixtureCatalog {
    static func models(for provider: ProviderID, testServer: Bool) -> [ProviderModelOption] {
        switch provider {
        case .chatgpt:
            return []
        case .openai:
            let payer = testServer ? "OpenAI API · Test server" : "OpenAI API · Fixture"
            return [
                ProviderModelOption(
                    provider: .openai, slug: "gpt-5.4", displayName: "GPT-5.4",
                    payerLine: payer, isFixture: true),
                ProviderModelOption(
                    provider: .openai, slug: "gpt-5.4-mini", displayName: "GPT-5.4 mini",
                    payerLine: payer, isFixture: true),
            ]
        case .claude:
            return [
                ProviderModelOption(
                    provider: .claude, slug: "claude-sonnet-4-6", displayName: "Claude Sonnet 4.6",
                    payerLine: "Claude API · Fixture", isFixture: true),
                ProviderModelOption(
                    provider: .claude, slug: "claude-opus-4-6", displayName: "Claude Opus 4.6",
                    payerLine: "Claude API · Fixture", isFixture: true),
            ]
        case .grok:
            return [
                ProviderModelOption(
                    provider: .grok, slug: "grok-4", displayName: "Grok 4",
                    payerLine: "Grok API · Fixture", isFixture: true),
                ProviderModelOption(
                    provider: .grok, slug: "grok-4-fast", displayName: "Grok 4 Fast",
                    payerLine: "Grok API · Fixture", isFixture: true),
            ]
        }
    }
}

/// Storage adapter for per-provider API keys (Keychain on iOS, in-memory in portable tests).
protocol ProviderKeyStorage: Sendable {
    func load(_ provider: ProviderID) throws -> ProviderCredentialRecord?
    func save(_ record: ProviderCredentialRecord) throws
    func delete(_ provider: ProviderID) throws
}

/// Validation adapter so the shared provider layer can replace fixture checks with live provider probes.
protocol ProviderKeyValidating: Sendable {
    func validate(key: String, provider: ProviderID) async -> ProviderKeyValidationState
}

struct FixtureProviderKeyValidator: ProviderKeyValidating {
    let testServer: Bool

    func validate(key: String, provider: ProviderID) async -> ProviderKeyValidationState {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let spec = ProviderKeySpec.spec(for: provider) else {
            return .invalid("This account uses Sign in with ChatGPT.")
        }
        if let formatError = spec.formatError(for: trimmed) {
            return .invalid(formatError)
        }
        if trimmed.localizedCaseInsensitiveContains("invalid")
            || trimmed.localizedCaseInsensitiveContains("bad")
        {
            return .invalid("\(provider.displayName) rejected this key. Check it and try again.")
        }
        let suffix = String(trimmed.suffix(4))
        let label =
            testServer
            ? "Test server · …\(suffix)"
            : "Fixture account · …\(suffix)"
        return .valid(accountLabel: label, isFixture: true)
    }
}

/// Portable manager for API-key provider accounts (Claude, Grok, and OpenAI adapter).
final class MemoryProviderKeyStorage: ProviderKeyStorage, @unchecked Sendable {
    private var records: [ProviderID: ProviderCredentialRecord] = [:]
    private let lock = NSLock()

    func load(_ provider: ProviderID) throws -> ProviderCredentialRecord? {
        lock.lock()
        defer { lock.unlock() }
        return records[provider]
    }

    func save(_ record: ProviderCredentialRecord) throws {
        lock.lock()
        defer { lock.unlock() }
        records[record.provider] = record
    }

    func delete(_ provider: ProviderID) throws {
        lock.lock()
        defer { lock.unlock() }
        records.removeValue(forKey: provider)
    }
}

/// Resolves the active model label, payer, and available choices for a channel without silent fallback.
struct ModelPickerSnapshot: Equatable, Sendable {
    struct Section: Equatable, Identifiable, Sendable {
        let provider: ProviderID
        let header: String
        let payerLine: String
        let options: [ProviderModelOption]
        var id: ProviderID { provider }
    }

    let currentLabel: String
    let currentPayer: String?
    let needsChoice: Bool
    let sections: [Section]
    let addableProviders: [ProviderID]

    static func build(
        channelProviderRaw: String?,
        channelModelSlug: String?,
        chatGPTConnected: Bool,
        chatGPTModels: [Model],
        chatGPTTestServer: Bool,
        connectedAPIProviders: [ProviderID: ProviderAccountSummary],
        testServer: Bool
    ) -> ModelPickerSnapshot {
        var sections = [Section]()

        if chatGPTConnected && !chatGPTModels.isEmpty {
            let payer = chatGPTTestServer ? "Test server" : "ChatGPT plan"
            var options = [
                ProviderModelOption(
                    provider: .chatgpt, slug: "", displayName: "Auto",
                    payerLine: payer, isFixture: chatGPTTestServer)
            ]
            options.append(
                contentsOf: chatGPTModels.filter { $0.visibility == "list" }.map {
                    ProviderModelOption(
                        provider: .chatgpt, slug: $0.slug, displayName: $0.displayName,
                        payerLine: payer, isFixture: chatGPTTestServer)
                }
            )
            sections.append(
                Section(provider: .chatgpt, header: "ChatGPT", payerLine: payer, options: options))
        }

        for provider in ProviderID.apiKeyProviders {
            guard let summary = connectedAPIProviders[provider] else { continue }
            let options = ProviderFixtureCatalog.models(
                for: provider, testServer: testServer || summary.isFixture)
            let payer = options.first?.payerLine ?? provider.payerLabel
            sections.append(
                Section(provider: provider, header: provider.displayName, payerLine: payer, options: options)
            )
        }

        // Progressive disclosure: unconnected providers stay hidden as model sections,
        // surfaced only as compact "Add Claude" / "Add Grok" deep-link rows.
        let addable = ProviderID.apiKeyProviders.filter { connectedAPIProviders[$0] == nil }

        let activeProvider = channelProviderRaw.flatMap(ProviderID.init(rawValue:)) ?? .chatgpt
        if activeProvider == .chatgpt {
            guard chatGPTConnected else {
                return ModelPickerSnapshot(
                    currentLabel: "Choose model", currentPayer: nil, needsChoice: true,
                    sections: sections, addableProviders: addable)
            }
            if let slug = channelModelSlug {
                if let match = chatGPTModels.first(where: { $0.slug == slug }) {
                    return ModelPickerSnapshot(
                        currentLabel: match.displayName,
                        currentPayer: chatGPTTestServer ? "Test server" : "ChatGPT plan",
                        needsChoice: false, sections: sections, addableProviders: addable)
                }
                return ModelPickerSnapshot(
                    currentLabel: "Choose model", currentPayer: nil, needsChoice: true,
                    sections: sections, addableProviders: addable)
            }
            return ModelPickerSnapshot(
                currentLabel: "Auto",
                currentPayer: chatGPTTestServer ? "Test server" : "ChatGPT plan",
                needsChoice: false, sections: sections, addableProviders: addable)
        }

        // Non-ChatGPT provider selected: NEVER silently fall back to ChatGPT if its key was removed.
        guard let section = sections.first(where: { $0.provider == activeProvider }),
            let slug = channelModelSlug,
            let match = section.options.first(where: { $0.slug == slug })
        else {
            return ModelPickerSnapshot(
                currentLabel: "Choose model", currentPayer: nil, needsChoice: true,
                sections: sections, addableProviders: addable)
        }
        return ModelPickerSnapshot(
            currentLabel: match.displayName, currentPayer: match.payerLine,
            needsChoice: false, sections: sections, addableProviders: addable)
    }
}
