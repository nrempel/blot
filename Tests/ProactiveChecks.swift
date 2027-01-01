import Foundation

enum ProactiveChecks {
    static func run() async throws {
        checkQuietHours()
        checkSchedulingAndDeduplication()
        checkPrivacy()
        checkDeepLinkRouting()
        try await checkStorePermissionsAndPersistence()
        print(
            "Proactive updates scheduling, deduplication, quiet hours, privacy and deep-link routing passed")
    }

    private static func makeDate(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int,
        timeZone: TimeZone
    ) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.date(
            from: DateComponents(
                timeZone: timeZone, year: year, month: month, day: day, hour: hour, minute: minute, second: 0
            ))!
    }

    private static func checkQuietHours() {
        let pacific = TimeZone(identifier: "America/Los_Angeles")!
        var overnight = QuietHours(
            enabled: true, startMinutes: 22 * 60, endMinutes: 7 * 60,
            timeZoneIdentifier: pacific.identifier)

        let atStart = makeDate(2027, 1, 10, 22, 0, timeZone: pacific)
        let lateNight = makeDate(2027, 1, 10, 23, 30, timeZone: pacific)
        let earlyMorning = makeDate(2027, 1, 11, 2, 15, timeZone: pacific)
        let atEnd = makeDate(2027, 1, 11, 7, 0, timeZone: pacific)
        let afternoon = makeDate(2027, 1, 11, 14, 0, timeZone: pacific)

        assert(overnight.isQuiet(at: atStart))
        assert(overnight.isQuiet(at: lateNight))
        assert(overnight.isQuiet(at: earlyMorning))
        assert(!overnight.isQuiet(at: atEnd))
        assert(!overnight.isQuiet(at: afternoon))

        let expectedEnd = makeDate(2027, 1, 11, 7, 0, timeZone: pacific)
        assert(overnight.nextDeliveryDate(after: lateNight) == expectedEnd)
        assert(overnight.nextDeliveryDate(after: earlyMorning) == expectedEnd)
        assert(overnight.nextDeliveryDate(after: afternoon) == afternoon)

        // Daytime window (13:00–15:00)
        let daytime = QuietHours(
            enabled: true, startMinutes: 13 * 60, endMinutes: 15 * 60,
            timeZoneIdentifier: pacific.identifier)
        let beforeDay = makeDate(2027, 1, 11, 12, 59, timeZone: pacific)
        let duringDay = makeDate(2027, 1, 11, 13, 30, timeZone: pacific)
        let endDay = makeDate(2027, 1, 11, 15, 0, timeZone: pacific)
        assert(!daytime.isQuiet(at: beforeDay))
        assert(daytime.isQuiet(at: duringDay))
        assert(!daytime.isQuiet(at: endDay))
        assert(daytime.nextDeliveryDate(after: duringDay) == endDay)

        // Equal start and end disables quiet window instead of silencing 24/7
        let zeroWidth = QuietHours(
            enabled: true, startMinutes: 22 * 60, endMinutes: 22 * 60,
            timeZoneIdentifier: pacific.identifier)
        assert(!zeroWidth.isQuiet(at: lateNight))
        assert(zeroWidth.nextDeliveryDate(after: lateNight) == lateNight)

        // Disabled quiet hours never defer
        overnight.enabled = false
        assert(!overnight.isQuiet(at: lateNight))
        assert(overnight.nextDeliveryDate(after: lateNight) == lateNight)
    }

    private static func checkSchedulingAndDeduplication() {
        let pacific = TimeZone(identifier: "America/Los_Angeles")!
        let now = makeDate(2027, 1, 11, 14, 0, timeZone: pacific)

        let home = Channel(name: "General")
        var studio = Channel(name: "Studio")
        studio.notifications = ChannelNotifications(
            workFinished: true, needsDecision: true, dueReminders: true)

        // Bundled multi-worker turn: both workers finished -> 1 workFinished notification, not 2
        var w1 = Worker(title: "Checkout review", instructions: ["Check checkout"], note: "Done")
        w1.phase = .finished
        w1.answer = "Two changes found"
        var w2 = Worker(title: "Funnel comparison", instructions: ["Check funnel"], note: "Done")
        w2.phase = .finished
        w2.answer = "Trial starts flat"
        let finishedTurn = Turn(prompt: "Investigate trials", workers: [w1, w2])

        // Decision turn: one worker blocked while sibling is still running -> needsDecision fires
        var blockedWorker = Worker(
            title: "Analytics", instructions: ["Check metrics"], note: "Access expired")
        blockedWorker.phase = .blocked
        let runningWorker = Worker(title: "Release notes", instructions: ["Read notes"], note: "Working")
        let decisionTurn = Turn(prompt: "Compare conversion", workers: [blockedWorker, runningWorker])

        // Future follow-up due during quiet hours (23:00)
        let dueDuringQuiet = makeDate(2027, 1, 11, 23, 0, timeZone: pacific)
        let followUp = BriefItem(kind: .commitment, text: "Renew studio lease", due: dueDuringQuiet)
        studio.savedItems = [followUp]

        // Routine due tomorrow morning (attempted 24h earlier -> next == tomorrow 09:00)
        let routineAttempted = makeDate(2027, 1, 11, 9, 0, timeZone: pacific)
        let routineDue = makeDate(2027, 1, 12, 9, 0, timeZone: pacific)
        let routine = ReturnCheck(
            repo: "example/studio", owner: nil, attempted: routineAttempted, onAppReturn: true)
        studio.onReturn = routine
        studio.turns = [finishedTurn, decisionTurn]

        var workspace = Workspace(home)
        workspace.channels.append(studio)
        workspace.selected = home.id
        workspace.quietHours = QuietHours(
            enabled: true, startMinutes: 22 * 60, endMinutes: 7 * 60,
            timeZoneIdentifier: pacific.identifier)

        var scheduler = ProactiveScheduler()
        let firstPlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(firstPlan.cancel.isEmpty)
        assert(firstPlan.schedule.count == 4)

        let workNotices = firstPlan.schedule.filter { $0.kind == .workFinished }
        assert(workNotices.count == 1)
        assert(workNotices[0].itemID == finishedTurn.id)
        assert(workNotices[0].deliverAt == nil)

        let decisionNotices = firstPlan.schedule.filter { $0.kind == .needsDecision }
        assert(decisionNotices.count == 1)
        assert(decisionNotices[0].itemID == decisionTurn.id)
        assert(decisionNotices[0].attemptID == blockedWorker.generation)
        assert(decisionNotices[0].deliverAt == nil)

        let dueNotices = firstPlan.schedule.filter { $0.kind == .dueReminder }
        assert(dueNotices.count == 2)
        let followUpNotice = dueNotices.first { $0.itemID == followUp.reminderID }!
        // Due at 23:00 during quiet hours -> shifted to 07:00 next morning
        assert(followUpNotice.deliverAt == makeDate(2027, 1, 12, 7, 0, timeZone: pacific))
        let routineNotice = dueNotices.first { $0.itemID == routine.id }!
        assert(routineNotice.deliverAt == routineDue)

        // Deduplication: re-evaluating identical state produces zero schedules and zero cancels
        let duplicatePlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(duplicatePlan.schedule.isEmpty)
        assert(duplicatePlan.cancel.isEmpty)

        // Completing the follow-up cancels its pending notification
        workspace.channels[1].savedItems?[0].done = true
        let afterComplete = scheduler.evaluate(workspace: workspace, now: now)
        assert(afterComplete.schedule.isEmpty)
        assert(afterComplete.cancel == [followUpNotice.identifier])

        // Quiet-hours deferral for workFinished, then cancelling when user opens that channel
        var lateWorker = Worker(title: "Summary", instructions: ["Summarize"], note: "Done")
        lateWorker.phase = .finished
        let lateTurn = Turn(prompt: "Nightly summary", workers: [lateWorker])
        workspace.channels[1].turns.append(lateTurn)
        let night = makeDate(2027, 1, 11, 23, 15, timeZone: pacific)
        let nightPlan = scheduler.evaluate(workspace: workspace, now: night)
        assert(nightPlan.schedule.count == 1)
        assert(nightPlan.schedule[0].kind == .workFinished)
        assert(nightPlan.schedule[0].deliverAt == makeDate(2027, 1, 12, 7, 0, timeZone: pacific))

        // User opens Studio in foreground -> deferred workFinished notification is cancelled
        workspace.selected = studio.id
        let openedPlan = scheduler.evaluate(workspace: workspace, now: night, inBackground: false)
        assert(openedPlan.cancel == [nightPlan.schedule[0].identifier])

        // Muting results suppresses workFinished but keeps needsDecision
        workspace.selected = home.id
        workspace.channels[1].muteResults = true
        var mutedFinished = Worker(title: "Draft", instructions: ["Draft"], note: "Done")
        mutedFinished.phase = .finished
        let mutedTurn = Turn(prompt: "Muted work", workers: [mutedFinished])
        var mutedBlocked = Worker(title: "Approval", instructions: ["Ask"], note: "Blocked")
        mutedBlocked.phase = .blocked
        let mutedDecisionTurn = Turn(prompt: "Needs approval", workers: [mutedBlocked])
        workspace.channels[1].turns.append(contentsOf: [mutedTurn, mutedDecisionTurn])
        let mutedPlan = scheduler.evaluate(workspace: workspace, now: now)
        assert(mutedPlan.schedule.count == 1)
        assert(mutedPlan.schedule[0].kind == .needsDecision)
        assert(mutedPlan.schedule[0].itemID == mutedDecisionTurn.id)

        // Suppressed turn (already delivered via manual ResultAlert) is not duplicated
        // even on a subsequent evaluation with empty suppressedTurns.
        var supWorker = Worker(title: "Review", instructions: ["Review"], note: "Blocked")
        supWorker.phase = .blocked
        let supTurn = Turn(prompt: "Already alerted", workers: [supWorker])
        workspace.channels[1].turns.append(supTurn)
        let suppressedPlan = scheduler.evaluate(
            workspace: workspace, now: now, suppressedTurns: [supTurn.id])
        assert(suppressedPlan.schedule.isEmpty)
        let afterSwitchSuppressed = scheduler.evaluate(workspace: workspace, now: now)
        assert(afterSwitchSuppressed.schedule.isEmpty)

        // Work finished while viewing the channel in foreground is marked seen and
        // does not fire after switching to another channel.
        workspace.selected = studio.id
        workspace.channels[1].muteResults = false
        var seenWorker = Worker(title: "Live", instructions: ["Live"], note: "Done")
        seenWorker.phase = .finished
        workspace.channels[1].turns.append(Turn(prompt: "Watched live", workers: [seenWorker]))
        let whileViewing = scheduler.evaluate(workspace: workspace, now: now, inBackground: false)
        assert(whileViewing.schedule.isEmpty)
        workspace.selected = home.id
        let afterLeaving = scheduler.evaluate(workspace: workspace, now: now, inBackground: false)
        assert(afterLeaving.schedule.isEmpty)

        // Timed alert that already fired (now >= deliverAt) is not re-sent immediately
        // on the next evaluation.
        let pastRoutineTime = makeDate(2027, 1, 12, 9, 5, timeZone: pacific)
        let afterTimedDelivery = scheduler.evaluate(workspace: workspace, now: pastRoutineTime)
        assert(afterTimedDelivery.schedule.isEmpty)

        // Baseline marking prevents replaying historical turns when enabling notifications
        var freshScheduler = ProactiveScheduler()
        freshScheduler.markExistingWorkSeen(in: workspace)
        let afterBaseline = freshScheduler.evaluate(workspace: workspace, now: now)
        assert(afterBaseline.schedule.allSatisfy { $0.kind == .dueReminder })
    }

    private static func checkPrivacy() {
        let secret = "sk-live-SUPER-SECRET-TOKEN-99999"
        let privateChannelName = "Confidential Payroll"
        let privatePrompt = "Send salary breakdown with \(secret)"

        let home = Channel(name: "General")
        var secretChannel = Channel(name: privateChannelName)
        secretChannel.notifications = ChannelNotifications(
            workFinished: true, needsDecision: true, dueReminders: true)
        var worker = Worker(title: "Payroll", instructions: [privatePrompt], note: secret)
        worker.phase = .finished
        worker.answer = "Confidential answer containing \(secret)"
        secretChannel.turns = [Turn(prompt: privatePrompt, workers: [worker])]
        secretChannel.savedItems = [
            BriefItem(kind: .commitment, text: "Rotate \(secret)", due: Date().addingTimeInterval(3600))
        ]

        var workspace = Workspace(home)
        workspace.channels.append(secretChannel)
        workspace.selected = home.id

        var scheduler = ProactiveScheduler()
        let plan = scheduler.evaluate(workspace: workspace, now: Date())
        assert(plan.schedule.count == 2)
        for notice in plan.schedule {
            let serialized = ([notice.identifier, notice.body] + notice.userInfo.values).joined(
                separator: " ")
            assert(!serialized.contains(secret))
            assert(!serialized.contains(privateChannelName))
            assert(!serialized.contains("salary"))
            assert(!serialized.contains("Confidential"))
        }
    }

    private static func checkDeepLinkRouting() {
        let home = Channel(name: "General")
        var studio = Channel(name: "Studio")
        var w1 = Worker(title: "Checkout", instructions: ["Check"], note: "Done")
        w1.phase = .finished
        let workTurn = Turn(prompt: "Check checkout", workers: [w1])

        var blocked = Worker(title: "Analytics", instructions: ["Check"], note: "Blocked")
        blocked.phase = .blocked
        let decisionTurn = Turn(prompt: "Check analytics", workers: [blocked])

        let followUp = BriefItem(
            kind: .commitment, text: "Review renewal", due: Date().addingTimeInterval(3600))
        var doneFollowUp = BriefItem(
            kind: .commitment, text: "Already done", due: Date().addingTimeInterval(3600))
        doneFollowUp.done = true
        studio.savedItems = [followUp, doneFollowUp]

        let routine = ReturnCheck(repo: "example/studio", owner: nil, onAppReturn: true)
        studio.onReturn = routine
        studio.turns = [workTurn, decisionTurn]

        var workspace = Workspace(home)
        workspace.channels.append(studio)

        // Work finished -> exact worker thread
        let workNotice = ProactiveNotification(
            kind: .workFinished, channelID: studio.id, itemID: workTurn.id,
            attemptID: w1.generation, deliverAt: nil, deduplicationKey: "k1")
        let workTap = workNotice.tap()!
        assert(
            workspace.proactiveRoute(for: workTap)
                == .workerThread(WorkerRoute(channel: studio.id, turn: workTurn.id, worker: w1.id)))

        // Work finished with stale/missing attempt -> falls back to exact turn
        let turnOnlyTap = ReminderTap(identifier: workNotice.identifier, attempt: UUID().uuidString)!
        assert(
            workspace.proactiveRoute(for: turnOnlyTap)
                == .turn(channel: studio.id, turn: workTurn.id))

        // Needs decision -> exact blocked worker thread
        let decisionNotice = ProactiveNotification(
            kind: .needsDecision, channelID: studio.id, itemID: decisionTurn.id,
            attemptID: blocked.generation, deliverAt: nil, deduplicationKey: "k2")
        assert(
            workspace.proactiveRoute(for: decisionNotice.tap()!)
                == .workerThread(WorkerRoute(channel: studio.id, turn: decisionTurn.id, worker: blocked.id)))

        // Decision resolved elsewhere -> opens turn showing current state
        workspace.channels[1].turns[1].workers[0].phase = .finished
        assert(
            workspace.proactiveRoute(for: decisionNotice.tap()!)
                == .turn(channel: studio.id, turn: decisionTurn.id))

        // Due follow-up -> exact channel & brief item
        let dueNotice = ProactiveNotification(
            kind: .dueReminder, channelID: studio.id, itemID: followUp.reminderID,
            attemptID: nil, deliverAt: nil, deduplicationKey: "k3")
        assert(
            workspace.proactiveRoute(for: dueNotice.tap()!)
                == .followUp(channel: studio.id, item: followUp.id))

        // Completed follow-up -> resolved message
        let doneNotice = ProactiveNotification(
            kind: .dueReminder, channelID: studio.id, itemID: doneFollowUp.reminderID,
            attemptID: nil, deliverAt: nil, deduplicationKey: "k4")
        assert(
            workspace.proactiveRoute(for: doneNotice.tap()!)
                == .resolved(message: "That follow-up is already complete."))

        // Due routine -> exact channel routine
        let routineNotice = ProactiveNotification(
            kind: .dueReminder, channelID: studio.id, itemID: routine.id,
            attemptID: nil, deliverAt: nil, deduplicationKey: "k5")
        assert(workspace.proactiveRoute(for: routineNotice.tap()!) == .routine(channel: studio.id))

        // Other workspace / unknown ID -> unavailable
        assert(Workspace().proactiveRoute(for: workTap) == .unavailable)

        // Malformed identifiers rejected
        assert(ReminderTap(identifier: "proactive.unknown.\(UUID().uuidString)") == nil)
        assert(ReminderTap(identifier: "proactive.work.not-a-uuid") == nil)
    }

    @MainActor
    private static func checkStorePermissionsAndPersistence() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "blot-proactive-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = Store(localFolder: dir)
        var promptCount = 0
        var posted = [ProactiveNotification]()
        var cancelled = [String]()
        store.postProactive = { notice, _ in posted.append(notice) }
        store.cancelProactive = { cancelled.append(contentsOf: $0) }
        store.proactiveAuthorization = { true }

        let channelID = store.channel.id

        // Setting quiet hours never prompts for notification permission
        let quiet = QuietHours(
            enabled: true, startMinutes: 22 * 60, endMinutes: 7 * 60,
            timeZoneIdentifier: "UTC")
        store.setQuietHours(quiet)
        assert(promptCount == 0)
        assert(store.state.quietHours == quiet)

        // Denied permission keeps notifications off
        do {
            try await store.setChannelNotifications(
                ChannelNotifications(workFinished: true), in: channelID
            ) {
                promptCount += 1
                return false
            }
            assertionFailure("Expected permission denial error")
        } catch {
            assert(promptCount == 1)
            assert(store.channel.notifications == nil)
        }

        // First enable prompts once and saves
        try await store.setChannelNotifications(
            ChannelNotifications(workFinished: true, needsDecision: false, dueReminders: false),
            in: channelID
        ) {
            promptCount += 1
            return true
        }
        assert(promptCount == 2)
        assert(store.channel.notifications?.workFinished == true)

        // Enabling a second toggle does NOT prompt again
        try await store.setChannelNotifications(
            ChannelNotifications(workFinished: true, needsDecision: true, dueReminders: true),
            in: channelID
        ) {
            promptCount += 1
            return true
        }
        assert(promptCount == 2)
        assert(store.channel.notifications?.dueReminders == true)

        // Reload from disk verifies persistence
        let reloaded = Store(localFolder: dir)
        assert(reloaded.state.quietHours == quiet)
        assert(
            reloaded.channel.notifications
                == ChannelNotifications(
                    workFinished: true, needsDecision: true, dueReminders: true))

        // Disabling all updates after relaunch cancels stale pending OS requests
        // for the active owner without cancelling another account's pending requests.
        let staleID = "proactive.due.\(UUID().uuidString)"
        let otherAccountID = "proactive.due.\(UUID().uuidString)"
        let otherOwner = UUID()
        let pendingByOwner: [UUID?: Set<String>] = [
            reloaded.state.owner: [staleID],
            otherOwner: [otherAccountID],
        ]
        var relaunchCancelled = [String]()
        reloaded.pendingProactiveIdentifiers = { owner, _ in pendingByOwner[owner] ?? [] }
        reloaded.cancelProactive = { relaunchCancelled.append(contentsOf: $0) }
        try await reloaded.setChannelNotifications(
            ChannelNotifications(), in: channelID
        ) {
            promptCount += 1
            return true
        }
        assert(promptCount == 2)
        assert(reloaded.channel.notifications == nil)
        assert(relaunchCancelled.contains(staleID))
        assert(!relaunchCancelled.contains(otherAccountID))

        // Saving a follow-up or changing a routine automatically reconciles proactive updates
        var autoScheduled = [ProactiveNotification]()
        var autoCancelled = [String]()
        reloaded.pendingProactiveIdentifiers = { _, _ in [] }
        reloaded.postProactive = { notice, _ in autoScheduled.append(notice) }
        reloaded.cancelProactive = { autoCancelled.append(contentsOf: $0) }
        reloaded.proactiveNow = { makeDate(2027, 1, 11, 10, 0, timeZone: pacific) }
        try await reloaded.setChannelNotifications(
            ChannelNotifications(dueReminders: true), in: channelID
        ) { true }

        let dueFollowUp = BriefItem(
            kind: .commitment,
            text: "Confirm release notes",
            due: makeDate(2027, 1, 11, 16, 0, timeZone: pacific)
        )
        reloaded.state.channels[0].savedItems = [dueFollowUp]
        reloaded.save()
        await reloaded.flushProactiveReconcile()
        assert(autoScheduled.contains { $0.itemID == dueFollowUp.reminderID && $0.kind == .dueReminder })

        // Completing the follow-up and saving cancels its pending proactive alert
        reloaded.state.channels[0].savedItems?[0].done = true
        reloaded.save()
        await reloaded.flushProactiveReconcile()
        let expectedID = "proactive.due.\(dueFollowUp.reminderID.uuidString)"
        assert(autoCancelled.contains(expectedID))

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
