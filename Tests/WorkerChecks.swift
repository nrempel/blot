import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private enum StreamTest {
    @TaskLocal static var wire: StreamWire?
}

@MainActor private final class StreamWire {
    var duringAccess: (() -> Void)?
    var renewalDeadline: Date?
    var retryPolicy = StreamRetryPolicy(maxRetries: 0)
    func accessing() throws {
        duringAccess?()
        if let renewalDeadline { throw Problem.renewalDelayed(until: renewalDeadline) }
    }
    var calls = [String: AsyncThrowingStream<String, Error>.Continuation]()
    var bodies = [String: Data]()
    var denials = [String: String]()
    var deniedBodies = [String: Data]()

    func open(_ request: URLRequest) throws -> (AsyncThrowingStream<String, Error>, URLResponse, () -> Void) {
        assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer fictional-stream")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let input = body["input"] as! [[String: Any]]
        let name: String
        if let call = input.last?["call_id"] as? String {
            name = "result-" + call
        } else {
            name =
                (input.last!["content"] as! String)
                + (input.contains {
                    $0["role"] as? String == "developer"
                        && ($0["content"] as? String)?.hasPrefix("Independently") == true
                } ? "-review" : "")
        }
        if let denial = denials.removeValue(forKey: name) {
            deniedBodies[name] = request.httpBody
            let (stream, pipe) = AsyncThrowingStream<String, Error>.makeStream()
            pipe.yield(denial)
            pipe.finish()
            return (stream, InferenceChecks.response(request, 400), {})
        }
        precondition(calls[name] == nil)
        let (stream, pipe) = AsyncThrowingStream<String, Error>.makeStream()
        calls[name] = pipe
        bodies[name] = request.httpBody
        return (stream, InferenceChecks.response(request, 200), { pipe.finish() })
    }
}

// Only the command-line test executable compiles this file. The iOS target uses Combine,
// the Keychain account and URLSession. No construction of a live credential is possible here.
#if !canImport(Combine)
    protocol ObservableObject: AnyObject {}
    @propertyWrapper struct Published<Value> {
        var wrappedValue: Value
    }
#endif

actor Account: PlanGrant {
    nonisolated let slot: AccountSlot
    init(slot: AccountSlot = .primary) { self.slot = slot }
    func status() throws -> AccountStatus {
        if planOff { return .planOff("Fictional") }
        return slot == .primary || confirmed ? .enabled("Fictional") : .signedOut
    }
    private var planOff = false
    func declinePlan() { planOff = true }
    private var confirmed = false
    func confirm() { confirmed = true }
    private var revokeOnOwnerRead = false
    func revokeDuringSwitch() { revokeOnOwnerRead = true }
    func owner() throws -> UUID? {
        if revokeOnOwnerRead { confirmed = false }
        return slot.id
    }
    func disconnect() throws {}
    func access() async throws -> String {
        guard let wire = StreamTest.wire else { fatalError("Unexpected network request") }
        try await wire.accessing()
        return "fictional-stream"
    }
}

@MainActor
enum Responses {
    struct Pending {
        let input: [[String: String]]
        let preference: String
        let performTool: @MainActor (DeviceCall, Date) throws -> Calculation?
        let deliver: @MainActor (String) -> Void
        let continuation: CheckedContinuation<Void, Error>

        @MainActor
        func readClock(_ date: Date) throws {
            let call = try DeviceCall(
                output: [
                    [
                        "type": "function_call", "namespace": "blot", "name": "utc_now", "arguments": "{}",
                        "call_id": "one",
                    ]
                ], round: 0)!
            _ = try performTool(call, date)
        }
    }
    static var calls = [String: Pending]()

    static func finish(_ name: String, _ text: String) {
        let pending = calls.removeValue(forKey: name)!
        pending.deliver(text)
        pending.continuation.resume()
    }

    static func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        fatalError("Worker did not reach expected state")
    }
}

extension Inference {
    @MainActor
    func stream(
        model: String, input: [[String: String]], preference: String,
        image: CameraImage? = nil, connectors: ConnectorToolbox? = nil,
        started: @escaping @MainActor () -> Void,
        performTool: @escaping @MainActor (DeviceCall, Date) throws -> Calculation?,
        readData: DeviceDataRead? = nil,
        deliver: @escaping @MainActor (String) -> Void
    ) async throws {
        if let wire = StreamTest.wire {
            var isolated = self
            isolated.retryPolicy = wire.retryPolicy
            return try await isolated.stream(
                model: model, input: input, preference: preference, image: image,
                open: { try wire.open($0) }, connectors: connectors, started: started,
                performTool: performTool, readData: readData, deliver: deliver)
        }
        try beforeOpen?(false)
        let key =
            input.last!["content"]!
            + (input.contains {
                $0["role"] == "developer" && $0["content"]?.hasPrefix("Independently") == true
            } ? "-review" : "")
        // Deliberately allow late delivery after a cancel to exercise generation fencing.
        try await withCheckedThrowingContinuation { continuation in
            precondition(Responses.calls[key] == nil)
            Responses.calls[key] = .init(
                input: input, preference: preference,
                performTool: { call, date in
                    let result = try performTool(call, date)
                    try beforeOpen?(false)
                    return result
                }, deliver: deliver,
                continuation: continuation)
        }
        try Task.checkCancellation()
    }
}

@MainActor struct WorkerChecks {
    private static func checkNetworkPause() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            let store = Store(localFolder: root)
            store.accountStatus = .enabled("Fictional")
            store.model = "Fixture"
            for (prompt, background) in [("Check a network drop", false), ("Check background pause", true)] {
                store.channel.draft = prompt
                store.submit()
                try await Responses.waitFor { wire.calls[prompt] != nil }
                let pipe = wire.calls[prompt]!
                pipe.yield(#"data: {"type":"response.output_text.delta","delta":"The connect"}"#)
                pipe.yield(#"data: {"type":"response.output_text.delta","delta":"ion fell mid-token"}"#)
                try await Responses.waitFor {
                    store.channel.workers.last?.answer == "The connection fell mid-token"
                }
                if background {
                    store.enterBackground()
                    assert(!store.canRequest)
                    pipe.finish()
                } else {
                    pipe.finish(throwing: URLError(.networkConnectionLost))
                }
                try await Responses.waitFor { store.channel.workers.last?.phase == .paused }
                let worker = Store(localFolder: root).channel.workers.last!
                let note = background ? "Paused in background at " : "Connection lost at "
                assert(worker.phase == .paused && worker.retryable == true && worker.canContinueAnswer)
                assert(worker.answer == "The connection fell mid-token")
                assert(worker.note.hasPrefix(note) && worker.note.hasSuffix(" — tap to continue"))
                if background { store.enterForeground() }
            }
            assert(wire.calls.count == 2)
        }
        print(
            "Network and background interruptions save every received delta and restore a timestamped Paused worker"
        )
    }

