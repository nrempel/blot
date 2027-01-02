import Foundation

/// Distinguishes multiple key items per provider (e.g. Grok Console `xai-` chat key vs Grok Build `crsr_` Cloud Agents key).
enum ProviderKeyKind: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case api
    case chat
    case cloudAgent = "cloud-agent"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .api: "API key"
        case .chat: "Chat"
        case .cloudAgent: "Cloud agent"
        }
    }
}

/// First-class model and hosted-agent providers on the user's own account, aligned with `ModelProvider`.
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

    var keyKinds: [ProviderKeyKind] {
        switch self {
        case .chatgpt: []
        case .openai, .claude: [.api]
        case .grok: [.chat, .cloudAgent]
        }
    }

    var defaultKeyKind: ProviderKeyKind {
        self == .grok ? .chat : .api
    }

    var capabilities: [ProviderCapability] {
        switch self {
        case .chatgpt: [.chatOnPlan]
        case .openai: [.chat, .browser, .background, .schedules]
        case .claude: [.chat, .researchComputer, .background]
        case .grok: [.chat, .cloudAgent, .background]
        }
    }

    /// Canonical chat payer label ("Your ChatGPT plan", "Your OpenAI account", "Your Claude account", "Your xAI API credits").
    var payerLabel: String {
        switch self {
        case .chatgpt: "Your ChatGPT plan"
        case .openai: "Your OpenAI account"
        case .claude: "Your Claude account"
        case .grok: "Your xAI API credits"
        }
    }

    /// Canonical hosted-run payer label (Grok Cloud Agents bills the Grok plan separately from xAI API chat credits).
    var hostedPayerLabel: String {
        self == .grok ? "Your Grok plan" : payerLabel
    }

    var accountType: ProviderAccountType {
        self == .chatgpt ? .chatGPTPlan : .apiKey
    }

    /// Canonical provider capabilities aligned with `Blot/ModelProvider.swift` and `Blot/HostedProvider.swift`.
    var providerCapabilities: ProviderCapabilities {
        switch self {
        case .chatgpt: [.chat, .functionTools, .webSearch, .mcp]
        case .openai:
            [
                .chat, .functionTools, .webSearch, .mcp, .hostedRun, .browser, .hostedMCP, .background,
                .schedules,
            ]
        case .claude: [.chat, .functionTools, .webSearch, .mcp, .hostedRun, .hostedMCP, .background]
        case .grok: [.chat, .functionTools, .mcp, .hostedRun, .background]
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

    var hostedRoute: ProviderRoute {
        ProviderRoute(
            providerID: rawValue,
            providerName: displayName,
            accountType: accountType,
            payerLabel: hostedPayerLabel,
            capabilities: providerCapabilities
        )
    }

    func supports(_ capability: ProviderCapability) -> Bool {
        capabilities.contains(capability)
    }

    /// Providers that can run a hosted browser task (Grok browser/desktop control is disabled pending per-site limits).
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
    case cloudAgent
    case background
    case schedules

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chatOnPlan: "Chat on your plan"
        case .chat: "Chat"
        case .browser: "Browser"
        case .researchComputer: "Research computer"
        case .cloudAgent: "Cloud agent"
        case .background: "Background"
        case .schedules: "Schedules"
        }
    }
}

/// Static key-entry metadata, prefix detection, permissions guidance and consent disclosures per API-key provider.
struct ProviderKeySpec: Equatable, Sendable {
    struct PrefixRule: Equatable, Sendable {
        let prefix: String
        let kind: ProviderKeyKind
        let payerLine: String
    }

    let provider: ProviderID
    let rules: [PrefixRule]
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

    var keyPrefix: String { rules.first?.prefix ?? "" }

