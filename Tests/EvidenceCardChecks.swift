import Foundation

/// Portable checks for evidence cards and work status. See the ownership table in docs/design.md.
enum EvidenceCardChecks {
    @MainActor static func run() async throws {
        let now = Date(timeIntervalSince1970: 5_000)
        let prompt = "What changed in checkout?"
        var worker = Worker(title: "Checkout", instructions: [prompt], answer: "Plan selection changed.")
        let phases: [(Worker.Phase, InkStatus)] = [
            (.running, .working), (.blocked, .needsYou), (.paused, .paused),
            (.finished, .ready), (.partial, .ready), (.stopped, .stopped), (.closed, .stopped),
        ]
        for (phase, word) in phases {
            worker.phase = phase
            assert(WorkStatus(worker: worker, now: now).word == word)
        }

        let active = WorkStatus.resolve(
            phase: .running, fact: "Reading two sources", lastConfirmed: now, now: now, hasEvidence: false)
        assert(active.statusLine == "Working · Reading two sources · just now")
        let waiting = WorkStatus.resolve(
            phase: .paused, fact: "Waiting for the device", lastConfirmed: nil, now: now, hasEvidence: false)
        assert(waiting.statusLine == "Paused · Waiting for the device")
        assert(waiting.age == nil)
        var requestedStop = Worker(title: prompt, instructions: [prompt], phase: .stopped)
        requestedStop.note = requestedStop.stoppedNotice
        assert(WorkStatus(worker: requestedStop, now: now).statusLine == "Stopped · By you")
        requestedStop.answer = "Partial finding"
        assert(WorkStatus(worker: requestedStop, now: now).fact.isEmpty)
        requestedStop.note = "Connection lost"
        assert(WorkStatus(worker: requestedStop, now: now).fact == "Connection lost")
        var permission = Worker(
            title: "Read a page", instructions: [prompt], pageRequest: "example.org", phase: .paused,
            answer: "Partial finding")
        assert(WorkStatus(worker: permission, now: now).word == .needsYou)
        permission.phase = .partial
        assert(WorkStatus(worker: permission, now: now).word == .ready)
        permission.phase = .finished
        assert(WorkStatus(worker: permission, now: now).word == .ready)
        assert(
            WorkStatus(
                worker: Worker(title: "Paused worker", instructions: [prompt], phase: .paused),
                now: now, canRecover: true
            ).word == .needsYou)

        for phase in [Worker.Phase.finished, .partial] {
            worker.phase = phase
            worker.answer = "  "
            worker.coverage = "This week · Partial coverage"
            let failed = WorkStatus(worker: worker, now: now)
            assert(failed.statusLine == "Stopped · Couldn't finish")
            worker.retryable = true
            assert(WorkStatus(worker: worker, now: now).word == .needsYou)
            worker.retryable = nil
        }
        let failureWithOutput = WorkStatus.resolve(
            phase: .finished, fact: "Session failed", lastConfirmed: now, now: now,
            hasEvidence: true, failed: true)
        assert(failureWithOutput.word == .stopped)

        worker.phase = .running
        worker.updated = now.addingTimeInterval(-120)
        var blocker = Worker(title: "Trial counts", instructions: [prompt], phase: .blocked)
        blocker.note = "Analytics access expired"
        var turn = Turn(prompt: prompt, workers: [worker, blocker])
        let stoppingWorkers: Set<UUID> = [worker.generation]
        let stopping = WorkStatus(turn: turn, now: now, stoppingWorkers: stoppingWorkers)
        assert(stopping.isStopping)
        assert(stopping.statusLine == "Working · Stopping… · 2m ago")
        assert(
            stopping.voiceOverLabel(assignment: prompt, action: "Show evidence")
                == "What changed in checkout?, Working, Stopping…, 2m ago, Show evidence")
        turn.workers[0].phase = .stopped
        let stopped = WorkStatus(worker: turn.workers[0], now: now, isStopping: true)
        assert(stopped.word == .stopped && !stopped.isStopping && stopped.fact != "Stopping…")
        assert(WorkStatus(turn: turn, now: now, stoppingWorkers: stoppingWorkers).word == .needsYou)

        worker.phase = .partial
        worker.answer = "Plan selection changed."
        worker.coverage = "This week · Partial coverage"
        worker.repo = "demo/checkout"
        turn.workers = [worker, blocker]
        assert(
            WorkStatus.missingCoverageSummary(for: turn)
                == "Couldn't check · changes outside the reviewed selection in demo/checkout; "
                + "Trial counts: Analytics access expired")
        turn.workers[1].phase = .closed
        assert(WorkStatus.missingCoverageSummary(for: turn)?.contains("Analytics access expired") == true)
        assert(WorkStatus(worker: worker, now: now).word == .ready)
        assert(WorkStatus.missingCoverageSummary(for: Turn(prompt: prompt, workers: [])) == nil)
        assert(WorkStatus(turn: Turn(prompt: prompt, workers: []), now: now).word == .stopped)

        var pageWorker = Worker(title: "Read pages", instructions: [prompt, "Check these pages"])
        pageWorker.readings = [
            ToolReading(
                instruction: 0, date: now,
                page: PageReceipt(host: "old.example.org", url: nil, failure: "Previous attempt failed")),
            ToolReading(
                instruction: 1, date: now,
                page: PageReceipt(host: "missing.example.org", url: nil, failure: "Page unavailable")),
            ToolReading(instruction: 1, date: now, page: PageReceipt(host: "read.example.org", url: nil)),
            ToolReading(instruction: 1, date: now),
        ]
        assert(
            WorkStatus.missingCoverageSummary(for: pageWorker)
                == "Couldn't check · Couldn’t open missing.example.org: Page unavailable")
        pageWorker.readings?.remove(at: 1)
        assert(WorkStatus.missingCoverageSummary(for: pageWorker) == nil)

        let commit = String(repeating: "a", count: 40)
        let url = URL(string: "https://github.com/demo/checkout/commit/" + commit)!
        worker.evidence = [Evidence(id: commit, title: "Checkout change", url: url)]
        let claims = EvidenceClaim.inAnswer("Plan selection changed in commit aaaaaaaa.", worker: worker)
        assert(claims.map(\.isStyledAsLink) == [false, true, false])
        assert(claims[0].attributed.runs.allSatisfy { $0.link == nil })
        assert(claims[1].sourceHost == "github.com" && claims[1].attributed.runs.first?.link == url)
        assert(EvidenceClaim.inAnswer("", worker: worker).isEmpty)
        let unknown = EvidenceClaim.inAnswer("Checkout changed in PR #42.", worker: worker)
        assert(unknown.count == 1 && unknown[0].sourceHost == nil && !unknown[0].isStyledAsLink)
        let closed = EvidenceClaim.inAnswer("Commit aaaaaaaa.", worker: worker, allowLinks: false)
        assert(closed.count == 1 && !closed[0].isStyledAsLink)

        let computer = WorkStatus.resolve(
            phase: .paused, fact: "Browser waiting for sign-in", lastConfirmed: now.addingTimeInterval(-3600),
            now: now, hasEvidence: false, needsChoice: true)
        assert(computer.statusLine == "Needs you · Browser waiting for sign-in · 1h ago")
        let scheduled = WorkStatus.resolve(
            phase: .finished, fact: "Checked all three sources", lastConfirmed: now, now: now,
            hasEvidence: true)
        assert(scheduled.statusLine == "Ready · Checked all three sources · just now")
        print("Evidence card checks passed: five words, stop confirmation, age, coverage and source styling")
    }
}