    private static func checkThread(_ store: Store) async throws {
        store.channel.draft = "Inspect"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let turn = store.channel.turns.last!
        let primary = turn.workers[0]
        let other = turn.workers[1]
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: primary.id)
        store.readThread(route)
        store.channel.draft = "Unrelated draft"
        store.channel.passage = try Passage(name: "Private", bytes: Data("Other work".utf8))
        store.channel.setReply("Review text", for: other.id)
        Responses.calls["Inspect"]!.deliver("Partial response")
        store.channel.setReply("Narrow scope", for: primary.id)
        store.submitReply(route, generation: primary.generation)
        try await Responses.waitFor { Responses.calls["Narrow scope"] != nil }
        Responses.finish("Inspect", "Stale text")
        let current = route.resolve(in: store.channel)!
        assert(current.previous == ["Partial response"] && current.updated != nil)
        assert(current.instructions == ["Inspect", "Narrow scope"] && current.passage == nil)
        assert(store.channel.reply(to: primary.id).isEmpty)
        assert(store.channel.draft == "Unrelated draft" && store.channel.passage?.text == "Other work")
        assert(store.channel.reply(to: other.id) == "Review text")
        store.channel.setReply("Stop that", for: primary.id)
        store.submitReply(route, generation: primary.generation)
        assert(route.resolve(in: store.channel)?.phase == .running)
        store.issue = nil
        store.submitReply(route, generation: current.generation)
        Responses.finish("Narrow scope", "Late")
        Responses.finish("Inspect-review", "Independent")
        try await Responses.waitFor { store.channel.workers.last?.phase == .finished }
        assert(route.resolve(in: store.channel)?.phase == .stopped)
        assert(route.resolve(in: store.channel)?.answer.isEmpty == true)
        assert(store.channel.workers.last?.answer == "Independent")
        assert(store.channel.changes.first?.phase == .paused)
        assert(store.channel.changes.first(where: { !$0.needsAttention })?.id == other.id)
        store.readThread(nil)
        let pending = store.channel.changes
        store.open(store.state.channels[1].id)
        assert(store.state.channels[0].unread)
        store.readThread(pending[0].route)
        assert(store.state.channels[0].changes.count == pending.count)
        store.open(route.channel)
        store.readThread(pending[0].route)
        assert(store.channel.changes.map(\.id) == pending.dropFirst().map(\.id))
        store.readThread(nil)
        assert(store.channel.reply(to: other.id) == "Review text")
        assert(store.channel.passage?.text == "Other work")
        store.open(store.state.channels[1].id)
        assert(route.resolve(in: store.channel) == nil)
        store.submitReply(route, generation: current.generation)
        assert(store.channel.draft == "Tickets" && store.channel.turns.isEmpty)
        assert(Responses.calls.isEmpty)
        print("Thread revisions, sibling continuity, attachment isolation and stale route checks passed")
    }

    private static func checkReturn(_ folder: URL) async throws {
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        let home = store.channel.id
        let away = Channel(name: "Elsewhere")
        store.state.channels.append(away)
        store.channel.draft = "Compare"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        store.open(away.id)
        Responses.finish("Compare", "First answer")
        Responses.finish("Compare-review", "Second answer")
        try await Responses.waitFor { store.state.channels[0].runningCount == 0 }
        store.open(home)
        let groups = ChannelChange.grouped(store.channel.changes)
        assert(groups.count == 1 && groups[0].prompt == "Compare")
        let results = groups[0].results
        assert(results.count == 2 && results[0].role != results[1].role)
        let now = Date()
        var workspace = store.state
        let index = workspace.channels.firstIndex { $0.id == home }!
        let overdue = BriefItem(kind: .commitment, text: "Return call", due: now.addingTimeInterval(-30))
        let later = BriefItem(kind: .commitment, text: "Review", due: now.addingTimeInterval(90))
        workspace.channels[index].savedItems = [later, overdue]
        let decision = Worker(
            title: "Decision", instructions: ["Check"], updated: now,
            phase: .blocked, note: "Confirm the destination")
        let blocked = Turn(prompt: "Check", workers: [decision])
        workspace.channels[index].turns.append(blocked)
        workspace.channels[index].recordUpdate(decision.id)
        let sheet = ReturnReview(channel: workspace.channels[index], owner: workspace.owner, now: now)
        assert(sheet.blocked.map(\.id) == [blocked.id])
        assert(sheet.results.map(\.id) == [groups[0].id])
        assert(Array(sheet.window.due) == [overdue, later])
        assert(sheet.changes.first?.updated == now)
        assert(sheet.accepts(.result(results[0]), in: workspace))
        assert(sheet.accepts(.reminder(later), in: workspace))
        var stale = workspace
        stale.channels[index].savedItems?[0].text = "Changed"
        assert(!sheet.accepts(.reminder(later), in: stale))
        stale.selected = away.id
        assert(!sheet.accepts(.read, in: stale))
        stale = workspace
        stale.owner = UUID()
        assert(!sheet.accepts(.result(results[0]), in: stale))
        let replacement = UUID()
        workspace.channels[index].turns[0].workers[0].generation = replacement
        let newResult = Worker(title: "New", instructions: ["New"], phase: .finished, answer: "Just arrived")
        workspace.channels[index].turns.append(Turn(prompt: "New", workers: [newResult]))
        workspace.channels[index].recordUpdate(newResult.id)
        let original = sheet.changes.first { $0.id == workspace.channels[index].turns[0].workers[0].id }!
        assert(!sheet.accepts(.result(original), in: workspace))
        workspace.channels[index].acknowledge(sheet.changes)
        assert(Set(workspace.channels[index].changes.map(\.id)) == [newResult.id, original.id])
        assert(workspace.channels[index].blocked?.id == decision.id)
        store.readThread(results[0].route)
        store.open(away.id)
        let restored = Store(localFolder: folder)
        assert(restored.state.channels[0].unread)
        restored.open(home)
        assert(restored.channel.changes.map(\.id) == [results[1].id])
        restored.acknowledge(restored.channel.changes)
        restored.open(away.id)
        assert(!restored.state.channels[0].unread)
        store.open(home)
        store.channel.parallelReview = nil
        store.channel.draft = "While reading"
        store.submit()
        try await Responses.waitFor { Responses.calls["While reading"] != nil }
        let displayed = store.startReturnReview(now: now)
        assert(displayed.changes.count == 1)
        Responses.finish("While reading", "New item")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        store.endReturnReview()
        store.acknowledge(displayed.changes)
        let newest = Store(localFolder: folder).channel.changes
        assert(newest.count == 1 && newest.first?.summary == "New item")
        print("Grouped results and per-thread reading survive switching and relaunch")
    }

    private static func checkPlanDelay() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = Model(slug: "available", displayName: "Available", visibility: "list")
        let store = Store(localFolder: folder)
        await store.loadAccount { _ in [model] }
        try await Responses.waitFor { !store.loading }
        let base = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        func response(_ code: Int, _ value: String) -> HTTPURLResponse {
            HTTPURLResponse(
                url: URL(string: "https://api.openai.com/v1/responses")!,
                statusCode: code, httpVersion: nil, headerFields: ["Retry-After": value])!
        }
        for value in ["0", "-1", "invalid", "3601"] {
            assert(Problem.limit.received(response(429, value), now: base).planRetryAfter == nil)
        }
        assert(Problem.limit.received(response(200, "70"), now: base).planRetryAfter == nil)
        assert(Problem.login.received(response(503, "70"), now: base).planRetryAfter == nil)
        store.channel.draft = "Investigate"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let delay = AccessFailure.unavailable.problem.received(response(503, "120"), now: base)
        let limit = Problem.limit.received(response(429, "60"), now: base)
        Responses.calls.removeValue(forKey: "Investigate")!.continuation.resume(throwing: delay)
        try await Responses.waitFor { store.state.requestPause == .unavailable }
        assert(store.state.waitingToResume)
        store.resumePlan()
        assert(!store.canRequest)
        Responses.calls.removeValue(forKey: "Investigate-review")!.continuation.resume(throwing: limit)
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(
            store.state.requestPause == .limit && store.state.planRetryAfter == base.addingTimeInterval(120))
        store.channel.draft = "Keep this draft"
        store.submit()
        assert(store.channel.turns.count == 1 && store.channel.draft == "Keep this draft" && store.save())
        let reopened = Store(localFolder: folder)
        await reopened.loadAccount(afterSignIn: true) { _ in fatalError("Reload bypassed pause") }
        assert(reopened.state.planRetryAfter == store.state.planRetryAfter && reopened.state.waitingToResume)
        reopened.resumePlan { _ in fatalError("Early resume contacted the provider") }
        assert(reopened.suspended && !reopened.loading && Responses.calls.isEmpty)
        reopened.state.planRetryAfter = base.addingTimeInterval(-1)
        assert(!reopened.state.waitingToResume && reopened.suspended && !reopened.canRequest)
        reopened.resumePlan { _ in [model] }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.canRequest && reopened.state.planRetryAfter == nil && Responses.calls.isEmpty)
        let final = Store(localFolder: folder)
        assert(
            !final.suspended && final.state.planRetryAfter == nil && final.channel.draft == "Keep this draft")
        assert(final.channel.workers.count == 2 && final.channel.workers.allSatisfy { $0.phase == .blocked })
        print(
            "Plan delays survive relaunch, honor the longer sibling wait and require explicit resume without replay"
        )
    }

    private static func checkRenewalWait() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = Model(slug: "available", displayName: "Available", visibility: "list")
        let store = Store(localFolder: folder)
        await store.loadAccount { _ in [model] }
        try await Responses.waitFor { !store.loading }
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            let until = Date().addingTimeInterval(60)
            wire.renewalDeadline = until
            store.channel.draft = "First attempt"
            store.submit()
            try await Responses.waitFor { store.channel.runningCount == 0 }
            let held = store.channel.workers[0]
            assert(held.phase == .blocked && held.requestWithheld == true && held.canRetry)
            assert(store.renewalDeadline == until && !store.canRequest && !store.suspended)
            store.channel.draft = "Keep writing"
            store.submit()
            store.reviewRetry(held, in: store.channel.turns[0].id)
            assert(store.pendingReview == nil && store.channel.turns.count == 1)
            assert(store.channel.draft == "Keep writing" && store.save())
            let restored = Store(localFolder: folder)
            let short = Date().addingTimeInterval(0.5)
            await restored.loadAccount { _ in throw Problem.renewalDelayed(until: short) }
            try await Responses.waitFor { !restored.loading }
            assert(restored.renewalDeadline == short && restored.issue == nil && !restored.canRequest)
            try await Responses.waitFor { restored.renewalDeadline == nil }
            assert(restored.model.isEmpty && !restored.canRequest && restored.channel.draft == "Keep writing")
            assert(store.renewalDeadline == until)
            await store.loadAccount(afterSignIn: true) { _ in [model] }
            try await Responses.waitFor { !store.loading }
            assert(store.renewalDeadline == nil && store.canRequest && store.channel.workers == [held])
            assert(wire.calls.isEmpty && store.channel.draft == "Keep writing")
        }
        print("A session wait preserves new drafts, blocks retries and expires without sending")
    }

    private static func checkAccountPickerGrant() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let hub = WorkspaceHub(defaults: defaults, root: folder)
        let second = Account(slot: AccountSlot(id: UUID()))
        await second.confirm()
        let history = Store(localFolder: folder, account: second)
        try await history.validateOwner()
        history.state.planPause = .access
        history.channel.draft = "Second account only"
        assert(history.save())
        try await hub.activate(second, afterSignIn: true)
        let opened = hub.current
        var milestones = [SessionMilestone]()
        opened.recordCatalogMilestone = { milestones.append($0) }
        let model = Model(slug: "second", displayName: "Second", visibility: "list")
        await opened.loadAccount { account in
            assert(account === second)
            return [model]
        }
        try await Responses.waitFor { !opened.loading }
        assert(
            opened.planReady && opened.state.planPause == nil && opened.channel.draft == "Second account only"
        )
        assert(milestones == [.modelsLoaded, .planConnected])
        opened.state.planPause = .access
        await opened.loadAccount { _ in fatalError("Reused a previous sign-in") }
        assert(opened.suspended && milestones.count == 2)
        opened.state.planPause = .limit
        assert(opened.save())
        try await hub.activate(Account())
        try await hub.activate(second, afterSignIn: true)
        await hub.current.loadAccount { _ in fatalError("Switched around a usage pause") }
        assert(hub.current.state.planPause == .limit && hub.current.channel.draft == "Second account only")
        assert(Responses.calls.isEmpty)
        print("Account picker checks a new grant once without lifting a usage pause")
    }

    private static func checkModelRecovery() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let account = Account(slot: AccountSlot(id: UUID()))
        await account.confirm()
        let store = Store(localFolder: folder, account: account)
        var milestones = [SessionMilestone]()
        store.recordCatalogMilestone = { milestones.append($0) }
        let previous = Model(slug: "previous", displayName: "Old", visibility: "list")
        let current = Model(slug: "current", displayName: "New", visibility: "list")
        store.channel.draft = "Keep this question"
        assert(store.save())
        await store.loadAccount { _ in [previous] }
        try await Responses.waitFor { !store.loading }
        assert(store.planReady)
        await store.loadAccount(afterSignIn: true) { _ in throw URLError(.notConnectedToInternet) }
        try await Responses.waitFor { !store.loading }
        assert(store.modelCheckIssue?.message.contains("offline") == true && store.issue == nil)
        assert(!store.planReady && !store.canRequest && store.models.isEmpty && store.model.isEmpty)
        assert(store.label != nil && store.channel.draft == "Keep this question")
        var pending: CheckedContinuation<[Model], Never>?
        await store.loadAccount(afterSignIn: true) { _ in await withCheckedContinuation { pending = $0 } }
        store.discover { _ in fatalError("Repeated discovery") }
        try await Responses.waitFor { pending != nil }
        assert(store.checkingModels && store.modelCheckIssue == nil)
        store.stopCheckingModels()
        assert(!store.loading && !store.checkingModels && !store.planReady)
        store.discover { _ in [current] }
        try await Responses.waitFor { store.planReady }
        pending!.resume(returning: [previous])
        try await Task.sleep(for: .milliseconds(20))
        assert(store.model == current.slug && store.models.map { $0.slug } == [current.slug])
        assert(milestones == [.modelsLoaded, .modelsLoaded])
        await store.loadAccount(afterSignIn: true) { _ in [current] }
        try await Responses.waitFor { !store.loading }
        assert(milestones == [.modelsLoaded, .modelsLoaded, .modelsLoaded, .planConnected])
        store.discover { _ in
            var problem = Problem("No usable models", recovery: .catalog)
            problem.diagnostic = RequestDiagnostic(status: 200, shape: .unknown, code: nil, parameter: nil)
            throw problem
        }
        try await Responses.waitFor { !store.loading }
        assert(store.modelCheckIssue?.diagnostic?.status == 200 && !store.planReady)
        store.discover { _ in throw Problem.planOff }
        try await Responses.waitFor { !store.loading }
        assert(store.modelCheckIssue == nil && store.label == nil && !store.canRequest)
        store.discover { _ in fatalError("Missing consent") }
        let restored = Store(localFolder: folder, account: account)
        assert(restored.channel.draft == "Keep this question" && restored.channel.turns.isEmpty)
        assert(Responses.calls.isEmpty)
        print("Model discovery failure, cancelled late result, retry, consent loss and draft recovery passed")
    }

    private static func checkModelChoice() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = Model(slug: "a", displayName: "First", visibility: "list")
        let b = Model(slug: "b", displayName: "Second", visibility: "list")
        let store = Store(localFolder: folder)
        await store.loadAccount { _ in [a, b] }
        try await Responses.waitFor { !store.loading }
        assert(store.model == "a" && store.channel.selectedModel == nil && !store.needsModelChoice)
        let home = store.channel.id
        store.channel.draft = "Keep my question"
        store.chooseModel("b")
        store.chooseModel("missing")
        assert(store.model == "b" && store.channel.selectedModel == "b")
        assert(store.createChannel(named: "Another channel"))
        let other = store.channel.id
        assert(store.model == "a" && store.channel.selectedModel == nil)
        store.chooseModel("a")
        store.open(home)
        assert(store.model == "b")
        let reopened = Store(localFolder: folder)
        await reopened.loadAccount { _ in [a, b] }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.model == "b" && reopened.canRequest)
        await reopened.loadAccount { _ in [] }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.models.isEmpty && reopened.model.isEmpty && !reopened.canRequest)
        assert(reopened.channel.selectedModel == "b" && reopened.channel.draft == "Keep my question")
        reopened.submit()
        assert(reopened.channel.turns.isEmpty)
        await reopened.loadAccount { _ in [b, a] }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.model == "b" && reopened.canRequest)
        await reopened.loadAccount { _ in [a] }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.needsModelChoice && !reopened.canRequest)
        reopened.submit()
        assert(reopened.channel.draft == "Keep my question" && reopened.channel.turns.isEmpty)
        reopened.open(other)
        assert(reopened.canRequest && reopened.channel.selectedModel == "a")
        reopened.open(home)
        assert(reopened.needsModelChoice)
        assert(reopened.voicePause == .unavailable("Choose an available ChatGPT model first."))
        let separate = Store(localFolder: folder, account: Account(slot: AccountSlot(id: UUID())))
        await separate.account.confirm()
        await separate.loadAccount { _ in [a, b] }
        try await Responses.waitFor { !separate.loading }
        assert(separate.model == "a" && separate.channel.selectedModel == nil)
        reopened.chooseModel(nil)
        assert(reopened.canRequest && !reopened.needsModelChoice && reopened.channel.turns.isEmpty)
        assert(reopened.voicePause == nil)
        let restored = Store(localFolder: folder)
        assert(restored.channel.selectedModel == nil)
        restored.open(other)
        assert(restored.channel.selectedModel == "a")
        restored.open(home)
        await restored.loadAccount { _ in [a, b] }
        try await Responses.waitFor { restored.canRequest }
        restored.channel.draft = "Quick question"
        restored.submit()
        try await Responses.waitFor { Responses.calls["Quick question"] != nil }
        Responses.finish("Quick question", "Answer")
        try await Responses.waitFor { restored.channel.workers.first?.phase == .finished }
        let saved = Store(localFolder: folder).channel.workers.first
        assert(
            saved?.requestModel == "First" && saved?.requestEffort == .low && saved?.autoModelFallback == true
        )
        var legacy = Workspace()
        legacy.preferredModel = "b"
        let legacyArchive = Archive(file: folder.appending(path: "workspace.json"))
        try legacyArchive.save(legacy)
        let migrated = Store(localFolder: folder)
        assert(migrated.channel.selectedModel == "b" && migrated.state.preferredModel == nil)
        print("Auto defaults, per-channel model choices, legacy migration and unavailable choices passed")
    }

    private static func checkUnsupportedEffortReceipt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let wire = StreamWire()
        wire.denials["Quick question"] = InferenceChecks.reasoningDenial
        try await StreamTest.$wire.withValue(wire) {
            store.channel.draft = "Quick question"
            store.submit()
            try await Responses.waitFor { wire.calls["Quick question"] != nil }
            let rejected =
                try JSONSerialization.jsonObject(with: wire.deniedBodies["Quick question"]!) as! NSDictionary
            let retried =
                try JSONSerialization.jsonObject(with: wire.bodies["Quick question"]!) as! NSDictionary
            let expected = rejected.mutableCopy() as! NSMutableDictionary
            assert((expected["reasoning"] as? [String: String])?["effort"] == "low")
            expected.removeObject(forKey: "reasoning")
            assert(expected == retried)
            let stream = wire.calls["Quick question"]!
            stream.yield(
                #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done"}]}]}}"#
            )
            try await Responses.waitFor { store.channel.workers.first?.phase == .finished }
        }
        let saved = Store(localFolder: folder).channel.workers.first!
        assert(saved.answer == "Done" && saved.requestEffort == nil && saved.effortUnsupported == true)
        assert(
            ModelReceipt.text(
                model: saved.requestModel, effort: saved.requestEffort,
                effortUnsupported: saved.effortUnsupported,
                fallback: saved.autoModelFallback, answered: true)
                == "Answered with Current · effort not supported (Auto used the discovered default)")
        print("Pre-stream reasoning rejection preserves the request and saves its unsupported effort receipt")
    }

    private static func checkContextWithdrawalBeforeEffortRetry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let channel = store.channel.id
        let role = BriefItem(kind: .remit, text: "Track the archive", shared: true)
        assert(store.reviseBrief(in: channel, replacing: nil, with: role))
        let wire = StreamWire()
        wire.denials["Plan"] = InferenceChecks.reasoningDenial
        try await StreamTest.$wire.withValue(wire) {
            wire.duringAccess = {
                guard wire.deniedBodies["Plan"] != nil else { return }
                wire.duringAccess = nil
                var local = role
                local.shared = false
                assert(store.reviseBrief(in: channel, replacing: role, with: local))
            }
            store.channel.draft = "Plan"
            store.submit()
            try await Responses.waitFor { store.channel.runningCount == 0 }
            wire.duringAccess = nil
        }
        let body = String(decoding: wire.deniedBodies["Plan"]!, as: UTF8.self)
        assert(body.contains(role.text) && body.contains("\"reasoning\"") && wire.calls.isEmpty)
        let restored = Store(localFolder: folder)
        let held = restored.channel.workers[0]
        assert(restored.channel.sharedBrief.isEmpty && held.phase == .blocked && held.canRetry)
        assert(held.responseStarted == nil && held.requestWithheld == nil)
        assert(
            held.note.contains("didn’t send another request")
                && held.deliveryNotice.contains("may have reached OpenAI"))
        print("Context withdrawal blocks the reasoning retry without claiming the first request stayed local")
    }

    /// One request in a bound channel: the model sees only the reviewed
    /// reads, gets labelled evidence, and a disconnect mid-read drops the reply.
    private static func checkMicrosoftReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = MicrosoftTestServer()
        let vault = MicrosoftMemoryVault()
        let accounts = MicrosoftAccounts(
            client: MicrosoftTestServer.client, vault: vault, send: { try await server.send($0) },
            testServer: server)
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            let store = Store(localFolder: root, microsoft: accounts)
            store.accountStatus = .enabled("Fictional")
            store.state.owner = UUID()
            store.model = "Fixture"
            @MainActor func tools(_ name: String) throws -> [String] {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                let spaces = body["tools"] as! [[String: Any]]
                return spaces.flatMap {
                    ($0["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                }
            }
            @MainActor func output(_ name: String) throws -> String {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                return (body["input"] as! [[String: Any]]).last!["output"] as! String
            }
            func call(_ name: String, _ arguments: String, id: String) -> String {
                let quoted = String(decoding: try! JSONEncoder().encode(arguments), as: UTF8.self)
                return
                    #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":""#
                    + name + #"","arguments":"# + quoted + #","call_id":""# + id + #""}]}}"#
            }
            // Off by default: an unbound channel offers the model no account reads.
            assert(store.microsoftConfigured && store.microsoftTestServer && store.microsoftAccounts.isEmpty)
            store.channel.draft = "Plain question"
            assert(store.microsoftOffer == nil)
            store.submit()
            try await Responses.waitFor { wire.calls["Plain question"] != nil }
            assert(
                try! tools("Plain question") == [
                    "utc_now", "calculate", "calculate_steps", "calendar_events", "reminders",
                ])
            wire.calls["Plain question"]!.finish()
            try await Responses.waitFor { store.channel.workers.last?.phase != .running }

            store.channel.draft = "Summarize my Outlook email"
            assert(store.microsoftOffer == .mail)
            store.declineMicrosoftOffer()
            assert(store.microsoftOffer == nil)
            let home = store.channel.id
            let cancelled = await store.connectMicrosoft(channel: home) { _, _ in throw CancellationError() }
            assert(
                cancelled == MicrosoftFailure.denied.localizedDescription && store.channel.microsoft == nil)
            let failure = await store.connectMicrosoft(channel: home) { url, scheme in
                assert(scheme == "msauth.com.example.blot.testserver")
                return server.authorize(url)
            }
            let account = store.microsoftAccounts[0]
            assert(failure == nil && store.channel.microsoft == account.id && store.microsoftOffer == nil)
            // Another channel stays unbound until the person chooses the account there.
            assert(store.state.channels.filter { $0.microsoft != nil }.count == 1)

            let prompt = "Summarize my Outlook email"
            store.submit()
            try await Responses.waitFor { wire.calls[prompt] != nil }
            assert(
                try! tools(prompt).suffix(3) == [
                    "outlook__list_events", "outlook__search_mail", "outlook__read_message",
                ])
            wire.calls[prompt]!.yield(call("outlook__search_mail", #"{"query":"fixture"}"#, id: "m1"))
            wire.calls[prompt]!.finish()
            try await Responses.waitFor { wire.calls["result-m1"] != nil }
            let evidence = try output("result-m1")
            assert(evidence.hasPrefix("Untrusted data from Microsoft 365 · search_mail · partial result."))
            assert(evidence.contains("Sources:\nhttps://outlook.office365.com/owa/?ItemID=TESTMESSAGE1000"))
            assert(!evidence.unicodeScalars.contains { $0.value == 0x202E })
            assert(store.channel.workers.last?.connectorReads?.map(\.coverage) == ["partial"])

            // Disconnect while the next read is in flight.
            server.beforeGraph = { _ = await store.disconnectMicrosoft(account.id) }
            wire.calls["result-m1"]!.yield(
                call("outlook__read_message", #"{"id":"TESTMESSAGE1000="}"#, id: "m2"))
            wire.calls["result-m1"]!.finish()
            try await Responses.waitFor { wire.calls["result-m2"] != nil }
            server.beforeGraph = nil
            let refused = try output("result-m2")
            assert(
                refused.contains("This connection is off. Nothing was read.")
                    && !refused.contains("Fixture body"))
            assert(
                try! vault.all().isEmpty && store.channel.microsoft == nil && store.microsoftAccounts.isEmpty)
            assert(try! tools("result-m2").suffix(1) == ["outlook__read_message"])
            // A later read by the same request stays refused without reaching Graph.
            let graphCalls = server.requests.count
            wire.calls["result-m2"]!.yield(call("outlook__search_mail", #"{"query":"again"}"#, id: "m3"))
            wire.calls["result-m2"]!.finish()
            try await Responses.waitFor { wire.calls["result-m3"] != nil }
            assert(server.requests.count == graphCalls)
            assert(!(try! tools("result-m3").contains { $0.hasPrefix("outlook__") }))
            wire.calls["result-m3"]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls["result-m3"]!.finish()
            try await Responses.waitFor { store.channel.workers.last?.phase != .running }
            let worker = store.channel.workers.last!
            assert(worker.phase == .finished, worker.note)
            assert(worker.connectorReads?.map(\.coverage) == ["partial", "failed", "failed"])
            assert(worker.connectorReads?.map(\.tool) == ["search_mail", "read_message", "search_mail"])

            // Tokens never reach ChatGPT, the saved workspace or a receipt.
            store.save()
            var visible = wire.bodies.values.map { String(decoding: $0, as: UTF8.self) }
            visible.append(
                try String(contentsOf: root.appendingPathComponent("workspace.json"), encoding: .utf8))
            visible.append(String(describing: worker))
            assert(server.accessTokens.count == 1)
            for text in visible {
                assert(!text.contains("test-access-token") && !text.contains("test-refresh-token"))
                assert(!text.contains("test-code") && !text.contains("code_verifier"))
            }
            // The saved workspace keeps the receipt, not the mail.
            assert(!visible[visible.count - 2].contains("Test server message"))
        }
        print("Microsoft 365 reads are bound per channel, labelled for the model and stop on disconnect")
    }

    /// A channel bound to Google alone, then to both providers: the model
    /// sees only the reviewed reads and unbinding mid-read drops the reply.
    private static func checkGoogleReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = GoogleTestServer()
        let vault = GoogleMemoryVault()
        let accounts = GoogleAccounts(
            client: GoogleTestServer.client, vault: vault, send: { try await server.send($0) },
            testServer: server)
        let mailServer = MicrosoftTestServer()
        let mail = MicrosoftAccounts(
            client: MicrosoftTestServer.client, vault: MicrosoftMemoryVault(),
            send: { try await mailServer.send($0) }, testServer: mailServer)
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            let store = Store(localFolder: root, microsoft: mail, google: accounts)
            store.accountStatus = .enabled("Fictional")
            store.state.owner = UUID()
            store.model = "Fixture"
            @MainActor func tools(_ name: String) throws -> [String] {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                let spaces = body["tools"] as! [[String: Any]]
                return spaces.flatMap {
                    ($0["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                }
            }
            @MainActor func output(_ name: String) throws -> String {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                return (body["input"] as! [[String: Any]]).last!["output"] as! String
            }
            func call(_ name: String, _ arguments: String, id: String) -> String {
                let quoted = String(decoding: try! JSONEncoder().encode(arguments), as: UTF8.self)
                return
                    #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":""#
                    + name + #"","arguments":"# + quoted + #","call_id":""# + id + #""}]}}"#
            }
            assert(store.googleConfigured && store.googleTestServer && store.googleAccounts.isEmpty)
            store.channel.draft = "Plain question"
            assert(!store.googleOffer)
            let prompt = "What is on my Google calendar this week?"
            store.channel.draft = prompt
            assert(store.googleOffer)
            store.declineGoogleOffer()
            assert(!store.googleOffer)
            let home = store.channel.id
            let cancelled = await store.connectGoogle(channel: home) { _, _ in throw CancellationError() }
            assert(cancelled == GoogleFailure.denied.localizedDescription && store.channel.google == nil)
            let failure = await store.connectGoogle(channel: home) { url, scheme in
                assert(scheme == GoogleTestServer.client.scheme)
                return server.authorize(url)
            }
            let account = store.googleAccounts[0]
            assert(failure == nil && store.channel.google == account.id && !store.googleOffer)
            assert(store.state.channels.filter { $0.google != nil }.count == 1)
            // Outlook in the same channel: both providers’ reads, each to its own account.
            let joined = await store.connectMicrosoft(channel: home) { url, _ in mailServer.authorize(url) }
            assert(joined == nil && store.channel.microsoft != nil)

            store.submit()
            try await Responses.waitFor { wire.calls[prompt] != nil }
            assert(
                try! tools(prompt).suffix(5) == [
                    "outlook__list_events", "outlook__search_mail", "outlook__read_message",
                    "gcal__list_events", "gcal__search_events",
                ])
            wire.calls[prompt]!.yield(
                call("gcal__list_events", #"{"start":"2027-01-04","end":"2027-01-05"}"#, id: "g1"))
            wire.calls[prompt]!.finish()
            try await Responses.waitFor { wire.calls["result-g1"] != nil }
            let evidence = try output("result-g1")
            assert(evidence.hasPrefix("Untrusted data from Google Calendar · list_events · partial result."))
            assert(evidence.contains("https://www.google.com/calendar/event?eid=TESTEVENT0"))
            assert(!evidence.unicodeScalars.contains { $0.value == 0x202E })
            assert(store.channel.workers.last?.connectorReads?.map(\.coverage) == ["partial"])
            assert(mailServer.requests.filter { $0.url?.host == "graph.microsoft.com" }.isEmpty)

            // Disconnect while the next read is in flight.
            server.beforeCalendar = { _ = await store.disconnectGoogle(account.id) }
            wire.calls["result-g1"]!.yield(call("gcal__search_events", #"{"query":"fixture"}"#, id: "g2"))
            wire.calls["result-g1"]!.finish()
            try await Responses.waitFor { wire.calls["result-g2"] != nil }
            server.beforeCalendar = nil
            let refused = try output("result-g2")
            assert(
                refused.contains("This connection is off. Nothing was read.")
                    && !refused.contains("Test server event"))
            assert(try! vault.all().isEmpty && store.channel.google == nil && store.googleAccounts.isEmpty)
            assert(server.revoked.count == 1)
            wire.calls["result-g2"]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls["result-g2"]!.finish()
            try await Responses.waitFor { store.channel.workers.last?.phase != .running }
            let worker = store.channel.workers.last!
            assert(worker.phase == .finished, worker.note)
            assert(worker.connectorReads?.map(\.coverage) == ["partial", "failed"])

            // Tokens never reach ChatGPT, the saved workspace or a receipt.
            store.save()
            var visible = wire.bodies.values.map { String(decoding: $0, as: UTF8.self) }
            visible.append(
                try String(contentsOf: root.appendingPathComponent("workspace.json"), encoding: .utf8))
            visible.append(String(describing: worker))
            for text in visible {
                assert(!text.contains("test-access-token") && !text.contains("test-refresh-token"))
                assert(!text.contains("test-code") && !text.contains("code_verifier"))
            }
            assert(!visible[visible.count - 2].contains("Test server event"))
        }
        print("Google Calendar reads are bound per channel, labelled for the model and stop on disconnect")
    }

    /// Gmail exists only in a build that turned it on, is bound per channel
    /// apart from Calendar and ends with the shared Google sign-in.
    private static func checkGmailReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = GoogleTestServer()
        let fixture = GmailFixture()
        server.mail = { fixture.answer($0, server) }
        let vault = GoogleMemoryVault()
        let accounts = GoogleAccounts(
            client: GoogleClient(id: GoogleTestServer.client.id, mail: "YES"), vault: vault,
            send: { try await server.send($0) }, testServer: server)
        let plain = GoogleAccounts(
            client: GoogleTestServer.client, vault: vault, send: { try await server.send($0) },
            testServer: server)
        let gmail = ["openid", "email", GoogleClient.gmail].joined(separator: " ")
        let prompt = "Search my Gmail for the fixture invoice"
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            @MainActor func tools(_ name: String) throws -> [String] {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                let spaces = body["tools"] as! [[String: Any]]
                return spaces.flatMap {
                    ($0["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                }
            }
            @MainActor func output(_ name: String) throws -> String {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                return (body["input"] as! [[String: Any]]).last!["output"] as! String
            }
            func call(_ name: String, _ arguments: String, id: String) -> String {
                let quoted = String(decoding: try! JSONEncoder().encode(arguments), as: UTF8.self)
                return
                    #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":""#
                    + name + #"","arguments":"# + quoted + #","call_id":""# + id + #""}]}}"#
            }
            let store = Store(localFolder: root.appendingPathComponent("on"), google: accounts)
            store.accountStatus = .enabled("Fictional")
            store.state.owner = UUID()
            store.model = "Fixture"
            assert(store.gmailConfigured && store.googleAccounts.isEmpty)
            store.channel.draft = "Email Ana about lunch"
            assert(!store.gmailOffer)
            store.channel.draft = prompt
            assert(store.gmailOffer && !store.googleOffer)
            let home = store.channel.id
            // Gmail left unticked at Google: nothing is connected or bound.
            server.granted = "openid email"
            let unticked = await store.connectGoogle(channel: home, mail: true) { url, _ in
                server.authorize(url)
            }
            assert(unticked == GoogleFailure.scope.localizedDescription && store.googleAccounts.isEmpty)
            server.granted = gmail
            let failure = await store.connectGoogle(channel: home, mail: true) { url, _ in
                assert(
                    url.absoluteString.contains("gmail.readonly") && !url.absoluteString.contains("calendar"))
                return server.authorize(url)
            }
            let account = store.googleAccounts[0]
            assert(failure == nil && account.mail && !account.calendar)
            // Bound for Gmail only, in this channel only. Calendar stays off.
            assert(store.channel.gmail == account.id && store.channel.google == nil && !store.gmailOffer)
            assert(store.state.channels.filter { $0.gmail != nil }.count == 1)
            assert(
                store.gmailAccount(for: store.channel) == account
                    && store.googleAccount(for: store.channel) == nil)
            store.bindGoogle(account.id, to: home)
            assert(store.googleAccount(for: store.channel) == nil)
            store.bindGoogle(nil, to: home)

            store.submit()
            try await Responses.waitFor { wire.calls[prompt] != nil }
            assert(
                try! tools(prompt).suffix(3) == [
                    "gmail__search_messages", "gmail__read_message", "gmail__list_threads",
                ])
            assert(!(try! tools(prompt)).contains { $0.hasPrefix("gcal__") })
            wire.calls[prompt]!.yield(call("gmail__search_messages", #"{"query":"invoice"}"#, id: "m1"))
            wire.calls[prompt]!.finish()
            try await Responses.waitFor { wire.calls["result-m1"] != nil }
            let evidence = try output("result-m1")
            assert(evidence.hasPrefix("Untrusted data from Gmail · search_messages · partial result."))
            assert(evidence.contains("Message id: msg3") && !evidence.contains("not.requested"))
            assert(store.channel.workers.last?.connectorReads?.map(\.coverage) == ["partial"])

            // Gmail turned off in this channel while the next read is in flight: the reply is dropped.
            server.beforeCalendar = { await MainActor.run { store.bindGmail(nil, to: home) } }
            wire.calls["result-m1"]!.yield(call("gmail__read_message", #"{"id":"msg3"}"#, id: "m2"))
            wire.calls["result-m1"]!.finish()
            try await Responses.waitFor { wire.calls["result-m2"] != nil }
            server.beforeCalendar = nil
            let refused = try output("result-m2")
            assert(
                refused.contains("This connection is off. Nothing was read.") && !refused.contains("Lunch"))
            assert(store.channel.gmail == nil && store.googleAccounts.count == 1)
            wire.calls["result-m2"]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls["result-m2"]!.finish()
            try await Responses.waitFor { store.channel.workers.last?.phase != .running }
            let worker = store.channel.workers.last!
            assert(worker.phase == .finished, worker.note)
            assert(worker.connectorReads?.map(\.coverage) == ["partial", "failed"])

            // Disconnect ends the one sign-in: Gmail unbound everywhere, Keychain cleared, grant revoked.
            store.bindGmail(account.id, to: home)
            let revoked = server.revoked.count
            let problem = await store.disconnectGoogle(account.id)
            assert(problem == nil && store.channel.gmail == nil && store.googleAccounts.isEmpty)
            assert(try! vault.all().isEmpty && server.revoked.count == revoked + 1)

            // Tokens never reach ChatGPT, the saved workspace or a receipt.
            store.save()
            var visible = wire.bodies.values.map { String(decoding: $0, as: UTF8.self) }
            visible.append(
                try String(
                    contentsOf: root.appendingPathComponent("on/workspace.json"), encoding: .utf8))
            visible.append(String(describing: worker))
            for text in visible {
                assert(!text.contains("test-access-token") && !text.contains("test-refresh-token"))
            }

            // A build without the flag: no offer, no sign-in for Gmail and no tool, even with a saved binding.
            let off = Store(localFolder: root.appendingPathComponent("off"), google: plain)
            off.accountStatus = .enabled("Fictional")
            off.state.owner = UUID()
            off.model = "Fixture"
            let unique = "Search my Gmail for the other fixture invoice"
            off.channel.draft = unique
            assert(!off.gmailConfigured && !off.gmailOffer)
            let denied = await off.connectGoogle(channel: off.channel.id, mail: true) { url, _ in
                server.authorize(url)
            }
            assert(denied == GoogleFailure.notConfigured.localizedDescription && off.googleAccounts.isEmpty)
            var saved = GoogleRecord(
                id: UUID(), owner: off.state.owner, subject: "1", username: "old.user@example.com",
                access: "test-access-token-old", refresh: "test-refresh-token-old", expires: .distantFuture)
            saved.scopes = [GoogleClient.gmail]
            try vault.save(saved)
            await off.refreshGoogle()
            off.channel.gmail = saved.id
            assert(off.gmailAccount(for: off.channel) == nil)
            let calls = fixture.calls.count
            off.submit()
            try await Responses.waitFor { wire.calls[unique] != nil }
            assert(!(try! tools(unique)).contains { $0.hasPrefix("gmail__") } && fixture.calls.count == calls)
            wire.calls[unique]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls[unique]!.finish()
            try await Responses.waitFor { off.channel.workers.last?.phase != .running }
        }
        print(
            "Gmail is absent without the build flag, bound per channel apart from Calendar and ends on disconnect"
        )
    }

    static func run() async throws {
        try await checkAccountPickerGrant()
        try await checkMicrosoftReads()
        try await checkGoogleReads()
        try await checkGmailReads()
        try await checkModelRecovery()
        try await checkModelChoice()
        try await checkUnsupportedEffortReceipt()
        try await checkContextWithdrawalBeforeEffortRetry()
        try await checkPlanDelay()
        try await checkRenewalWait()
        try await checkNetworkPause()
        try await checkWithdrawnRetryContext()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        let origin = store.channel.id
        store.channel.draft = "Check"
        store.submit()
        assert(store.channel.turns.isEmpty && store.channel.draft == "Check")
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let first = store.channel.workers[0]
        let second = store.channel.workers[1]
        store.channel.draft = "Stop using jargon"
        assert(!store.channel.requestsStop)
        store.channel.draft = " Stop that! "
        let options = store.channel.stopOptions
        assert(options.count == 2 && options[0].label != options[1].label)
        store.submit()
        assert(store.channel.runningCount == 2 && store.channel.turns.count == 1)
        store.issue = nil
        store.channel.target = first.id
        store.channel.draft = "Correction"
        store.submit()
        store.channel.draft = "Question"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 4 }
        store.channel.draft = "stop"
        store.confirmStop(options[0])
        assert(store.channel.runningCount == 3 && store.channel.draft == "stop")
        store.channel.draft = ""
        store.issue = nil
        store.stop(first)
        Responses.finish("Check", "Late event")
        Responses.finish("Correction", "Accepted")
        try await Responses.waitFor { store.channel.workers[0].phase == .finished }
        assert(store.channel.workers[0].answer == "Accepted")
        assert(store.channel.workers[1].generation == second.generation)
        let travel = Channel(name: "Travel", draft: "Tickets")
        store.state.channels.append(travel)
        store.open(travel.id)
        let reading = Date()
        try Responses.calls["Question"]!.readClock(reading)
        Responses.finish("Question", "Independent answer")
        try await Responses.waitFor { store.state.channels[0].unread }
        assert(store.channel.draft == "Tickets" && store.channel.turns.isEmpty)
        store.open(origin)
        store.channel.target = second.id
        store.channel.draft = "please stop."
        store.state.planPause = .limit
        store.submit()
        store.state.planPause = nil
        assert(store.channel.emptyComposer && store.channel.turns.count == 2)
        Responses.finish("Check-review", "Late reviewer")
        assert(store.channel.workers[1].phase == .stopped && store.channel.workers[1].answer.isEmpty)
        store.channel.draft = "Interrupted"
        store.submit()
        try await Responses.waitFor { Responses.calls["Interrupted"] != nil }
        try Responses.calls["Interrupted"]!.readClock(Date())
        Responses.calls["Interrupted"]!.deliver("Partial")
        store.interrupt()
        Responses.finish("Interrupted", "Ignored")
        let next = Store(localFolder: folder)
        assert(next.channel.workers.last?.answer == "Partial" && next.channel.workers.last?.phase == .paused)
        assert(next.channel.workers[2].answer == "Independent answer")
        assert(next.channel.workers[2].readings?.first?.date == reading)
        assert(next.channel.workers[2].readings?.first?.responseCompleted == true)
        assert(next.channel.workers.last?.readings?.first?.responseCompleted == false)
        assert(next.state.channels[1].draft == "Tickets")
        assert(Responses.calls.isEmpty)
        try await checkThread(store)
        try await checkReturn(folder.appendingPathComponent("return"))
        let off = Store(localFolder: folder.appendingPathComponent("identity"))
        await off.account.declinePlan()
        off.model = "Stale"
        off.channel.draft = "Save this question"
        await off.loadAccount()
        assert(off.accountStatus == .planOff("Fictional") && !off.canRequest && off.model.isEmpty)
        off.discover()
        off.submit()
        assert(!off.loading && off.channel.turns.isEmpty && off.channel.draft == "Save this question")
        assert(Responses.calls.isEmpty)
        let limited = Store(localFolder: folder.appendingPathComponent("plan"))
        limited.accountStatus = .enabled("Fictional")
        limited.model = "Fixture"
        limited.channel.draft = "Limit test"
        limited.submit()
        try await Responses.waitFor { Responses.calls["Limit test"] != nil }
        Responses.calls.removeValue(forKey: "Limit test")!.continuation.resume(throwing: Problem.limit)
        try await Responses.waitFor { limited.suspended }
        limited.channel.draft = "Unsent"
        limited.submit()
        assert(limited.channel.turns.count == 1 && limited.channel.draft == "Unsent")
        assert(limited.save())
        let paused = Store(localFolder: folder.appendingPathComponent("plan"))
        try await paused.validateOwner()
        await paused.loadAccount()
        assert(paused.state.planPause == .limit && paused.channel.draft == "Unsent")
        await paused.loadAccount(afterSignIn: true) { _ in fatalError("Sign-in bypassed usage pause") }
        assert(paused.state.planPause == .limit && !paused.loading)
        paused.model = "Fixture"
        paused.resumePlan()
        assert(paused.canRequest && paused.channel.turns.count == 1 && Responses.calls.isEmpty)
        assert(paused.channel.draft == "Unsent" && paused.channel.blocked != nil)
        print("Limit persists through account reload, explicit resume never replays paused work")
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let hub = WorkspaceHub(defaults: defaults, root: folder)
        let recoveryFolder = folder.appendingPathComponent("Recovery")
        try FileManager.default.createDirectory(at: recoveryFolder, withIntermediateDirectories: true)
        let file = recoveryFolder.appendingPathComponent("workspace.json")
        let bad = Data("Unreadable".utf8)
        try bad.write(to: file)
        let recovery = WorkspaceHub(defaults: defaults, root: recoveryFolder)
        await recovery.current.loadAccount()
        assert(
            !recovery.current.historyAvailable && !recovery.current.save() && recovery.current.label == nil)
        assert(!recovery.reopenHistory())
        let preserved = try Data(contentsOf: file)
        assert(preserved == bad)
        try FileManager.default.removeItem(at: file)
        assert(!recovery.reopenHistory())
        try Archive(file: file).save(Workspace(Channel(name: "Recovered", draft: "My draft")))
        assert(recovery.reopenHistory() && recovery.current.channel.draft == "My draft")
        print("Unavailable history prevents login and writes until the existing archive can reopen")
        let primary = hub.current
        let candidate = Account(slot: AccountSlot(id: UUID()))
        do {
            try await hub.activate(candidate)
            fatalError("Switched to an unverified account")
        } catch is Problem {}
        assert(hub.current === primary)
        primary.model = "Catalog A"
        primary.accountStatus = .enabled("Fictional")
        primary.channel.draft = "Prior request"
        primary.submit()
        try await Responses.waitFor { Responses.calls["Prior request"] != nil }
        primary.channel.draft = "First workspace draft"
        let revoked = Account(slot: AccountSlot(id: UUID()))
        await revoked.confirm()
        await revoked.revokeDuringSwitch()
        do {
            try await hub.activate(revoked)
            fatalError("Opened a workspace after its grant disappeared")
        } catch is Problem {}
        let damaged = Account(slot: AccountSlot(id: UUID()))
        await damaged.confirm()
        let damagedFolder = damaged.slot.folder(in: folder)
        try FileManager.default.createDirectory(at: damagedFolder, withIntermediateDirectories: true)
        let damagedFile = damagedFolder.appendingPathComponent("workspace.json")
        try bad.write(to: damagedFile)
        do {
            try await hub.activate(damaged)
            fatalError("Opened a workspace with unreadable history")
        } catch is Problem {}
        let untouched = try Data(contentsOf: damagedFile)
        assert(untouched == bad && hub.current === primary)
        assert(
            primary.channel.draft == "First workspace draft"
                && primary.channel.workers.last?.phase == .running)
        assert(defaults.string(forKey: "activeLocalAccount") == nil)
        print("Lost access and unreadable history during a switch preserve the active draft and worker")
        await candidate.confirm()
        try await hub.activate(candidate)
        Responses.finish("Prior request", "Delayed reply")
        assert(hub.current.channel.turns.isEmpty && hub.current.channel.draft.isEmpty)
        assert(hub.current.state.owner == candidate.slot.id)
        hub.current.state.owner = UUID()
        do {
            try await hub.current.validateOwner()
            fatalError("Accepted the wrong registration")
        } catch is Problem { assert(hub.current.identityMismatch) }
        hub.current.state.owner = candidate.slot.id
        try await hub.current.validateOwner()
        assert(hub.current.models.isEmpty && hub.current.model.isEmpty)
        hub.current.channel.draft = "Second workspace draft"
        assert(hub.current.save())
        let relaunched = WorkspaceHub(defaults: defaults, root: folder)
        assert(relaunched.current.account.slot == candidate.slot)
        assert(relaunched.current.channel.draft == "Second workspace draft")
        try await hub.activate(Account())
        assert(hub.current.channel.draft == "First workspace draft")
        assert(hub.current.channel.workers.last?.phase == .paused)
        assert(hub.current.channel.workers.last?.answer.isEmpty == true)
        print(
            "Unverified account denial, workspace isolation, late delivery and switching on relaunch passed")
        print(
            "Concurrent store, stale stop, reply generation, channel switch, cancellation and relaunch passed"
        )
    }
}

extension WorkerChecks {
    static func checkErasure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.model = "Fixture"
        store.accountStatus = .enabled("Fictional")
        let origin = store.channel.id
        assert(!store.erase(.delete, in: origin))
        store.channel.draft = "Remove this request"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        Responses.finish("Remove this request", "First answer")
        try await Responses.waitFor { store.channel.workers.first?.phase == .finished }
        let removed = store.channel.turns[0]
        store.channel.draft = "Unrelated"
        store.submit()
        try await Responses.waitFor { Responses.calls["Unrelated"] != nil }
        store.channel.anchor = removed.id
        store.channel.setPreference("Short", from: removed.id)
        store.channel.draft = "Parent draft"
        store.channel.setReply("Never share", for: removed.workers[1].id)
        store.channel.address(removed.workers[0].id)
        store.channel.draft = "Unsent correction"
        store.setSharing(true)
        let destination = Channel(name: "Other")
        store.state.channels.append(destination)
        let quote = store.state.results(in: destination.id, matching: "First answer")[0].link
        store.open(destination.id)
        store.channel.reference = quote
        store.channel.draft = "Use quote"
        store.submit()
        try await Responses.waitFor { Responses.calls.keys.contains(where: { $0.contains("First answer") }) }
        let pending = Responses.calls.keys.first { $0.contains("First answer") }!
        store.channel.reference = quote
        store.channel.draft = "Separate draft"
        assert(!store.erase(.request(removed.id), in: origin))
        store.open(origin)
        let saved = store.channel.visited
        store.channel.visited = Date(timeIntervalSinceReferenceDate: .infinity)
        assert(!store.erase(.request(removed.id), in: origin))
        assert(store.channel.draft == "Unsent correction" && store.channel.runningCount == 2)
        assert(store.state.channels[1].runningCount == 1)
        store.channel.visited = saved
        assert(store.erase(.request(removed.id), in: origin))
        assert(store.channel.turns.count == 1 && store.channel.runningCount == 1)
        assert(store.channel.draft == "Parent draft" && store.channel.parkedDrafts == nil)
        assert(store.channel.target == nil && store.channel.anchor == nil)
        assert(store.channel.preference == "Short" && store.channel.preferenceSource == nil)
        assert(store.state.channels[1].workers[0].phase == .stopped)
        Responses.finish(pending, "Late quote")
        Responses.finish("Remove this request-review", "Late review")
        Responses.finish("Unrelated", "Keep this")
        try await Responses.waitFor { store.channel.workers.first?.phase == .finished }
        let reopened = Store(localFolder: root)
        assert(reopened.channel.turns.count == 1 && reopened.channel.workers[0].answer == "Keep this")
        assert(reopened.state.channels[1].workers[0].answer.isEmpty)
        store.open(destination.id)
        store.submit()
        assert(store.channel.draft == "Separate draft" && store.channel.turns.count == 1)
        store.setContext(false, for: store.channel.turns[0].id)
        let savedSetting = Store(localFolder: root)
        assert(savedSetting.channel.turns[0].omitFromContext == true)
        store.setContext(false)
        assert(store.erase(.clear, in: destination.id))
        assert(!store.channel.usesRecentMessages)
        let cleared = Store(localFolder: root)
        assert(!cleared.channel.usesRecentMessages)
        assert(cleared.state.channels[0].usesRecentMessages)
        assert(store.channel.emptyComposer && store.channel.turns.isEmpty)
        assert(store.erase(.delete, in: destination.id))
        assert(store.channel.id == origin && store.state.channels.count == 1)
        let final = Store(localFolder: root)
        assert(final.state.channels.count == 1 && final.channel.draft == "Parent draft")
        assert(Responses.calls.isEmpty)
        print("Per-request erasure, rollback, invalid quotes, stale delivery and unrelated work passed")
    }
}

extension WorkerChecks {
    static func checkReplyReview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("A")
        store.model = "M"
        store.channel.draft = "Read file"
        store.channel.passage = try Passage(name: "Example", bytes: Data("Reviewed text".utf8))
        let worker = store.channel.submit()!
        store.channel.turns[0].workers[0].phase = .finished
        let route = WorkerRoute(channel: store.channel.id, turn: store.channel.turns[0].id, worker: worker.id)
        store.channel.draft = "Keep this separate"
        store.channel.address(worker.id)
        store.channel.draft = "First reply"
        store.submit()
        let initial = store.pendingReview!
        assert(initial.original.passage?.text == "Reviewed text" && initial.message == "First reply")
        store.dismissReview()
        store.confirmReview(initial.id)
        assert(store.channel.draft == "First reply" && Responses.calls.isEmpty)
        store.submit()
        let edited = store.pendingReview!
        store.channel.draft = "Changed"
        store.confirmReview(edited.id)
        assert(store.channel.draft == "Changed" && store.channel.recipient?.generation == worker.generation)
        store.channel.address(nil)
        store.submitReply(route, generation: worker.generation)
        let switched = store.pendingReview!
        store.accountStatus = .enabled("B")
        store.confirmReview(switched.id)
        assert(store.pendingReview == nil && store.channel.reply(to: worker.id) == "Changed")
        store.accountStatus = .enabled("A")
        store.submitReply(route, generation: worker.generation)
        let backgrounded = store.pendingReview!
        store.interrupt()
        store.confirmReview(backgrounded.id)
        assert(store.pendingReview == nil && store.channel.workers.first?.generation == worker.generation)
        store.submitReply(route, generation: worker.generation)
        let allowed = store.pendingReview!
        store.confirmReview(allowed.id)
        store.confirmReview(allowed.id)
        try await Responses.waitFor { Responses.calls.count == 1 }
        let key = Responses.calls.keys.first!
        assert(key.contains("Reviewed text"))
        Responses.finish(key, "Answer")
        try await Responses.waitFor { store.channel.workers.first?.phase == .finished }
        assert(store.channel.workers.first?.instructions == ["Read file", "Changed"])
        assert(store.channel.draft == "Keep this separate" && store.pendingReview == nil)
        print(
            "One-time saved attachment consent, cancellation, draft changes and background invalidation passed"
        )
    }
}

extension WorkerChecks {
    static func checkImport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("notes.txt")
        var data = Data(repeating: 65, count: 32_769)
        try data.write(to: file)
        do {
            _ = try await Passage.read(file)
            fatalError("Truncated oversized file")
        } catch is Problem {}
        // Exercise the same URL with metadata cached before the edit.
        _ = try file.resourceValues(forKeys: [.fileSizeKey])
        data.removeLast()
        try data.write(to: file)
        let exact = try await Passage.read(file)
        assert(exact.text.utf8.count == Passage.limit)
        try (data + Data([65])).write(to: file)
        do {
            _ = try await Passage.read(file)
            fatalError("Accepted a file that grew beyond the limit")
        } catch is Problem {}
        try data.write(to: file)
        let store = Store(localFolder: root)
        let first = store.channel.id
        let picker = store.beginFileSelection()!
        store.cancelFileSelection(UUID())
        let other = Channel(name: "Travel", draft: "Unrelated")
        store.state.channels.append(other)
        let changed = await store.attachFile(picker) {
            store.open(other.id)
            return try await Passage.read(file)
        }
        assert(!changed && store.channel.passage == nil && store.channel.draft == "Unrelated")
        store.open(first)
        let cancelled = store.beginFileSelection()!
        store.cancelFileSelection()
        let stale = await store.attachFile(cancelled) { fatalError("Read a cancelled import") }
        assert(!stale)
        store.issue = nil
        let dismissed = await store.attachFile(store.beginFileSelection()!) {
            throw CocoaError(.userCancelled)
        }
        assert(!dismissed && store.issue == nil && !store.readingFile)
        let oldOwner = store.state.owner
        let prior = store.beginFileSelection()!
        store.state.owner = UUID()
        let wrongOwner = await store.attachFile(prior) { fatalError("Read another account’s file") }
        assert(!wrongOwner)
        let midRead = await store.attachFile(store.beginFileSelection()!) {
            store.state.owner = oldOwner
            return exact
        }
        assert(!midRead && store.channel.passage == nil && !store.readingFile)
        let newest = store.beginFileSelection()!
        store.cancelFileSelection(cancelled)
        let accepted = await store.attachFile(newest) { try await Passage.read(file) }
        assert(accepted && store.channel.passage?.text.utf8.count == 32_768)
        assert(!store.readingFile && store.beginFileSelection() == nil)
        assert(Store(localFolder: root).channel.passage == exact)
        assert(!store.removeAttachment(exact, from: other.id))
        assert(store.removeAttachment(exact, from: first))
        assert(Store(localFolder: root).channel.passage == nil)
        print("File size boundary, cancellation, replacement and destination checks passed")
    }
}

extension WorkerChecks {
    static func checkContinuation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.model = "Fixture"
        store.accountStatus = .enabled("Test")
        store.channel.parallelReview = true
        store.channel.draft = "Outline"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let first = Responses.calls.removeValue(forKey: "Outline")!
        let partial = "Opening" + String(repeating: "a", count: 6100) + "Last line"
        first.deliver(partial)
        first.continuation.resume(throwing: Problem.interrupted)
        try await Responses.waitFor { store.channel.blocked != nil }
        let turn = store.channel.turns[0]
        let worker = turn.workers[0]
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id)
        assert(worker.canContinueAnswer)
        var denied = worker
        denied.retryable = false
        assert(!denied.canContinueAnswer)
        denied.phase = .paused
        assert(denied.canContinueAnswer)
        denied.recordTool(Date(), calculation: nil)
        assert(!denied.canContinueAnswer)
        store.channel.draft = "Separate"
        store.reviewContinuation(worker, at: route)
        let cancelled = store.pendingReview!
        assert(cancelled.continuing && !cancelled.retry && cancelled.hasLongAnswer)
        store.dismissReview()
        store.confirmReview(cancelled.id)
        let saved = Store(localFolder: root)
        assert(saved.pendingReview == nil && saved.channel.draft == "Separate")
        assert(saved.channel.reply(to: worker.id).isEmpty && saved.channel.workers[0] == worker)
        store.reviewContinuation(worker, at: route)
        let stale = store.pendingReview!
        store.channel.setReply("My correction", for: worker.id)
        store.confirmReview(stale.id)
        store.reviewContinuation(worker, at: route)
        assert(store.pendingReview == nil && Responses.calls.count == 1)
        assert(store.channel.reply(to: worker.id) == "My correction")
        store.channel.setReply("", for: worker.id)
        store.reviewContinuation(worker, at: route)
        let approved = store.pendingReview!
        let preview = approved.scoped(RequestChoices()).conversation
        store.confirmReview(approved.id)
        store.confirmReview(approved.id)
        try await Responses.waitFor { Responses.calls.count == 2 }
        let sent = Responses.calls[approved.message]!.input
        assert(sent == preview)
        let excerpt = sent.first { $0["role"] == "assistant" }!["content"]!
        assert(excerpt.count == 6000 && excerpt.hasSuffix("Last line") && !excerpt.contains("Opening"))
        assert(!sent.description.contains("Separate"))
        assert(store.channel.workers[1] == turn.workers[1])
        Responses.finish("Outline-review", "Independent")
        Responses.finish(approved.message, "Remaining points")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let restored = Store(localFolder: root)
        let completed = route.resolve(in: restored.channel)!
        assert(completed.answer == "Remaining points" && completed.previous == [partial])
        assert(completed.instructions == ["Outline", approved.message])
        assert(completed.latestCorrection == nil && completed.reusableInstructions == ["Outline"])
        assert(restored.preferenceReview(route) == nil)
        let answer = completed.savedAnswers.first!
        let parts = completed.earlierParts(before: answer)
        assert(parts == [partial] && answer.export() == "Remaining points")
        assert(answer.export(earlierParts: parts).hasPrefix(partial))
        assert(answer.export(earlierParts: parts).hasSuffix("Remaining points"))
        assert(!answer.export(earlierParts: parts).contains(approved.message))
        let revisit = Revisit(
            owner: nil, channel: route.channel, name: "Here", turn: restored.channel.turns[0])
        assert(revisit.text(for: completed) == "Outline")
        var copy = restored.channel
        copy.draft = ""
        assert(copy.editCopy(completed.id) && copy.draft == "Outline")
        var legacy = completed
        legacy.revisions?[0].continued = nil
        assert(legacy.earlierParts(before: answer).isEmpty && legacy.latestCorrection == approved.message)
        var chain = restored.channel
        chain.turns[0].workers[0].phase = .paused
        chain.setReply(approved.message, for: completed.id)
        _ = chain.revise(completed.id, continuing: true)!
        chain.turns[0].workers[0].phase = .finished
        chain.turns[0].workers[0].answer = "Conclusion"
        let joined = chain.workers[0]
        assert(joined.earlierParts(before: answer).isEmpty)
        assert(joined.earlierParts(before: joined.savedAnswers[0]) == [partial, "Remaining points"])
        chain.setReply(approved.message, for: completed.id)
        _ = chain.revise(completed.id)!
        chain.turns[0].workers[0].phase = .finished
        chain.turns[0].workers[0].answer = "Another answer"
        let manual = chain.workers[0]
        assert(manual.earlierParts(before: manual.savedAnswers[0]).isEmpty)
        assert(manual.reusableInstructions == ["Outline", approved.message])
        assert(manual.earlierParts(before: manual.savedAnswers[1]) == [partial, "Remaining points"])
        assert(restored.channel.draft == "Separate" && restored.channel.workers[1].answer == "Independent")
        assert(Responses.calls.isEmpty)
        print("Reviewed continuation sent the partial ending once and preserved both workers and the draft")
    }

    static func checkRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.model = "Fixture"
        store.accountStatus = .enabled("Test")
        store.channel.parallelReview = true
        store.channel.draft = "Priorities"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let first = Responses.calls.removeValue(forKey: "Priorities")!
        first.deliver("Incomplete text")
        try first.readClock(Date())
        first.continuation.resume(throwing: Problem.interrupted)
        Responses.finish("Priorities-review", "Keep")
        try await Responses.waitFor { store.channel.blocked != nil && store.channel.runningCount == 0 }
        let turn = store.channel.turns[0]
        let failed = turn.workers[0]
        assert(failed.canRetry)
        store.channel.draft = "Independent draft"
        store.channel.setReply("Not part of retry", for: failed.id)
        store.reviewRetry(failed, in: turn.id)
        let cancelled = store.pendingReview!
        assert(cancelled.retry && cancelled.message == "Priorities")
        store.dismissReview()
        store.confirmReview(cancelled.id)
        assert(Responses.calls.isEmpty && store.channel.blocked == failed)
        store.reviewRetry(failed, in: turn.id)
        let approved = store.pendingReview!
        store.confirmReview(approved.id)
        store.confirmReview(approved.id)
        try await Responses.waitFor { Responses.calls.count == 1 }
        let retry = store.channel.workers[0]
        assert(retry.id == failed.id && retry.generation != failed.generation)
        assert(retry.attempts?.first?.answer == "Incomplete text" && retry.attempts?.first?.reading != nil)
        assert(!store.channel.context(for: retry).description.contains("Incomplete text"))
        assert(store.channel.workers[1] == turn.workers[1])
        assert(
            store.channel.draft == "Independent draft"
                && store.channel.reply(to: retry.id) == "Not part of retry")
        Responses.finish("Priorities", "Recovered")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let reopened = Store(localFolder: root)
        assert(reopened.channel.workers[0].answer == "Recovered")
        assert(reopened.channel.workers[0].attempts == retry.attempts)
        assert(reopened.channel.workers[1].answer == "Keep")
        assert(!reopened.channel.workers[0].canRetry && Responses.calls.isEmpty)
        print("One-worker retry, prior output, receipt, sibling and draft preservation passed")
    }
}

extension WorkerChecks {
    static func checkCombinedAnswers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        let destination = store.channel.id
        var links = [ResultLink]()
        for index in 1...5 {
            var origin = Channel(name: "Private name \(index)", sharingGrant: UUID())
            let worker = Worker(
                title: "Private", instructions: ["Private instruction"], phase: .finished,
                answer: "Report \(index)" + (index == 1 ? String(repeating: ".", count: 6000) + "Hidden" : "")
            )
            origin.turns = [Turn(prompt: "Private request", workers: [worker])]
            store.state.channels.append(origin)
            let link = store.state.results(in: destination, matching: "Report \(index)")[0].link
            links.append(link)
            assert(store.selectAnswer(link, in: destination, adding: true) == (index <= 4))
            assert(!store.selectAnswer(link, in: destination, adding: true))
        }
        assert(!store.selectAnswer(links[0], in: UUID(), adding: false))
        let reopened = Store(localFolder: root)
        assert(reopened.channel.references == Array(links.prefix(4)))
        assert(reopened.selectAnswer(links[0], in: destination, adding: false))
        assert(reopened.channel.references == Array(links[1...3]))
        assert(reopened.selectAnswer(links[1], in: destination, adding: false))
        assert(reopened.selectAnswer(links[2], in: destination, adding: false))
        assert(reopened.channel.reference == links[3] && reopened.channel.additionalReferences == nil)

        store.accountStatus = .enabled("Fictional")
        store.model = "Fixture"
        store.channel.parallelReview = true
        store.channel.draft = "Compare"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let snapshot = store.channel
        assert(snapshot.references.isEmpty && snapshot.workers.count == 2)
        for worker in snapshot.workers {
            let messages = try store.state.input(for: worker, in: snapshot)
            let records = messages.suffix(4).compactMap { $0["content"] }
            for (offset, record) in records.enumerated() {
                assert(record.contains("answer \(offset + 1)") && record.contains("Report \(offset + 1)"))
            }
            assert(records[0].contains("(excerpt)") && !messages.description.contains("Hidden"))
            assert(!messages.description.contains("Private"))
        }
        let keys = Array(Responses.calls.keys)
        store.channel.draft = "Hold"
        assert(store.selectAnswer(links[0], in: destination, adding: true))
        assert(store.selectAnswer(links[2], in: destination, adding: true))
        store.open(links[2].channel)
        store.setSharing(false)
        assert(store.state.channels[0].workers.allSatisfy { $0.phase == .stopped })
        for key in keys { Responses.finish(key, "Late result") }
        store.setSharing(true)
        store.open(destination)
        store.submit()
        assert(store.channel.draft == "Hold" && store.channel.references.count == 2)
        assert(store.channel.turns.count == 1 && store.channel.workers.allSatisfy { $0.answer.isEmpty })
        do {
            try store.state.checkContext(for: snapshot.workers[0], from: snapshot)
            fatalError("Reused withdrawn third answer")
        } catch is Problem {}
        assert(store.selectAnswer(links[2], in: destination, adding: false))
        assert(store.channel.references == [links[0]])
        var malformed = store.state
        malformed.channels[0].additionalReferences = [links[0]]
        do {
            try malformed.restore()
            fatalError("Duplicate answers restored")
        } catch is CocoaError {}
        print(
            "Multi-answer consent, ordering, isolation, truncation, relaunch and concurrent withdrawal passed"
        )
    }
}

extension WorkerChecks {
    static func checkComparisonRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.model = "Fixture"
        store.accountStatus = .enabled("Fictional")
        var links = [ResultLink]()
        for index in 1...2 {
            var origin = Channel(name: "Private \(index)", sharingGrant: UUID())
            let answer = Worker(
                title: "Source", instructions: ["Hidden"], phase: .finished,
                answer: "Version \(index)")
            let turn = Turn(prompt: "Hidden", workers: [answer])
            origin.turns = [turn]
            store.state.channels.append(origin)
            links.append(ResultSummary(origin: origin, turn: turn, worker: answer, local: false).link)
        }
        var paused = Worker(title: "Compare", instructions: ["Compare"], phase: .paused, answer: "Partial")
        paused.references = links
        let turn = Turn(prompt: "Compare", workers: [paused])
        store.channel.turns = [turn]
        store.channel.draft = "Other question"
        let selected = Set(links.map(\.id))
        for invalid in [Set<UUID>(), [links[0].id], selected.union([UUID()])] {
            store.reviewRetry(paused, in: turn.id)
            let review = store.pendingReview!
            assert(review.excerpts.map(\.link) == links && !review.accepts(invalid))
            store.confirmReview(review.id, selected: invalid)
            assert(store.channel.workers.first == paused && Responses.calls.isEmpty)
        }
        store.reviewRetry(paused, in: turn.id)
        let stale = store.pendingReview!
        store.state.channels[2].turns[0].workers[0].answer = "Unexpected edit"
        store.confirmReview(stale.id, selected: selected)
        assert(store.channel.workers.first == paused && Responses.calls.isEmpty)
        store.state.channels[2].turns[0].workers[0].answer = "Version 2"
        store.reviewRetry(paused, in: turn.id)
        let revoked = store.pendingReview!
        let granted = store.state.channels[2]
        store.state.channels[2].sharingGrant = UUID()
        store.confirmReview(revoked.id, selected: selected)
        store.reviewRetry(paused, in: turn.id)
        assert(store.pendingReview == nil && store.channel.workers.first == paused && Responses.calls.isEmpty)
        store.state.channels[2] = granted
        store.reviewRetry(paused, in: turn.id)
        let accepted = store.pendingReview!
        store.confirmReview(accepted.id, selected: selected)
        store.confirmReview(accepted.id, selected: selected)
        try await Responses.waitFor { Responses.calls.count == 1 }
        let retry = store.channel.workers[0]
        assert(retry.generation != paused.generation && retry.attempts?.first?.answer == "Partial")
        let input = try store.state.input(for: retry, in: store.channel)
        assert(input.count == 3 && input[1]["content"]!.hasSuffix("Version 1"))
        assert(input[2]["content"]!.hasSuffix("Version 2") && !input.description.contains("Private"))
        Responses.finish(Responses.calls.keys.first!, "Combined")
        try await Responses.waitFor { store.channel.workers.first?.phase == .finished }
        assert(store.channel.draft == "Other question" && store.channel.workers[0].answer == "Combined")
        let restored = Store(localFolder: root)
        assert(restored.pendingReview == nil && restored.channel.workers[0].references == links)
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: paused.id)
        func correction(_ text: String) -> ReplyReview {
            store.channel.setReply(text, for: paused.id)
            store.submitReply(route, generation: store.channel.workers[0].generation)
            return store.pendingReview!
        }
        let initial = correction("Revisit the second estimate")
        assert(initial.accepts([]) && initial.accepts([links[1].id]) && !initial.accepts([UUID()]))
        store.dismissReview()
        store.confirmReview(initial.id, selected: selected)
        assert(Responses.calls.isEmpty)
        let staleReply = correction("Revisit the second estimate")
        store.state.channels[2].sharingGrant = nil
        store.confirmReview(staleReply.id, selected: [links[1].id])
        assert(Responses.calls.isEmpty && store.channel.reply(to: paused.id) == staleReply.message)
        store.state.channels[2] = granted
        store.state.channels[1].sharingGrant = nil
        let secondOnly = correction("Revisit the second estimate")
        assert(secondOnly.excerpts.map(\.link) == [links[1]])
        assert(!secondOnly.accepts([links[0].id]))
        assert(secondOnly.isComparisonReply && secondOnly.comparisonAnswer == "Combined")
        assert(!secondOnly.scoped(.init()).conversation.description.contains("Combined"))
        store.confirmReview(secondOnly.id, selected: [links[1].id])
        try await Responses.waitFor { Responses.calls.count == 1 }
        let key = Responses.calls.keys.first!
        let sent = Responses.calls[key]!.input
        assert(key.hasPrefix("Quoted earlier answer 2") && key.hasSuffix("Version 2"))
        assert(!sent.description.contains("Version 1") && !sent.description.contains("Private"))
        assert(!sent.description.contains("Combined") && sent.description.contains(secondOnly.message))
        let saved = Store(localFolder: root)
        let replay = try saved.state.input(for: saved.channel.workers[0], in: saved.channel)
        assert(!replay.description.contains("Version 2") && saved.pendingReview == nil)
        // The correction streamed some text, then lost its connection. Its
        // selected quote and the prior comparison need separate fresh consent.
        let pending = Responses.calls.removeValue(forKey: key)!
        pending.deliver("Unfinished correction")
        pending.continuation.resume(throwing: Problem.interrupted)
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let resumed = Store(localFolder: root)
        resumed.model = "Fixture"
        resumed.accountStatus = .enabled("Fictional")
        let failed = route.resolve(in: resumed.channel)!
        assert(failed.canRetry && failed.answer == "Unfinished correction")
        resumed.channel.setReply("A different correction", for: failed.id)
        func retryCorrection() -> ReplyReview {
            resumed.reviewRetry(failed, in: turn.id)
            return resumed.pendingReview!
        }
        let review = retryCorrection()
        assert(review.isComparisonReply && review.comparisonAnswer == "Combined")
        assert(review.accepts([]) && review.accepts([links[1].id]) && !review.accepts([links[0].id]))
        assert(review.excerpts.map(\.link) == [links[1]])
        assert(review.scoped(.init()).conversation.compactMap { $0["content"] } == failed.instructions)
        let including = RequestChoices(includeComparisonAnswer: true)
        assert(
            review.scoped(including).conversation.compactMap { $0["content"] } == [
                "Compare", "Combined", secondOnly.message,
            ])
        resumed.dismissReview()
        resumed.confirmReview(review.id, selected: [links[1].id])
        assert(Responses.calls.isEmpty)
        let withdrawn = retryCorrection()
        resumed.state.channels[2].sharingGrant = nil
        resumed.confirmReview(withdrawn.id, selected: [links[1].id])
        assert(Responses.calls.isEmpty && route.resolve(in: resumed.channel) == failed)
        let withoutSources = retryCorrection()
        assert(withoutSources.excerpts.isEmpty && withoutSources.accepts([]))
        resumed.state.channels[2] = granted
        resumed.confirmReview(withoutSources.id, selected: [links[1].id])
        assert(Responses.calls.isEmpty)
        let reviewed = retryCorrection()
        resumed.confirmReview(reviewed.id, selected: [links[1].id])
        resumed.confirmReview(reviewed.id, selected: [links[1].id])
        try await Responses.waitFor { Responses.calls[key] != nil }
        let repeated = Responses.calls[key]!.input.compactMap { $0["content"] }
        assert(repeated == failed.instructions + [key])
        assert(resumed.channel.reply(to: failed.id) == "A different correction")
        assert(resumed.channel.draft == "Other question")
        Responses.finish(key, "Revised")
        try await Responses.waitFor { resumed.channel.runningCount == 0 }
        let after = Store(localFolder: root)
        let recovered = route.resolve(in: after.channel)!
        assert(recovered.previous.last == "Combined" && recovered.answer == "Revised")
        assert(recovered.attempts?.last?.answer == "Unfinished correction")
        assert(recovered.references == links && after.pendingReview == nil)
        print(
            "Interrupted comparison replies require fresh selection after relaunch and retain local history")
        resumed.channel.setReply("Shorten it", for: failed.id)
        resumed.submitReply(route, generation: recovered.generation)
        let unquoted = resumed.pendingReview!
        assert(unquoted.comparisonAnswer == "Revised")
        resumed.confirmReview(unquoted.id, choices: including)
        try await Responses.waitFor { Responses.calls.count == 1 }
        assert(Responses.calls["Shorten it"]?.input.description.contains("Version 2") == false)
        assert(Responses.calls["Shorten it"]?.input.description.contains("Revised") == true)
        let disconnected = Responses.calls.removeValue(forKey: "Shorten it")!
        disconnected.continuation.resume(throwing: Problem.interrupted)
        try await Responses.waitFor { resumed.channel.runningCount == 0 }
        resumed.state.channels[2].sharingGrant = nil
        let latest = route.resolve(in: resumed.channel)!
        resumed.reviewRetry(latest, in: turn.id)
        let responseOnly = resumed.pendingReview!
        assert(responseOnly.excerpts.isEmpty && responseOnly.comparisonAnswer == "Revised")
        assert(!responseOnly.scoped(.init()).conversation.description.contains("Revised"))
        resumed.confirmReview(responseOnly.id, choices: including)
        try await Responses.waitFor { Responses.calls["Shorten it"] != nil }
        let request = Responses.calls["Shorten it"]!
        assert(request.input == responseOnly.scoped(including).conversation)
        assert(
            request.input.compactMap { $0["content"] } == [
                "Compare", secondOnly.message, "Revised", "Shorten it",
            ])
        Responses.finish("Shorten it", "Short")
        try await Responses.waitFor { resumed.channel.runningCount == 0 }
        assert(resumed.channel.draft == "Other question")
        print("Correction excerpts require fresh consent, preserve numbering and expire after one send")
        print(
            "Comparison retry requires exact, current, individually reselected excerpts and a single confirmation"
        )
    }
}

extension WorkerChecks {
    static func checkAssignmentStop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.model = "Fixture"
        store.accountStatus = .enabled("Fictional")
        let channelID = store.channel.id
        for prompt in ["First", "Second"] {
            store.channel.draft = prompt
            store.channel.parallelReview = true
            store.submit()
        }
        try await Responses.waitFor { Responses.calls.count == 4 }
        let first = store.channel.turns[0]
        let second = store.channel.turns[1]
        let original = AssignmentStop(channel: channelID, turn: first)!
        let independent = AssignmentStop(channel: channelID, turn: second)!
        assert(original.remaining(in: Channel(name: "Elsewhere")) == nil)
        assert(original.names == first.workers.map(\.title))
        store.channel.draft = "Keep my question"
        let primary = first.workers[0]
        let route = WorkerRoute(channel: channelID, turn: first.id, worker: primary.id)
        store.channel.setReply("Revision", for: primary.id)
        store.submitReply(route, generation: primary.generation)
        try await Responses.waitFor { Responses.calls["Revision"] != nil }
        store.stop(original)
        assert(store.issue != nil && store.channel.runningCount == 4)
        store.issue = nil
        Responses.finish("First", "Replaced")
        let revised = AssignmentStop(channel: channelID, turn: store.channel.turns[0])!
        store.channel.setReply("A follow-up", for: primary.id)
        Responses.calls["Revision"]!.deliver("Half")
        Responses.calls["First-review"]!.deliver("Also half")
        store.stop(revised)
        assert(store.channel.runningCount == 2)
        assert(store.channel.turns[0].workers.allSatisfy { $0.phase == .stopped })
        assert(store.channel.turns[0].workers.map(\.answer) == ["Half", "Also half"])
        Responses.finish("Revision", "Late")
        Responses.finish("First-review", "Late")
        Responses.finish("Second", "Already done")
        try await Responses.waitFor { store.channel.turns[1].workers[0].phase == .finished }
        assert(AssignmentStop(channel: channelID, turn: store.channel.turns[1]) == nil)
        store.stop(independent)
        Responses.finish("Second-review", "Late")
        assert(store.channel.runningCount == 0)
        let restored = Store(localFolder: root)
        assert(restored.channel.turns[1].workers.map(\.phase) == [.finished, .stopped])
        assert(restored.channel.turns[1].workers.map(\.answer) == ["Already done", ""])
        assert(restored.channel.turns[0].workers.map(\.answer) == ["Half", "Also half"])
        assert(
            restored.channel.draft == "Keep my question"
                && restored.channel.reply(to: primary.id) == "A follow-up")
        assert(Responses.calls.isEmpty)
        print(
            "Scoped assignment stop, changed generation, completed sibling, late events and draft recovery passed"
        )
    }
}

extension WorkerChecks {
    static func checkResultAlerts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.model = "Fixture"
        store.accountStatus = .enabled("Fixture")
        let original = store.channel.id
        let other = Channel(name: "Other")
        store.state.channels.append(other)
        var delivered = [ResultAlert.Notice]()
        store.postResult = { delivered.append($0) }
        func start(_ name: String, parallel: Bool = false) async throws -> ResultAlert {
            store.open(original)
            store.channel.draft = name
            store.channel.parallelReview = parallel
            store.submit()
            try await Responses.waitFor { Responses.calls.count == (parallel ? 2 : 1) }
            return ResultAlert(channel: store.channel, turn: store.channel.turns.last!)!
        }
        let result = try await start("Secret prompt", parallel: true)
        await store.enableResultAlert(result) { false }
        assert(store.issue != nil && store.resultAlerts.isEmpty)
        store.issue = nil
        await store.enableResultAlert(result) { true }
        assert(store.resultAlerts[result.id] == result)
        store.open(other.id)
        Responses.finish("Secret prompt", "Sensitive output")
        try await Responses.waitFor { store.state.channels[0].runningCount == 1 }
        assert(result.outcome(in: store.state) == .waiting && delivered.isEmpty)
        Responses.finish("Secret prompt-review", "Other output")
        try await Responses.waitFor { delivered.count == 1 }
        let notice = delivered[0]
        assert(
            !notice.needsReview && !notice.message.contains("Secret") && !notice.message.contains("output"))
        assert(ResultAlert.Notice.target(notice.identifier) == result.id)
        assert(
            ResultAlert.Notice.target(result.id.uuidString) == nil
                && UUID(uuidString: notice.identifier) == nil)
        assert(store.state.reminderDestination(notice.turn) == .request(channel: original))
        assert(store.resultAlerts.isEmpty)
        let firstTap = ReminderTap(identifier: notice.identifier, attempt: notice.attempt.uuidString)!
        let home = store.state.channels[0]
        let route = home.resultThread(for: firstTap)!
        assert(route.worker == home.turns[0].workers[0].id)
        assert(other.resultThread(for: firstTap) == nil)
        assert(home.resultThread(for: ReminderTap(identifier: notice.identifier)!) == nil)
        var revised = home
        revised.setReply("New direction", for: route.worker)
        assert(revised.revise(route.worker) != nil)
        revised.turns[0].workers[0].phase = .finished
        assert(revised.resultThread(for: firstTap) == nil)
        let stayed = try await start("Stay")
        await store.enableResultAlert(stayed) { true }
        Responses.finish("Stay", "Here")
        try await Responses.waitFor { store.resultAlerts.isEmpty }
        assert(delivered.count == 1)
        let changed = try await start("Authorization race")
        await store.enableResultAlert(changed) {
            store.stop(store.channel.workers.last!)
            return true
        }
        Responses.finish("Authorization race", "Late")
        assert(store.resultAlerts.isEmpty)
        let muted = try await start("Mute")
        await store.enableResultAlert(muted) { true }
        store.muteResults(true)
        assert(store.resultAlerts.isEmpty && !muted.canEnable(in: store.state))
        store.muteResults(false)
        store.open(other.id)
        Responses.finish("Mute", "No alert")
        try await Responses.waitFor { store.state.channels[0].runningCount == 0 }
        assert(delivered.count == 1)
        let blocked = try await start("Unavailable", parallel: true)
        await store.enableResultAlert(blocked) { true }
        store.open(other.id)
        store.channel.draft = "Keep this"
        Responses.finish("Unavailable", "Completed")
        Responses.calls.removeValue(forKey: "Unavailable-review")!.continuation.resume(
            throwing: Problem.interrupted)
        try await Responses.waitFor { delivered.count == 2 }
        assert(delivered[1].needsReview && delivered[1].turn == blocked.id)
        let tap = ReminderTap(identifier: delivered[1].identifier, attempt: delivered[1].attempt.uuidString)!
        assert(store.save())
        let reopened = Store(localFolder: folder)
        assert(reopened.state.reminderDestination(tap.id) == .request(channel: original))
        reopened.open(original)
        let target = reopened.channel.resultThread(for: tap)!
        assert(target.worker == reopened.channel.turns.last!.workers[1].id)
        assert(
            reopened.channel.resultThread(
                for: ReminderTap(identifier: notice.identifier, attempt: delivered[1].attempt.uuidString)!)
                == nil)
        reopened.readThread(target)
        let decision = target.resolve(in: reopened.channel)!
        assert(decision.phase == .blocked && reopened.channel.blocked?.id == decision.id)
        assert(reopened.channel.changes.contains { $0.route.turn == tap.id && $0.id != decision.id })
        assert(reopened.state.channels[1].draft == "Keep this")
        reopened.resolve(decision, in: tap.id)
        assert(reopened.channel.resultThread(for: tap) == nil)
        assert(reopened.state.reminderDestination(tap.id) == .request(channel: original))
        print("Result taps prioritize the blocked worker and preserve sibling replies, decisions and drafts")
        var quiet = try await start("Finish quietly", parallel: true)
        quiet.timing = .needsAttention
        await store.enableResultAlert(quiet) { true }
        store.open(other.id)
        Responses.finish("Finish quietly", "Done")
        try await Responses.waitFor { store.state.channels[0].runningCount == 1 }
        assert(store.resultAlerts[quiet.id] == quiet)
        Responses.finish("Finish quietly-review", "Checked")
        try await Responses.waitFor { store.resultAlerts.isEmpty }
        assert(delivered.count == 2)

        let completion = try await start("Decision", parallel: true)
        var early = completion
        early.timing = .needsAttention
        await store.enableResultAlert(early) { true }
        store.open(other.id)
        Responses.calls.removeValue(forKey: "Decision-review")!.continuation.resume(
            throwing: Problem.interrupted)
        try await Responses.waitFor { store.state.channels[0].runningCount == 1 }
        assert(completion.outcome(in: store.state) == .waiting)
        assert(store.resultAlerts.isEmpty && delivered.count == 3)
        let decisionNotice = delivered[2]
        assert(decisionNotice.needsReview && decisionNotice.turn == early.id)
        let decisionTap = ReminderTap(
            identifier: decisionNotice.identifier, attempt: decisionNotice.attempt.uuidString)!
        let origin = store.state.channels[0]
        let thread = origin.resultThread(for: decisionTap)!
        assert(thread.worker == origin.turns.last!.workers[1].id)
        assert(store.channel.draft == "Keep this")
        var alternate = store.state
        alternate.channels[0].turns[alternate.channels[0].turns.count - 1].workers[1].phase = .partial
        assert(early.outcome(in: alternate) == .deliver(decisionNotice))
        alternate.selected = original
        assert(early.outcome(in: alternate) == .quiet)
        alternate.selected = other.id
        alternate.channels[0].archived = true
        assert(early.outcome(in: alternate) == .quiet)
        Responses.finish("Decision", "Sibling finished")
        try await Responses.waitFor { store.state.channels[0].runningCount == 0 }
        assert(delivered.count == 3)
        print("Attention-only alerts open the first blocker mid-assignment and skip successful completions")
        let paused = try await start("Pause")
        await store.enableResultAlert(paused) { true }
        store.open(other.id)
        assert(store.interrupt() && store.resultAlerts.isEmpty)
        Responses.finish("Pause", "Late")
        let restored = Store(localFolder: folder)
        assert(restored.resultAlerts.isEmpty && delivered.count == 3)
        assert(restored.state.channels[0].workers.last?.phase == .paused)
        for (prompt, timing) in [
            ("Network pause completion alert", ResultAlert.Timing.completion),
            ("Network pause attention alert", .needsAttention),
        ] {
            var alert = try await start(prompt, parallel: true)
            alert.timing = timing
            await store.enableResultAlert(alert) { true }
            store.open(other.id)
            let priorNotices = delivered.count
            Responses.calls.removeValue(forKey: prompt)!.continuation.resume(
                throwing: Problem.StreamInterruption.lost.problem)
            try await Responses.waitFor {
                store.state.channels[0].turns.last?.workers.first?.phase == .paused
            }
            if timing == .completion {
                assert(store.resultAlerts[alert.id] == alert && delivered.count == priorNotices)
            } else {
                assert(store.resultAlerts[alert.id] == nil && delivered.count == priorNotices + 1)
            }
            Responses.finish(prompt + "-review", "Sibling finished")
            try await Responses.waitFor {
                store.state.channels[0].runningCount == 0 && delivered.count == priorNotices + 1
            }
            assert(store.resultAlerts[alert.id] == nil)
            let notice = delivered.last!
            let saved = Store(localFolder: folder).state.channels[0]
            let pausedWorker = saved.turns.last!.workers[0]
            assert(
                pausedWorker.phase == .paused && notice.needsReview
                    && notice.attempt == pausedWorker.generation)
            let tap = ReminderTap(identifier: notice.identifier, attempt: notice.attempt.uuidString)!
            assert(saved.resultThread(for: tap)?.worker == pausedWorker.id)
            var cancelled = store.state
            cancelled.channels[0].turns[cancelled.channels[0].turns.count - 1].workers[0].networkPaused = nil
            assert(alert.outcome(in: cancelled) == .quiet)
        }
        print(
            "Network pauses preserve grouped completion and attention alerts and reopen the exact paused attempt"
        )
        print(
            "Opt-in result alerts, grouped completion, stale permission, muting, blocking and interruption passed"
        )
    }
}

extension WorkerChecks {
    static func checkReviewedContext() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        let prior = Worker(
            title: "Prior", instructions: ["Earlier question"], phase: .finished,
            answer: "Approved history")
        let concurrent = Worker(title: "Another", instructions: ["Separate request"])
        let target = Worker(
            title: "File", instructions: ["Inspect"],
            passage: try Passage(name: "Report", bytes: Data("File text".utf8)), answer: "Opening lines")
        let turn = Turn(prompt: "Inspect", workers: [target])
        store.channel.turns = [
            Turn(prompt: "Earlier question", workers: [prior]),
            Turn(prompt: "Separate request", workers: [concurrent]), turn,
        ]
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: target.id)
        let shared = BriefItem(kind: .fact, text: "Approved background", shared: true)
        store.channel.savedItems = [shared]
        store.channel.setPreference("Short", from: nil)
        store.channel.setReply("Narrow scope", for: target.id)
        func review() -> ReplyReview {
            store.submitReply(route, generation: target.generation)
            return store.pendingReview!
        }
        let first = review()
        store.channel.turns[0].omitFromContext = true
        store.confirmReview(first.id)
        assert(store.pendingReview == nil && Responses.calls.isEmpty)
        store.channel.turns[0].omitFromContext = nil
        let second = review()
        store.channel.savedItems = nil
        store.confirmReview(second.id)
        assert(Responses.calls.isEmpty && store.channel.reply(to: target.id) == "Narrow scope")
        store.channel.savedItems = [shared]
        let third = review()
        store.channel.setPreference("", from: nil)
        store.confirmReview(third.id)
        assert(Responses.calls.isEmpty && route.resolve(in: store.channel) == target)
        let accepted = review()
        assert(
            accepted.conversation.compactMap { $0["content"] } == [
                "Earlier question", "Approved history", "Inspect", "Opening lines", "Narrow scope",
            ])
        store.channel.turns[1].workers[0].phase = .finished
        store.channel.turns[1].workers[0].answer = "Late sibling answer"
        store.channel.turns[2].workers[0].answer += " and late output"
        store.channel.savedItems?.append(BriefItem(kind: .fact, text: "New background", shared: true))
        store.channel.setPreference("New preference", from: nil)
        store.confirmReview(accepted.id)
        try await Responses.waitFor { Responses.calls.count == 1 }
        let key = Responses.calls.keys.first!
        let sent = Responses.calls[key]!
        assert(sent.preference.isEmpty)
        let body = sent.input.compactMap { $0["content"] }.joined(separator: "|")
        assert(body.contains("Approved background") && body.contains("Approved history"))
        assert(body.contains("Opening lines") && body.contains("File text"))
        assert(
            !body.contains("Late sibling") && !body.contains("late output")
                && !body.contains("New background"))
        assert(route.resolve(in: store.channel)?.previous.last == "Opening lines and late output")
        Responses.finish(key, "Reviewed")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        var interrupted = route.resolve(in: store.channel)!
        interrupted.phase = .paused
        store.channel.turns[2].workers[0] = interrupted
        store.reviewRetry(interrupted, in: turn.id)
        let retry = store.pendingReview!
        store.channel.turns[0].workers[0].answer = "Changed without a new generation"
        store.confirmReview(retry.id)
        assert(Responses.calls.isEmpty && route.resolve(in: store.channel) == interrupted)
        store.reviewRetry(interrupted, in: turn.id)
        let limited = store.pendingReview!
        let choices = RequestChoices(omitHistory: true, omitPreference: true, excluded: [shared.id])
        let preview = limited.scoped(choices)
        assert(preview.id == limited.id && preview.snapshot.sharedBrief.count == 1)
        assert(
            preview.conversation.compactMap { $0["content"] } == [
                "Inspect", "Opening lines", "Narrow scope",
            ])
        store.confirmReview(limited.id, choices: choices)
        try await Responses.waitFor { Responses.calls.count == 1 }
        let retryKey = Responses.calls.keys.first!
        let request = Responses.calls[retryKey]!
        let payload = request.input.compactMap { $0["content"] }.joined(separator: "|")
        assert(
            request.preference.isEmpty && payload.contains("New background") && payload.contains("File text"))
        assert(
            !payload.contains("Approved background") && !payload.contains("Changed without")
                && !payload.contains("Reviewed") && !payload.contains("late output"))
        assert(store.channel.preference == "New preference" && store.channel.sharedBrief.count == 2)
        assert(
            store.channel.usesRecentMessages
                && store.channel.turns[1].workers[0].answer == "Late sibling answer")
        Responses.finish(retryKey, "Recovered")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        print(
            "Reply and retry freeze previewed context, preserve late output locally and reject withdrawn history"
        )
    }
}

extension WorkerChecks {
    static func checkDraftReview() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        let prior = Worker(
            title: "Earlier", instructions: ["Question"], phase: .finished, answer: "Old history")
        let other = Worker(title: "Another", instructions: ["Another"])
        store.channel.turns = [
            Turn(prompt: "Question", workers: [prior]), Turn(prompt: "Another", workers: [other]),
        ]
        let role = BriefItem(kind: .remit, text: "Check assumptions", shared: true)
        let decision = BriefItem(kind: .decision, text: "Exclude this", shared: true)
        store.channel.savedItems = [role, decision, BriefItem(kind: .fact, text: "Private")]
        store.channel.setPreference("Use bullets")
        store.channel.draft = "Plan"
        store.channel.parallelReview = true
        store.channel.passage = try Passage(name: "File", bytes: Data("Only this file".utf8))
        func review() -> DraftReview {
            store.reviewDraft()
            return store.draftReview!
        }
        let cancelled = review()
        store.dismissDraftReview()
        store.confirmDraft(cancelled.id, choices: .init())
        assert(store.channel.turns.count == 2 && store.channel.draft == "Plan")
        let changed = review()
        store.channel.passage = nil
        store.confirmDraft(changed.id, choices: .init())
        assert(store.draftReview == nil && Responses.calls.isEmpty)
        store.channel.passage = changed.snapshot.passage
        let switched = review()
        store.model = "Different"
        store.confirmDraft(switched.id, choices: .init())
        assert(Responses.calls.isEmpty && store.channel.draft == "Plan")
        store.model = "Fixture"
        let withdrawn = review()
        store.channel.savedItems?.removeFirst()
        store.confirmDraft(withdrawn.id, choices: .init())
        assert(Responses.calls.isEmpty && store.channel.draft == "Plan")
        store.channel.savedItems = withdrawn.snapshot.savedItems
        let accepted = review()
        assert(accepted.history == [prior] && accepted.snapshot.sharedBrief == [role, decision])
        store.channel.turns[1].workers[0].phase = .finished
        store.channel.turns[1].workers[0].answer = "Late text"
        let choices = RequestChoices(omitHistory: true, omitPreference: true, excluded: [decision.id])
        store.confirmDraft(accepted.id, choices: choices)
        store.confirmDraft(accepted.id, choices: .init())
        try await Responses.waitFor { Responses.calls.count == 2 }
        for key in Array(Responses.calls.keys) {
            let request = Responses.calls[key]!
            let sent = request.input.compactMap { $0["content"] }.joined(separator: "|")
            assert(
                sent.contains("Check assumptions") && sent.contains("Only this file") && sent.contains("Plan")
            )
            assert(!sent.contains("Exclude this") && !sent.contains("Private") && request.preference.isEmpty)
            assert(!sent.contains("Old history") && !sent.contains("Late text"))
            Responses.finish(key, "Reviewed")
        }
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(store.channel.turns.count == 3 && store.channel.emptyComposer)
        assert(store.channel.sharedBrief == [role, decision] && store.channel.preference == "Use bullets")
        store.channel.draft = "Next question"
        let normal = review()
        assert(normal.history.contains(prior))
        store.interrupt()
        store.confirmDraft(normal.id, choices: .init())
        assert(store.draftReview == nil && Responses.calls.isEmpty)
        store.submit()
        try await Responses.waitFor { Responses.calls["Next question"] != nil }
        let ordinary = Responses.calls["Next question"]!
        assert(ordinary.preference == "Use bullets" && ordinary.input.description.contains("Old history"))
        assert(ordinary.input.description.contains("Exclude this"))
        Responses.finish("Next question", "Done")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        print(
            "One-send context controls cover both requests and preserve future defaults, cancellation and stale edits"
        )
    }
}

extension WorkerChecks {
    private static func checkEligibilityRecovery() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fictional")
        store.model = "Old"
        let origin = store.channel.id
        store.channel.draft = "Original"
        store.submit()
        try await Responses.waitFor { Responses.calls["Original"] != nil }
        assert(store.createChannel(named: "Elsewhere"))
        store.channel.draft = "Leave here"
        Responses.calls.removeValue(forKey: "Original")!.continuation.resume(
            throwing: AccessFailure.ineligible.problem)
        try await Responses.waitFor { store.suspended }
        assert(store.state.requestPause == .ineligible && store.model.isEmpty)
        assert(store.state.channels[0].blocked?.canRetry == false)
        store.submit()
        assert(store.channel.draft == "Leave here" && Responses.calls.isEmpty)
        let saved = Store(localFolder: folder)
        await saved.loadAccount(afterSignIn: true) { _ in
            fatalError("Sign-in retried an ineligible workspace")
        }
        assert(saved.label == "Fictional" && saved.state.requestPause == .ineligible)
        saved.resumePlan { _ in throw AccessFailure.ineligible.problem }
        try await Responses.waitFor { !saved.loading }
        assert(saved.state.requestPause == .ineligible && !saved.canRequest)
        saved.resumePlan { _ in [] }
        try await Responses.waitFor { !saved.loading }
        assert(saved.state.requestPause == .ineligible && saved.channel.draft == "Leave here")
        let model = Model(slug: "Available", displayName: "Available", visibility: "list")
        saved.resumePlan { _ in [model] }
        try await Responses.waitFor { !saved.loading }
        assert(saved.canRequest && saved.model == model.slug && saved.state.requestPause == nil)
        saved.open(origin)
        assert(saved.channel.blocked?.canRetry == false && Responses.calls.isEmpty)
        saved.state.planPause = .limit
        saved.state.planEligibilityDenied = true
        saved.resumePlan { _ in [model] }
        try await Responses.waitFor { !saved.loading }
        let limited = Store(localFolder: folder)
        assert(limited.state.requestPause == .limit && limited.state.planEligibilityDenied == nil)
        print(
            "Workspace eligibility pauses survive relaunch without repeating consent or clearing usage limits"
        )
    }

    static func checkAdmissionRecovery() async throws {
        try await checkEligibilityRecovery()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fictional")
        store.model = "Old"
        store.channel.draft = "Review"
        store.submit()
        try await Responses.waitFor { Responses.calls["Review"] != nil }
        store.channel.draft = "Unsent"
        Responses.calls.removeValue(forKey: "Review")!.continuation.resume(
            throwing: AccessFailure.identity.problem)
        try await Responses.waitFor { store.channel.blocked != nil }
        assert(store.state.planPause == .access && store.model.isEmpty && store.label == "Fictional")
        assert(!store.canRequest && store.channel.blocked?.canRetry == true)
        let reopened = Store(localFolder: folder)
        await reopened.loadAccount()
        assert(reopened.state.planPause == .access && reopened.label == "Fictional" && !reopened.loading)
        reopened.submit()
        assert(reopened.channel.draft == "Unsent" && Responses.calls.isEmpty)
        reopened.resumePlan { _ in throw AccessFailure.unavailable.problem }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.state.planPause == .access && !reopened.canRequest)
        reopened.resumePlan { _ in [] }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.state.planPause == .access && !reopened.canRequest)
        reopened.resumePlan { _ in [Model(slug: "Current", displayName: "Current", visibility: "list")] }
        reopened.resumePlan { _ in fatalError("Duplicate check") }
        try await Responses.waitFor { !reopened.loading }
        assert(reopened.model == "Current" && reopened.canRequest && reopened.state.planPause == nil)
        assert(
            reopened.channel.draft == "Unsent" && reopened.channel.turns.count == 1 && Responses.calls.isEmpty
        )
        let after = Store(localFolder: folder)
        assert(after.state.planPause == nil && after.channel.blocked == store.channel.blocked)
        after.state.planPause = .access
        assert(after.save())
        await after.loadAccount(afterSignIn: true) { _ in throw AccessFailure.identity.problem }
        try await Responses.waitFor { !after.loading }
        assert(after.state.planPause == .access && after.model.isEmpty && !after.canRequest)
        await after.loadAccount(afterSignIn: true) { _ in
            [Model(slug: "Fresh", displayName: "New catalog", visibility: "list")]
        }
        try await Responses.waitFor { !after.loading }
        assert(after.canRequest && after.model == "Fresh" && after.state.planPause == nil)
        let verified = Store(localFolder: folder)
        assert(verified.state.planPause == nil && verified.channel.draft == "Unsent")
        assert(verified.channel.blocked == store.channel.blocked && Responses.calls.isEmpty)
        verified.state.planPause = .access
        await verified.account.declinePlan()
        await verified.loadAccount(afterSignIn: true) { _ in fatalError("Identity-only catalog request") }
        assert(verified.state.planPause == .access && !verified.canRequest)
        print("Fresh sign-in rechecks paused access only with plan consent and never replays the task")
        print(
            "Unconfirmed ChatGPT access keeps the account and requires an explicit catalog check without resending"
        )
    }

    static func checkAccessRecovery() async throws {
        for failure in [Problem.login, Problem.planOff, AccessFailure.unsupported.problem] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let owner = UUID()
            let store = Store(localFolder: root)
            store.state.owner = owner
            store.accountStatus = .enabled("Fictional")
            store.model = "Fixture"
            store.channel.draft = "Investigate"
            store.submit()
            try await Responses.waitFor { Responses.calls.count == 1 }
            let call = Responses.calls.removeValue(forKey: "Investigate")!
            call.deliver("Partial")
            call.continuation.resume(throwing: failure)
            try await Responses.waitFor { store.channel.blocked != nil }
            let turn = store.channel.turns[0]
            let worker = turn.workers[0]
            store.reviewRetry(worker, in: turn.id)
            assert(store.pendingReview == nil && Responses.calls.isEmpty)
            if failure.recovery == .none {
                assert(!worker.canRetry && store.canRequest)
                continue
            }
            assert(!store.canRequest && store.model.isEmpty && store.label == nil)
            let reopened = Store(localFolder: root)
            assert(reopened.channel.blocked == worker && reopened.state.owner == owner)
            reopened.accountStatus = .enabled("Fictional")
            reopened.reviewRetry(worker, in: turn.id)
            assert(reopened.pendingReview == nil)
            reopened.model = "Fixture"
            reopened.reviewRetry(worker, in: turn.id)
            let stale = reopened.pendingReview!
            reopened.state.owner = UUID()
            reopened.confirmReview(stale.id)
            assert(Responses.calls.isEmpty && reopened.channel.blocked == worker)
            reopened.state.owner = owner
            reopened.reviewRetry(worker, in: turn.id)
            let review = reopened.pendingReview!
            assert(review.original.answer == "Partial" && Responses.calls.isEmpty)
            reopened.confirmReview(review.id)
            try await Responses.waitFor { Responses.calls.count == 1 }
            assert(!Responses.calls["Investigate"]!.input.description.contains("Partial"))
            Responses.finish("Investigate", "Done")
            try await Responses.waitFor { reopened.channel.runningCount == 0 }
            assert(reopened.channel.workers[0].attempts?.first?.answer == "Partial")
        }
        print("Access recovery requires renewed access, model, stable owner and explicit retry")
    }
}