    static func spec(for provider: ProviderID) -> ProviderKeySpec? {
        switch provider {
        case .chatgpt:
            return nil
        case .openai:
            return ProviderKeySpec(
                provider: .openai,
                rules: [
                    PrefixRule(
                        prefix: "sk-", kind: .api,
                        payerLine: "Billed to your OpenAI account. ChatGPT plan stays separate.")
                ],
                placeholder: "sk-…",
                whoPaysLine: "Billed to your OpenAI account. ChatGPT plan stays separate.",
                permissionsTitle: "Restricted key permissions",
                permissionsGuidance:
                    "Turn on only Agents and Responses access, and set a monthly spend limit.",
                permissionsCopyText: "api.agents.read\napi.agents.write\napi.responses.write",
                portalTitle: "Open OpenAI keys",
                portalURL: URL(string: "https://platform.openai.com/api-keys")!,
                limitsTitle: "Set monthly limit",
                limitsURL: URL(string: "https://platform.openai.com/settings/organization/limits")!,
                detailsWhy:
                    "Unlocks OpenAI API chat models, hosted browser, background tasks and schedules.",
                detailsWhatIsSent:
                    "Only prompts and context for messages or tasks you explicitly run with OpenAI.",
                detailsToWhom: "OpenAI directly from this iPhone. Blot runs no server.",
                detailsWhoPays:
                    "Your OpenAI account. Never used as a silent fallback for ChatGPT.",
                detailsRetention:
                    "Key stays in this iPhone’s Keychain only — never synced, logged, exported or sent to a model."
            )
        case .claude:
            return ProviderKeySpec(
                provider: .claude,
                rules: [
                    PrefixRule(
                        prefix: "sk-ant-", kind: .api,
                        payerLine: "Billed to your Claude account. Used only when you pick Claude.")
                ],
                placeholder: "sk-ant-…",
                whoPaysLine: "Billed to your Claude account. Used only when you pick Claude.",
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
                    "Your Claude account. Never used as a silent fallback for another provider.",
                detailsRetention:
                    "Key stays in this iPhone’s Keychain only — never synced, logged, exported or sent to a model."
            )
        case .grok:
            return ProviderKeySpec(
                provider: .grok,
                rules: [
                    PrefixRule(
                        prefix: "xai-", kind: .chat,
                        payerLine: "Chat key (xai-) bills your xAI API credits."),
                    PrefixRule(
                        prefix: "crsr_", kind: .cloudAgent,
                        payerLine: "Grok Build key (crsr_) bills your Grok plan."),
                ],
                placeholder: "xai-… or crsr_…",
                whoPaysLine:
                    "Chat (xai-) bills your xAI API credits; Cloud Agents (crsr_) bill your Grok plan.",
                permissionsTitle: "Two Grok keys",
                permissionsGuidance:
                    "Paste an xAI Console key (xai-) for chat or a Grok Build key (crsr_) for Cloud Agents.",
                permissionsCopyText: nil,
                portalTitle: "Open xAI Console",
                portalURL: URL(string: "https://console.x.ai")!,
                limitsTitle: "Open Grok Build",
                limitsURL: URL(string: "https://grok.com/build")!,
                detailsWhy:
                    "xai- unlocks Grok chat models; crsr_ unlocks Grok Build Cloud Agents for background runs.",
                detailsWhatIsSent:
                    "Only prompts and context for messages or tasks you explicitly run with Grok.",
                detailsToWhom: "xAI directly from this iPhone. Blot runs no server.",
                detailsWhoPays:
                    "Your xAI API credits for chat; your Grok plan for Cloud Agents. Never a silent fallback.",
                detailsRetention:
                    "Keys stay in this iPhone’s Keychain only — never synced, logged, exported or sent to a model."
            )
        }
    }

    /// Detects the key kind from its prefix (e.g. `xai-` -> `.chat`, `crsr_` -> `.cloudAgent`).
    func detectKind(for rawKey: String) -> ProviderKeyKind? {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return rules.first(where: { trimmed.hasPrefix($0.prefix) })?.kind
    }

    func payerLine(for rawKey: String) -> String {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rule = rules.first(where: { trimmed.hasPrefix($0.prefix) }) {
            return rule.payerLine
        }
        return whoPaysLine
    }

    /// Fast, local format check before hitting any network or test server.
    func formatError(for rawKey: String) -> String? {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else {
            return "Keys cannot contain spaces."
        }
        if let rule = rules.first(where: { trimmed.hasPrefix($0.prefix) }) {
            guard trimmed.count >= rule.prefix.count + 8 else {
                return "Key looks too short. Paste the full key starting with \(rule.prefix)."
            }
            return nil
        }
        if provider == .openai {
            return
                "That doesn’t look like an OpenAI API key. Keys start with sk-. Never paste a ChatGPT password or token."
        }
        if provider == .grok {
            return "Grok keys start with xai- (chat) or crsr_ (Cloud Agents)."
        }
        return "Keys for \(provider.displayName) start with \(keyPrefix) and contain no spaces."
    }
}

struct ProviderCredentialRecord: Codable, Equatable, Sendable {
    let provider: ProviderID
    let kind: ProviderKeyKind
    let key: String
    var accountLabel: String
    var isFixture: Bool

    init(
        provider: ProviderID,
        kind: ProviderKeyKind? = nil,
        key: String,
        accountLabel: String,
        isFixture: Bool
    ) {
        self.provider = provider
        self.kind = kind ?? provider.defaultKeyKind
        self.key = key
        self.accountLabel = accountLabel
        self.isFixture = isFixture
    }
}

