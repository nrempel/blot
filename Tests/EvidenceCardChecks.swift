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
        assert(WorkStatus(worker: requestedStop, now: now).statusLine == "Stopped · You stopped this")
        requestedStop.answer = "Partial finding"
        assert(WorkStatus(worker: requestedStop, now: now).fact == "You stopped this")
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

        // Audit every terminal and paused worker state: each produces a short human cause
        // and preserves partial answers with an obvious recovery path.
        // 1. Stopped by user
        var userStopped = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .stopped, answer: "Partial text")
        userStopped.note = userStopped.stoppedNotice
        assert(userStopped.stoppedOnRequest && userStopped.canRetry && userStopped.answer == "Partial text")
        assert(
            WorkStatus(worker: userStopped, now: now).statusLine == "Stopped · You stopped this · just now")

        // 2. Stopped by follow-up (voice interruption + web pages off + replaced by correction)
        var followUpStopped = userStopped
        followUpStopped.voiceInterruptedContext = true
        assert(
            WorkStatus(worker: followUpStopped, now: now).statusLine
                == "Stopped · Stopped by your follow-up · just now")
        var pagesOff = Worker(
            title: "Pages", instructions: ["Read"], updated: now, phase: .stopped,
            note: "Web pages turned off. " + userStopped.stoppedNotice)
        assert(WorkStatus(worker: pagesOff, now: now).fact == "Web pages turned off")
        pagesOff.note = "Replaced by your correction. OpenAI started this response."
        assert(WorkStatus(worker: pagesOff, now: now).fact == "Stopped by your follow-up")

        // 3. App killed / relaunch
        var relaunched = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .paused,
            note: "Interrupted on this iPhone. No automatic retry.", answer: "Partial before kill")
        assert(
            relaunched.canRetry && relaunched.canContinueAnswer && relaunched.answer == "Partial before kill")
        assert(
            WorkStatus(worker: relaunched, now: now).statusLine
                == "Paused · Paused when Blot closed · just now")
        relaunched.note = "Paused when you signed out. Interrupted on this iPhone. No automatic retry."
        assert(WorkStatus(worker: relaunched, now: now).fact == "Paused when you signed out")

        // 4. iOS ended background task
        var bgPaused = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .paused,
            note: "Paused in background at 12:04 PM", answer: "Partial in background")
        bgPaused.retryable = true
        assert(bgPaused.canRetry && bgPaused.canContinueAnswer)
        assert(WorkStatus(worker: bgPaused, now: now).fact == "Paused in background")
        bgPaused.note = "Paused when iOS ended background time."
        assert(WorkStatus(worker: bgPaused, now: now).fact == "Paused when iOS ended background time")

        // 5. Network loss
        var netPaused = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .paused,
            note: "Connection lost at 12:04 PM", answer: "Partial before disconnect")
        netPaused.networkPaused = true
        netPaused.retryable = true
        assert(netPaused.canRetry && netPaused.canContinueAnswer)
        assert(WorkStatus(worker: netPaused, now: now).statusLine == "Paused · Connection lost · just now")
        let offline = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .blocked,
            note: Problem.transport(URLError(.notConnectedToInternet)).message)
        assert(WorkStatus(worker: offline, now: now).fact == "You’re offline")

        // 6. ChatGPT plan limit
        var planLimited = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .paused,
            note: Problem.limit.message, answer: "Partial before limit")
        planLimited.planPaused = true
        planLimited.retryable = true
        assert(planLimited.isPlanPaused && planLimited.answer == "Partial before limit")
        assert(
            WorkStatus(worker: planLimited, now: now).statusLine
                == "Paused · Usage limit reached · just now")

        // 7. Revoked access
        var revoked = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .blocked,
            note: Problem.login.message, answer: "Partial before revoke")
        revoked.lostAccess = "ChatGPT"
        assert(
            WorkStatus(worker: revoked, now: now).statusLine
                == "Needs you · ChatGPT access revoked · just now")

        // 8. Provider error
        var providerErr = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .blocked,
            note: "OpenAI encountered a server error. Check the request before trying again later.",
            answer: "Partial before 500")
        providerErr.retryable = true
        assert(
            providerErr.canRetry && WorkStatus(worker: providerErr, now: now).fact == "OpenAI server error")
        providerErr.note = "OpenAI stopped this response because of a content filter."
        providerErr.retryable = false
        assert(
            !providerErr.canRetry
                && WorkStatus(worker: providerErr, now: now).fact == "Blocked by content filter")

        // 9. Hosted run failure
        var hosted = ComputerTask(prompt: "Run checks")
        hosted.state = .stopped
        hosted.failed = true
        hosted.note = ComputerTask.explain("idle_timeout").note
        assert(hosted.statusSummary == "Stopped · Timed out")
        hosted.note = ComputerTask.explain("internal_error").note
        assert(hosted.statusSummary == "Stopped · Hosted run failed")
        hosted.state = .paused
        hosted.failed = false
        hosted.note = ComputerTask.explain("authentication_error").note
        assert(hosted.statusSummary == "Paused · API key rejected")
        hosted.note = ComputerTask.explain("session_budget_exceeded").note
        assert(hosted.statusSummary == "Paused · Spend limit reached")

        // 10. Withheld request
        var withheld = Worker(
            title: "Test", instructions: ["Test"], updated: now, phase: .paused,
            note: "Paused before sending. No automatic retry.")
        withheld.requestWithheld = true
        assert(withheld.canRetry && WorkStatus(worker: withheld, now: now).fact == "Paused before sending")
        withheld.phase = .stopped
        withheld.note = withheld.stoppedNotice
        assert(WorkStatus(worker: withheld, now: now).fact == "Stopped before sending")
        withheld.phase = .blocked
        withheld.withholdChangedContext()
        assert(WorkStatus(worker: withheld, now: now).fact == "Held for review")

        print(
            "Evidence card checks passed: five words, stop confirmation, age, coverage, all 10 recovery states and source styling"
        )
    }
}