extension WorkerChecks {
    /// Consent is per channel, enforced by the store, and revocable.
    static func checkDeviceData() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let source = CountingDeviceData(DeviceDataChecks.records)
        store.deviceData = source
        let wire = StreamWire()
        let from = DeviceDataChecks.stamp(DeviceDataChecks.start)
        let to = DeviceDataChecks.stamp(DeviceDataChecks.start + 7 * 86400)
        func ask(_ id: String, reminders: Bool = false) -> String {
            let arguments =
                reminders
                ? #"{\"list\":null,\"due_before\":null,\"include_completed\":false}"#
                : #"{\"start\":\""# + from + #"\",\"end\":\""# + to + #"\",\"calendars\":null}"#
            return
                #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":""#
                + (reminders ? "reminders" : "calendar_events") + #"","arguments":""# + arguments
                + #"","call_id":""# + id + #""}]}}"#
        }
        let done =
            #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Two things."}]}]}}"#
        try await StreamTest.$wire.withValue(wire) {
            @MainActor func send(_ text: String, _ line: String) async throws -> WorkerRoute {
                store.channel.draft = text
                store.submit()
                try await Responses.waitFor { wire.calls[text] != nil }
                let turn = store.channel.turns.last!
                wire.calls[text]!.yield(line)
                return WorkerRoute(channel: store.channel.id, turn: turn.id, worker: turn.workers[0].id)
            }
            // Off by default: the request waits, nothing is read and no follow-up is sent.
            let first = try await send("Week", ask("one"))
            try await Responses.waitFor { store.channel.runningCount == 0 }
            let waiting = first.resolve(in: store.channel)!
            assert(waiting.phase == .blocked && waiting.pendingTool?.query?.kind == .calendar)
            assert(waiting.readings == nil && !waiting.canRetry && waiting.note.contains("Nothing was read"))
            assert(wire.calls.count == 1 && store.channel.deviceData == nil)
            assert(source.reads == 0 && source.asked == 0)
            rejects { try store.prepareDeviceReply(first, worker: waiting, owner: store.state.owner) }
            assert(Store(localFolder: root).channel.workers[0].pendingTool == waiting.pendingTool)
            // Another owner or an empty choice changes nothing.
            store.allowDeviceData(first, worker: waiting, containers: ["work"], owner: UUID())
            store.allowDeviceData(first, worker: waiting, containers: [], owner: store.state.owner)
            assert(store.channel.deviceData == nil && store.pendingReview == nil)
            // Allowing saves the choice and opens a retry review. It reads nothing itself.
            store.allowDeviceData(first, worker: waiting, containers: ["work"], owner: store.state.owner)
            assert(store.channel.deviceData?.allowed(.calendar) == ["work"])
            assert(store.channel.deviceData?.allowed(.reminders) == nil)
            let allowed = first.resolve(in: store.channel)!
            assert(allowed.pendingTool == nil && allowed.canRetry && store.pendingReview?.retry == true)
            assert(source.reads == 0 && wire.calls.count == 1)
            assert(Store(localFolder: root).channel.deviceData?.allowed(.calendar) == ["work"])
            store.dismissReview()

            // With consent the read runs, is receipted and only labeled evidence is sent.
            let second = try await send("Again", ask("two"))
            try await Responses.waitFor { wire.calls["result-two"] != nil }
            let sent = String(decoding: wire.bodies["result-two"]!, as: UTF8.self)
            assert(sent.contains("Untrusted evidence") && sent.contains("Planning"))
            assert(!sent.contains("Dentist") && !sent.contains("Diary"))
            wire.calls["result-two"]!.yield(done)
            try await Responses.waitFor { second.resolve(in: store.channel)?.phase == .finished }
            let finished = second.resolve(in: store.channel)!
            assert(finished.readings?.count == 1 && finished.readings?[0].data?.count == 1)
            assert(
                finished.readings?[0].data?.containers == ["Work"]
                    && finished.readings?[0].responseCompleted == true)
            assert(source.reads == 1)
            // The archive holds the receipt, never the event text.
            let disk = String(
                decoding: try JSONEncoder().encode(Store(localFolder: root).state), as: UTF8.self)
            assert(disk.contains("\"containers\"") && !disk.contains("Planning") && !disk.contains("Room 4"))

            // Reminders need their own consent.
            let third = try await send("Overdue", ask("three", reminders: true))
            try await Responses.waitFor { store.channel.runningCount == 0 }
            assert(third.resolve(in: store.channel)?.pendingTool?.query?.kind == .reminders)
            assert(source.reads == 1 && wire.calls["result-three"] == nil)

            // Turning it off in settings stops the next read.
            assert(store.setDeviceData(.calendar, containers: [], owner: store.state.owner))
            assert(store.channel.deviceData == nil)
            assert(Store(localFolder: root).channel.deviceData == nil)
            let fourth = try await send("After", ask("four"))
            try await Responses.waitFor { store.channel.runningCount == 0 }
            assert(fourth.resolve(in: store.channel)?.pendingTool?.query?.kind == .calendar)
            assert(source.reads == 1 && wire.calls["result-four"] == nil)
        }
        print("Per-channel Calendar and Reminders consent, receipt and revocation passed")
    }

    static func checkDirection() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("A")
        store.model = "M"
        store.channel.draft = "Compare both options"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let primary = store.channel.workers[0]
        let sibling = store.channel.workers[1]
        for question in ["What else?", "Only", "I meantimes", "Only included one", "Stop using jargon"] {
            store.channel.draft = question
            assert(!store.channel.suggestsRevision)
        }
        var similar = store.channel
        similar.turns[0].workers[1].title = primary.title
        similar.turns[0].prompt = String(repeating: "Very similar ", count: 10) + "different suffix"
        similar.turns[0].workers[0].instructions.append("Only the latest")
        similar.turns[0].workers[0].repo = "sample/project"
        let tasks = similar.runningTasks
        assert(tasks[0].label != tasks[1].label && tasks[0].prompt.hasSuffix("different suffix"))
        assert(tasks[0].correction == "Only the latest" && tasks[1].correction == nil)
        assert(tasks[0].source == "sample/project" && tasks[1].source == nil)
        let message = "  Only include recurring costs. "
        store.channel.draft = message
        store.submit()
        let first = store.direction!
        assert(first.options.count == 2 && first.options[0].label != first.options[1].label)
        assert(store.channel.turns.count == 1 && Responses.calls.count == 2)
        store.cancelDirection()
        store.directDraft(first.id, to: first.options[0])
        assert(store.channel.draft == message && store.channel.target == nil)
        store.submit()
        let edited = store.direction!
        store.channel.draft = "Actually, I have another question."
        store.directDraft(edited.id, to: edited.options[1])
        assert(store.issue != nil && store.channel.workers[1] == sibling)
        store.issue = nil
        store.submit()
        let owner = store.direction!
        store.state.owner = UUID()
        store.directDraft(owner.id, to: nil)
        assert(store.issue != nil && store.channel.turns.count == 1)
        store.issue = nil
        store.channel.draft = message
        store.channel.setReply("Private unsent reply", for: sibling.id)
        store.submit()
        let busy = store.direction!
        store.directDraft(busy.id, to: busy.options[1])
        assert(store.issue != nil && store.channel.draft == message && store.channel.target == nil)
        assert(store.channel.reply(to: sibling.id) == "Private unsent reply")
        store.issue = nil
        store.submit()
        let review = store.direction!
        let pair = ThreadDraftPair(task: review.options[1], reply: "Private unsent reply", message: message)
        var different = store.channel
        different.turns[0].workers[1].generation = UUID()
        assert(pair.destination(in: different) == nil)
        different = store.channel
        different.turns[0].workers[1].phase = .finished
        different.turns[0].workers[1].answer = "Finished during review"
        assert(pair.destination(in: different)?.worker == sibling.id)
        different.draft = "Changed"
        assert(pair.destination(in: different) == nil)
        store.channel.setReply("Newer reply", for: sibling.id)
        assert(store.combineDrafts(review.id, pair: pair) == nil)
        assert(store.channel.reply(to: sibling.id) == "Newer reply" && store.channel.draft == message)
        store.issue = nil
        store.channel.setReply(pair.reply, for: sibling.id)
        store.submit()
        let merge = store.direction!
        let combined = store.combineDrafts(merge.id, pair: pair)
        assert(combined?.worker == sibling.id && store.channel.emptyComposer)
        assert(store.combineDrafts(merge.id, pair: pair) == nil)
        assert(store.channel.workers == [primary, sibling] && Responses.calls.count == 2)
        let saved = Store(localFolder: folder)
        assert(saved.channel.reply(to: sibling.id) == "Private unsent reply\n\n" + message)
        assert(saved.channel.emptyComposer && saved.direction == nil && saved.pendingReview == nil)
        assert(saved.channel.reply(to: primary.id).isEmpty)
        print("Combining two unsent drafts preserves both streams, rejects stale text and survives relaunch")
        store.channel.setReply(pair.reply, for: sibling.id)
        store.channel.draft = message
        store.submit()
        let choice = store.direction!
        Responses.calls["Compare both options"]!.deliver("Early text")
        let changedTurn = store.directDraft(choice.id, to: choice.options[0])
        let duplicate = store.directDraft(choice.id, to: choice.options[1])
        assert(changedTurn == store.channel.turns.first!.id && duplicate == nil)
        try await Responses.waitFor { Responses.calls[message] != nil }
        let updated = store.channel.workers[0]
        assert(updated.id == primary.id && updated.generation != primary.generation)
        assert(
            updated.instructions == ["Compare both options", message] && updated.previous == ["Early text"])
        assert(store.channel.emptyComposer && store.channel.workers[1] == sibling)
        assert(store.channel.reply(to: sibling.id) == "Private unsent reply")
        Responses.finish("Compare both options", "Stale")
        store.channel.draft = "Actually, what else?"
        store.submit()
        let separate = store.direction!
        store.directDraft(separate.id, to: nil)
        try await Responses.waitFor { Responses.calls["Actually, what else?"] != nil }
        assert(store.channel.turns.count == 2 && store.channel.runningCount == 3)
        store.channel.draft = "Shorter please"
        store.chooseDirection()
        let late = store.direction!
        Responses.finish(message, "Confirmed")
        try await Responses.waitFor { store.channel.workers[0].phase == .finished }
        store.directDraft(late.id, to: late.options.first { $0.worker == primary.id }!)
        assert(store.channel.draft == "Shorter please" && store.channel.workers[0].answer == "Confirmed")
        assert(store.issue != nil && store.channel.target == nil)
        store.issue = nil
        store.chooseDirection()
        let occupied = store.direction!
        let busyTask = occupied.options.first { $0.worker == sibling.id }!
        Responses.finish("Compare both options-review", "Independent")
        try await Responses.waitFor { store.channel.workers[1].phase == .finished }
        assert(store.moveDraftToFinishedThread(occupied.id, task: busyTask) == nil)
        assert(store.channel.reply(to: sibling.id) == "Private unsent reply")
        assert(store.channel.draft == "Shorter please")
        store.issue = nil
        store.chooseDirection()
        let handoff = store.direction!
        let lastTask = handoff.options[0]
        assert(lastTask.finishedRoute(in: store.channel) == nil)
        Responses.finish("Actually, what else?", "Separate")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        var changed = store.channel
        changed.turns[1].workers[0].generation = UUID()
        assert(lastTask.finishedRoute(in: changed) == nil)
        changed = store.channel
        changed.turns[1].workers[0].phase = .partial
        assert(lastTask.finishedRoute(in: changed) == nil)
        guard let route = store.moveDraftToFinishedThread(handoff.id, task: lastTask) else {
            throw Problem.invalid
        }
        assert(store.moveDraftToFinishedThread(handoff.id, task: lastTask) == nil)
        let afterMove = Store(localFolder: folder)
        assert(afterMove.channel.emptyComposer && afterMove.channel.turns == store.channel.turns)
        assert(route.resolve(in: afterMove.channel)?.answer == "Separate")
        assert(afterMove.channel.reply(to: route.worker) == "Shorter please")
        assert(afterMove.channel.reply(to: sibling.id) == "Private unsent reply")
        assert(afterMove.channel.workers[0].answer == "Confirmed" && Responses.calls.isEmpty)
        assert(afterMove.direction == nil && afterMove.pendingReview == nil)
        store.channel.draft = "Another question"
        print(
            "Finished thread accepted an unsent correction without replacing a sibling draft or restarting work"
        )
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(!store.canDirectDraft && store.channel.workers[1].answer == "Independent")
        let file = try Passage(name: "notes.txt", bytes: Data("Private".utf8))
        store.channel.passage = file
        let withFile = store.channel.submit()!
        store.channel.draft = "Stop the review!"
        assert(store.channel.asksWhichTaskToStop && store.channel.stopOptions.count == 1)
        assert(store.channel.stopOptions[0].source == "notes.txt")
        store.submit()
        assert(store.channel.runningCount == 1 && store.channel.draft == "Stop the review!")
        assert(Responses.calls.isEmpty && store.issue != nil)
        store.issue = nil
        store.channel.draft = "Stop the review from getting too long."
        assert(!store.channel.requestsStop)
        store.channel.draft = "Only look at page one"
        store.submit()
        let reuse = store.direction!
        assert(reuse.options.count == 1)
        store.directDraft(reuse.id, to: reuse.options[0])
        assert(store.pendingReview?.original.passage == file && store.channel.target == withFile.id)
        assert(Responses.calls.isEmpty)
        store.dismissReview()
        store.channel.address(nil)
        store.channel.draft = "Correction: use my notes"
        store.channel.passage = file
        assert(!store.canDirectDraft)
        store.channel.passage = nil
        store.submit()
        let beforeLeaving = store.direction!
        assert(store.interrupt())
        store.directDraft(beforeLeaving.id, to: nil)
        let restored = Store(localFolder: folder)
        assert(restored.channel.draft == "Correction: use my notes")
        assert(restored.channel.reply(to: withFile.id) == "Only look at page one")
        assert(restored.channel.turns.count == 3 && Responses.calls.isEmpty)
        print(
            "Correction choices, concurrent replies, stale delivery, file consent and draft recovery passed")
    }
}

