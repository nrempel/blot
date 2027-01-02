import Foundation

private final class StubOpenAIKeys: ComputerKeys, @unchecked Sendable {
    var stored: ComputerCredential?
    init(_ stored: ComputerCredential? = nil) { self.stored = stored }
    func load() throws -> ComputerCredential? { stored }
    func save(_ credential: ComputerCredential) throws { stored = credential }
    func delete() throws { stored = nil }
}

enum ProviderAccountChecks {
    static func run() async throws {
        // 1. Canonical capabilities, payer labels, and browser provider filtering.
        assert(ProviderID.chatgpt.capabilities == [.chatOnPlan])
        assert(ProviderID.openai.capabilities == [.chat, .browser, .background, .schedules])
        assert(ProviderID.claude.capabilities == [.chat, .researchComputer, .background])
        assert(ProviderID.grok.capabilities == [.chat, .cloudAgent, .background])
        assert(ProviderID.browserProviders == [.openai])
        assert(!ProviderID.claude.supports(.browser))
        assert(!ProviderID.grok.supports(.browser))
        assert(ProviderID.claude.supports(.researchComputer))
        assert(ProviderID.grok.supports(.cloudAgent))

        assert(ProviderID.chatgpt.route.accountType == .chatGPTPlan)
        assert(ProviderID.chatgpt.route.payerLabel == "Your ChatGPT plan")
        assert(ProviderID.chatgpt.route.capabilities.contains(.mcp))
        assert(!ProviderID.chatgpt.route.capabilities.contains(.hostedMCP))
        assert(ProviderID.openai.route.payerLabel == "Your OpenAI account")
        assert(ProviderID.openai.route.capabilities.contains(.hostedMCP))
        assert(ProviderID.claude.route.payerLabel == "Your Claude account")
        assert(ProviderID.claude.route.capabilities.contains(.hostedMCP))
        assert(!ProviderID.claude.route.capabilities.contains(.browser))
        assert(ProviderID.grok.route.payerLabel == "Your xAI API credits")
        assert(ProviderID.grok.hostedRoute.payerLabel == "Your Grok plan")
        assert(!ProviderID.grok.route.capabilities.contains(.browser))
        assert(!ProviderID.grok.route.capabilities.contains(.webSearch))
        assert(!ProviderID.grok.route.capabilities.contains(.hostedMCP))

        // 2. Key format and prefix detection (including Grok dual keys: xai- chat vs crsr_ Cloud Agents).
        let openaiSpec = ProviderKeySpec.spec(for: .openai)!
        let claudeSpec = ProviderKeySpec.spec(for: .claude)!
        let grokSpec = ProviderKeySpec.spec(for: .grok)!
        assert(ProviderKeySpec.spec(for: .chatgpt) == nil)
        assert(openaiSpec.formatError(for: "invalid") != nil)
        assert(openaiSpec.formatError(for: "sk-test-12345678") == nil)
        assert(claudeSpec.formatError(for: "sk-12345678") != nil)
        assert(claudeSpec.formatError(for: "sk-ant-api03-12345678") == nil)
        assert(grokSpec.formatError(for: "sk-12345678") != nil)
        assert(grokSpec.formatError(for: "xai-1234567890") == nil)
        assert(grokSpec.formatError(for: "crsr_1234567890") == nil)
        assert(grokSpec.detectKind(for: "xai-1234567890") == .chat)
        assert(grokSpec.detectKind(for: "crsr_1234567890") == .cloudAgent)

        // 3. Fixture validator marks results explicitly as fixtures, detects Grok key kind, and rejects bad keys.
        let validator = FixtureProviderKeyValidator(testServer: false)
        let validClaude = await validator.validate(key: "sk-ant-api03-test0001", provider: .claude)
        guard case .valid(let claudeLabel, let isFixture, let claudeKind) = validClaude,
            isFixture, claudeKind == .api, claudeLabel.contains("0001")
        else { fatalError("Expected fixture validation for Claude key") }
        let validGrokBuild = await validator.validate(key: "crsr_fixture_9999", provider: .grok)
        guard case .valid(_, let grokFixture, let grokKind) = validGrokBuild,
            grokFixture, grokKind == .cloudAgent
        else { fatalError("Expected fixture validation for Grok Build crsr_ key") }
        let badGrok = await validator.validate(key: "xai-invalid-0001", provider: .grok)
        guard case .invalid = badGrok else { fatalError("Expected invalid Grok key rejection") }

        // 4. Existing saved OpenAI Agents API key immediately shows OpenAI as connected in ProviderKeyStorage,
        //    and Grok dual keys store independently under .chat and .cloudAgent.
        let existingOpenAI = StubOpenAIKeys(
            ComputerCredential(
                key: "sk-existing-agents-key",
                identity: KeyIdentity(organization: "Acme Org", project: nil)))
        let storage = MemoryProviderKeyStorage(existingOpenAIKeys: existingOpenAI)
        let loadedOpenAI = try storage.load(.openai, kind: .api)
        assert(loadedOpenAI?.key == "sk-existing-agents-key")
        assert(loadedOpenAI?.accountLabel == "Acme Org")

        try storage.save(
            ProviderCredentialRecord(
                provider: .grok, kind: .chat, key: "xai-chat-11111111",
                accountLabel: "Chat · …1111", isFixture: true))
        let grokChatOnly = ProviderAccountSummary(
            provider: .grok, accountLabel: "Chat · …1111", isFixture: true, connectedKinds: [.chat])
        assert(grokChatOnly.activeCapabilities == [.chat])
        assert(grokChatOnly.missingKeyPrompt == "Add Grok Build key")
        assert(grokChatOnly.supportsChatSelection)

        try storage.save(
            ProviderCredentialRecord(
                provider: .grok, kind: .cloudAgent, key: "crsr_agent_22222222",
                accountLabel: "Cloud agent · …2222", isFixture: true))
        let allGrok = try storage.loadAll(.grok)
        assert(allGrok.count == 2)
        assert(allGrok[.chat]?.key == "xai-chat-11111111")
        assert(allGrok[.cloudAgent]?.key == "crsr_agent_22222222")

        let grokAgentOnly = ProviderAccountSummary(
            provider: .grok, accountLabel: "Cloud agent · …2222", isFixture: true,
            connectedKinds: [.cloudAgent])
        assert(grokAgentOnly.activeCapabilities == [.cloudAgent, .background])
        assert(grokAgentOnly.missingKeyPrompt == "Add chat key")
        assert(!grokAgentOnly.supportsChatSelection)

        // 5. Progressive disclosure & Model Picker section headers (payer + single Fixture tag in header).
        let chatModels = [
            Model(slug: "gpt-5", displayName: "GPT-5", visibility: "list"),
            Model(slug: "gpt-5-mini", displayName: "GPT-5 mini", visibility: "list"),
        ]
        let baseSnapshot = ModelPickerSnapshot.build(
            channelProviderRaw: nil, channelModelSlug: nil,
            chatGPTConnected: true, chatGPTModels: chatModels, chatGPTTestServer: false,
            connectedAPIProviders: [:], testServer: false)
        assert(baseSnapshot.currentLabel == "Auto")
        assert(baseSnapshot.currentPayer == "Your ChatGPT plan")
        assert(!baseSnapshot.needsChoice)
        assert(baseSnapshot.sections.map(\.provider) == [.chatgpt])
        assert(baseSnapshot.sections.first?.title == "ChatGPT · Your ChatGPT plan")
        assert(baseSnapshot.addableProviders == [.openai, .claude, .grok])

        let connectedClaude: [ProviderID: ProviderAccountSummary] = [
            .claude: ProviderAccountSummary(
                provider: .claude, accountLabel: "Fixture · …0001", isFixture: true),
            .grok: grokAgentOnly,
        ]
        let claudeSnapshot = ModelPickerSnapshot.build(
            channelProviderRaw: ProviderID.claude.rawValue, channelModelSlug: "claude-sonnet-4-6",
            chatGPTConnected: true, chatGPTModels: chatModels, chatGPTTestServer: false,
            connectedAPIProviders: connectedClaude, testServer: false)
        assert(claudeSnapshot.currentLabel == "Claude Sonnet 4.6")
        assert(claudeSnapshot.currentPayer == "Your Claude account")
        assert(!claudeSnapshot.needsChoice)
        assert(claudeSnapshot.sections.map(\.provider) == [.chatgpt, .claude])
        assert(claudeSnapshot.sections[1].title == "Claude · Your Claude account · Fixture")
        assert(claudeSnapshot.addableProviders == [.openai, .grok])

        // 6. Never silent fallback: removing Claude key while channel selected Claude shows needsChoice.
        let removedClaudeSnapshot = ModelPickerSnapshot.build(
            channelProviderRaw: ProviderID.claude.rawValue, channelModelSlug: "claude-sonnet-4-6",
            chatGPTConnected: true, chatGPTModels: chatModels, chatGPTTestServer: false,
            connectedAPIProviders: [:], testServer: false)
        assert(removedClaudeSnapshot.needsChoice)
        assert(removedClaudeSnapshot.currentLabel == "Choose model")
        assert(removedClaudeSnapshot.currentPayer == nil)

        // 7. Per-channel model + provider persistence round-trips cleanly through JSON.
        var channel = Channel(name: "Research")
        channel.selectedProvider = ProviderID.claude.rawValue
        channel.selectedModel = "claude-opus-4-6"
        let encoded = try JSONEncoder().encode(channel)
        let decoded = try JSONDecoder().decode(Channel.self, from: encoded)
        assert(decoded.selectedProvider == ProviderID.claude.rawValue)
        assert(decoded.selectedModel == "claude-opus-4-6")

        print(
            "Provider accounts, dual keys, existing OpenAI key, progressive disclosure and no-fallback checks passed"
        )
    }
}
