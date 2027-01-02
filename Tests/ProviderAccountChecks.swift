import Foundation

enum ProviderAccountChecks {
    static func run() async throws {
        // 1. Capabilities and browser provider filtering match the multi-model product spec.
        assert(ProviderID.chatgpt.capabilities == [.chatOnPlan])
        assert(ProviderID.openai.capabilities == [.chat, .browser, .background, .schedules])
        assert(ProviderID.claude.capabilities == [.chat, .researchComputer, .background])
        assert(ProviderID.grok.capabilities == [.chat, .browser, .background])
        assert(ProviderID.browserProviders == [.openai, .grok])
        assert(!ProviderID.claude.supports(.browser))
        assert(ProviderID.claude.supports(.researchComputer))
        assert(ProviderID.chatgpt.route.accountType == .chatGPTPlan)
        assert(ProviderID.chatgpt.route.capabilities.contains(.mcp))
        assert(!ProviderID.chatgpt.route.capabilities.contains(.hostedMCP))
        assert(ProviderID.openai.route.capabilities.contains(.hostedMCP))
        assert(ProviderID.claude.route.capabilities.contains(.hostedMCP))

        // 2. Key format checks reject empty/malformed/wrong-prefix keys before any network call.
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

        // 3. Fixture validator marks results explicitly as fixtures and rejects bad keys.
        let validator = FixtureProviderKeyValidator(testServer: false)
        let validClaude = await validator.validate(key: "sk-ant-api03-test0001", provider: .claude)
        guard case .valid(let claudeLabel, let isFixture) = validClaude, isFixture,
            claudeLabel.contains("0001")
        else { fatalError("Expected fixture validation for Claude key") }
        let badGrok = await validator.validate(key: "xai-invalid-0001", provider: .grok)
        guard case .invalid = badGrok else { fatalError("Expected invalid Grok key rejection") }

        // 4. Progressive disclosure: unconnected API providers stay hidden as model sections,
        //    only appearing in addableProviders.
        let chatModels = [
            Model(slug: "gpt-5", displayName: "GPT-5", visibility: "list"),
            Model(slug: "gpt-5-mini", displayName: "GPT-5 mini", visibility: "list"),
        ]
        let baseSnapshot = ModelPickerSnapshot.build(
            channelProviderRaw: nil, channelModelSlug: nil,
            chatGPTConnected: true, chatGPTModels: chatModels, chatGPTTestServer: false,
            connectedAPIProviders: [:], testServer: false)
        assert(baseSnapshot.currentLabel == "Auto")
        assert(baseSnapshot.currentPayer == "ChatGPT plan")
        assert(!baseSnapshot.needsChoice)
        assert(baseSnapshot.sections.map(\.provider) == [.chatgpt])
        assert(baseSnapshot.addableProviders == [.openai, .claude, .grok])

        // 5. Adding Claude reveals Claude's section and removes Claude from addableProviders.
        let connectedClaude: [ProviderID: ProviderAccountSummary] = [
            .claude: ProviderAccountSummary(
                provider: .claude, accountLabel: "Fixture · 0001", isFixture: true)
        ]
        let claudeSnapshot = ModelPickerSnapshot.build(
            channelProviderRaw: ProviderID.claude.rawValue, channelModelSlug: "claude-sonnet-4-6",
            chatGPTConnected: true, chatGPTModels: chatModels, chatGPTTestServer: false,
            connectedAPIProviders: connectedClaude, testServer: false)
        assert(claudeSnapshot.currentLabel == "Claude Sonnet 4.6")
        assert(claudeSnapshot.currentPayer == "Claude API · Fixture")
        assert(!claudeSnapshot.needsChoice)
        assert(claudeSnapshot.sections.map(\.provider) == [.chatgpt, .claude])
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

        print("Provider accounts, key validation, progressive disclosure and no-fallback checks passed")
    }
}