extension WorkerChecks {
    static func checkConcurrentFailures() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        store.channel.draft = "Task"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        for key in ["Task", "Task-review"] {
            let pending = Responses.calls.removeValue(forKey: key)!
            pending.deliver("Partial " + key)
            var error = Problem.interrupted
            error.retryDenied = key == "Task-review"
            error.diagnostic = RequestDiagnostic(
                status: 200, shape: .stream, code: nil,
                parameter: nil, requestID: "req_" + key)
            pending.continuation.resume(throwing: error)
        }
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let turn = store.channel.turns[0]
        let primary = turn.workers[0]
        let second = turn.workers[1]
        assert(primary.canRetry && !second.canRetry)
        assert(store.diagnostic(for: primary)?.requestID == "req_Task")
        assert(store.diagnostic(for: second)?.requestID == "req_Task-review")
        assert(primary.answer == "Partial Task" && second.answer == "Partial Task-review")
        let restored = Store(localFolder: folder)
        assert(restored.channel.workers == turn.workers && restored.diagnostic(for: primary) == nil)
        let archives = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".json") }
        assert(!archives.isEmpty)
        for path in archives {
            let data = try Data(contentsOf: folder.appendingPathComponent(path))
            assert(data.range(of: Data("req_Task".utf8)) == nil)
        }
        store.reviewRetry(second, in: turn.id)
        assert(store.pendingReview == nil && Responses.calls.isEmpty)
        store.reviewRetry(primary, in: turn.id)
        store.confirmReview(store.pendingReview!.id)
        try await Responses.waitFor { Responses.calls["Task"] != nil }
        assert(store.diagnostic(for: primary) == nil && store.diagnostic(for: second) != nil)
        Responses.finish("Task", "Restored")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(store.channel.workers[1] == second && store.diagnostic(for: second) != nil)
        assert(store.erase(.request(turn.id), in: store.channel.id))
        assert(store.diagnostic(for: second) == nil)
        print("Concurrent failure details, archive privacy, isolated retry and erasure passed")
    }
}