struct ProviderAccountSummary: Equatable, Sendable {
    let provider: ProviderID
    let accountLabel: String
    let isFixture: Bool
    let connectedKinds: Set<ProviderKeyKind>

    init(
        provider: ProviderID,
        accountLabel: String,
        isFixture: Bool,
        connectedKinds: Set<ProviderKeyKind>? = nil
    ) {
        self.provider = provider
        self.accountLabel = accountLabel
        self.isFixture = isFixture
        self.connectedKinds = connectedKinds ?? [provider.defaultKeyKind]
    }

    var activeCapabilities: Set<ProviderCapability> {
        switch provider {
        case .chatgpt:
            return [.chatOnPlan]
        case .openai:
            return connectedKinds.isEmpty ? [] : Set(provider.capabilities)
        case .claude:
            return connectedKinds.isEmpty ? [] : Set(provider.capabilities)
        case .grok:
            var active = Set<ProviderCapability>()
            if connectedKinds.contains(.chat) { active.insert(.chat) }
            if connectedKinds.contains(.cloudAgent) {
                active.insert(.cloudAgent)
                active.insert(.background)
            }
            return active
        }
    }

    /// True when the provider has a key that can run chat models in the Model Picker.
    var supportsChatSelection: Bool {
        switch provider {
        case .chatgpt: true
        case .openai, .claude: connectedKinds.contains(.api)
        case .grok: connectedKinds.contains(.chat)
        }
    }

    /// Prompt label for adding the missing second key on dual-key providers (Grok).
    var missingKeyPrompt: String? {
        guard provider == .grok else { return nil }
        if connectedKinds.contains(.chat) && !connectedKinds.contains(.cloudAgent) {
            return "Add Grok Build key"
        }
        if connectedKinds.contains(.cloudAgent) && !connectedKinds.contains(.chat) {
            return "Add chat key"
        }
        return nil
    }
}

enum ProviderKeyValidationState: Equatable, Sendable {
    case idle
    case checking
    case valid(accountLabel: String, isFixture: Bool, kind: ProviderKeyKind)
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
            let payer = provider.payerLabel
            return [
                ProviderModelOption(
                    provider: .openai, slug: "gpt-5.4", displayName: "GPT-5.4",
                    payerLine: payer, isFixture: true),
                ProviderModelOption(
                    provider: .openai, slug: "gpt-5.4-mini", displayName: "GPT-5.4 mini",
                    payerLine: payer, isFixture: true),
            ]
        case .claude:
            let payer = provider.payerLabel
            return [
                ProviderModelOption(
                    provider: .claude, slug: "claude-sonnet-4-6", displayName: "Claude Sonnet 4.6",
                    payerLine: payer, isFixture: true),
                ProviderModelOption(
                    provider: .claude, slug: "claude-opus-4-6", displayName: "Claude Opus 4.6",
                    payerLine: payer, isFixture: true),
            ]
        case .grok:
            let payer = provider.payerLabel
            return [
                ProviderModelOption(
                    provider: .grok, slug: "grok-4", displayName: "Grok 4",
                    payerLine: payer, isFixture: true),
                ProviderModelOption(
                    provider: .grok, slug: "grok-4-fast", displayName: "Grok 4 Fast",
                    payerLine: payer, isFixture: true),
            ]
        }
    }
}

/// Single key store abstraction for every provider and key kind (Keychain on iOS, in-memory in portable tests).
protocol ProviderKeyStorage: Sendable {
    func load(_ provider: ProviderID, kind: ProviderKeyKind) throws -> ProviderCredentialRecord?
    func save(_ record: ProviderCredentialRecord) throws
    func delete(_ provider: ProviderID, kind: ProviderKeyKind) throws
}

extension ProviderKeyStorage {
    func load(_ provider: ProviderID) throws -> ProviderCredentialRecord? {
        try load(provider, kind: provider.defaultKeyKind)
    }

    func delete(_ provider: ProviderID) throws {
        for kind in provider.keyKinds {
            try delete(provider, kind: kind)
        }
    }

    func loadAll(_ provider: ProviderID) throws -> [ProviderKeyKind: ProviderCredentialRecord] {
        var found: [ProviderKeyKind: ProviderCredentialRecord] = [:]
        for kind in provider.keyKinds {
            if let record = try load(provider, kind: kind) {
                found[kind] = record
            }
        }
        return found
    }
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
        let kind = spec.detectKind(for: trimmed) ?? provider.defaultKeyKind
        if trimmed.localizedCaseInsensitiveContains("invalid")
            || trimmed.localizedCaseInsensitiveContains("bad")
        {
            return .invalid("\(provider.displayName) rejected this key. Check it and try again.")
        }
        let suffix = String(trimmed.suffix(4))
        let prefixLabel = provider == .grok ? "\(kind.displayName) · " : ""
        let label =
            testServer
            ? "\(prefixLabel)Test server · …\(suffix)"
            : "\(prefixLabel)Fixture account · …\(suffix)"
        return .valid(accountLabel: label, isFixture: true, kind: kind)
    }
}

