import Foundation

// Only the command-line test executable compiles this file. The iOS target uses Combine,
// the Keychain account and URLSession. No construction of a live credential is possible here.
#if !canImport(Combine)
    protocol ObservableObject: AnyObject {}
    @propertyWrapper struct Published<Value> {
        var wrappedValue: Value
    }
#endif

actor Account: PlanGrant {
    func label() throws -> String? { nil }
    func disconnect() throws {}
    func access() throws -> String { fatalError("Unexpected network request") }
}

@MainActor
private enum Responses {
    struct Pending {
        let deliver: @MainActor (String) -> Void
        let continuation: CheckedContinuation<Void, Error>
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
        deliver: @escaping @MainActor (String) -> Void
    ) async throws {
        let key =
            input.last!["content"]!
            + (input.first?["role"] == "developer"
                && input.first?["content"]?.hasPrefix("Independently") == true ? "-review" : "")
        // Deliberately allow late delivery after a cancel to exercise generation fencing.
        try await withCheckedThrowingContinuation { continuation in
            Responses.calls[key] = .init(deliver: deliver, continuation: continuation)
        }
        try Task.checkCancellation()
    }
}

@MainActor struct WorkerChecks {
    static func run() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        let origin = store.channel.id
        store.channel.draft = "Check"
        store.submit()
        assert(store.channel.turns.isEmpty && store.channel.draft == "Check")
        store.label = "Fixture"
        store.model = "Fixture"
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let first = store.channel.workers[0]
        let second = store.channel.workers[1]
        store.channel.target = first.id
        store.channel.draft = "Correction"
        store.submit()
        store.channel.draft = "Question"
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 4 }
        store.stop(first)
        Responses.finish("Check", "Late event")
        Responses.finish("Correction", "Accepted")
        try await Responses.waitFor { store.channel.workers[0].phase == .finished }
        assert(store.channel.workers[0].answer == "Accepted")
        assert(store.channel.workers[1].generation == second.generation)
        let travel = Channel(name: "Travel", draft: "Tickets")
        store.state.channels.append(travel)
        store.open(travel.id)
        Responses.finish("Question", "Independent answer")
        try await Responses.waitFor { store.state.channels[0].unread }
        assert(store.channel.draft == "Tickets" && store.channel.turns.isEmpty)
        store.open(origin)
        store.stop(second)
        Responses.finish("Check-review", "Late reviewer")
        assert(store.channel.workers[1].phase == .stopped && store.channel.workers[1].answer.isEmpty)
        store.channel.draft = "Interrupted"
        store.submit()
        try await Responses.waitFor { Responses.calls["Interrupted"] != nil }
        Responses.calls["Interrupted"]!.deliver("Partial")
        store.interrupt()
        Responses.finish("Interrupted", "Ignored")
        let next = Store(localFolder: folder)
        assert(next.channel.workers.last?.answer == "Partial" && next.channel.workers.last?.phase == .paused)
        assert(next.channel.workers[2].answer == "Independent answer")
        assert(next.state.channels[1].draft == "Tickets")
        assert(Responses.calls.isEmpty)
        print(
            "Concurrent store, stale stop, reply generation, channel switch, cancellation and relaunch passed"
        )
    }
}
