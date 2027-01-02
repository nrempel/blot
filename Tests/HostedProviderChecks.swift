import Foundation

enum HostedProviderChecks {
    private static func demand(_ condition: Bool, _ message: String) {
        precondition(condition, message)
    }

    static func run() throws {
        let expected = [
            [true, true, false, false, true, true, false, false, false, false],
            [true, true, true, true, true, false, true, true, true, false],
            [true, true, true, false, true, false, true, true, true, true],
            [true, true, false, false, true, false, true, false, false, false],
        ]
        let capabilities: [ProviderCapabilities] = [
            .chat, .functionTools, .hostedRun, .browser, .webSearch, .mcp, .hostedMCP, .background,
            .schedules,
            .perRunSpendCap,
        ]
        for (provider, flags) in zip(HostedProvider.allCases, expected) {
            demand(
                capabilities.map { provider.capabilities.contains($0) } == flags,
                "capabilities for \(provider)")
        }

        for (capability, selected, other) in [
            (HostedCapability.browser, HostedProvider.claude, HostedProvider.openai),
            (.keepGoing, .chatgptPlan, .openai), (.schedule, .openai, .claude),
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
        let empty = HostedRouting.route(.schedule, selected: HostedProvider.claude.route, available: [])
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
                task.sourceLabel == provider.computerLabel + " · billed to " + provider.accountName,
                "run provenance and payer")
            demand(job.sourceLabel == "Each run is billed to " + provider.accountName, "schedule payer")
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

        var claude = ComputerConfiguration(provider: .claude, spendLimit: 125)
        var deployment = oldJob
        deployment.provider = .claude
        let payload = claude.claudeDeployment(deployment, agent: "agent", environment: "env")
        let budget = payload?["budget"] as? [String: Any]
        demand(budget?["type"] as? String == "limit", "Claude deployment has a per-run limit")
        demand(
            budget?["max_list_cost"] as? [String: String] == ["amount": "125", "currency": "USD"],
            "Claude budget uses USD cents as an integer string")
        demand(payload?["spend_control"] == nil, "never borrow the OpenAI wire format")
        demand(
            claude.claudeDeployment(oldJob, agent: "agent", environment: "env") == nil,
            "provider mismatch cannot produce a deployment")
        claude.spendLimit = 0
        demand(
            claude.claudeDeployment(deployment, agent: "agent", environment: "env") == nil,
            "a missing spend cap cannot produce a deployment")
        demand(!ComputerConfiguration(provider: .openai).allowsScheduleCreation, "no live OpenAI schedules")
        demand(!ComputerConfiguration(provider: .grok).allowsScheduleCreation, "no live Grok schedules")
        demand(!claude.allowsScheduleCreation, "no live Claude schedule without a transport")
        demand(!claude.matches(.openai, fixture: false), "never reuse a transport for another provider")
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
        print("Hosted provider routing, payer labels, legacy records and deployment budget passed")
    }
}