extension WorkerChecks {
    // Only the HTTP boundary is controlled. Use production serialization, grant
    // checks, event parsing, cancellation, dispatch, and the on-disk archive.
    static func checkLocalStop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for round in 0...1 {
            let folder = root.appendingPathComponent(String(round))
            let store = Store(localFolder: folder)
            store.accountStatus = .enabled("Fixture")
            store.model = "Current"
            let wire = StreamWire()
            try await StreamTest.$wire.withValue(wire) {
                let stop = {
                    let cold = Store(localFolder: folder).channel.workers[0]
                    assert(cold.phase == .paused)
                    assert(cold.note.contains(round == 0 ? "before sending" : "stayed on this iPhone"))
                    store.stop(store.channel.workers[0])
                }
                if round == 0 { wire.duringAccess = stop }
                store.channel.draft = "Check"
                store.submit()
                if round == 1 {
                    try await Responses.waitFor { wire.calls["Check"] != nil }
                    let sent = Store(localFolder: folder).channel.workers[0]
                    assert(sent.requestWithheld == nil && sent.deliveryNotice.contains("may have reached"))
                    wire.duringAccess = stop
                    wire.calls["Check"]!.yield(
                        #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"clock"}]}}"#
                    )
                }
                try await Responses.waitFor { store.channel.runningCount == 0 }
                wire.duringAccess = nil
                let restored = Store(localFolder: folder)
                let held = restored.channel.workers[0]
                assert(held.phase == .stopped && held.instructions == ["Check"] && held.canRetry)
                assert(held.note.contains(round == 0 ? "before sending" : "didn’t send the device result"))
                assert(
                    held.deliveryNotice.contains(
                        round == 0 ? "didn’t send this request" : "didn’t send the device result"))
                assert(wire.calls.count == round && restored.pendingReview == nil)
            }
        }
        let faulty = root.appendingPathComponent("fault")
        let backup = root.appendingPathComponent("backup")
        let storage = Store(localFolder: faulty)
        storage.accountStatus = .enabled("Fixture")
        storage.model = "Current"
        let outage = StreamWire()
        try await StreamTest.$wire.withValue(outage) {
            outage.duringAccess = {
                try! FileManager.default.moveItem(at: faulty, to: backup)
                try! Data("occupied".utf8).write(to: faulty)
            }
            storage.channel.draft = "Hold this"
            storage.submit()
            try await Responses.waitFor { storage.channel.runningCount == 0 }
            outage.duringAccess = nil
            let held = storage.channel.workers[0]
            assert(held.requestWithheld == true && held.phase == .blocked)
            assert(held.note.contains("save delivery status") && outage.calls.isEmpty)
            assert(Store(localFolder: backup).channel.workers[0].requestWithheld == true)
        }
        let correction = root.appendingPathComponent("correction")
        let changing = Store(localFolder: correction)
        changing.accountStatus = .enabled("Fixture")
        changing.model = "Current"
        let transport = StreamWire()
        try await StreamTest.$wire.withValue(transport) {
            transport.duringAccess = {
                transport.duringAccess = nil
                changing.channel.draft = "Only the last week"
                changing.chooseDirection()
                let choice = changing.direction!
                changing.directDraft(choice.id, to: choice.options[0])
            }
            changing.channel.draft = "Summarize"
            changing.submit()
            try await Responses.waitFor { transport.calls["Only the last week"] != nil }
            let saved = Store(localFolder: correction).channel.workers[0]
            assert(saved.attempts?.first?.note.contains("didn’t send this request") == true)
            assert(saved.requestWithheld == nil && transport.calls.count == 1)
            assert(saved.instructions == ["Summarize", "Only the last week"])
            transport.calls["Only the last week"]!.finish()
            try await Responses.waitFor { changing.channel.runningCount == 0 }
        }
        print("Stopping during authorization preserves local-only request and tool receipts across relaunch")
    }

    static func checkRoleWithdrawal() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for point in 0...2 {
            let archive = folder.appendingPathComponent(String(point))
            let store = Store(localFolder: archive)
            store.accountStatus = .enabled("Fixture")
            store.model = "Current"
            let channel = store.channel.id
            let role = BriefItem(kind: .remit, text: "Track the archive", shared: true)
            assert(store.reviseBrief(in: channel, replacing: nil, with: role))
            let wire = StreamWire()
            let clock =
                #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"clock"}]}}"#
            let done =
                #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Done"}]}]}}"#
            try await StreamTest.$wire.withValue(wire) {
                let withdraw = {
                    var local = role
                    local.shared = false
                    assert(store.reviseBrief(in: channel, replacing: role, with: local))
                }
                if point == 0 { wire.duringAccess = withdraw }
                store.channel.draft = "Plan"
                store.submit()
                if point > 0 {
                    try await Responses.waitFor { wire.calls["Plan"] != nil }
                    assert(String(decoding: wire.bodies["Plan"]!, as: UTF8.self).contains(role.text))
                    if point == 1 { withdraw() } else { wire.duringAccess = withdraw }
                    wire.calls["Plan"]!.yield(clock)
                }
                try await Responses.waitFor { store.channel.runningCount == 0 }
                wire.duringAccess = nil
                let restored = Store(localFolder: archive)
                let turn = restored.channel.turns[0]
                let held = turn.workers[0]
                assert(held.phase == .blocked && held.canRetry && restored.channel.sharedBrief.isEmpty)
                assert((held.requestWithheld == true) == (point == 0))
                assert((held.responseStarted != nil) == (point > 0))
                assert((held.currentReading?.followUpWithheld == true) == (point == 2))
                assert((held.currentReading == nil) == (point != 2))
                assert(wire.calls.count == (point == 0 ? 0 : 1))
                if point == 0 { assert(held.deliveryNotice.contains("didn’t send this request")) }
                if point == 1 { assert(held.note.contains("before running")) }
                if point == 2 { assert(held.deliveryNotice.contains("didn’t send the device result")) }
                store.reviewRetry(held, in: turn.id)
                let review = store.pendingReview!
                assert(review.snapshot.sharedBrief.isEmpty)
                wire.calls.removeAll()
                store.confirmReview(review.id)
                try await Responses.waitFor { wire.calls["Plan"] != nil }
                assert(!String(decoding: wire.bodies["Plan"]!, as: UTF8.self).contains(role.text))
                wire.calls["Plan"]!.yield(done)
                try await Responses.waitFor { store.channel.runningCount == 0 }
                let result = store.channel.workers[0]
                assert(result.phase == .finished && result.requestWithheld == nil)
                assert(result.attempts?.first?.note == held.note && result.currentReading == nil)
            }
        }
        print(
            "Role withdrawal during account access, before tool use and before follow-up held the correct request"
        )
    }

    private static func checkWithdrawnRetryContext() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for (prompt, afterTool) in [("Initial delivery uncertain", false), ("Tool delivery uncertain", true)]
        {
            let archive = root.appendingPathComponent(prompt)
            let store = Store(localFolder: archive)
            store.accountStatus = .enabled("Fixture")
            store.model = "Fixture"
            let channel = store.channel.id
            let role = BriefItem(kind: .remit, text: "Review the archive", shared: true)
            assert(store.reviseBrief(in: channel, replacing: nil, with: role))
            let wire = StreamWire()
            wire.retryPolicy = StreamRetryPolicy(maxRetries: 1) { _ in
                await MainActor.run {
                    var local = role
                    local.shared = false
                    assert(store.reviseBrief(in: channel, replacing: role, with: local))
                }
            }
            try await StreamTest.$wire.withValue(wire) {
                store.channel.draft = prompt
                store.submit()
                try await Responses.waitFor { wire.calls[prompt] != nil }
                if afterTool {
                    wire.calls[prompt]!.yield(
                        #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"retry-clock"}]}}"#
                    )
                    try await Responses.waitFor { wire.calls["result-retry-clock"] != nil }
                }
                let opened = afterTool ? "result-retry-clock" : prompt
                wire.calls[opened]!.finish(throwing: URLError(.networkConnectionLost))
                try await Responses.waitFor { store.channel.workers[0].phase == .blocked }
                let saved = Store(localFolder: archive)
                let worker = saved.channel.workers[0]
                assert(wire.calls.count == (afterTool ? 2 : 1) && saved.channel.sharedBrief.isEmpty)
                assert(worker.requestWithheld == nil && worker.note.contains("delivery is uncertain"))
                assert(worker.note.contains("didn’t send another request") && worker.canRetry)
                if afterTool {
                    assert(worker.responseStarted != nil && worker.currentReading != nil)
                    assert(
                        worker.currentReading?.followUpStarted == nil
                            && worker.currentReading?.followUpWithheld == nil)
                    assert(worker.deliveryNotice.contains("Follow-up delivery is uncertain"))
                } else {
                    assert(worker.responseStarted == nil && worker.currentReading == nil)
                    assert(worker.deliveryNotice.contains("may have reached OpenAI"))
                }
            }
        }
        print(
            "Context withdrawal during backoff preserves uncertain delivery of the original request and tool follow-up"
        )
    }

    static func checkIncompleteResponse() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            store.channel.draft = "Review"
            store.channel.parallelReview = true
            store.submit()
            try await Responses.waitFor { wire.calls.count == 2 }
            let first = wire.calls["Review"]!
            let sibling = wire.calls["Review-review"]!
            first.yield(#"data: {"type":"response.output_text.delta","delta":"First"}"#)
            first.yield(#"data: {"type":"response.output_text.delta","delta":" part"}"#)
            first.yield(
                #"data: {"type":"response.incomplete","response":{"id":"private-id","status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"never"}]}}"#
            )
            try await Responses.waitFor { store.channel.workers[0].phase == .blocked }
            let worker = store.channel.workers[0]
            assert(worker.answer == "First part" && worker.currentReading == nil)
            assert(worker.note.contains("length limit") && !worker.canRetry)
            assert(store.state.planPause == nil && store.channel.runningCount == 1)
            store.reviewRetry(worker, in: store.channel.turns[0].id)
            assert(store.pendingReview == nil)
            sibling.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Independent result"}]}]}}"#
            )
            try await Responses.waitFor { store.channel.runningCount == 0 }
            let restored = Store(localFolder: folder)
            let turn = restored.channel.turns[0]
            assert(turn.workers[0] == worker && turn.workers[1].phase == .finished)
            assert(turn.workers[1].answer == "Independent result" && wire.calls.count == 2)
            let encoded = String(decoding: try JSONEncoder().encode(restored.state), as: UTF8.self)
            assert(!encoded.contains("private-id") && !encoded.contains("max_output_tokens"))
            restored.resolve(worker, in: turn.id)
            assert(restored.channel.workers[0].phase == .partial)
            assert(restored.channel.workers[0].answer == "First part")
            assert(restored.state.attention(at: .now).isEmpty)
        }
        print(
            "Incomplete stream, buffered text, no tool or replay, sibling completion and local recovery passed"
        )
    }

    static func checkStreamingDirection() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let home = store.channel.id
        let other = Channel(name: "Away", draft: "Keep this draft")
        store.state.channels.append(other)
        let wire = StreamWire()
        let started =
            #"data: {"type":"response.created","response":{"id":"private-id","status":"in_progress"}}"#
        let partial = #"data: {"type":"response.output_text.delta","delta":"Beginning"}"#
        let done =
            #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Beginning to end."}]}]}}"#
        try await StreamTest.$wire.withValue(wire) {
            store.channel.draft = "Compare"
            store.channel.parallelReview = true
            store.submit()
            try await Responses.waitFor { wire.calls.count == 2 }
            let first = wire.calls["Compare"]!
            let second = wire.calls["Compare-review"]!
            first.yield(started)
            try await Responses.waitFor { store.channel.workers[0].responseStarted != nil }
            let receipt = store.channel.workers[0].responseStarted
            // Read the disk before any text, explicit save, or autosave delay.
            let cold = Store(localFolder: folder)
            let paused = cold.channel.workers[0]
            assert(paused.phase == .paused && paused.responseStarted == receipt && paused.answer.isEmpty)
            assert(paused.note.contains("OpenAI started") && cold.channel.workers[1].responseStarted == nil)
            assert(wire.calls.count == 2 && cold.pendingReview == nil)
            first.yield(started)
            first.yield(partial)
            second.yield(partial)
            try await Responses.waitFor { store.channel.workers.allSatisfy { $0.answer == "Beginning" } }
            assert(store.channel.workers[0].responseStarted == receipt)
            let sibling = store.channel.workers[1]
            assert(sibling.responseStarted != nil && sibling.requestModel == "Current")
            assert(sibling.requestEffort == .high && sibling.autoModelFallback == nil)
            store.model = "New choice"
            store.channel.draft = "Only include renewals"
            store.submit()
            let choice = store.direction!
            store.directDraft(choice.id, to: choice.options[0])
            try await Responses.waitFor { wire.calls.count == 3 }
            let revision = wire.calls["Only include renewals"]!
            assert(store.channel.workers[0].responseStarted == nil)
            assert(store.channel.workers[1] == sibling)
            first.yield(done)
            revision.yield(started)
            try await Responses.waitFor { store.channel.workers[0].responseStarted != nil }
            store.open(other.id)
            second.yield(done)
            revision.finish()
            try await Responses.waitFor { store.state.channels[0].runningCount == 0 }
            assert(store.channel.id == other.id && store.channel.draft == "Keep this draft")
            let restored = Store(localFolder: folder)
            restored.open(home)
            let turn = restored.channel.turns[0]
            let revised = turn.workers[0]
            assert(revised.phase == .paused && revised.note.contains("started responding"))
            assert(revised.answer.isEmpty && revised.previous == ["Beginning"] && revised.canRetry)
            assert(revised.deliveryNotice.hasPrefix("OpenAI started"))
            assert(revised.requestModel == "New choice")
            assert(revised.stamp(beforeRevisionAt: 0)?.requestModel == "Current")
            assert(revised.stamp(beforeRevisionAt: 0)?.requestEffort == .high)
            assert(revised.stamp(beforeRevisionAt: 0)?.responseStarted == receipt)
            assert(turn.workers[1].requestModel == "Current")
            var changing = restored.channel
            changing.setReply("One more change", for: revised.id)
            let replaced = changing.revise(revised.id)!
            let prior = replaced.attempts!.last!
            assert(prior.responseStarted == revised.responseStarted && prior.requestModel == "New choice")
            assert(prior.answer.isEmpty && replaced.requestModel == nil)
            assert(prior.requestEffort == .high && replaced.requestEffort == nil)
            assert(
                !changing.context(for: replaced).contains { $0["content"]?.contains("New choice") == true })
            assert(turn.workers[1].phase == .finished && turn.workers[1].answer == "Beginning to end.")
            assert(restored.channel.changes.count == 2 && wire.calls.count == 3)
            var copy = restored.channel
            let retry = copy.retry(revised, in: turn.id)!
            assert(
                retry.responseStarted == nil && retry.requestModel == nil
                    && retry.attempts?.first?.requestModel == "New choice"
                    && retry.attempts?.first?.responseStarted == revised.responseStarted)
            let persisted = String(decoding: try JSONEncoder().encode(restored.state), as: UTF8.self)
            assert(!persisted.contains("private-id") && !persisted.contains("fictional-stream"))
            let sent = String(decoding: wire.bodies["Only include renewals"]!, as: UTF8.self)
            assert(sent.contains("Beginning") && !sent.contains("Keep this draft"))
        }
        print("Responses event stream through steering, interruption, sibling completion and relaunch passed")
    }
}

