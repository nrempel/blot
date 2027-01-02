import Foundation

@MainActor enum SecondMessageChecks {
    static func run() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await checkComposerSend(in: folder.appendingPathComponent("Send"))
        try await checkCancelledBeforeSending(in: folder.appendingPathComponent("Withheld"))
        try await checkOverlappingAnswers(in: folder.appendingPathComponent("Writing"), partial: "Friday")
        try await checkOverlappingAnswers(in: folder.appendingPathComponent("Waiting"), partial: "")
        checkDraftContinuity(in: folder.appendingPathComponent("Drafts"))
        try checkLabels()
        checkExplicitRouting(in: folder.appendingPathComponent("Routing"))
        print("Composer target, draft continuity, independent sends and explicit routing passed")
    }

    private static func checkCancelledBeforeSending(in folder: URL) async throws {
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let first = "Keep this question local"
        let second = "What time is it?"
        // Stay on the main actor until Stop so neither request has started its transport.
        store.channel.draft = first
        store.submit()
        let held = store.channel.workers[0]
        assert(held.requestWithheld == true && store.channel.recentExchanges(includeWriting: true).isEmpty)
        store.channel.draft = second
        store.sendFromComposer()
        store.stop(held)
        try await Responses.waitFor { Responses.calls[second] != nil }
        let stopped = store.channel.workers[0]
        assert(stopped.phase == .stopped && stopped.requestWithheld == true && Responses.calls[first] == nil)
        let users = Responses.calls[second]!.input.filter { $0["role"] == "user" }
        assert(users.compactMap { $0["content"] } == [second])
        Responses.finish(second, "Noon")
        try await Responses.waitFor { store.channel.runningCount == 0 }
    }

    private static func checkOverlappingAnswers(in folder: URL, partial: String) async throws {
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let first = "Plan a weekend trip"
        let second = "Also include the train"
        store.channel.draft = first
        store.submit()
        try await Responses.waitFor { Responses.calls[first] != nil }
        let original = store.channel.workers[0]
        assert(original.requestWithheld != true && original.requestModel != nil)
        assert(store.channel.recentExchanges(includeWriting: true).map(\.id) == [original.id])
        if !partial.isEmpty {
            Responses.calls[first]?.deliver(partial)
            try await Responses.waitFor { store.channel.composerStopAnswer != nil }
        } else {
            store.state.channels[0].turns[0].workers[0].recordResponseStart(.now)
        }
        store.channel.draft = second
        assert(store.channel.composerStopAnswer == nil)
        store.state.planPause = .limit
        store.sendFromComposer()
        assert(store.channel.draft == second && store.channel.runningCount == 1)
        store.state.planPause = nil
        store.sendFromComposer()
        store.sendFromComposer()
        try await Responses.waitFor { Responses.calls[second] != nil }
        let context = [first, partial, second].filter { !$0.isEmpty }
        assert(Responses.calls[second]?.input.suffix(context.count).compactMap { $0["content"] } == context)
        assert(store.channel.turns.map(\.prompt) == [first, second] && store.channel.draft.isEmpty)
        assert(store.channel.runningCount == 2 && store.channel.workers[0].generation == original.generation)
        let snapshot = store.channel
        let next = snapshot.workers[1]
        let history = snapshot.automaticHistory(for: next, includeWriting: true)
        assert(history.map(\.answer) == [partial])
        var privateState = store.state
        privateState.channels[0].turns[0].workers[0].requestWithheld = true
        assert(privateState.channels[0].automaticHistory(for: next, includeWriting: true).isEmpty)
        assert((try? privateState.checkContext(for: next, from: snapshot, history: history)) == nil)
        privateState = store.state
        privateState.channels[0].recentMessages = false
        assert(privateState.channels[0].automaticHistory(for: next, includeWriting: true).isEmpty)
        assert((try? privateState.checkContext(for: next, from: snapshot, history: history)) == nil)
        privateState = store.state
        privateState.channels[0].turns[0].omitFromContext = true
        assert(privateState.channels[0].automaticHistory(for: next, includeWriting: true).isEmpty)
        assert((try? privateState.checkContext(for: next, from: snapshot, history: history)) == nil)
        privateState = store.state
        privateState.channels[0].turns[0].workers[0].generation = UUID()
        assert((try? privateState.checkContext(for: next, from: snapshot, history: history)) == nil)
        if !partial.isEmpty {
            privateState = store.state
            privateState.channels[0].turns[0].workers[0].answer = "Replaced answer"
            assert((try? privateState.checkContext(for: next, from: snapshot, history: history)) == nil)
        }

        store.channel.draft = "My next question"
        Responses.finish(first, " evening")
        try await Responses.waitFor { store.channel.runningCount == 1 }
        // A later tool call revalidates the snapshot after the first reply grew.
        try Responses.calls[second]!.readClock(Date())
        Responses.finish(second, "Train at six")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(store.channel.workers.allSatisfy { $0.phase == .finished })
        assert(store.channel.workers.map(\.answer) == [partial + " evening", "Train at six"])
        assert(store.channel.draft == "My next question")
    }

    private static func checkComposerSend(in folder: URL) async throws {
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let assignment = "Investigate trial starts"
        let correction = "Only look at iOS"
        let question = "What does activation mean?"

        store.channel.draft = assignment
        store.channel.parallelReview = true
        store.submit()
        try await Responses.waitFor { Responses.calls.count == 2 }
        let original = store.channel.turns[0]
        let first = original.workers[0]
        let sibling = original.workers[1]

        store.channel.draft = question
        store.channel.address(first.id)
        store.submit()
        assert(store.channel.turns == [original] && store.channel.target == first.id)
        assert(Responses.calls.count == 2)

        store.channel.draft = correction
        store.submit()
        try await Responses.waitFor { Responses.calls[correction] != nil }
        let revisedTurn = store.channel.turns[0]
        let revised = revisedTurn.workers[0]
        assert(revisedTurn.id == original.id && revisedTurn.prompt == assignment)
        assert(revised.id == first.id && revised.generation != first.generation)
        assert(revised.instructions == [assignment, correction] && revised.phase == .running)
        assert(revisedTurn.workers[1] == sibling && sibling.phase == .running)
        assert(store.channel.target == nil && store.channel.draft == question)

        store.submit()
        try await Responses.waitFor { Responses.calls[question] != nil }
        assert(store.channel.turns.count == 2 && store.channel.turns[0] == revisedTurn)
        assert(store.channel.turns[1].prompt == question && store.channel.target == nil)
        assert(store.channel.turns[1].workers.map(\.instructions) == [[question]])
        assert(Set(Responses.calls.keys) == Set([assignment, assignment + "-review", correction, question]))

        Responses.finish(assignment, "Superseded response")
        Responses.finish(assignment + "-review", "Independent result")
        Responses.finish(correction, "iOS result")
        Responses.finish(question, "Ordinary answer")
        try await Responses.waitFor { store.channel.runningCount == 0 }
        assert(store.channel.turns[0].workers.map(\.answer) == ["iOS result", "Independent result"])
    }

    private static func checkDraftContinuity(in folder: URL) {
        let store = Store(localFolder: folder)
        let home = store.channel.id
        let away = Channel(name: "Travel", draft: "Book the early train")
        let worker = Worker(title: "Checkout review", instructions: ["Investigate"])
        let general = "General question"
        let reply = "Only look at iOS\nKeep the date range."
        store.state.channels.append(away)
        store.channel.turns = [Turn(prompt: "Investigate", workers: [worker])]
        store.channel.draft = general
        store.channel.address(worker.id)
        assert(store.channel.draft.isEmpty)
        store.channel.draft = reply

        store.channel.address(nil)
        assert(store.channel.target == nil && store.channel.draft == general)
        store.channel.address(worker.id)
        assert(store.channel.target == worker.id && store.channel.draft == reply)

        store.open(away.id)
        assert(store.channel.draft == away.draft && store.channel.target == nil)
        store.open(home)
        assert(store.channel.target == worker.id && store.channel.draft == reply)

        let restored = Store(localFolder: folder)
        assert(restored.channel.id == home && restored.channel.target == worker.id)
        assert(restored.channel.draft == reply)
        restored.channel.address(nil)
        assert(restored.channel.draft == general && restored.channel.reply(to: worker.id) == reply)
    }

    private static func checkLabels() throws {
        let first = Worker(title: "Checkout review", instructions: ["Investigate"], repo: "sample/project")
        let sibling = Worker(title: "Funnel comparison", instructions: ["Investigate"])
        let file = try Passage(name: "trial notes.txt", bytes: Data("Notes".utf8))
        let duplicate = Worker(title: "checkout review", instructions: ["Compare"], passage: file)
        var channel = Channel(name: "Studio")
        channel.turns = [Turn(prompt: "Investigate", workers: [first, sibling])]
        assert(channel.recipientLabel == nil && channel.composerSendLabel == "Send")
        channel.address(UUID())
        assert(channel.recipientLabel == nil && channel.composerSendLabel == "Send")
        channel.address(first.id)
        assert(channel.recipientLabel == "Checkout review")
        assert(channel.composerSendLabel == "Send to Checkout review")

        channel.turns.append(Turn(prompt: "Compare", workers: [duplicate]))
        assert(channel.recipientLabel == "Checkout review · #1.1 · sample/project")
        assert(channel.composerSendLabel == "Send to Checkout review · #1.1 · sample/project")
        channel.address(duplicate.id)
        assert(channel.recipientLabel == "checkout review · #2 · trial notes.txt")
        channel.turns[1].workers[0].passage = nil
        assert(channel.recipientLabel == "checkout review · #2")
    }

    private static func checkExplicitRouting(in folder: URL) {
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Current"
        let worker = Worker(title: "Checkout review", instructions: ["Investigate"])
        let turn = Turn(prompt: "Investigate", workers: [worker])
        store.channel.turns = [turn]
        store.channel.draft = "Only look at iOS"
        assert(store.channel.suggestsRevision)
        store.submit()
        assert(store.direction?.options.map(\.worker) == [worker.id])
        assert(store.channel.target == nil && store.channel.turns == [turn] && Responses.calls.isEmpty)

        store.cancelDirection()
        store.channel.draft = "Stop the review"
        assert(store.channel.asksWhichTaskToStop && store.channel.stopOptions.count == 1)
        store.submit()
        assert(store.issue == "Choose a task to stop.")
        assert(store.channel.turns == [turn] && store.channel.draft == "Stop the review")
        assert(Responses.calls.isEmpty)
    }
}