/// Portable in-memory key store supporting multiple key kinds per provider (and optional existing OpenAI Agents key).
final class MemoryProviderKeyStorage: ProviderKeyStorage, @unchecked Sendable {
    private struct Slot: Hashable {
        let provider: ProviderID
        let kind: ProviderKeyKind
    }

    private var records: [Slot: ProviderCredentialRecord] = [:]
    private let existingOpenAIKeys: (any ComputerKeys)?
    private let lock = NSLock()

    init(existingOpenAIKeys: (any ComputerKeys)? = nil) {
        self.existingOpenAIKeys = existingOpenAIKeys
    }

    func load(_ provider: ProviderID, kind: ProviderKeyKind) throws -> ProviderCredentialRecord? {
        if provider == .openai, let existingOpenAIKeys {
            guard let credential = try existingOpenAIKeys.load() else { return nil }
            let label =
                credential.identity.organization
                ?? credential.identity.project
                ?? "Connected on this iPhone"
            return ProviderCredentialRecord(
                provider: .openai, kind: .api, key: credential.key,
                accountLabel: label, isFixture: false)
        }
        lock.lock()
        defer { lock.unlock() }
        return records[Slot(provider: provider, kind: kind)]
    }

    func save(_ record: ProviderCredentialRecord) throws {
        if record.provider == .openai, let existingOpenAIKeys {
            try existingOpenAIKeys.save(
                ComputerCredential(
                    key: record.key,
                    identity: KeyIdentity(organization: record.accountLabel, project: nil)))
            return
        }
        lock.lock()
        defer { lock.unlock() }
        records[Slot(provider: record.provider, kind: record.kind)] = record
    }

    func delete(_ provider: ProviderID, kind: ProviderKeyKind) throws {
        if provider == .openai, let existingOpenAIKeys {
            try existingOpenAIKeys.delete()
            return
        }
        lock.lock()
        defer { lock.unlock() }
        records.removeValue(forKey: Slot(provider: provider, kind: kind))
    }
}

/// Resolves the active model label, payer, and available choices for a channel without silent fallback.
struct ModelPickerSnapshot: Equatable, Sendable {
    struct Section: Equatable, Identifiable, Sendable {
        let provider: ProviderID
        let header: String
        let payerLine: String
        let isFixture: Bool
        let options: [ProviderModelOption]
        var id: ProviderID { provider }

        /// Section header title showing provider + payer, with Fixture shown once here rather than on every row.
        var title: String {
            isFixture ? "\(header) · \(payerLine) · Fixture" : "\(header) · \(payerLine)"
        }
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
            let payer = chatGPTTestServer ? "Test server" : ProviderID.chatgpt.payerLabel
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
                Section(
                    provider: .chatgpt, header: "ChatGPT", payerLine: payer,
                    isFixture: false, options: options))
        }

        for provider in ProviderID.apiKeyProviders {
            guard let summary = connectedAPIProviders[provider], summary.supportsChatSelection else {
                continue
            }
            let isFixture = testServer || summary.isFixture
            let options = ProviderFixtureCatalog.models(for: provider, testServer: isFixture)
            sections.append(
                Section(
                    provider: provider, header: provider.displayName,
                    payerLine: provider.payerLabel, isFixture: isFixture, options: options)
            )
        }

        // Progressive disclosure: unconnected (or chat-key-missing) providers stay hidden as model sections,
        // surfaced only as compact "Add Claude" / "Add Grok" deep-link rows.
        let addable = ProviderID.apiKeyProviders.filter {
            !(connectedAPIProviders[$0]?.supportsChatSelection ?? false)
        }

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
                        currentPayer: chatGPTTestServer ? "Test server" : ProviderID.chatgpt.payerLabel,
                        needsChoice: false, sections: sections, addableProviders: addable)
                }
                return ModelPickerSnapshot(
                    currentLabel: "Choose model", currentPayer: nil, needsChoice: true,
                    sections: sections, addableProviders: addable)
            }
            return ModelPickerSnapshot(
                currentLabel: "Auto",
                currentPayer: chatGPTTestServer ? "Test server" : ProviderID.chatgpt.payerLabel,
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
            currentLabel: match.displayName, currentPayer: section.payerLine,
            needsChoice: false, sections: sections, addableProviders: addable)
    }
}