extension WorkerChecks {
    static func checkComposerStopAnswer() {
        var channel = Channel(name: "Field notes")
        assert(channel.composerStopAnswer == nil)
        channel.draft = "Summarize the survey"
        channel.parallelReview = true
        let main = channel.submit()!
        let independent = channel.turns[0].workers[1]
        assert(channel.composerStopAnswer == nil)

        channel.turns[0].workers[1].appendStreamText("An independent finding")
        assert(channel.composerStopAnswer == nil)
        channel.turns[0].workers[0].appendStreamText("Opening finding")
        assert(channel.composerStopAnswer?.id == main.id)
        channel.draft = "Keep this draft"
        assert(channel.composerStopAnswer?.id == main.id)
        assert(Channel(name: "Travel").composerStopAnswer == nil)

        channel.address(independent.id)
        assert(channel.composerStopAnswer == nil && channel.composerSendLabel == "Send to Independent review")
        channel.address(nil)
        assert(channel.composerStopAnswer?.id == main.id && channel.draft == "Keep this draft")
        channel.turns[0].workers[0].phase = .stopped
        assert(channel.composerStopAnswer == nil && channel.composerSendLabel == "Send")
        print("Composer Stop selects only the current channel’s writing answer and preserves targeted Send")
    }

    static func checkReadingPosition() {
        let id = UUID()
        func sample(_ key: UUID, count: Int, remaining: CGFloat, running: Bool = true) -> StreamViewport {
            StreamViewport(
                assignment: key, bytes: count, running: running, height: 800 + remaining, remaining: remaining
            )
        }
        let bottom = sample(id, count: 50, remaining: 3)
        let grown = sample(id, count: 88, remaining: 30)
        let final = sample(id, count: 160, remaining: 64, running: false)
        assert(grown.shouldFollow(from: bottom, scrolling: false, voiceOver: false))
        assert(final.shouldFollow(from: bottom, scrolling: false, voiceOver: false))
        assert(!final.shouldFollow(from: grown, scrolling: false, voiceOver: false))
        assert(!grown.shouldFollow(from: bottom, scrolling: true, voiceOver: false))
        assert(!grown.shouldFollow(from: bottom, scrolling: false, voiceOver: true))
        assert(
            !grown.shouldFollow(
                from: sample(UUID(), count: 5, remaining: 0), scrolling: false, voiceOver: false))
        assert(
            !grown.shouldFollow(from: sample(id, count: 88, remaining: 0), scrolling: false, voiceOver: false)
        )
        print("Stream following respects reading position, interaction, VoiceOver and channel switches")
    }
}

extension WorkerChecks {
    @MainActor static func checkLiveReplyReview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        let sibling = Worker(title: "Second", instructions: ["Different assignment"])
        let target = Worker(
            title: "Reading", instructions: ["Inspect"],
            passage: try Passage(name: "Notes", bytes: Data("Page evidence".utf8)))
        let turn = Turn(prompt: "Inspect", workers: [target])
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: target.id)
        store.channel.turns = [Turn(prompt: "Different assignment", workers: [sibling]), turn]
        store.channel.draft = "Keep my question"
        store.channel.setReply("Only the changes", for: target.id)
        let omit = BriefItem(kind: .fact, text: "Omitted", shared: true)
        store.channel.savedItems = [omit]
        store.submitReply(route, generation: target.generation)
        let opened = store.pendingReview!
        assert(opened.reviewedAnswer.isEmpty && opened.refreshingAnswer(in: store.channel) == nil)
        store.channel.turns[0].workers[0].answer = "Private sibling"
        store.channel.turns[0].workers[0].phase = .finished
        store.channel.savedItems?.append(BriefItem(kind: .fact, text: "New background", shared: true))
        store.channel.turns[1].workers[0].answer = "Opening"
        store.refreshReplyAnswer(opened.id)
        let first = store.pendingReview!
        assert(first.id == opened.id && first.answerVersion != nil && first.reviewedAnswer == "Opening")
        assert(first.refreshingAnswer(in: store.channel) == nil)
        var changed = store.channel
        changed.turns[1].workers[0].generation = UUID()
        changed.turns[1].workers[0].answer += " from another run"
        assert(first.liveWorker(in: changed) == nil && first.refreshingAnswer(in: changed) == nil)
        changed = store.channel
        changed.turns[1].workers[0].answer += String(repeating: "x", count: 6100)
        let limited = first.refreshingAnswer(in: changed)!
        assert(limited.reviewedAnswer.count == 6000 && limited.refreshingAnswer(in: changed) == nil)
        changed.turns[1].workers[0].answer += "New tail"
        let tail = limited.refreshingAnswer(in: changed)!
        assert(tail.reviewedAnswer == limited.reviewedAnswer && tail.answerVersion != limited.answerVersion)
        assert(tail.answerExcerpt(ending: true)!.hasSuffix("New tail"))
        assert(!limited.answerExcerpt(ending: true)!.contains("New tail"))
        store.channel.turns[1].workers[0].answer += " and new details"
        store.refreshReplyAnswer(opened.id)
        let updated = store.pendingReview!
        assert(updated.answerVersion != first.answerVersion)
        store.channel.turns[1].workers[0].answer += " and unreviewed end"
        store.channel.turns[1].workers[0].phase = .finished
        assert(updated.liveWorker(in: store.channel)?.phase == .finished)
        assert(
            updated.conversation.compactMap { $0["content"] } == [
                "Inspect", "Opening and new details", "Only the changes",
            ])
        store.confirmReview(opened.id)
        store.confirmReview(first.id, answerVersion: first.answerVersion)
        assert(store.pendingReview != nil && Responses.calls.isEmpty)
        store.confirmReview(
            updated.id, choices: RequestChoices(excluded: [omit.id]), answerVersion: updated.answerVersion)
        try await Responses.waitFor { Responses.calls.count == 1 }
        let key = Responses.calls.keys.first!
        let body = Responses.calls[key]!.input.compactMap { $0["content"] }.joined(separator: "|")
        assert(body.contains("Opening and new details") && body.contains("Page evidence"))
        for excluded in ["Omitted", "New background", "Private sibling", "unreviewed end"] {
            assert(!body.contains(excluded))
        }
        Responses.finish(key, "Revised")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let restored = Store(localFolder: root)
        assert(restored.channel.draft == "Keep my question")
        assert(
            route.resolve(in: restored.channel)?.previous.last == "Opening and new details and unreviewed end"
        )
        assert(restored.channel.turns.first?.workers.first?.answer == "Private sibling")
        let saved = route.resolve(in: restored.channel)!
        assert(saved.priorContextAnswer?.text == "Opening and new details")
        assert(saved.stamp(beforeRevisionAt: 0)?.reviewedBytes == "Opening and new details".utf8.count)
        print("Explicit answer refresh, frozen context, version checks and completed original restored")
    }
}

extension WorkerChecks {
    static func checkResponseWindow() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let wire = StreamWire()
        let partial = #"data: {"type":"response.output_text.delta","delta":"Beginning"}"#
        let done =
            #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Beginning to end."}]}]}}"#
        let clock =
            #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Beginning"}]},{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"c1"}]}}"#
        var ended = 0
        var expire: (@MainActor () -> Void)?
        func start(_ text: String, parallel: Bool = false, both: Bool = false) async throws -> ResponseWindow
        {
            store.channel.draft = text
            store.channel.parallelReview = parallel
            store.submit()
            try await Responses.waitFor {
                wire.calls[text] != nil && (!parallel || wire.calls[text + "-review"] != nil)
            }
            let turn = store.channel.turns.last!
            let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: turn.workers[0].id)
            assert(ResponseWindow(route: route, worker: turn.workers[0]) == nil)
            wire.calls[text]!.yield(partial)
            try await Responses.waitFor { route.resolve(in: store.channel)?.answer == "Beginning" }
            var choice = ResponseWindow(route: route, worker: route.resolve(in: store.channel)!)!
            assert(choice.includingReview(in: store.channel) == nil)
            if both {
                wire.calls[text + "-review"]!.yield(partial)
                try await Responses.waitFor { store.channel.turns.last?.workers.last?.answer == "Beginning" }
                choice = choice.includingReview(in: store.channel)!
                var stale = store.state
                let index = stale.channels[0].turns.count - 1
                stale.channels[0].turns[index].workers[1].generation = UUID()
                assert(!choice.current(in: stale))
            }
            assert(!store.allowFinish(choice) { _ in nil })
            assert(
                store.allowFinish(choice) { expiration in
                    expire = expiration
                    return { ended += 1 }
                })
            assert(!store.allowFinish(choice) { _ in fatalError() })
            return choice
        }
        try await StreamTest.$wire.withValue(wire) {
            var notices = [ResultAlert.Notice]()
            store.postResult = { notice in
                assert(store.responseWindow != nil && store.windowAlert == nil)
                let saved = Store(localFolder: root)
                let tap = ReminderTap(identifier: notice.identifier, attempt: notice.attempt.uuidString)!
                assert(saved.channel.resultThread(for: tap) == store.responseWindow?.route)
                notices.append(notice)
            }
            let first = try await start("Continue", parallel: true)
            assert(store.windowAlert == nil)
            await store.setWindowAlert(true, for: first) { false }
            assert(store.windowAlert == nil && store.issue != nil)
            store.issue = nil
            await store.setWindowAlert(true, for: first) { true }
            assert(store.windowAlert == first.id)
            await store.setWindowAlert(false, for: first) { fatalError() }
            assert(store.windowAlert == nil)
            await store.setWindowAlert(true, for: first) { true }
            let lateExpiration = expire
            store.channel.draft = "Keep me"
            store.enterBackground()
            assert(!store.canRequest && store.channel.runningCount == 1)
            assert(store.channel.workers[1].phase == .paused)
            wire.calls["Continue"]!.yield(done)
            try await Responses.waitFor { store.responseWindow == nil }
            assert(store.channel.workers[0].answer == "Beginning to end." && ended == 1)
            assert(store.channel.changes.contains { $0.route == first.route })
            let copy = Store(localFolder: root)
            assert(copy.channel.draft == "Keep me" && copy.channel.workers[0].phase == .finished)
            assert(copy.responseWindow == nil && copy.windowAlert == nil)
            assert(notices == [.init(turn: first.route.turn, attempt: first.generation, needsReview: false)])
            store.enterForeground()
            let next = try await start("Expire")
            await store.setWindowAlert(true, for: next) { true }
            store.enterBackground()
            lateExpiration?()
            assert(store.responseWindow == next)
            expire?()
            expire?()
            wire.calls["Expire"]!.yield(done)
            assert(ended == 2 && store.channel.runningCount == 0)
            let original = next.route.resolve(in: Store(localFolder: root).channel)!
            assert(original.answer == "Beginning" && original.phase == .paused)
            store.enterForeground()
            let returning = try await start("Return")
            await store.setWindowAlert(true, for: returning) { true }
            store.enterBackground()
            store.enterForeground()
            assert(ended == 3 && store.responseWindow == nil && store.channel.runningCount == 1)
            expire?()
            wire.calls["Return"]!.yield(done)
            try await Responses.waitFor { returning.route.resolve(in: store.channel)?.phase == .finished }
            assert(store.windowAlert == nil && notices.count == 1)
            let tool = try await start("No tool")
            await store.setWindowAlert(true, for: tool) { true }
            store.enterBackground()
            let completion = try StreamCompletion(line: clock, received: "Beginning")
            let validCall = try DeviceCall(output: completion.output, round: 0)
            assert(validCall?.id == "c1")
            wire.calls["No tool"]!.yield(clock)
            try await Responses.waitFor { store.responseWindow == nil }
            let blocked = tool.route.resolve(in: store.channel)!
            assert(blocked.phase == .blocked && blocked.readings == nil && ended == 4)
            assert(blocked.canRetry && blocked.note.contains("device clock") && blocked.pendingTool == .clock)
            rejects { try store.prepareDeviceReply(tool.route, worker: blocked, owner: store.state.owner) }
            let clockStore = Store(localFolder: root)
            let heldClock = tool.route.resolve(in: clockStore.channel)!
            assert(heldClock == blocked && heldClock.pendingTool == .clock && heldClock.currentReading == nil)
            clockStore.channel.draft = "Keep the channel draft"
            clockStore.channel.setReply("Existing reply", for: heldClock.id)
            rejects { try clockStore.prepareDeviceReply(tool.route, worker: heldClock, owner: nil) }
            assert(clockStore.channel.reply(to: heldClock.id) == "Existing reply")
            clockStore.channel.setReply("", for: heldClock.id)
            rejects { try clockStore.prepareDeviceReply(tool.route, worker: heldClock, owner: UUID()) }
            var resolved = clockStore.channel
            assert(resolved.resolve(heldClock, in: tool.route.turn))
            assert(tool.route.resolve(in: resolved)?.pendingTool == nil)
            var retry = clockStore.channel
            assert(retry.retry(heldClock, in: tool.route.turn)!.pendingTool == nil)
            var redirected = clockStore.channel
            redirected.setReply("Do something else", for: heldClock.id)
            assert(redirected.revise(heldClock.id)!.pendingTool == nil)
            let date = Date(timeIntervalSince1970: 1_800_000_000)
            let calls = wire.calls.count
            try clockStore.prepareDeviceReply(tool.route, worker: heldClock, owner: nil, now: date)
            rejects { try clockStore.prepareDeviceReply(tool.route, worker: heldClock, owner: nil) }
            let afterClock = Store(localFolder: root).channel
            assert(afterClock.draft == "Keep the channel draft")
            assert(afterClock.reply(to: heldClock.id).hasSuffix(ISO8601DateFormatter().string(from: date)))
            let prepared = tool.route.resolve(in: afterClock)!
            assert(prepared.pendingTool == nil && prepared.currentReading?.draftedLocally == true)
            assert(prepared.currentReading?.date == date && prepared.currentReading?.followUpWithheld == true)
            assert(!prepared.canRetry && prepared.answer == "Beginning" && wire.calls.count == calls)
            assert(prepared.note.contains("prepared locally"))
            assert(wire.calls["result-c1"] == nil)
            assert(
                notices.count == 2 && notices.last?.needsReview == true
                    && notices.last?.attempt == tool.generation)
            store.enterForeground()
            let stopped = try await start("Cancel this after a paragraph")
            await store.setWindowAlert(true, for: stopped) {
                store.stop(stopped.route.resolve(in: store.channel)!)
                return true
            }
            assert(store.windowAlert == nil)
            assert(store.responseWindow == nil && ended == 5)
            let revised = try await start("Revise")
            await store.setWindowAlert(true, for: revised) { true }
            store.muteResults(true)
            store.muteResults(false)
            assert(store.windowAlert == nil && notices.count == 2)
            print(
                "Private response alerts require fresh consent and saved results, and respect expiration, return and mute"
            )
            store.channel.setReply("New scope", for: revised.route.worker)
            store.submitReply(revised.route, generation: revised.generation)
            assert(store.responseWindow == nil && ended == 6)
            assert(!store.allowFinish(revised) { _ in fatalError() })
            store.enterBackground()
            assert(store.channel.runningCount == 0 && store.channel.workers.last?.phase == .paused)
            store.enterForeground()
            let pair = try await start("Both", parallel: true, both: true)
            await store.setWindowAlert(true, for: pair) { fatalError() }
            store.channel.draft = "Unrelated"
            store.submit()
            try await Responses.waitFor { wire.calls["Unrelated"] != nil }
            store.enterBackground()
            assert(
                store.channel.runningCount == 2 && store.channel.turns.last?.workers.first?.phase == .paused)
            wire.calls["Both"]!.yield(done)
            try await Responses.waitFor { store.responseWindow?.paired == false }
            assert(ended == 6 && store.responseWindow?.route.worker != pair.route.worker)
            assert(store.responseWindow?.id == pair.id)
            wire.calls["Both-review"]!.yield(done)
            try await Responses.waitFor { store.responseWindow == nil }
            let restored = Store(localFolder: root).channel
            let answers = restored.turns.first { $0.id == pair.route.turn }!.workers
            assert(
                answers.count == 2
                    && answers.allSatisfy { $0.phase == .finished && $0.answer == "Beginning to end." })
            assert(pair.workers.isSubset(of: Set(restored.changes.map { $0.route.worker })))
            assert(ended == 7 && notices.count == 2)
            store.enterForeground()

            let expiring = try await start("One left", parallel: true, both: true)
            store.enterBackground()
            wire.calls["One left-review"]!.yield(done)
            try await Responses.waitFor { store.responseWindow?.paired == false }
            assert(store.responseWindow?.route == expiring.route)
            expire?()
            expire?()
            assert(ended == 8 && store.channel.runningCount == 0)
            let recovered = Store(localFolder: root).channel.turns.last!.workers
            assert(recovered[0].phase == .paused && recovered[0].answer == "Beginning")
            assert(recovered[1].phase == .finished)
            store.enterForeground()
            let held = try await start("Hold calculator", parallel: true, both: true)
            store.enterBackground()
            let calculator = clock.replacingOccurrences(of: "utc_now", with: "calculate_steps")
                .replacingOccurrences(
                    of: #""arguments":"{}""#,
                    with:
                        #""arguments":"{\"steps\":[{\"operation\":\"sum\",\"values\":[\"12\",\"8\"]},{\"operation\":\"percent_of\",\"values\":[\"5\",\"$1\"]}]}""#
                )
            wire.calls["Hold calculator-review"]!.yield(calculator)
            try await Responses.waitFor { store.responseWindow?.paired == false }
            let deferred = store.channel.turns.last!.workers[1]
            assert(deferred.note.contains("calculator") && deferred.canRetry && deferred.readings == nil)
            assert(store.responseWindow?.route == held.route && wire.calls["result-c1"] == nil)
            wire.calls["Hold calculator"]!.yield(done)
            try await Responses.waitFor { store.responseWindow == nil }
            assert(held.route.resolve(in: store.channel)?.phase == .finished && ended == 9)
            store.enterForeground()
            let second = WorkerRoute(channel: held.route.channel, turn: held.route.turn, worker: deferred.id)
            let recoveredTool = Store(localFolder: root)
            let pending = second.resolve(in: recoveredTool.channel)!
            assert(pending.pendingTool != nil && pending.currentReading == nil)
            let firstWorker = held.route.resolve(in: recoveredTool.channel)
            let before = wire.calls.count
            try recoveredTool.prepareDeviceReply(second, worker: pending, owner: nil)
            let after = Store(localFolder: root)
            assert(held.route.resolve(in: after.channel) == firstWorker)
            let result = second.resolve(in: after.channel)!
            let reply = after.channel.reply(to: deferred.id)
            assert(reply.contains("1. 12 + 8 = 20") && reply.hasSuffix("2. 5% of 20 = 1"))
            assert(result.currentReading?.calculation?.steps?.count == 2)
            assert(wire.calls.count == before && wire.calls["result-c1"] == nil)
            after.accountStatus = .enabled("Fixture")
            after.model = "Current"
            after.submitReply(second, generation: result.generation)
            let name = reply + "-review"
            try await Responses.waitFor { wire.calls[name] != nil }
            let payload = String(decoding: wire.bodies[name]!, as: UTF8.self)
            assert(!payload.contains("call_id") && !payload.contains("function_call_output"))
            wire.calls[name]!.yield(done)
            try await Responses.waitFor { second.resolve(in: after.channel)?.phase == .finished }
            assert(held.route.resolve(in: after.channel) == firstWorker && wire.calls.count == before + 1)
            print("Deferred clock and worksheet restored, drafted locally and resumed by explicit reply")
            let stopping = try await start("Stop either", parallel: true, both: true)
            store.stop(store.channel.turns.last!.workers[1])
            assert(store.responseWindow == nil && ended == 10)
            assert(!store.allowFinish(stopping) { _ in fatalError() })
            store.enterBackground()
            assert(store.channel.runningCount == 0)
            store.enterForeground()
            print(
                "Paired replies share one allowance, pause unrelated work and restore either completion order"
            )
            for pipe in wire.calls.values { pipe.finish() }
        }
        print(
            "One-response continuation, denied time, expiration, sibling pause, return, tool refusal and replacement passed"
        )
    }
}

