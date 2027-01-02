import Foundation

enum HostedProviderChecks {
    private static func demand(_ condition: Bool, _ message: String) {
        precondition(condition, message)
    }

    static func run() throws {
        let expected: [(HostedProvider, String, ProviderCapabilities, String, String)] = [
            (
                .chatgptPlan, "openai", [.chat, .functionTools, .webSearch, .mcp], "your ChatGPT plan",
                "your ChatGPT plan"
            ),
            (
                .openai, "openai",
                [
                    .chat, .functionTools, .webSearch, .mcp, .hostedRun, .browser, .hostedMCP, .background,
                    .schedules,
                ],
                "your OpenAI account", "your OpenAI account"
            ),
            (
                .claude, "claude",
                [.chat, .functionTools, .webSearch, .mcp, .hostedRun, .hostedMCP, .background],
                "your Claude account", "your Claude account"
            ),
            (
                .grok, "grok", [.chat, .functionTools, .mcp, .hostedRun, .background], "your xAI API credits",
                "your Grok plan"
            ),
        ]
        demand(Set(expected.map { $0.0 }) == Set(HostedProvider.allCases), "all providers are in the table")
        for (provider, id, capabilities, payer, hostedPayer) in expected {
            demand(provider.route.providerID == id, "stable provider ID for \(provider)")
            demand(provider.route.capabilities == capabilities, "exact capabilities for \(provider)")
            demand(provider.route.payerLabel == payer, "canonical payer for \(provider)")
            demand(provider.hostedPayerLabel == hostedPayer, "hosted payer for \(provider)")
        }

        for (capability, selected, other) in [
            (HostedCapability.browser, HostedProvider.claude, HostedProvider.openai),
            (.browser, .grok, .openai),
            (.keepGoing, .chatgptPlan, .openai),
        ] {
            let available = [selected.route, other.route]
            let route = HostedRouting.route(capability, selected: selected.route, available: available)
            guard case .unavailable(let reason, let alternative) = route else {
                demand(false, "unsupported provider never falls back silently")
                return
            }
            demand(!reason.isEmpty && !reason.contains("\n"), "one-line reason")
            demand(
                alternative?.provider == other.route && alternative?.label == "Use " + other.displayName,
                "explicit alternative")
            demand(
                HostedRouting.route(capability, selected: other.route, available: available)
                    == .available(other.route),
                "explicitly selected supporting provider")
        }
        let openai = HostedProvider.openai.route
        let claude = HostedProvider.claude.route
        let plan = HostedProvider.chatgptPlan.route
        demand(openai.providerID == plan.providerID, "the plan and API key share an OpenAI provider ID")
        demand(HostedProvider(route: plan) == .chatgptPlan, "account type identifies the archived route")
        let restricted = ProviderRoute(
            providerID: openai.providerID, providerName: openai.providerName, accountType: openai.accountType,
            payerLabel: openai.payerLabel, capabilities: .background)
        guard case .unavailable = HostedRouting.route(.browser, selected: openai, available: [restricted])
        else {
            demand(false, "declared browser support must not override the available route’s capabilities")
            return
        }
        let reminderRoute = HostedRoute.unavailable(
            reason: "Claude doesn’t support capped schedules.",
            alternative: .init(label: "Remind me to run this", provider: nil))
        demand(
            HostedRouting.route(.schedule, selected: claude, available: HostedProvider.allCases.map(\.route))
                == reminderRoute,
            "Claude schedules offer a local reminder even when every provider is available")
        let capped = ProviderRoute(
            providerID: "capped", providerName: "Capped provider", accountType: .apiKey,
            payerLabel: "your account", capabilities: [.schedules, .perRunSpendCap])
        demand(
            HostedRouting.route(.schedule, selected: openai, available: [openai, capped])
                == .unavailable(
                    reason: ComputerFailure.unsupportedScheduleLimit.message,
                    alternative: .init(label: "Use Capped provider", provider: capped)),
            "an available provider with an enforceable cap is offered only as an explicit alternative")
        let empty = HostedRouting.route(.schedule, selected: claude, available: [])
        guard case .unavailable(_, let reminder) = empty else {
            demand(false, "no transport must not be treated as available")
            return
        }
        demand(reminder?.provider == nil && reminder?.label == "Remind me to run this", "local alternative")

        let time = ScheduleTime(hour: 9, minute: 0, timezone: "UTC")!
        let oldTask = ComputerTask(prompt: "Check opening hours")
        let oldJob = ComputerSchedule(prompt: oldTask.prompt, time: time, baseline: nil)
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let taskData = try encoder.encode(oldTask)
        let jobData = try encoder.encode(oldJob)
        for data in [taskData, jobData] {
            let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            demand(fields?["provider"] == nil, "legacy record has no provider field")
        }
        let decodedTask = try decoder.decode(ComputerTask.self, from: taskData)
        let decodedJob = try decoder.decode(ComputerSchedule.self, from: jobData)
        demand(decodedTask.hostedProvider == .openai && decodedJob.hostedProvider == .openai, "legacy payer")
        for provider in [HostedProvider.openai, .claude, .grok] {
            var task = oldTask
            task.provider = provider
            task.creation = .confirmed
            var job = oldJob
            job.provider = provider
            demand(
                task.sourceLabel == provider.computerLabel + " · billed to " + provider.hostedPayerLabel,
                "run provenance and payer")
            demand(job.sourceLabel == "Each run is billed to " + provider.hostedPayerLabel, "schedule payer")
            task.testServer = true
            job.testServer = true
            demand(
                task.sourceLabel == provider.fixtureLabel && job.sourceLabel == provider.fixtureLabel,
                "fixtures never imply live operation or billing")
            let receipt = ComputerSchedule.Receipt(
                id: "fixture", started: .now, seen: .now, outcome: .missed, session: "fixture",
                provider: provider)
            demand(receipt.costLine == provider.scheduleCostNotReported, "missing cost retains provenance")
            demand(receipt.line.contains(provider.displayName), "missed result retains provenance")
        }

        var grok = oldTask
        grok.provider = .grok
        grok.kind = .keepGoing
        grok.creation = .confirmed
        demand(grok.sourceLabel == "Keep going · Grok · billed to your Grok plan", "Grok Keep going payer")
        demand(HostedProvider.grok.runningLabel == "Working · on Grok · your Grok plan", "Grok running payer")
        demand(
            HostedProvider.grok.unreportedCost == "Grok didn’t report the cost. Check your Grok plan.",
            "Grok receipt refers to the hosted payer")

        var claudeConfiguration = ComputerConfiguration(provider: .claude)
        var deployment = oldJob
        deployment.provider = .claude
        demand(!ComputerConfiguration(provider: .openai).allowsScheduleCreation, "no live OpenAI schedules")
        demand(!ComputerConfiguration(provider: .grok).allowsScheduleCreation, "no live Grok schedules")
        demand(!claudeConfiguration.allowsScheduleCreation, "no live Claude schedules")
        demand(
            !claudeConfiguration.matches(.openai, fixture: false),
            "never reuse a transport for another provider")
        claudeConfiguration.testServer = true
        demand(
            !claudeConfiguration.allowsScheduleCreation,
            "Claude cannot use the OpenAI schedule fixture transport")
        var channel = Channel(name: "Studio")
        demand(channel.hostedAttention.isEmpty, "no empty hosted attention")
        var waiting = ComputerTask(prompt: "Review this", testServer: true, provider: .claude)
        waiting.state = .needsYou
        var blocked = deployment
        blocked.creation = .confirmed
        blocked.hold = .key
        waiting.schedule = blocked.id
        channel.computerTasks = [waiting]
        channel.computerSchedules = [blocked]
        let attention = Attention(Workspace(channel), at: .now).needsYou
        demand(
            attention.count == 1 && attention.first?.detail == HostedProvider.claude.fixtureLabel,
            "only the actionable run appears, labeled as a fixture")
        waiting.state = .ready
        channel.computerTasks = [waiting]
        let stale = attention.first?.id.available(in: Workspace(channel), now: .now)
        demand(stale == false, "answered request is no longer an available destination")
        demand(
            channel.hostedAttention.first?.detail == HostedProvider.claude.scheduleBilledLine,
            "a separately blocked schedule identifies the payer")
        print("Canonical provider capabilities, hosted payer labels, routing and legacy records passed")
    }
}
