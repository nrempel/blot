import Foundation

enum ProactiveChecks {
    private static func makeDate(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int,
        timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!
    ) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.date(
            from: DateComponents(
                timeZone: timeZone, year: year, month: month, day: day, hour: hour, minute: minute,
                second: 0)
        )!
    }

    @MainActor static func run() async throws {
        checkAlertLevelsAndBundling()
        checkQuietHoursAndAssignmentLifecycle()
        checkDueRemindersAndRoutines()
        checkPrivacyAndInterruptionLevels()
        checkDeepLinkRouting()
        checkLazyHistoryNotLoaded()
        try await checkPermissionPersistenceAndRouting()
        print(
            "Proactive alerts scheduling, deduplication, lazy-history, privacy and deep-link routing passed"
        )
    }

    private static func checkQuietHoursAndAssignmentLifecycle() {
        let now = makeDate(2027, 1, 11, 23, 0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var channel = Channel(name: "Work")
        channel.alerts = .whenSomethingChanges
        var worker = Worker(title: "Review", instructions: ["Review"])
        worker.phase = .blocked
        let turn = Turn(prompt: "Review this", workers: [worker])
        channel.turns = [turn]
        var workspace = Workspace(channel)
        var scheduler = ProactiveScheduler()
        let hours = QuietHours(enabled: true)
        let pending = scheduler.evaluate(
            workspace: workspace, now: now, inBackground: true, quietHours: hours, calendar: calendar)
        assert(pending.schedule.count == 1)
        assert(pending.schedule[0].deliverAt == makeDate(2027, 1, 12, 7, 0))
        assert(
            workspace.proactiveRoute(for: pending.schedule[0].tap()!)
                == .workerThread(
                    WorkerRoute(channel: channel.id, turn: turn.id, worker: worker.id)))
        let restored = scheduler.evaluate(workspace: workspace, now: now, inBackground: true)
        assert(restored.schedule.count == 1)
        assert(restored.schedule[0].identifier == pending.schedule[0].identifier)
        assert(restored.schedule[0].deliverAt == nil)
        assert(!scheduler.claimAssignmentAlert(channelID: channel.id, turn: turn, now: now))
        workspace.channels[0].turns[0].workers[0].phase = .finished
        assert(scheduler.evaluate(workspace: workspace, now: now, inBackground: true).schedule.isEmpty)
    }

    private static func checkAlertLevelsAndBundling() {
        let now = makeDate(2027, 1, 11, 10, 0)
        var home = Channel(name: "General")
        var research = Channel(name: "Research")

        var finishedA = Worker(title: "Audit A", instructions: ["Audit"], note: "Done")
        finishedA.phase = .finished
        finishedA.answer = "Secret finding: API_KEY=sk-live-123"
        var finishedB = Worker(title: "Audit B", instructions: ["Audit"], note: "Done")
        finishedB.phase = .finished
        finishedB.answer = "Another finished note"
        let finishedTurn = Turn(prompt: "Check private notes", workers: [finishedA, finishedB])

        var blocked = Worker(title: "Deploy", instructions: ["Ship"], note: "Approve release?")
        blocked.phase = .blocked
        let decisionTurn = Turn(prompt: "Prepare release", workers: [blocked])

        research.turns = [finishedTurn, decisionTurn]

        // Default `.inBlotOnly` schedules nothing
        var workspace = Workspace(home)
        workspace.channels.append(research)
        workspace.selected = home.id
        var scheduler = ProactiveScheduler()
        assert(scheduler.evaluate(workspace: workspace, now: now).schedule.isEmpty)

        // `.whenItNeedsMe` alerts only for Needs you items (decisions/blockers), not finished work
        workspace.channels[1].alerts = .whenItNeedsMe
        let needsMePlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(needsMePlan.schedule.count == 1)
        assert(needsMePlan.schedule[0].kind == .needsDecision)
        assert(needsMePlan.schedule[0].itemID == decisionTurn.id)
        assert(needsMePlan.schedule[0].identifier == "assignment.\(decisionTurn.id.uuidString)")
        assert(needsMePlan.schedule[0].attemptID == blocked.generation)
        assert(!needsMePlan.schedule[0].isPassive)

        // Deduplication: re-evaluating does not reschedule the same decision
        assert(scheduler.evaluate(workspace: workspace, now: now).schedule.isEmpty)

        // Upgrading to `.whenSomethingChanges` adds one bundled alert for the finished turn (not per worker)
        workspace.channels[1].alerts = .whenSomethingChanges
        let changesPlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(changesPlan.schedule.count == 1)
        assert(changesPlan.schedule[0].kind == .workFinished)
        assert(changesPlan.schedule[0].itemID == finishedTurn.id)
        assert(changesPlan.schedule[0].identifier == "assignment.\(finishedTurn.id.uuidString)")
        assert(changesPlan.schedule[0].isPassive)

        // Deduplication: re-evaluating schedules nothing
        assert(scheduler.evaluate(workspace: workspace, now: now).schedule.isEmpty)

        // Suppressed turns (e.g. already covered by a manual ResultAlert) never send proactive duplicates
        var suppressedWorker = Worker(title: "Manual", instructions: ["Run"], note: "Need choice")
        suppressedWorker.phase = .blocked
        let suppressedTurn = Turn(prompt: "Manual alert turn", workers: [suppressedWorker])
        workspace.channels[1].turns.append(suppressedTurn)
        assert(
            scheduler.evaluate(
                workspace: workspace, now: now, suppressedTurns: [suppressedTurn.id]
            ).schedule.isEmpty)
        assert(scheduler.evaluate(workspace: workspace, now: now).schedule.isEmpty)

        // New worker generation triggers a fresh alert
        var retried = blocked
        retried.generation = UUID()
        workspace.channels[1].turns[1].workers = [retried]
        let retryPlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(retryPlan.schedule.count == 1)
        assert(retryPlan.schedule[0].attemptID == retried.generation)

        // Muted channel suppresses finished work even under `.whenSomethingChanges`, keeps decisions
        var muted = Channel(name: "Muted")
        muted.alerts = .whenSomethingChanges
        muted.muteResults = true
        var mutedDone = Worker(title: "Done", instructions: ["Go"], note: "Done")
        mutedDone.phase = .finished
        var mutedBlocked = Worker(title: "Blocked", instructions: ["Go"], note: "Need choice")
        mutedBlocked.phase = .blocked
        muted.turns = [
            Turn(prompt: "Done", workers: [mutedDone]),
            Turn(prompt: "Blocked", workers: [mutedBlocked]),
        ]
        workspace.channels.append(muted)
        let mutedPlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(mutedPlan.schedule.count == 1)
        assert(mutedPlan.schedule[0].kind == .needsDecision)

        // Viewing the channel in foreground marks work seen and does not alert
        var seenScheduler = ProactiveScheduler()
        home.alerts = .whenSomethingChanges
        var fgDone = Worker(title: "Quick", instructions: ["Hi"], note: "Done")
        fgDone.phase = .finished
        home.turns = [Turn(prompt: "Hi", workers: [fgDone])]
        var fgWorkspace = Workspace(home)
        fgWorkspace.channels.append(Channel(name: "Other"))
        assert(seenScheduler.evaluate(workspace: fgWorkspace, now: now, inBackground: false).schedule.isEmpty)
        // Switching away later must not alert for work already seen in foreground
        fgWorkspace.selected = fgWorkspace.channels[1].id
        assert(seenScheduler.evaluate(workspace: fgWorkspace, now: now, inBackground: false).schedule.isEmpty)
    }

    private static func checkDueRemindersAndRoutines() {
        let now = makeDate(2027, 1, 11, 10, 0)
        let dueLater = makeDate(2027, 1, 11, 15, 30)
        let home = Channel(name: "General")
        var ops = Channel(name: "Ops")
        ops.alerts = .whenItNeedsMe

        let followUp = BriefItem(kind: .commitment, text: "Send tax receipt", due: dueLater)
        ops.savedItems = [followUp]
        var rule = ReturnCheck(
            repo: "example/ops", owner: nil, attempted: makeDate(2027, 1, 10, 14, 0)
        )
        rule.id = UUID()
        ops.onReturn = rule

        var workspace = Workspace(home)
        workspace.channels.append(ops)
        workspace.selected = home.id

        var scheduler = ProactiveScheduler()
        let first = scheduler.evaluate(workspace: workspace, now: now)
        assert(first.schedule.count == 2)
        assert(first.schedule.allSatisfy { $0.kind == .dueReminder && !$0.isPassive })
        assert(first.schedule.contains { $0.itemID == followUp.reminderID && $0.deliverAt == dueLater })
        assert(first.schedule.contains { $0.itemID == rule.id && $0.deliverAt == rule.next })

        // Re-evaluating with no changes schedules nothing
        assert(scheduler.evaluate(workspace: workspace, now: now).schedule.isEmpty)

        // After delivery time passes, OS has delivered it; re-evaluating must not fire again
        let afterDue = makeDate(2027, 1, 11, 16, 0)
        assert(scheduler.evaluate(workspace: workspace, now: afterDue).schedule.isEmpty)

        // Turning alerts back to `.inBlotOnly` cancels pending scheduled reminders
        var cancelScheduler = ProactiveScheduler()
        _ = cancelScheduler.evaluate(workspace: workspace, now: now)
        workspace.channels[1].alerts = nil
        let turnedOff = cancelScheduler.evaluate(workspace: workspace, now: now)
        assert(turnedOff.schedule.isEmpty)
        assert(turnedOff.cancel.count == 2)

        // Completing a follow-up cancels its pending reminder
        workspace.channels[1].alerts = .whenItNeedsMe
        var completeScheduler = ProactiveScheduler()
        _ = completeScheduler.evaluate(workspace: workspace, now: now)
        workspace.channels[1].savedItems?[0].done = true
        let completed = completeScheduler.evaluate(workspace: workspace, now: now)
        assert(completed.cancel == ["proactive.due.\(followUp.reminderID.uuidString)"])

        // Manual "Alert me when due" suppresses duplicate proactive follow-up alerts
        workspace.channels[1].savedItems?[0].done = false
        var manualScheduler = ProactiveScheduler()
        let suppressedPlan = manualScheduler.evaluate(
            workspace: workspace, now: now, suppressedReminders: [followUp.reminderID])
        assert(suppressedPlan.schedule.count == 1)
        assert(suppressedPlan.schedule[0].itemID == rule.id)
        // Once the manual reminder's due time passes and it is no longer pending, no duplicate fires
        assert(manualScheduler.evaluate(workspace: workspace, now: afterDue).schedule.isEmpty)
        // Installing a manual due alert later cancels an already-scheduled proactive alert
        var laterManualScheduler = ProactiveScheduler()
        _ = laterManualScheduler.evaluate(workspace: workspace, now: now)
        let replaced = laterManualScheduler.evaluate(
            workspace: workspace, now: now, suppressedReminders: [followUp.reminderID])
        assert(replaced.cancel == ["proactive.due.\(followUp.reminderID.uuidString)"])

        // Archiving the channel cancels its pending alerts
        workspace.channels[1].savedItems?[0].done = false
        var archiveScheduler = ProactiveScheduler()
        _ = archiveScheduler.evaluate(workspace: workspace, now: now)
        workspace.channels[1].archived = true
        let archived = archiveScheduler.evaluate(workspace: workspace, now: now)
        assert(archived.cancel.count == 2)
    }

    private static func checkPrivacyAndInterruptionLevels() {
        let now = makeDate(2027, 1, 11, 10, 0)
        var secretChannel = Channel(name: "Project-X-Secret-Name")
        secretChannel.alerts = .whenSomethingChanges

        var doneWorker = Worker(
            title: "Bearer sk-secret-token-999",
            instructions: ["Fetch private payroll"],
            note: "Payroll $450,000"
        )
        doneWorker.phase = .finished
        doneWorker.answer = "CONFIDENTIAL: ssn=123-45-6789 token=ghp_abc123"

        var blockedWorker = Worker(
            title: "Approve wire transfer",
            instructions: ["Wire $10,000"],
            note: "Account 987654321"
        )
        blockedWorker.phase = .blocked

        secretChannel.turns = [
            Turn(prompt: "Private prompt with secret-key", workers: [doneWorker]),
            Turn(prompt: "Another secret prompt", workers: [blockedWorker]),
        ]
        secretChannel.savedItems = [
            BriefItem(
                kind: .commitment,
                text: "Call Dr. Smith about private test results",
                due: makeDate(2027, 1, 11, 11, 0)
            )
        ]

        var workspace = Workspace(Channel(name: "Home"))
        workspace.channels.append(secretChannel)
        var scheduler = ProactiveScheduler()
        let plan = scheduler.evaluate(workspace: workspace, now: now)
        assert(plan.schedule.count == 3)

        let forbidden = [
            "Project-X", "Secret", "sk-secret", "payroll", "CONFIDENTIAL",
            "123-45-6789", "ghp_", "987654321", "Dr. Smith", "wire", "private",
        ]
        for notice in plan.schedule {
            for word in forbidden {
                assert(!notice.body.localizedCaseInsensitiveContains(word))
                assert(!notice.identifier.localizedCaseInsensitiveContains(word))
                for value in notice.userInfo.values {
                    assert(!value.localizedCaseInsensitiveContains(word))
                }
            }
            if notice.kind == .workFinished {
                assert(notice.body == "A result is ready in Blot.")
                assert(notice.isPassive)
            } else {
                assert(notice.body == "A channel needs you.")
                assert(!notice.isPassive)
            }
        }
    }

    private static func checkDeepLinkRouting() {
        var channel = Channel(name: "Ops")
        var doneWorker = Worker(title: "Audit", instructions: ["Audit"], note: "Done")
        doneWorker.phase = .finished
        let doneTurn = Turn(prompt: "Audit", workers: [doneWorker])

        var blockedWorker = Worker(title: "Ship", instructions: ["Ship"], note: "Approve?")
        blockedWorker.phase = .blocked
        let blockedTurn = Turn(prompt: "Ship", workers: [blockedWorker])

        channel.turns = [doneTurn, blockedTurn]
        let followUp = BriefItem(
            kind: .commitment, text: "Check renewal", due: makeDate(2027, 1, 12, 9, 0)
        )
        channel.savedItems = [followUp]
        let routine = ReturnCheck(repo: "example/ops", owner: nil, attempted: makeDate(2027, 1, 11, 9, 0))
        channel.onReturn = routine

        var workspace = Workspace(Channel(name: "Home"))
        workspace.channels.append(channel)

        // Work finished -> exact worker thread when attempt matches, else turn
        let workTap = ReminderTap(
            identifier: "proactive.work.\(doneTurn.id.uuidString)",
            attempt: doneWorker.generation.uuidString
        )!
        assert(
            workspace.proactiveRoute(for: workTap)
                == .workerThread(WorkerRoute(channel: channel.id, turn: doneTurn.id, worker: doneWorker.id)))

        let workTurnTap = ReminderTap(identifier: "proactive.work.\(doneTurn.id.uuidString)")!
        assert(
            workspace.proactiveRoute(for: workTurnTap)
                == .open(.assignment(channelID: channel.id, turnID: doneTurn.id)))

        // Decision -> blocking worker thread, or an explanation if already resolved
        let decisionTap = ReminderTap(
            identifier: "proactive.decision.\(blockedTurn.id.uuidString)",
            attempt: blockedWorker.generation.uuidString
        )!
        assert(
            workspace.proactiveRoute(for: decisionTap)
                == .workerThread(
                    WorkerRoute(channel: channel.id, turn: blockedTurn.id, worker: blockedWorker.id)))

        workspace.channels[1].turns[1].workers[0].phase = .finished
        assert(
            workspace.proactiveRoute(for: decisionTap)
                == .resolved(
                    title: "Decision resolved", detail: "This assignment no longer needs a decision."))

        // Due follow-up -> exact follow-up item, or resolved message when completed
        let dueTap = ReminderTap(identifier: "proactive.due.\(followUp.reminderID.uuidString)")!
        assert(
            workspace.proactiveRoute(for: dueTap)
                == .open(.followUp(channelID: channel.id, itemID: followUp.id)))
        workspace.channels[1].savedItems?[0].done = true
        if case .resolved = workspace.proactiveRoute(for: dueTap) {
        } else {
            assertionFailure("Expected resolved route for completed follow-up")
        }

        // Due routine -> channel routine destination
        let routineTap = ReminderTap(identifier: "proactive.due.\(routine.id.uuidString)")!
        assert(
            workspace.proactiveRoute(for: routineTap)
                == .open(.routine(channelID: channel.id, routineID: routine.id)))

        // Unknown ID -> unavailable (account isolation)
        let foreignTap = ReminderTap(identifier: "proactive.work.\(UUID().uuidString)")!
        assert(workspace.proactiveRoute(for: foreignTap) == .unavailable)
    }

    private static func checkLazyHistoryNotLoaded() {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "blot-proactive-lazy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var quietChannel = Channel(name: "Archived-History")
        quietChannel.alerts = .whenSomethingChanges
        var finished1 = Worker(title: "Old 1", instructions: ["Old"], note: "Done")
        finished1.phase = .finished
        var finished2 = Worker(title: "Old 2", instructions: ["Old"], note: "Done")
        finished2.phase = .finished
        quietChannel.turns = [
            Turn(prompt: "Old question 1", workers: [finished1]),
            Turn(prompt: "Old question 2", workers: [finished2]),
        ]

        var saved = Workspace(Channel(name: "General"))
        saved.channels.append(quietChannel)
        let archive = Archive(file: dir.appending(path: "workspace.json"))
        try! archive.save(saved)

        let lazyArchive = Archive(file: dir.appending(path: "workspace.json"))
        let loaded = try! lazyArchive.loadRecovering(lazyThreshold: 0).workspace
        assert(loaded.channels[1].turnsDeferred)
        assert(lazyArchive.deferredLoads == 0)

        var scheduler = ProactiveScheduler()
        scheduler.markExistingWorkSeen(in: loaded)
        assert(loaded.channels[1].turnsDeferred)
        assert(lazyArchive.deferredLoads == 0)

        let plan = scheduler.evaluate(workspace: loaded, now: makeDate(2027, 1, 11, 10, 0))
        assert(plan.schedule.isEmpty)
        assert(loaded.channels[1].turnsDeferred)
        assert(lazyArchive.deferredLoads == 0)
    }

    @MainActor private static func checkPermissionPersistenceAndRouting() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "blot-proactive-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = Store(localFolder: dir)
        let channelID = store.channel.id
        var promptCount = 0

        // Denied permission keeps alerts off
        do {
            try await store.setChannelAlerts(.whenItNeedsMe, in: channelID) {
                promptCount += 1
                return false
            }
            assertionFailure("Expected denied notification permission to throw")
        } catch {}
        assert(promptCount == 1)
        assert(store.channel.alerts == nil)

        do {
            try await store.setChannelAlerts(.whenItNeedsMe, in: channelID) {
                throw CocoaError(.userCancelled)
            }
            assertionFailure("Expected a permission request error")
        } catch {
            assert(error.localizedDescription == "Couldn't save. Try again.")
        }
        assert(store.channel.alerts == nil)

        // First enable requests permission once
        try await store.setChannelAlerts(.whenItNeedsMe, in: channelID) {
            promptCount += 1
            return true
        }
        assert(promptCount == 2)
        assert(store.channel.alerts == .whenItNeedsMe)

        // Changing between enabled levels does NOT re-request permission
        try await store.setChannelAlerts(.whenSomethingChanges, in: channelID) {
            promptCount += 1
            return true
        }
        assert(promptCount == 2)
        assert(store.channel.alerts == .whenSomethingChanges)
        assert(store.assignmentAlerts == .whenSomethingChanges)
        store.testingDrafts = true
        assert(store.channelAlerts(for: channelID) == .whenSomethingChanges)
        assert(store.assignmentAlerts == .inBlotOnly)
        store.testingDrafts = false

        // Settings persist across relaunch
        let full = dir.appending(path: "full")
        let archive = Archive(file: dir.appending(path: "workspace.json")) { data, url, options in
            if FileManager.default.fileExists(atPath: full.path) { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: url, options: options)
        }
        let reloaded = Store(localFolder: dir, localArchive: archive)
        assert(reloaded.channel.alerts == .whenSomethingChanges)

        // Older builds could mute a channel without clearing its saved level.
        store.channel.muteResults = true
        assert(store.channelAlerts(for: channelID).label(muted: true) == "Results muted")
        do {
            try await store.setChannelAlerts(.whenItNeedsMe, in: channelID) {
                store.channel.alerts = .inBlotOnly
                return true
            }
            assertionFailure("A change during authorization must not be overwritten")
        } catch {
            assert(error.localizedDescription == "This channel changed. Go back and open Alerts again.")
        }
        assert(store.channel.muteResults == true && store.channel.alerts == .inBlotOnly)

        // Turning alerts back to `.inBlotOnly` does NOT request permission and cancels
        // pending OS requests for the active owner without touching another account's requests
        let staleID = "proactive.due.\(UUID().uuidString)"
        let otherAccountID = "proactive.due.\(UUID().uuidString)"
        let otherOwner = UUID()
        let pendingByOwner: [UUID?: Set<String>] = [
            reloaded.state.owner: [staleID],
            otherOwner: [otherAccountID],
        ]
        var relaunchCancelled = [String]()
        reloaded.proactive.pending = { owner, _ in pendingByOwner[owner] ?? [] }
        reloaded.proactive.cancel = { relaunchCancelled.append(contentsOf: $0) }
        try await reloaded.setChannelAlerts(.inBlotOnly, in: channelID) {
            promptCount += 1
            return true
        }
        assert(promptCount == 2)
        assert(reloaded.channel.alerts == .inBlotOnly)
        assert(relaunchCancelled.contains(staleID))
        assert(!relaunchCancelled.contains(otherAccountID))

        // Saving a follow-up automatically reconciles proactive alerts
        var autoScheduled = [ScheduledProactiveNotification]()
        var autoCancelled = [String]()
        reloaded.proactive.pending = { _, _ in [] }
        reloaded.proactive.post = { notice, _ in autoScheduled.append(notice) }
        reloaded.proactive.cancel = { autoCancelled.append(contentsOf: $0) }
        reloaded.proactive.now = { makeDate(2027, 1, 11, 10, 0) }
        try await reloaded.setChannelAlerts(.whenItNeedsMe, in: channelID) { true }
        let futureDue = makeDate(2027, 1, 11, 14, 0)
        let followUp = BriefItem(kind: .commitment, text: "Follow up on build", due: futureDue)
        assert(reloaded.reviseBrief(in: channelID, replacing: nil, with: followUp))
        await reloaded.flushProactiveReconcile()
        assert(autoScheduled.count == 1)
        assert(autoScheduled[0].kind == .dueReminder)
        assert(autoScheduled[0].deliverAt == futureDue)
        var doneFollowUp = followUp
        doneFollowUp.done = true
        assert(reloaded.reviseBrief(in: channelID, replacing: followUp, with: doneFollowUp))
        await reloaded.flushProactiveReconcile()
        assert(autoCancelled == [autoScheduled[0].identifier])

        // Choosing an alert on a muted channel turns it back on and saves the choice
        try await reloaded.setChannelAlerts(.inBlotOnly, in: channelID, muted: true) { false }
        assert(reloaded.channelAlerts(for: channelID).label(muted: true) == "Muted")
        assert(Store(localFolder: dir).channel.muteResults == true)
        assert(!reloaded.setChannelAlerts(.whenSomethingChanges, for: channelID))
        try await reloaded.setChannelAlerts(.whenItNeedsMe, in: channelID) { true }
        assert(reloaded.channel.alerts == .whenItNeedsMe)
        assert(reloaded.channel.muteResults != true)
        assert(Store(localFolder: dir).channel.alerts == .whenItNeedsMe)

        // A refused save says so, keeps the earlier choice and leaves quiet hours alone
        let originalHours = reloaded.quietHours
        defer { reloaded.quietHours = originalHours }
        let hours = QuietHours(enabled: true)
        reloaded.quietHours = hours
        try Data().write(to: full)
        do {
            try await reloaded.setChannelAlerts(.whenSomethingChanges, in: channelID) { true }
            assertionFailure("Expected a refused save to throw")
        } catch {
            assert(error.localizedDescription == "Couldn't save. Try again.")
        }
        try FileManager.default.removeItem(at: full)
        assert(reloaded.issue == nil)
        assert(reloaded.channel.alerts == .whenItNeedsMe)
        assert(reloaded.quietHours == hours)
        try await reloaded.setChannelAlerts(.whenSomethingChanges, in: channelID) { true }
        assert(reloaded.channel.alerts == .whenSomethingChanges)

        // Proactive notification deep links reuse IntentRouting
        var second = Channel(name: "Release")
        var doneWorker = Worker(title: "Checks", instructions: ["Run checks"], note: "All green")
        doneWorker.phase = .finished
        let doneTurn = Turn(prompt: "Verify build", workers: [doneWorker])
        second.turns = [doneTurn]
        reloaded.state.channels.append(second)
        let tap = ReminderTap(identifier: "proactive.work.\(doneTurn.id.uuidString)")!
        assert(IntentRouting.apply(.proactive(tap), to: reloaded))
        assert(reloaded.state.selected == second.id)
        assert(reloaded.channel.anchor == doneTurn.id)
    }
}