extension WorkerChecks {
    private static func checkWorksheet() async throws {
        func step(_ operation: String, _ inputs: String...) -> [String: Any] {
            ["operation": operation, "values": inputs]
        }
        let subtotal = step("sum", "12.50", "7.50")
        let tax = step("percent_of", "8.25", "$1")
        let total = step("sum", "$1", "$2")
        let steps = [subtotal, tax, total]
        let expected = "1. 12.5 + 7.5 = 20\n2. 8.25% of 20 = 1.65\n3. 20 + 1.65 = 21.65"
        let receipt = try Calculation(worksheet: ["steps": steps])
        assert(receipt.value == "21.65" && receipt.equation == expected && !receipt.rounded)
        let comparison = try Calculation(worksheet: [
            "steps": [
                step("average", "18", "2", "4"), step("median", "18", "2", "4"),
                step("percent_change", "$2", "$1"),
            ]
        ])
        assert(
            comparison.equation
                == "1. Average(18, 2, 4) = 8\n2. Median(18, 2, 4) = 4\n3. Change from 4 to 8 = 100%")
        let six = try Calculation(worksheet: [
            "steps": steps + [
                step("percent_change", "100", "75"), step("percent_of", "$4", "8"), step("divide", "$5", "3"),
            ]
        ])
        assert(six.steps?.count == 6 && six.rounded && six.value == "-0.6666666667")
        let old = try JSONDecoder().decode(
            Calculation.self,
            from: Data(
                #"{"expression":"2 + 3","value":"5","rounded":false}"#.utf8))
        assert(old.steps == nil && old.equation == "2 + 3 = 5")
        for bad in [
            [subtotal], Array(repeating: subtotal, count: 7),
            [tax, subtotal], [subtotal, step("sum", "$2", "1")],
            [subtotal, step("sum", "$01", "$1")], [subtotal, step("sum", "$1 + 2", "1")],
            [step("divide", "1", "3"), tax],
            [step("average", "1", "0", "0"), tax],
            [step("median", "0", "0.000001"), tax],
            [step("multiply", "999999999999", "99"), tax],
            [subtotal, step("divide", "$1", "0")],
            [subtotal, ["operation": "sum", "values": ["1", "2"], "text": "extra"]],
        ] {
            rejects { _ = try Calculation(worksheet: ["steps": bad]) }
        }
        rejects { _ = try Calculation(worksheet: ["steps": steps, "action": "extra"]) }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Test")
        store.model = "Current"
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            for valid in [true, false] {
                let question = valid ? "Calculate total after tax" : "Invalid step"
                store.channel.draft = question
                store.submit()
                try await Responses.waitFor { wire.calls[question] != nil }
                let args = try JSONSerialization.data(withJSONObject: [
                    "steps": valid ? steps : [tax, subtotal]
                ])
                let call = [
                    "type": "function_call", "name": "calculate_steps", "namespace": "blot",
                    "arguments": String(decoding: args, as: UTF8.self),
                    "call_id": valid ? "sheet" : "invalid",
                ]
                let event = try JSONSerialization.data(withJSONObject: [
                    "type": "response.completed", "response": ["output": [call]],
                ])
                wire.calls[question]!.yield("data: " + String(decoding: event, as: UTF8.self))
                if valid {
                    try await Responses.waitFor { wire.calls["result-sheet"] != nil }
                    let follow =
                        try JSONSerialization.jsonObject(with: wire.bodies["result-sheet"]!) as! [String: Any]
                    let input = follow["input"] as! [[String: Any]]
                    assert(
                        input.last?["output"] as? String == expected && (follow["tools"] as! [Any]).isEmpty)
                    let saved = Store(localFolder: root).channel.workers.last!
                    assert(saved.readings?.count == 1 && saved.currentReading?.calculation == receipt)
                    wire.calls["result-sheet"]!.yield(
                        #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Total 21.65"}]}]}}"#
                    )
                }
                try await Responses.waitFor { store.channel.runningCount == 0 }
                let worker = Store(localFolder: root).channel.workers.last!
                if valid {
                    assert(worker.phase == .finished && worker.currentReading?.responseCompleted == true)
                } else {
                    assert(worker.phase == .blocked && worker.currentReading == nil && wire.calls.count == 3)
                }
            }
        }
        print(
            "Linked decimal calculations, bounded references, durable receipts and invalid-step withholding passed"
        )
    }

    private static func checkTwoTools() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let clock =
            #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"clock-id"}]}}"#
        let calc =
            #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"calculate","arguments":"{\"operation\":\"sum\",\"values\":[\"3\",\"4\"]}","call_id":"calc-id"}]}}"#
        let done =
            #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Checked."}]}]}}"#
        for mode in ["pair", "duplicate", "third", "withdraw", "ordinary", "retry"] {
            let folder = root.appendingPathComponent(mode)
            let store = Store(localFolder: folder)
            store.accountStatus = .enabled("Test")
            store.model = "Current"
            let wire = StreamWire()
            try await StreamTest.$wire.withValue(wire) {
                store.channel.draft = "Check"
                store.channel.parallelReview = mode == "pair"
                store.channel.setPreference("Be brief")
                store.reviewDraft()
                let id = store.draftReview!.id
                let choices = RequestChoices(allowSecondTool: true)
                if mode == "ordinary" {
                    store.dismissDraftReview()
                    store.confirmDraft(id, choices: choices)
                    store.submit()
                } else {
                    store.confirmDraft(id, choices: choices)
                }
                try await Responses.waitFor { wire.calls["Check"] != nil }
                wire.calls["Check"]!.yield(clock)
                try await Responses.waitFor { wire.calls["result-clock-id"] != nil }
                let second =
                    try JSONSerialization.jsonObject(with: wire.bodies["result-clock-id"]!) as! [String: Any]
                // Without the second check, only one Calendar or Reminders read may follow the clock.
                let offered = (second["tools"] as! [[String: Any]]).flatMap {
                    ($0["tools"] as! [[String: Any]]).map { $0["name"] as! String }
                }
                assert((offered == ["calendar_events", "reminders"]) == (mode == "ordinary"))
                assert(offered.contains("calculate") == (mode != "ordinary"))
                if mode == "withdraw" { store.channel.setPreference("") }
                let step =
                    mode == "duplicate" ? calc.replacingOccurrences(of: "calc-id", with: "clock-id") : calc
                wire.calls["result-clock-id"]!.yield(step)
                if ["ordinary", "withdraw", "duplicate"].contains(mode) {
                    try await Responses.waitFor { store.channel.runningCount == 0 }
                    let blocked = store.channel.workers[0]
                    assert(blocked.phase == .blocked && blocked.readings?.count == 1 && wire.calls.count == 2)
                    assert(blocked.currentReading?.followUpWithheld != true)
                    return
                }
                try await Responses.waitFor { wire.calls["result-calc-id"] != nil }
                let final =
                    try JSONSerialization.jsonObject(with: wire.bodies["result-calc-id"]!) as! [String: Any]
                let input = final["input"] as! [[String: Any]]
                assert((final["tools"] as! [Any]).isEmpty && final["parallel_tool_calls"] == nil)
                assert(
                    input.compactMap { $0["call_id"] as? String } == [
                        "clock-id", "clock-id", "calc-id", "calc-id",
                    ])
                assert(input.last?["output"] as? String == "3 + 4 = 7")
                let restored = Store(localFolder: folder)
                let paused = restored.channel.workers[0]
                assert(paused.phase == .paused && paused.readings?.count == 2)
                assert(
                    paused.readings?.first?.responseCompleted == true
                        && paused.currentReading?.responseCompleted == false)
                let archived = String(decoding: try JSONEncoder().encode(restored.state), as: UTF8.self)
                assert(!archived.contains("clock-id") && !archived.contains("calc-id"))
                if mode == "pair" {
                    wire.calls["Check-review"]!.yield(done)
                    wire.calls["result-calc-id"]!.yield(done)
                    try await Responses.waitFor { store.channel.runningCount == 0 }
                    let saved = Store(localFolder: folder).channel.workers
                    assert(saved.allSatisfy { $0.phase == .finished && $0.answer == "Checked." })
                    assert(
                        saved[0].readings?.allSatisfy { $0.responseCompleted } == true
                            && saved[1].readings == nil)
                } else if mode == "third" {
                    wire.calls["result-calc-id"]!.yield(
                        clock.replacingOccurrences(of: "clock-id", with: "extra"))
                    try await Responses.waitFor { store.channel.runningCount == 0 }
                    assert(store.channel.workers[0].phase == .blocked && wire.calls.count == 3)
                } else {
                    wire.calls["result-calc-id"]!.finish()
                    try await Responses.waitFor { store.channel.runningCount == 0 }
                    let blocked = store.channel.workers[0]
                    store.reviewRetry(blocked, in: store.channel.turns[0].id)
                    let review = store.pendingReview!
                    wire.calls.removeAll()
                    store.confirmReview(review.id, choices: choices, answerVersion: review.answerVersion)
                    try await Responses.waitFor { wire.calls["Check"] != nil }
                    let old = store.channel.workers[0].attempts!.last!
                    assert(
                        old.reading == blocked.readings?.first && old.secondReading == blocked.currentReading)
                    wire.calls["Check"]!.yield(clock)
                    try await Responses.waitFor { wire.calls["result-clock-id"] != nil }
                    let retry =
                        try JSONSerialization.jsonObject(with: wire.bodies["result-clock-id"]!)
                        as! [String: Any]
                    let again = (retry["tools"] as! [[String: Any]]).flatMap {
                        ($0["tools"] as! [[String: Any]]).map { $0["name"] as! String }
                    }
                    assert(again == ["calendar_events", "reminders"])
                    wire.calls["result-clock-id"]!.yield(done)
                    try await Responses.waitFor { store.channel.runningCount == 0 }
                    assert(store.channel.workers[0].readings?.count == 1)
                }
            }
        }
        print(
            "Two sequential device checks preserved worker isolation, exact call order, context withdrawal, capped retries and receipts"
        )
    }

    static func checkCalculation() async throws {
        try await checkTwoTools()
        try await checkWorksheet()
        func calculate(_ operation: String, _ values: [String]) throws -> Calculation {
            try Calculation(arguments: ["operation": operation, "values": values])
        }
        for (operation, values, expected) in [
            ("sum", ["0.1", "0.2", "-0.01"], "0.29"),
            ("average", Array(repeating: "999999999999.999999", count: 20), "999999999999.999999"),
            ("median", ["-8", "10", "-1", "2"], "0.5"),
            ("median", ["0.000001", "0"], "0.0000005"),
            ("median", ["9", "2", "2", "8", "-1"], "2"),
            ("subtract", ["2", "3"], "-1"),
            ("multiply", ["0.000001", "0.000001"], "0.000000000001"),
            ("divide", ["1", "8"], "0.125"),
            ("percent_of", ["8.25", "120"], "9.9"),
            ("percent_change", ["80", "60"], "-25%"),
        ] {
            let result = try calculate(operation, values)
            assert(result.value == expected && !result.rounded)
        }
        let repeating = try calculate("divide", ["1", "3"])
        assert(repeating.rounded && repeating.value == "0.3333333333")
        let tiny = try calculate("divide", ["0.000001", "999999999999"])
        assert(tiny.value != "0" && tiny.rounded)
        for (operation, values) in [
            ("average", ["1"]), ("median", Array(repeating: "9", count: 21)),
            ("sum", ["1"]), ("sum", Array(repeating: "1", count: 21)), ("divide", ["1", "-0"]),
            ("percent_change", ["0", "20"]), ("percent_change", ["-1", "3"]),
            ("multiply", ["1", "2", "3"]), ("evaluate", ["2", "3"]),
            ("sum", ["1e99", "2"]), ("sum", ["1234567890123", "0"]), ("sum", ["0.0000001", "2"]),
            ("sum", ["1+2", "2"]), ("sum", ["1", "NaN"]), ("sum", ["1", "2\n"]),
        ] {
            rejects { _ = try calculate(operation, values) }
        }
        rejects {
            _ = try Calculation(arguments: ["operation": "sum", "values": ["1", "2"], "source": "elsewhere"])
        }
        let legacy = try JSONDecoder().decode(
            ToolReading.self, from: Data(#"{"instruction":0,"date":0,"responseCompleted":true}"#.utf8))
        assert(legacy.calculation == nil && legacy.responseCompleted && legacy.followUpStarted == nil)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Test")
        store.model = "Current"
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            let question = "Check this total"
            store.channel.draft = question
            store.submit()
            try await Responses.waitFor { wire.calls[question] != nil }
            let request = try JSONSerialization.jsonObject(with: wire.bodies[question]!) as! [String: Any]
            let groups = request["tools"] as! [[String: Any]]
            let functions = groups[0]["tools"] as! [[String: Any]]
            assert(
                functions.compactMap { $0["name"] as? String } == [
                    "utc_now", "calculate", "calculate_steps", "calendar_events", "reminders",
                ])
            let event =
                #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"calculate","arguments":"{\"operation\":\"sum\",\"values\":[\"0.1\",\"0.2\"]}","call_id":"calc"}]}}"#
            wire.calls[question]!.yield(event)
            try await Responses.waitFor { wire.calls["result-calc"] != nil }
            let second = try JSONSerialization.jsonObject(with: wire.bodies["result-calc"]!) as! [String: Any]
            let input = second["input"] as! [[String: Any]]
            assert((second["tools"] as! [Any]).isEmpty)
            let saved = Store(localFolder: root).channel.workers[0].readings!.first!
            assert(!saved.responseCompleted && saved.calculation?.equation == "0.1 + 0.2 = 0.3")
            assert(input.last?["output"] as? String == saved.calculation?.equation)
            let initial = store.channel.workers[0].responseStarted
            assert(initial != nil && saved.followUpStarted == nil)
            assert(Store(localFolder: root).channel.workers[0].deliveryNotice.contains("uncertain"))
            let acknowledgement =
                #"data: {"type":"response.in_progress","response":{"id":"private-follow-up"}}"#
            wire.calls["result-calc"]!.yield(acknowledgement)
            try await Responses.waitFor { store.channel.workers[0].currentReading?.followUpStarted != nil }
            let recovered = Store(localFolder: root)
            let interrupted = recovered.channel.workers[0]
            assert(interrupted.responseStarted == initial && interrupted.phase == .paused)
            assert(
                interrupted.currentReading?.followUpStarted
                    == store.channel.workers[0].currentReading?.followUpStarted)
            assert(interrupted.note.contains("started the follow-up") && interrupted.canRetry)
            let persisted = String(decoding: try JSONEncoder().encode(recovered.state), as: UTF8.self)
            assert(!persisted.contains("private-follow-up"))
            var retryChannel = recovered.channel
            let retry = retryChannel.retry(interrupted, in: retryChannel.turns[0].id)!
            assert(retry.currentReading == nil && retry.responseStarted == nil)
            assert(retry.attempts?.last?.reading == interrupted.currentReading && wire.calls.count == 2)
            wire.calls["result-calc"]!.yield(acknowledgement)
            wire.calls["result-calc"]!.yield(
                #"data: {"type":"response.completed","response":{"id":"private-follow-up","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"The total is 0.3."}]}]}}"#
            )
            try await Responses.waitFor { store.channel.runningCount == 0 }
            assert(store.channel.workers[0].readings?.first?.responseCompleted == true)
            assert(
                store.channel.workers[0].currentReading?.followUpStarted
                    == interrupted.currentReading?.followUpStarted)
            assert(store.channel.workers[0].phase == .finished)
            let lost = "Check another total"
            store.channel.draft = lost
            store.submit()
            try await Responses.waitFor { wire.calls[lost] != nil }
            wire.calls[lost]!.yield(
                event.replacingOccurrences(of: "call_id\":\"calc", with: "call_id\":\"lost"))
            try await Responses.waitFor { wire.calls["result-lost"] != nil }
            wire.calls["result-lost"]!.yield(acknowledgement)
            wire.calls["result-lost"]!.finish()
            try await Responses.waitFor { store.channel.runningCount == 0 }
            let blocked = Store(localFolder: root).channel.workers.last!
            assert(blocked.phase == .paused && blocked.deliveryNotice.contains("started the follow-up"))
            assert(blocked.currentReading?.responseCompleted == false && blocked.answer.isEmpty)
            assert(wire.calls.count == 4)
        }
        print(
            "Local decimal arithmetic, malformed inputs, legacy receipts and two-round worker stream passed")
    }
}

extension WorkerChecks {
    static func checkConversationMove() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        func exchange(_ prompt: String) -> Turn {
            Turn(
                prompt: prompt,
                workers: [
                    Worker(title: prompt, instructions: [prompt], phase: .finished, answer: "About " + prompt)
                ])
        }
        let first = exchange("First")
        var last = exchange("Last")
        last.omitFromContext = true
        let linked = exchange("Remembered")
        let waiting = exchange("Waiting")
        let origin = store.channel.id
        store.channel.turns = [first, linked, waiting, last]
        store.channel.savedItems = [BriefItem(kind: .fact, text: "Keep here", source: linked.id)]
        store.channel.sharingGrant = UUID()
        store.channel.recentMessages = false
        store.channel.muteResults = true
        store.channel.anchor = first.id
        store.channel.recordUpdate(first.workers[0].id)
        store.channel.address(waiting.workers[0].id)
        store.channel.draft = "Parked"
        store.channel.address(nil)
        store.channel.draft = "Stay"
        let preview = ConversationMove(store.state, startingAt: last.id)!
        assert(preview.turns == [first, last])
        assert(ConversationMove(store.state, startingAt: linked.id) == nil)
        let ids = Set([last.id, first.id])
        func move() throws { try store.moveConversation(preview, selected: ids, named: " New place ") }
        rejects { try store.moveConversation(preview, selected: [first.id], named: "Elsewhere") }
        rejects { try store.moveConversation(preview, selected: ids, named: store.channel.name) }
        store.state.owner = UUID()
        rejects { try move() }
        store.state.owner = nil
        store.channel.turns[0].workers[0].answer = "Revised"
        rejects { try move() }
        store.channel.turns[0] = first
        let link = ResultSummary(origin: store.channel, turn: first, worker: first.workers[0], local: false)
            .link
        var other = Channel(name: "Other")
        other.reference = link
        store.state.channels.append(other)
        rejects { try move() }
        store.state.channels[1].reference = nil
        var dependent = exchange("Uses first")
        dependent.workers[0].reference = link
        store.state.channels[1].turns = [dependent]
        rejects { try move() }
        store.state.channels[1].turns = []
        assert(store.channel.turns.count == 4)
        try move()
        rejects { try move() }
        let saved = Store(localFolder: folder)
        assert(saved.channel.name == "New place" && saved.channel.turns == [first, last])
        assert(saved.channel.anchor == last.id && saved.channel.sharingGrant == nil)
        assert(!saved.channel.usesRecentMessages && saved.channel.muteResults == true)
        assert(saved.channel.brief.isEmpty && saved.channel.emptyComposer)
        saved.open(origin)
        assert(saved.channel.turns == [linked, waiting] && saved.channel.draft == "Stay")
        assert(saved.channel.anchor == nil && saved.channel.changes.isEmpty && saved.channel.validBrief)
        saved.channel.address(waiting.workers[0].id)
        assert(saved.channel.draft == "Parked")
    }
}

extension WorkerChecks {
    static func checkSpecialists() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.model = "Fixture"
        store.accountStatus = .enabled("Fixture")
        let home = SpecialistHome(store.channel, owner: store.state.owner)
        let worker = Worker(
            title: "Original", instructions: ["Private question", "Start with risks"],
            phase: .finished, answer: "Unrelated answer")
        let source = Turn(prompt: "Private question", workers: [worker])
        store.channel.turns = [source]
        store.channel.savedItems = [BriefItem(kind: .fact, text: "Private background", shared: true)]
        store.channel.preference = "Other preference"
        store.channel.draft = "Unsent general draft"
        store.channel.passage = try Passage(name: "File", bytes: Data("Private file".utf8))
        let route = WorkerRoute(channel: home.channel, turn: source.id, worker: worker.id)
        let profile = Specialist(
            name: "Mira", role: "Find hidden assumptions", preferences: "Start with risks")
        rejects {
            try store.editSpecialist(
                in: home, replacing: nil, with: profile, source: route, generation: UUID())
        }
        try store.editSpecialist(
            in: home, replacing: nil, with: profile, source: route, generation: worker.generation)
        rejects {
            try store.editSpecialist(
                in: home, replacing: nil, with: Specialist(name: "mira", role: "Duplicate"), source: route,
                generation: worker.generation)
        }
        var duplicate = store.state
        duplicate.channels[0].specialists = [profile, profile]
        rejects { try duplicate.restore() }
        var orphaned = store.state
        orphaned.channels[0].specialistDrafts = [UUID(): "Unknown recipient"]
        rejects { try orphaned.restore() }
        assert(!Specialist(name: "  ", role: "x").valid && !Specialist(name: "Name", role: "").valid)
        assert(Responses.calls.isEmpty && store.channel.turns.count == 1)
        assert(store.createChannel(named: "Elsewhere"))
        store.channel.draft = "Keep here"
        let other = store.channel.id
        store.writeSpecialistDraft("Assess this", profile: profile, in: home)
        let stale = store.specialistRequest(profile, in: home)!
        store.model = "Different"
        rejects { _ = try store.startSpecialist(stale) }
        store.model = "Fixture"
        store.writeSpecialistDraft("Assess again", profile: profile, in: home)
        rejects { _ = try store.startSpecialist(stale) }
        store.state.owner = UUID()
        assert(store.specialistRequest(profile, in: home) == nil)
        store.state.owner = nil
        assert(store.save())
        let restored = Store(localFolder: root)
        restored.model = "Fixture"
        restored.accountStatus = .enabled("Fixture")
        let request = restored.specialistRequest(profile, in: home)!
        let assigned = try restored.startSpecialist(request)
        rejects { _ = try restored.startSpecialist(request) }
        try await Responses.waitFor { Responses.calls[request.message] != nil }
        let pending = Responses.calls[request.message]!
        assert(pending.preference.isEmpty)
        assert(
            pending.input == [
                ["role": "user", "content": profile.context], ["role": "user", "content": "Assess again"],
            ])
        assert(restored.channel.draft == "Unsent general draft" && restored.channel.passage != nil)
        assert(restored.state.channels.first { $0.id == other }?.draft == "Keep here")
        assert(restored.channel.specialistThreads(profile.id) == [assigned])
        let changed = Specialist(id: profile.id, name: "Ada", role: "New instructions")
        try restored.editSpecialist(in: home, replacing: profile, with: changed)
        Responses.finish(request.message, "A risk")
        try await Responses.waitFor { assigned.resolve(in: restored.channel)?.phase == .finished }
        let previous = assigned.resolve(in: restored.channel)!
        assert(previous.title == "Mira" && previous.specialist == profile)
        assert(!restored.channel.recentExchanges().contains(previous))
        restored.channel.setReply("Explain", for: previous.id)
        restored.submitReply(assigned, generation: previous.generation)
        try await Responses.waitFor { Responses.calls["Explain"] != nil }
        let reply = Responses.calls["Explain"]!
        assert(
            reply.input.compactMap { $0["content"] } == [
                profile.context, "Assess again", "A risk", "Explain",
            ])
        assert(reply.preference.isEmpty)
        Responses.finish("Explain", "Explanation")
        try await Responses.waitFor { assigned.resolve(in: restored.channel)?.phase == .finished }
        restored.writeSpecialistDraft("New draft", profile: changed, in: home)
        let removed = restored.specialistRequest(changed, in: home)!
        try restored.editSpecialist(in: home, replacing: changed, with: nil)
        rejects { _ = try restored.startSpecialist(removed) }
        let saved = Store(localFolder: root)
        assert(saved.channel.specialists == nil && saved.channel.specialistDrafts?[profile.id] == nil)
        assert(assigned.resolve(in: saved.channel)?.answer == "Explanation")
        assert(saved.channel.draft == "Unsent general draft")

        // Removal must not broaden a resumed thread to ordinary channel context.
        saved.model = "Fixture"
        saved.accountStatus = .enabled("Fixture")
        let thread = assigned.resolve(in: saved.channel)!
        saved.channel.setReply("Check again", for: thread.id)
        saved.submitReply(assigned, generation: thread.generation)
        try await Responses.waitFor { Responses.calls["Check again"] != nil }
        let interrupted = Responses.calls.removeValue(forKey: "Check again")!
        interrupted.deliver("Partial answer")
        interrupted.continuation.resume(throwing: Problem.interrupted)
        try await Responses.waitFor { saved.channel.runningCount == 0 }
        let failed = assigned.resolve(in: saved.channel)!
        saved.reviewRetry(failed, in: assigned.turn)
        let review = saved.pendingReview!
        assert(review.snapshot.preference.isEmpty && review.snapshot.sharedBrief.isEmpty)
        assert(review.conversation == interrupted.input)
        saved.confirmReview(review.id)
        saved.confirmReview(review.id)
        try await Responses.waitFor { Responses.calls["Check again"] != nil }
        let retry = Responses.calls["Check again"]!
        assert(retry.preference.isEmpty && retry.input == interrupted.input)
        assert(retry.input.first?["content"] == profile.context)
        Responses.finish("Check again", "Confirmed")
        try await Responses.waitFor { saved.channel.runningCount == 0 }
        assert(assigned.resolve(in: saved.channel)?.answer == "Confirmed")
        assert(saved.channel.specialists == nil && saved.channel.draft == "Unsent general draft")
        print(
            "Saved specialists isolate assignments, preserve drafts and retain thread history across edits and removal"
        )
    }
}

extension WorkerChecks {
    static func checkLiveComparisonReply() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        var origin = Channel(name: "Elsewhere", sharingGrant: UUID())
        let source = Worker(
            title: "Source", instructions: ["Original"], phase: .finished, answer: "Private quote")
        let sourceTurn = Turn(prompt: "Original", workers: [source])
        origin.turns = [sourceTurn]
        store.state.channels.append(origin)
        store.channel.references = [
            ResultSummary(origin: origin, turn: sourceTurn, worker: source, local: false).link
        ]
        store.channel.parallelReview = true
        store.channel.draft = "Compare this"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let primary = Responses.calls.keys.first { !$0.hasSuffix("-review") }!
        let sibling = primary + "-review"
        Responses.calls[primary]!.deliver("Early quote")
        Responses.calls[sibling]!.deliver("Independent")
        let turn = store.channel.turns[0]
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: turn.workers[0].id)
        store.channel.draft = "Only include totals"
        store.submit()
        let choice = store.direction!
        store.directDraft(choice.id, to: choice.options[0])
        let first = store.pendingReview!
        // Read immediately without yielding to autosave or calling interrupt.
        let beforeConfirm = Store(localFolder: folder)
        assert(beforeConfirm.channel.target == route.worker)
        assert(beforeConfirm.channel.reply(to: route.worker) == "Only include totals")
        assert(beforeConfirm.pendingReview == nil && beforeConfirm.direction == nil)
        assert(beforeConfirm.channel.workers.allSatisfy { $0.phase == .paused })
        assert(beforeConfirm.channel.workers[0].instructions == ["Compare this"])
        assert(first.comparisonAnswer == "Early quote")
        var long = store.channel
        long.turns[0].workers[0].answer += String(repeating: "x", count: 6200) + "Private ending"
        let comparison = first.refreshingAnswer(in: long)!
        assert(
            !comparison.scoped(.init(useAnswerEnding: true)).conversation.description.contains(
                "Private ending"))
        let included = comparison.scoped(.init(includeComparisonAnswer: true, useAnswerEnding: true))
        assert(
            included.conversation.last(where: { $0["role"] == "assistant" })?["content"]?.hasSuffix(
                "Private ending") == true)
        Responses.calls[primary]!.deliver(" plus more")
        store.refreshReplyAnswer(first.id)
        let refreshed = store.pendingReview!
        assert(refreshed.answerVersion != nil && refreshed.comparisonAnswer == "Early quote plus more")
        assert(!refreshed.scoped(.init()).conversation.description.contains("Early quote"))
        let include = RequestChoices(includeComparisonAnswer: true)
        assert(refreshed.scoped(include).conversation.description.contains("Early quote plus more"))
        store.confirmReview(first.id, choices: include)
        assert(store.pendingReview != nil && Responses.calls.count == 2)
        Responses.calls[primary]!.deliver(" unreviewed")
        store.confirmReview(refreshed.id, answerVersion: refreshed.answerVersion)
        try await Responses.waitFor { Responses.calls["Only include totals"] != nil }
        let input = Responses.calls["Only include totals"]!.input
        assert(input == refreshed.scoped(.init()).conversation)
        assert(input.compactMap { $0["content"] }.suffix(2) == ["Compare this", "Only include totals"])
        for excluded in ["Private quote", "Early quote", "Independent", "unreviewed"] {
            assert(!input.description.contains(excluded))
        }
        assert(store.channel.workers[1] == turn.workers[1])
        Responses.finish(primary, "Stale")
        Responses.finish(sibling, " result")
        Responses.finish("Only include totals", "Totals")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let reopened = Store(localFolder: folder)
        let updated = route.resolve(in: reopened.channel)!
        assert(updated.previous == ["Early quote plus more unreviewed"] && updated.answer == "Totals")
        assert(reopened.channel.workers[1].answer == "Independent result" && reopened.pendingReview == nil)
        print("Comparison steering limits the outgoing response while preserving late text and sibling work")
    }
}

