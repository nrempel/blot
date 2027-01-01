import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// One check per row of "Stress cases before expanding the product" in
/// docs/experience-review.md. Every name, prompt and file here is fictional.
extension WorkerChecks {
    static func checkStressCases() async throws {
        try checkStressSameRole()
        try checkStressSavedWorkerScope()
        try checkStressDirectionChange()
        try await checkStressSendTimeout()
        try await checkStressReturnAfterStop()
        checkStressLongReport()
        try await checkStressStaleFile()
        try await checkStressSignOut()
        checkStressArchive()
        checkStressAccessibleControls()
        print("Experience review stress cases passed")
    }

    private static func makeStore() -> (Store, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        return (store, folder)
    }

    /// Row 1: two workers with the same role.
    static func checkStressSameRole() throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let prompt = "Review the trial drop"
        let checkout = Worker(
            title: prompt, instructions: [prompt],
            passage: try Passage(name: "checkout.txt", bytes: Data("Checkout notes".utf8)))
        let funnel = Worker(
            title: prompt, instructions: [prompt],
            passage: try Passage(name: "funnel.txt", bytes: Data("Funnel notes".utf8)))
        store.channel.turns = [
            Turn(prompt: prompt, workers: [checkout]), Turn(prompt: prompt, workers: [funnel]),
        ]
        store.channel.draft = "Stop the review."
        let options = store.channel.stopOptions
        assert(store.channel.asksWhichTaskToStop && options.count == 2)
        assert(Set(options.map(\.label)).count == 2 && Set(options.compactMap(\.source)).count == 2)
        assert(options.allSatisfy { $0.prompt == prompt })
        store.submit()
        assert(store.issue == "Choose a task to stop." && store.channel.runningCount == 2)
        assert(store.channel.draft == "Stop the review.")
        let chosen = options.first { $0.source == "funnel.txt" }!
        store.confirmStop(chosen)
        let workers = store.channel.workers
        assert(workers.first { $0.id == funnel.id }?.phase == .stopped)
        assert(workers.first { $0.id == checkout.id }?.phase == .running)
    }

    /// Row 2: a saved worker is scoped to the channel that owns it.
    static func checkStressSavedWorkerScope() throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let profile = Specialist(name: "Mira", role: "Review checkout copy")
        store.channel.name = "Studio"
        store.channel.specialists = [profile]
        store.channel.specialistDrafts = [profile.id: "Check the trial screen"]
        store.channel.savedItems = [BriefItem(kind: .fact, text: "Private launch date")]
        let earlier = Worker(title: "Earlier", instructions: ["Earlier request"])
        store.channel.turns = [Turn(prompt: "Earlier request", workers: [earlier])]
        store.channel.turns[0].workers[0].phase = .finished
        store.channel.turns[0].workers[0].answer = "Earlier private answer"
        let studio = store.channel
        var travel = Channel(name: "Travel")
        let other = Worker(title: "Trip", instructions: ["Plan the trip"])
        travel.turns = [Turn(prompt: "Plan the trip", workers: [other])]
        store.state.channels.append(travel)
        assert(store.specialistRequest(profile, in: SpecialistHome(studio, owner: store.state.owner)) != nil)
        assert(store.specialistRequest(profile, in: SpecialistHome(travel, owner: store.state.owner)) == nil)
        var worker = Worker(title: profile.name, instructions: ["Check the trial screen"])
        worker.specialist = profile
        let scoped = studio.requestScope(for: worker)
        let context = scoped.context(for: worker).compactMap { $0["content"] }.joined(separator: "\n")
        assert(!context.contains("Earlier private answer") && !context.contains("Private launch date"))
        let route = WorkerRoute(channel: travel.id, turn: travel.turns[0].id, worker: other.id)
        assert(route.resolve(in: studio) == nil && route.resolve(in: travel) == other)
    }

    /// Row 3: direction changes while a device approval is pending.
    static func checkStressDirectionChange() throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        var waiting = Worker(title: "Main answer", instructions: ["When does the trial end?"])
        waiting.phase = .blocked
        waiting.pendingTool = .clock
        waiting.retryable = true
        let sibling = Worker(title: "Independent review", instructions: ["When does the trial end?"])
        let turn = Turn(prompt: "When does the trial end?", workers: [waiting, sibling])
        store.channel.turns = [turn]
        let tap = ReminderTap(
            identifier: "result." + turn.id.uuidString, attempt: waiting.generation.uuidString
        )!
        assert(store.channel.resultThread(for: tap) != nil)
        store.channel.address(waiting.id)
        store.channel.draft = "Use the billing date instead"
        let revised = store.channel.submit()!
        assert(revised.generation != waiting.generation && revised.pendingTool == nil)
        assert(revised.phase == .running && revised.instructions.last == "Use the billing date instead")
        assert(store.channel.turns[0].workers[1] == sibling)
        let stale = WorkerRoute(channel: store.channel.id, turn: turn.id, worker: waiting.id)
        do {
            try store.prepareDeviceReply(stale, worker: waiting, owner: store.state.owner)
            assertionFailure("A stale approval must not prepare a device reply")
        } catch {}
        assert(store.channel.reply(to: waiting.id).isEmpty)
        assert(store.channel.resultThread(for: tap) == nil)
        assert(store.state.reminderDestination(turn.id) == .request(channel: store.channel.id))
    }

    /// Row 4: a send timeout or a double tap never duplicates the request.
    static func checkStressSendTimeout() async throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.channel.draft = "Check stress trial starts"
        store.submit()
        store.submit()
        try await Responses.waitFor { Responses.calls["Check stress trial starts"] != nil }
        assert(store.channel.turns.count == 1 && store.channel.workers.count == 1)
        Responses.calls.removeValue(forKey: "Check stress trial starts")!
            .continuation.resume(throwing: URLError(.timedOut))
        try await Responses.waitFor { store.channel.runningCount == 0 }
        let worker = store.channel.workers[0]
        assert(worker.phase == .blocked && worker.canRetry)
        assert(worker.instructions == ["Check stress trial starts"])
        assert(worker.note.contains("Delivery couldn’t be confirmed"))
        let restored = Store(localFolder: folder)
        let restoredWorker = restored.channel.workers[0]
        assert(restoredWorker.phase == .blocked && restoredWorker.note == worker.note)
        store.reviewRetry(worker, in: store.channel.turns[0].id)
        assert(store.pendingReview != nil && Responses.calls["Check stress trial starts"] == nil)
    }

    /// Row 5: a worker returns after the user stopped it.
    static func checkStressReturnAfterStop() async throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.channel.draft = "Summarize stress changes"
        store.submit()
        try await Responses.waitFor { Responses.calls["Summarize stress changes"] != nil }
        let read = Date(timeIntervalSince1970: 1_800_000_000)
        try Responses.calls["Summarize stress changes"]!.readClock(read)
        Responses.calls["Summarize stress changes"]!.deliver("Two changes")
        store.stop(store.channel.workers[0])
        let stopped = store.channel.workers[0]
        assert(stopped.phase == .stopped && stopped.updated != nil && stopped.note == stopped.stoppedNotice)
        Responses.finish("Summarize stress changes", " and a late ending")
        try await Responses.waitFor { store.channel.workers[0].answer == "Two changes" }
        let final = store.channel.workers[0]
        assert(final.phase == .stopped && final.generation == stopped.generation)
        assert(final.readings?.contains { $0.date == read } == true)
        assert(store.channel.turns.count == 1 && Responses.calls["Summarize stress changes"] == nil)
        assert(Store(localFolder: folder).channel.workers[0] == final)
    }

    /// Row 6: a long report arrives while the user reads history.
    static func checkStressLongReport() {
        let id = UUID()
        let reading = StreamViewport(assignment: id, bytes: 80, running: true, height: 2000, remaining: 900)
        let longer = StreamViewport(
            assignment: id, bytes: 9000, running: false, height: 9000, remaining: 7900
        )
        assert(!longer.shouldFollow(from: reading, scrolling: false, voiceOver: false))
        var channel = Channel(name: "Reports")
        let old = Worker(title: "Earlier", instructions: ["Earlier"])
        let report = Worker(title: "Report", instructions: ["Report"])
        channel.turns = [Turn(prompt: "Earlier", workers: [old]), Turn(prompt: "Report", workers: [report])]
        var state = Workspace(channel)
        let route = WorkerRoute(channel: channel.id, turn: channel.turns[0].id, worker: old.id)
        state.update(report.id, generation: report.generation, reading: route) {
            $0.phase = .finished
            $0.answer = String(repeating: "Long report. ", count: 400)
        }
        assert(state.channels[0].changes.map(\.route.worker) == [report.id])
        assert(state.channels[0].turns[0].workers[0] == old)
    }

    /// Row 7: a missing, stale or inaccessible file.
    static func checkStressStaleFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("plan.txt")
        do {
            _ = try await Passage.read(file)
            assertionFailure("A missing file must not attach")
        } catch {}
        do {
            _ = try await Passage.read(folder)
            assertionFailure("A folder must not attach")
        } catch {}
        try Data("Version one".utf8).write(to: file)
        var channel = Channel(name: "Files")
        channel.passage = try await Passage.read(file)
        channel.draft = "Summarize the plan"
        let first = channel.submit()!
        try Data("Version two".utf8).write(to: file)
        let turn = channel.turns[0].id
        channel.turns[0].workers[0].phase = .stopped
        channel.turns[0].workers[0].retryable = true
        let retried = channel.retry(channel.turns[0].workers[0], in: turn)!
        assert(retried.passage == first.passage && retried.passage?.name == "plan.txt")
        let context = channel.context(for: retried).compactMap { $0["content"] }.joined()
        assert(context.contains("Version one") && !context.contains("Version two"))
        try FileManager.default.removeItem(at: file)
        assert(channel.context(for: retried).compactMap { $0["content"] }.joined().contains("Version one"))
    }

    /// Row 8: the account disconnects during active work.
    static func checkStressSignOut() async throws {
        let (store, folder) = makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        var earlier = Worker(title: "Earlier", instructions: ["Earlier"])
        earlier.phase = .finished
        earlier.answer = "Earlier result"
        store.channel.turns = [Turn(prompt: "Earlier", workers: [earlier])]
        store.channel.draft = "Long stress check"
        store.submit()
        try await Responses.waitFor { Responses.calls["Long stress check"] != nil }
        store.channel.draft = "Keep this draft"
        store.disconnect()
        let paused = store.channel.workers[1]
        assert(store.channel.runningCount == 0 && paused.phase == .paused)
        assert(paused.note.hasPrefix("Paused when you signed out. "))
        Responses.finish("Long stress check", "Late answer")
        try await Responses.waitFor { !store.loading }
        let restored = Store(localFolder: folder)
        assert(restored.channel.workers[1].phase == .paused && restored.channel.workers[1].answer.isEmpty)
        assert(restored.channel.workers[1].note == paused.note && restored.channel.workers[0] == earlier)
        assert(restored.channel.draft == "Keep this draft")
    }

    /// Row 9: a channel with active work is archived.
    static func checkStressArchive() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var studio = Channel(name: "Studio", archived: true, draft: "")
        var waiting = Worker(title: "Reply review", instructions: ["Draft a reply"])
        waiting.phase = .blocked
        waiting.note = "Approve the reply?"
        let running = Worker(title: "Still running", instructions: ["Check the funnel"])
        studio.turns = [
            Turn(prompt: "Draft a reply", workers: [waiting]),
            Turn(prompt: "Check the funnel", workers: [running]),
        ]
        var state = Workspace()
        state.channels.append(studio)
        let sidebar = state.sidebar(at: now)
        assert(sidebar.attention.contains { $0.kind == .blocked && $0.archived && $0.detail == waiting.note })
        assert(sidebar.active.contains { $0.archived && $0.id == studio.turns[1].id })
        assert(state.channels.count == 2)
    }

    /// Row 10: text equivalents for accessibility-sensitive controls.
    static func checkStressAccessibleControls() {
        var channel = Channel(name: "Access")
        let worker = Worker(title: "Main answer", instructions: ["Check"])
        channel.turns = [Turn(prompt: "Check the trial", workers: [worker])]
        channel.draft = "stop"
        assert(Channel.isStop(channel.draft) && channel.stopOptions.count == 1)
        let option = channel.stopOptions[0]
        assert(option.label == "#1" && option.prompt == "Check the trial" && option.worker == worker.id)
        let id = UUID()
        let bottom = StreamViewport(assignment: id, bytes: 10, running: true, height: 800, remaining: 0)
        let grown = StreamViewport(assignment: id, bytes: 90, running: true, height: 900, remaining: 100)
        assert(!grown.shouldFollow(from: bottom, scrolling: false, voiceOver: true))
    }
}