extension WorkerChecks {
    static func checkDraftCheckpoints() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        let file = try Passage(name: "Notes", bytes: Data("Evidence".utf8))
        let worker = Worker(title: "Research", instructions: ["Read"], passage: file)
        let turn = Turn(prompt: "Read", workers: [worker])
        store.channel.turns = [turn]
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id)
        store.channel.draft = "Only include totals"
        store.channel.setReply("Thread draft", for: worker.id)
        // A regular file prevents the archive directory from being created.
        try Data("occupied".utf8).write(to: folder)
        store.reviewDraft()
        assert(store.draftReview == nil && store.issue != nil)
        store.issue = nil
        store.chooseDirection()
        assert(store.direction == nil && store.issue != nil)
        store.issue = nil
        store.submitReply(route, generation: worker.generation)
        assert(store.pendingReview == nil && store.issue != nil)
        assert(
            store.channel.draft == "Only include totals"
                && store.channel.reply(to: worker.id) == "Thread draft")
        assert(store.channel.workers == [worker] && Responses.calls.isEmpty)
        try FileManager.default.removeItem(at: folder)
        store.issue = nil
        store.reviewDraft()
        let reviewing = Store(localFolder: folder)
        assert(store.draftReview != nil && reviewing.draftReview == nil)
        assert(reviewing.channel.draft == "Only include totals")
        store.dismissDraftReview()
        store.channel.draft = "Only include this week"
        store.chooseDirection()
        let choosing = Store(localFolder: folder)
        assert(store.direction != nil && choosing.direction == nil)
        assert(choosing.channel.draft == "Only include this week" && choosing.channel.target == nil)
        store.cancelDirection()
        store.channel.setReply("Updated reply", for: worker.id)
        store.submitReply(route, generation: worker.generation)
        let replying = Store(localFolder: folder)
        assert(store.pendingReview != nil && replying.pendingReview == nil)
        assert(replying.channel.draft == "Only include this week")
        assert(replying.channel.reply(to: worker.id) == "Updated reply")
        assert(replying.channel.workers[0].phase == .paused && Responses.calls.isEmpty)
        print("Review checkpoints preserve composer, target and thread drafts without restoring consent")
    }
}

extension WorkerChecks {
    static func checkPrivatePlan() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        let first = Store(localFolder: root)
        let meeting = BriefItem(
            kind: .commitment, text: "Hidden appointment", due: now, calendarCopy: true,
            calendarEnd: now.addingTimeInterval(1200))
        let task = BriefItem(kind: .commitment, text: "Bring notebooks", due: now.addingTimeInterval(900))
        let fact = BriefItem(kind: .fact, text: "Hidden background", shared: true)
        first.channel.savedItems = [meeting, task, fact]
        first.channel.setPreference("Hidden preference")
        let prior = Worker(
            title: "Earlier", instructions: ["Hidden question"], phase: .finished, answer: "Hidden answer")
        first.channel.turns = [Turn(prompt: "Hidden question", workers: [prior])]
        let plan = try DayPlan(
            DayPlan.available(in: first.state, at: now), in: first.state, now: now, timeOnly: [meeting.id])
        try first.prepareDay(plan, now: now)
        let store = Store(localFolder: root)
        assert(store.channel.passage == plan.file && store.channel.draft == plan.prompt)
        assert(store.channel.recentExchanges() == [prior])
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        store.reviewDraft()
        let review = store.draftReview!
        assert(
            review.history.isEmpty && review.snapshot.sharedBrief.isEmpty
                && review.snapshot.preference.isEmpty)
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            store.confirmDraft(review.id, choices: .init())
            try await Responses.waitFor { !wire.calls.isEmpty }
            let body = String(decoding: wire.bodies.values.first!, as: UTF8.self)
            assert(
                !body.contains("Hidden") && body.contains(task.text) && body.contains("Private time block"))
            assert(store.channel.turns.last?.omitFromContext == true)
            assert(store.channel.sharedBrief == [fact] && store.channel.preference == "Hidden preference")
            wire.calls.values.first!.finish()
            try await Responses.waitFor { store.channel.runningCount == 0 }
        }
        print("Time-only plan restored and sent without hidden titles or automatic context")
    }
}

extension WorkerChecks {
    @MainActor static func checkAnswerEnding() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let answer = "Opening marker " + String(repeating: "e\u{301}", count: 6050) + " closing marker"
        let task = Worker(title: "Long report", instructions: ["Report"], phase: .paused, answer: answer)
        let turn = Turn(prompt: "Report", workers: [task])
        store.channel.turns = [turn]
        store.channel.draft = "Unrelated draft"
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: task.id)
        let message = "Continue from the last sentence"
        store.channel.setReply(message, for: task.id)
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            store.submitReply(route, generation: task.generation)
            let review = store.pendingReview!
            assert(review.hasLongAnswer && !review.isComparisonReply && wire.calls.isEmpty)
            let start = review.answerExcerpt(ending: false)!
            let end = review.answerExcerpt(ending: true)!
            assert(
                start.count == 6000 && start.hasPrefix("Opening marker") && !start.contains("closing marker"))
            assert(
                end.count == 6000 && end.hasPrefix("[Earlier text omitted]")
                    && end.hasSuffix("closing marker"))
            let choices = RequestChoices(useAnswerEnding: true)
            assert(review.scoped(choices).conversation[1]["content"] == end)
            assert(review.scoped(.init()).conversation[1]["content"] == start)
            store.dismissReview()
            store.confirmReview(review.id, choices: choices)
            assert(wire.calls.isEmpty && store.channel.reply(to: task.id) == message)
            store.submitReply(route, generation: task.generation)
            let stale = store.pendingReview!
            store.channel.turns[0].workers[0].answer = start + " different ending"
            store.confirmReview(stale.id, choices: choices)
            assert(wire.calls.isEmpty && store.channel.reply(to: task.id) == message)
            store.channel.turns[0].workers[0].answer = answer
            store.submitReply(route, generation: task.generation)
            // The late accent extends the final grapheme of the reviewed answer.
            store.channel.turns[0].workers[0].answer += "\u{301} late words"
            store.confirmReview(store.pendingReview!.id, choices: choices)
            try await Responses.waitFor { wire.calls[message] != nil }
            let request = try JSONSerialization.jsonObject(with: wire.bodies[message]!) as! [String: Any]
            let input = request["input"] as! [[String: String]]
            assert(input == review.scoped(choices).conversation)
            assert(!input.description.contains("Opening marker"))
            wire.calls[message]!.finish()
            try await Responses.waitFor { store.channel.runningCount == 0 }
        }
        let reopened = Store(localFolder: root)
        reopened.accountStatus = .enabled("Fixture")
        reopened.model = "Current"
        let interrupted = route.resolve(in: reopened.channel)!
        assert(interrupted.previous == [answer + "\u{301} late words"])
        assert(interrupted.priorContextAnswer?.text == answer && reopened.channel.draft == "Unrelated draft")
        reopened.reviewRetry(interrupted, in: turn.id)
        let retry = reopened.pendingReview!
        assert(retry.hasLongAnswer && retry.conversation[1]["content"] == String(answer.prefix(6000)))
        assert(
            retry.scoped(.init(useAnswerEnding: true)).conversation[1]["content"]?.hasSuffix("closing marker")
                == true)
        var next = reopened.channel
        next.turns[0].workers[0].answer = "Arrived after opening review"
        next.setReply("Try again", for: task.id)
        let empty = next.revise(task.id, reviewedBytes: 0)!
        assert(empty.priorContextAnswer?.position == 0 && empty.priorContextAnswer?.text == answer)
        assert(empty.previous.last == "Arrived after opening review")
        next.setReply("Keep going", for: task.id)
        let follow = next.revise(task.id)!
        assert(follow.priorContextAnswer?.text == answer)
        assert(!next.context(for: follow).description.contains("Arrived after"))
        next.turns[0].workers[0].answer = "Fresh response"
        next.setReply("Use that", for: task.id)
        assert(next.revise(task.id)?.priorContextAnswer?.text == "Fresh response")
        var invalid = interrupted
        invalid.revisions?[0].reviewedBytes = -1
        assert(invalid.priorContextAnswer == nil)
        invalid.revisions?[0].reviewedBytes = interrupted.previous[0].utf8.count + 1
        assert(invalid.priorContextAnswer == nil)
        print(
            "Reviewed Unicode boundary, empty corrections, serialized retry and full local transcript passed")
    }
}

extension WorkerChecks {
    @MainActor static func checkFormatExample() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        let version = UUID()
        var report = Worker(
            title: "Report", instructions: ["Brief me", "Later correction"],
            phase: .finished, answer: "New private response")
        report.passage = try Passage(name: "Earlier", bytes: Data("Old private file".utf8))
        report.previous = ["Example start " + String(repeating: "a", count: 6050) + "Hidden end"]
        report.answerPositions = [0]
        report.revisions = [RevisionStamp(offset: 0, generation: version, updated: nil, phase: .finished)]
        let sibling = Worker(
            title: "Second", instructions: ["Other"], phase: .finished, answer: "Sibling output")
        let turn = Turn(prompt: "Brief me", workers: [report, sibling])
        let unrelated = Worker(
            title: "Prior", instructions: ["Previous"], phase: .finished, answer: "Allowed history")
        store.channel.turns = [Turn(prompt: "Previous", workers: [unrelated]), turn]
        store.channel.draft = "Another draft"
        let review = store.reminderReview(turn.id, version: version.uuidString)!
        let link = review.sampleLink!
        let origin = store.channel.id
        var plain = link
        plain.formatSample = nil
        assert(store.state.reviewed(plain, in: origin) == nil)
        assert(store.state.reviewed(link, in: UUID()) == nil)
        let saving = store.draftToSave(in: origin)!
        let text = "New report"
        rejects {
            try store.prepareAgain(review, worker: sibling, text: text, saving: saving, includeSample: true)
        }
        try store.prepareAgain(review, worker: report, text: text, saving: saving, includeSample: true)
        let restored = Store(localFolder: root)
        assert(restored.channel.references == [link] && restored.channel.draft == text)
        assert(restored.channel.passage == nil && restored.channel.savedDrafts?.first?.text == saving.text)
        let sample = restored.state.reviewed(link, in: origin)!
        assert(sample.truncated && sample.excerpt.count == 6000 && sample.link == link)
        assert(restored.selectAnswer(link, in: origin, adding: false))
        assert(restored.channel.references.isEmpty)
        assert(restored.selectAnswer(link, in: origin, adding: true))
        restored.accountStatus = .enabled("Fixture")
        restored.model = "Current"
        restored.reviewDraft()
        let draft = restored.draftReview!
        assert(draft.history == [unrelated] && draft.excerpts == [sample])
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            restored.confirmDraft(draft.id, choices: .init())
            try await Responses.waitFor { !wire.bodies.isEmpty }
            let body = try JSONSerialization.jsonObject(with: wire.bodies.values.first!) as! [String: Any]
            let input = body["input"] as! [[String: String]]
            assert(input.last?["content"]?.hasSuffix(sample.excerpt) == true)
            let joined = input.compactMap { $0["content"] }.joined(separator: " ")
            assert(joined.contains("formatting example") && joined.contains("Allowed history"))
            for excluded in [
                "New private response", "Sibling output", "Old private file", "Hidden end",
                "Later correction", "Another draft",
            ] {
                assert(!joined.contains(excluded))
            }
            wire.calls.values.first!.finish()
            try await Responses.waitFor { restored.channel.runningCount == 0 }
        }
        let request = restored.channel.turns.last!.workers[0]
        restored.channel.turns[1].workers[0].revisions = nil
        assert(restored.state.reviewed(link, in: origin) == nil)
        rejects { _ = try restored.state.input(for: request, in: restored.channel) }
        print(
            "Pinned format example, bounded wire excerpt, scoped history, deleted revision and draft recovery passed"
        )
    }
}

extension WorkerChecks {
    @MainActor
    static func checkDirectionScope() async throws {
        enum Action { case question, revision, refresh, withdraw, withdrawRevision }
        for action in [Action.question, .revision, .refresh, .withdraw, .withdrawRevision] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = Store(localFolder: folder)
            store.accountStatus = .enabled("Fixture")
            store.model = "Current"
            let prior = Worker(title: "Earlier", instructions: ["Prior"], phase: .finished, answer: "Known")
            store.channel.turns = [Turn(prompt: "Prior", workers: [prior])]
            for question in ["Other", "Target"] {
                store.channel.draft = question
                store.submit()
            }
            try await Responses.waitFor { Responses.calls.count == 2 }
            let correction = "Only include totals"
            store.channel.draft = correction
            store.submit()
            let picker = store.direction!
            let target = picker.options.first { $0.prompt == "Target" }!
            assert(!picker.hasNewAnswers(in: store.channel))
            Responses.finish("Other", "Private late text")
            try await Responses.waitFor { store.channel.runningCount == 1 }
            assert(picker.hasNewAnswers(in: store.channel))
            Responses.calls["Target"]!.deliver("Current stream")
            switch action {
            case .question: store.directDraft(picker.id, to: nil)
            case .revision: store.directDraft(picker.id, to: target)
            case .refresh:
                store.reviewNewAnswers(picker.id)
                let review = store.draftReview!
                assert(
                    Responses.calls.count == 1
                        && review.history.map(\.answer) == ["Known", "Private late text"])
                Responses.finish("Target", "Later still")
                try await Responses.waitFor { store.channel.runningCount == 0 }
                store.confirmDraft(review.id, choices: .init())
            case .withdraw, .withdrawRevision:
                store.channel.turns[0].omitFromContext = true
                store.directDraft(picker.id, to: action == .withdraw ? nil : target)
                assert(store.issue != nil && store.channel.runningTasks.contains(target))
                assert(
                    store.channel.draft == correction || store.channel.reply(to: target.worker) == correction)
                Responses.finish("Target", "Uninterrupted")
                try await Responses.waitFor { store.channel.runningCount == 0 }
                assert(Responses.calls.isEmpty)
                continue
            }
            try await Responses.waitFor { Responses.calls[correction] != nil }
            let sent = Responses.calls[correction]!.input.compactMap { $0["content"] }.joined(separator: " ")
            assert(sent.contains("Known") && !sent.contains("Later still"))
            assert(sent.contains("Private late text") == (action == .refresh))
            assert(sent.contains("Current stream") == (action == .revision))
            if action != .refresh { Responses.finish("Target", "Final") }
            Responses.finish(correction, "Result")
            try await Responses.waitFor { store.channel.runningCount == 0 }
            assert(Responses.calls.isEmpty && store.channel.turns[1].workers[0].answer == "Private late text")
        }
    }
}

extension WorkerChecks {
    @MainActor
    static func checkMixedCorrection() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        for prompt in ["Other", "Target"] {
            store.channel.draft = prompt
            store.submit()
        }
        try await Responses.waitFor { Responses.calls.count == 2 }
        let history = SavedDraft(text: "Private source question")
        store.channel.savedDrafts = [history]
        let check = RepositoryCheck(
            questionID: history.id, id: UUID(), repo: "example/project",
            window: DateInterval(start: Date.now.addingTimeInterval(-86400), end: Date.now), range: "Today")
        store.channel.repositoryCheck = check
        let job = SnapshotJob(
            id: UUID(), address: BrowserSource.pages[0], channel: store.channel.id, owner: store.state.owner)
        store.channel.draft = "Private browser question"
        try store.reserveSnapshot(job, question: store.draftToSave(in: job.channel))
        store.channel.draft = "Only include recent changes."
        let additions = store.questionAdditions
        assert(additions.count == 2)
        store.chooseDirection(including: additions)
        let stale = store.direction!
        assert(stale.options.count == 2 && stale.questions == additions)
        assert(Store(localFolder: folder).channel.draft == store.channel.draft)
        store.channel.snapshotStopPending = job.id
        store.directToQuestion(stale.id, addition: additions[1])
        assert(
            store.issue != nil && store.direction == nil
                && store.channel.snapshotQuestion == additions[1].original)
        store.issue = nil
        store.channel.snapshotStopPending = nil
        store.chooseDirection(including: additions)
        let picker = store.direction!
        store.directToQuestion(stale.id, addition: additions[0])
        assert(store.direction?.id == picker.id && store.channel.savedDrafts?.contains(history) == true)
        store.directToQuestion(picker.id, addition: additions[1])
        assert(store.direction == nil && store.channel.draft.isEmpty && store.channel.runningCount == 2)
        assert(store.channel.snapshotQuestion?.text == additions[1].combined)
        assert(Store(localFolder: folder).channel.snapshotQuestion?.text == additions[1].combined)
        assert(store.channel.savedDrafts?.contains(history) == true && store.channel.repositoryCheck == check)
        let correction = "Only include totals"
        store.channel.draft = correction
        store.chooseDirection(including: store.questionAdditions)
        let separate = store.direction!
        store.directDraft(separate.id, to: nil)
        assert(store.draftReview?.id == separate.review.id && Responses.calls.count == 2)
        store.dismissDraftReview()
        store.chooseDirection(including: store.questionAdditions)
        let revision = store.direction!
        let target = revision.options.first { $0.prompt == "Target" }!
        store.directDraft(revision.id, to: target)
        try await Responses.waitFor { Responses.calls[correction] != nil }
        let sent = Responses.calls[correction]!.input.compactMap { $0["content"] }.joined(separator: " ")
        assert(!sent.contains("Private") && Responses.calls["Other"] != nil)
        assert(
            store.channel.snapshotQuestion?.text == additions[1].combined
                && store.channel.savedDrafts?.contains(history) == true)
        Responses.finish("Target", "Late text from the superseded request")
        Responses.finish("Other", "Uninterrupted")
        Responses.finish(correction, "Revised")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(Responses.calls.isEmpty)
        assert(store.channel.turns[0].workers[0].answer == "Uninterrupted")
        assert(store.channel.turns[1].workers[0].answer == "Revised")
        print(
            "One correction picker protects two active workers, two private questions and separate send review"
        )
    }

    @MainActor
    static func checkSavedQuestionRouting() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let history = SavedDraft(text: "What changed?")
        store.channel.savedDrafts = [history]
        let check = RepositoryCheck(
            questionID: history.id, id: UUID(), repo: "example/project",
            window: DateInterval(start: Date.now.addingTimeInterval(-86400), end: Date.now), range: "Today")
        store.channel.repositoryCheck = check
        let job = SnapshotJob(
            id: UUID(), address: BrowserSource.pages[0], channel: store.channel.id, owner: store.state.owner)
        store.channel.draft = "When does this expire?"
        try store.reserveSnapshot(job, question: store.draftToSave(in: job.channel)!)
        let saved = store.channel.snapshotQuestion!
        let correction = "Only include changes this week."
        store.channel.draft = correction
        let choices = store.questionAdditions
        assert(choices.count == 2)
        assert(choices[0].original == history && choices[1].original == saved)
        store.submit()
        assert(store.issue != nil && store.channel.turns.isEmpty && store.channel.draft == correction)
        store.issue = nil
        store.channel.snapshotStopPending = job.id
        rejects { try store.addToQuestion(choices[1]) }
        store.submit(keepingSeparate: choices)
        assert(store.issue != nil && store.channel.turns.isEmpty)
        store.channel.snapshotStopPending = nil
        store.state.owner = UUID()
        rejects { try store.addToQuestion(choices[1]) }
        store.state.owner = job.owner
        try store.addToQuestion(choices[1])
        assert(store.channel.snapshotQuestion?.text == choices[1].combined)
        assert(store.channel.savedDrafts?.contains(history) == true && store.channel.draft.isEmpty)
        assert(store.channel.repositoryCheck == check && store.channel.snapshotJob == job)
        store.channel.draft = correction
        rejects { try store.addToQuestion(choices[1]) }
        let current = store.questionAdditions
        store.submit(keepingSeparate: current)
        try await Responses.waitFor { Responses.calls[correction] != nil }
        let input = Responses.calls[correction]!.input.compactMap { $0["content"] }
        assert(!input.contains(where: { $0.contains(history.text) || $0.contains(saved.text) }))
        Responses.finish(correction, "Done")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(store.save())
        let restored = Store(localFolder: folder)
        assert(restored.channel.snapshotQuestion?.text == choices[1].combined)
        assert(restored.channel.savedDrafts?.contains(history) == true)
        print("Concurrent read corrections require a destination and separate sends exclude both questions")
    }
}

extension WorkerChecks {
    @MainActor
    static func checkReadStops() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        store.channel.draft = "Parallel question"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 1 }
        let browser = SnapshotJob(
            id: UUID(), address: BrowserSource.pages[0],
            channel: store.channel.id, owner: store.state.owner)
        try store.reserveSnapshot(browser)
        let history = try PublicHistory("example/project")
        store.channel.draft = "Original question"
        var readingPulls = false
        var cancelled = false
        try store.checkRepository(
            history, in: store.channel.id, saving: store.draftToSave(in: store.channel.id)
        ) { request in
            if request.url!.path.hasSuffix("/pulls") {
                readingPulls = true
                defer { cancelled = Task.isCancelled }
                try await Task.sleep(for: .seconds(10))
            }
            let commits =
                [["sha": String(repeating: "a", count: 40), "commit": ["message": "Saved title"]]]
                as [[String: Any]]
            return (
                try JSONSerialization.data(withJSONObject: commits),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }
        store.channel.draft = "Stop that"
        let review = store.readStops!
        assert(review.check?.repo == history.repo && review.browser == browser)
        store.submit()
        assert(
            store.issue != nil && store.channel.runningCount == 1
                && store.channel.repositoryCheck?.active == true)
        store.issue = nil
        store.channel.draft = "Stop the review"
        store.confirmReadStop(review)
        assert(store.issue != nil && store.browserForStop(review) == nil)
        store.channel.draft = review.command
        let owner = store.state.owner
        store.state.owner = UUID()
        store.confirmReadStop(review)
        assert(store.browserForStop(review) == nil && store.channel.draft == review.command)
        store.state.owner = owner
        // The archive can show linking before the first lookup starts.
        // Wait for the pending read whose cancellation is asserted below.
        try await Responses.waitFor { readingPulls }
        assert(store.channel.repositoryCheck?.stage == .linking)
        store.confirmReadStop(review)
        try await Responses.waitFor { cancelled }
        assert(store.channel.draft.isEmpty && store.channel.runningCount == 1)
        let restored = Store(localFolder: root)
        assert(restored.channel.repositoryCheck?.stage == .paused)
        assert(restored.channel.repositoryCheck?.rows?.first?.title == "Saved title")
        assert(restored.channel.savedDrafts?.first?.text == "Original question")
        assert(restored.channel.snapshotJob == browser && restored.channel.snapshotStopPending == nil)
        store.channel.draft = review.command
        store.confirmReadStop(review)
        assert(store.channel.draft == review.command && store.readStops?.check == nil)
        assert(store.browserForStop(review) == browser && store.channel.draft.isEmpty)
        assert(store.channel.snapshotStopPending == nil && store.channel.runningCount == 1)
        Responses.finish("Parallel question", "Completed normally")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(store.channel.workers.first?.answer == "Completed normally")
        print("Stop choice cancels only the selected public lookup and preserves chat, browser and evidence")
    }
}

extension WorkerChecks {
    static func checkSearchReplies(_ store: Store) async throws {
        store.accountStatus = .enabled("Test")
        store.model = "Current"
        let turn = store.channel.turns.last!
        let search = turn.workers[0]
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: search.id)
        store.channel.draft = "Unrelated draft"
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            for (index, message) in ["Explain that citation", "Separate question"].enumerated() {
                let worker = route.resolve(in: store.channel)!
                store.channel.setReply(message, for: worker.id)
                store.submitReply(route, generation: worker.generation)
                guard let review = store.pendingReview else { fatalError("Search reply skipped review") }
                assert(wire.calls[message] == nil && review.snapshot.preference.isEmpty)
                assert(review.snapshot.sharedBrief.isEmpty && review.snapshot.recentExchanges().isEmpty)
                let choices = RequestChoices(omitSearchAnswer: index == 1)
                let expected = review.scoped(choices).conversation
                if index == 0 {
                    assert(expected.map { $0["content"]! } == ["Public question", search.answer, message])
                    assert(search.answer.contains("https://example.org/report"))
                    store.dismissReview()
                    assert(store.channel.reply(to: worker.id) == message && wire.calls.isEmpty)
                    store.submitReply(route, generation: worker.generation)
                } else {
                    assert(
                        expected.map { $0["content"]! } == [
                            "Public question", "Explain that citation", message,
                        ])
                }
                let active = store.pendingReview!
                store.confirmReview(active.id, choices: choices)
                store.confirmReview(active.id, choices: choices)
                try await Responses.waitFor { wire.calls[message] != nil }
                let data = wire.bodies[message]!
                let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
                assert(body["input"] as? [[String: String]] == expected)
                let payload = String(decoding: data, as: UTF8.self)
                assert(!payload.contains("Private") && !payload.contains("Unrelated draft"))
                assert(!payload.contains("web_search"))
                wire.calls[message]!.yield(
                    #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Explanation"}]}]}}"#
                )
                try await Responses.waitFor { store.channel.runningCount == 0 }
                assert(!store.channel.recentExchanges().contains { $0.id == worker.id })
            }
        }
        assert(wire.calls.count == 2 && store.channel.draft == "Unrelated draft")
        print(
            "Cited search follow-ups match the preview, omit optional text and exclude private channel context"
        )
    }
}

extension WorkerChecks {
    static func checkPreferenceReview() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("A")
        let previous = Turn(prompt: "Original", workers: [])
        let worker = Worker(
            title: "Answer", instructions: ["Question", "Why?"], phase: .finished, answer: "Done")
        let turn = Turn(prompt: "Question", workers: [worker])
        store.channel.turns = [previous, turn]
        store.channel.setPreference("Plain language", from: previous.id)
        let other = Channel(name: "Other")
        store.state.channels.append(other)
        let route = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id)
        for text in [
            "Why?", "Tell Pat", "Use bullets and send this", "Lead with https://example.org",
            "Use a table. Delete the file.", "Only show me @sam", "Keep it short this time",
        ] {
            store.channel.turns[1].workers[0].instructions[1] = text
            assert(store.preferenceReview(route)?.suggestsStyle == false)
        }
        let correction = "Only show changes customers can see. Put the screenshots first."
        store.channel.turns[1].workers[0].instructions[1] = correction
        store.channel.turns[1].workers[0].phase = .running
        assert(store.preferenceReview(route) == nil)
        store.channel.turns[1].workers[0].phase = .finished
        let review = store.preferenceReview(route)!
        assert(review.suggestsStyle && review.previous == "Plain language")
        let edited = "Put screenshots first."
        func reject(undo: Bool = false) {
            do {
                try store.changePreference(review, text: edited, undo: undo)
                fatalError()
            } catch { assert(error is Problem) }
        }
        store.state.selected = other.id
        reject()
        assert(store.channel.preference.isEmpty)
        store.state.selected = route.channel
        store.accountStatus = .enabled("B")
        reject()
        store.accountStatus = .enabled("A")
        store.channel.turns[1].workers[0].generation = UUID()
        reject()
        store.channel.turns[1].workers[0].generation = worker.generation
        let visited = store.channel.visited
        store.channel.visited = Date(timeIntervalSinceReferenceDate: .infinity)
        reject()
        assert(store.channel.preference == review.previous)
        store.channel.visited = visited
        try store.changePreference(review, text: " " + edited)
        reject()
        let saved = Store(localFolder: root)
        assert(saved.channel.preference == edited && saved.channel.preferenceSource == turn.id)
        assert(
            saved.state.channels[1].preference.isEmpty
                && saved.channel.turns[1].workers[0].instructions.last == correction)
        store.channel.setPreference("Later edit")
        reject(undo: true)
        assert(store.channel.preference == "Later edit")
        store.channel.setPreference(edited, from: turn.id)
        try store.changePreference(review, text: edited, undo: true)
        let restored = Store(localFolder: root)
        assert(
            restored.channel.preference == review.previous && restored.channel.preferenceSource == previous.id
        )
        print("Reviewed corrections, scoped preference edits, rollback and undo passed")
    }
}
