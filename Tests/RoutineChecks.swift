import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@MainActor
enum RoutineChecks {
    static func run() async throws {
        // Table-driven formatting preferences that must NOT be flagged as actions.
        let allowed = [
            "Only show changes customers can see. Put the screenshots first.",
            "Use bullets",
            "Keep it short",
            "Remove internal changes",
            "Lead with the customer impact",
            "Write in plain language",
            "Put the order summary first",
            "Reply in plain language",
            "Close the paragraph with a summary",
            "Keep the reply to one paragraph",
            "Put pre-merge checks first",
            "Put post-deploy notes first",
            "List non-email channels separately",
            "Re-read the opening sentence for clarity",
            "Start with the email subject line",
            "Email subject first",
            "Include email subject line",
            "Lead with email format notes",
            "Quote the merge request title first",
            "Quote merge request titles",
            "Show deploy notes at the top",
            "List the publish date first",
            "Summarize every email briefly",
            "Write like a blog post",
            "Format for Slack",
            "Keep push notifications short",
            "Use an email-style header",
            "Use one paragraph per blog post (to keep it short).",
            "Summarize that email in three bullets",
        ]
        for text in allowed {
            assert(WritingPreference.action(in: text) == nil, "Unexpected action match for: \(text)")
        }

        // Table-driven action requests that MUST be rejected.
        let rejected: [(String, String)] = [
            ("Send it to the team", "send"),
            ("Email Pat the summary", "email"),
            ("Post this to Slack", "post this"),
            ("Post the summary in #general", "post the"),
            ("Merge when green", "merge"),
            ("Open a pull request with the fix", "open a pull request"),
            ("Create a PR with the fix", "create a pr"),
            ("Create a pull request for this", "create a pull request"),
            ("Close the issue when done", "close the issue"),
            ("Close the PR automatically", "close the pr"),
            ("Reply to Sam with the summary", "reply to"),
            ("Push to main", "push to"),
            ("Push the fix", "push the"),
            ("Commit and push the fix", "commit and push"),
            ("Use bullets, then go ahead and publish", "go ahead and"),
            ("Delete the old draft", "delete"),
            ("Put the screenshots first and email it to Pat", "email"),
            ("Always forward it to Sam", "forward"),
            ("Start with a summary after you first email Pat the full report", "email"),
            ("Use bullets before you send it to Pat", "send"),
            ("Every Friday email Pat", "email"),
            ("Immediately send it to Pat", "send"),
            ("Directly forward it to Sam", "forward"),
            ("Will send it to the team", "send"),
            ("Must approve and merge", "approve"),
            ("Auto-send to Pat", "auto-send"),
            ("Auto-merge when green", "auto-merge"),
            ("Auto-publish the draft", "auto-publish"),
            ("Auto-approve", "auto-approve"),
            ("Use auto-send for updates", "auto-send"),
            ("Re-send it to Pat", "re-send"),
            ("Re-post this to Slack", "re-post"),
            ("Bulk-delete old drafts", "bulk-delete"),
            ("Force-push to main", "force-push"),
            ("Use bullets. After that post it in Slack.", "post it"),
            ("Before that send it to Pat", "send"),
            ("Keep it short (and email Pat).", "email"),
        ]
        for (text, word) in rejected {
            assert(
                WritingPreference.action(in: text) == word,
                "Expected '\(word)' for '\(text)', got '\(WritingPreference.action(in: text) ?? "nil")'")
        }

        let route = WorkerRoute(channel: UUID(), turn: UUID(), worker: UUID())
        func review(_ correction: String) -> PreferenceReview {
            PreferenceReview(
                route: route, generation: UUID(), owner: nil, identity: nil, name: "Studio",
                correction: correction, previous: "", source: nil)
        }
        assert(review("Put the screenshots first").suggestsStyle)
        assert(review("Put pre-merge checks first").suggestsStyle)
        assert(!review("Start with a summary. Send it to Pat.").suggestsStyle)
        assert(!review("Start with a summary after you first email Pat the full report").suggestsStyle)
        assert(!review("Publish this").suggestsStyle)
        assert(!review("Auto-send to Pat").suggestsStyle)
        assert(WritingPreference.scope("Studio").contains("Studio"))
        assert(WritingPreference.limit.contains("no access or permission to act"))

        // Scoped preference save, Undo + reload persistence, and legacy rollback.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("A")
        let priorTurn = Turn(prompt: "Legacy", workers: [])
        let worker = Worker(
            title: "Answer", instructions: ["Question", "Put the screenshots first"], phase: .finished,
            answer: "Done")
        let turn = Turn(prompt: "Question", workers: [worker])
        store.channel.turns = [priorTurn, turn]
        let stored = store.preferenceReview(
            WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id))!
        do {
            try store.changePreference(stored, text: "Put the screenshots first and email it to Pat")
            fatalError("A writing preference must not carry an action")
        } catch { assert(error.localizedDescription == WritingPreference.rejected) }
        assert(store.channel.preference.isEmpty)
        try store.changePreference(stored, text: "Put the screenshots first")
        assert(store.channel.preference == "Put the screenshots first")
        let reloaded = Store(localFolder: root)
        assert(reloaded.channel.preference == "Put the screenshots first")
        assert(reloaded.channel.preferenceSource == turn.id)

        // Undo restores the prior preference and persists across reload.
        try store.changePreference(stored, text: "Put the screenshots first", undo: true)
        assert(store.channel.preference.isEmpty && store.channel.preferenceSource == nil)
        let afterUndo = Store(localFolder: root)
        assert(afterUndo.channel.preference.isEmpty && afterUndo.channel.preferenceSource == nil)

        // Undo still works when restoring a legacy workspace preference containing an action word.
        store.channel.setPreference("Legacy email note", from: priorTurn.id)
        let legacyReview = store.preferenceReview(
            WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id))!
        try store.changePreference(legacyReview, text: "Put the screenshots first")
        assert(store.channel.preference == "Put the screenshots first")
        try store.changePreference(legacyReview, text: "Put the screenshots first", undo: true)
        assert(
            store.channel.preference == "Legacy email note"
                && store.channel.preferenceSource == priorTurn.id)
        let afterLegacyUndo = Store(localFolder: root)
        assert(
            afterLegacyUndo.channel.preference == "Legacy email note"
                && afterLegacyUndo.channel.preferenceSource == priorTurn.id)

        // Channel Details editor goes through the same WritingPreference validation and persists.
        for bad in [
            "Auto-send to Pat", "Every Friday email Pat", "Put screenshots first and create a PR",
            "Start with a summary after you first email Pat the full report",
        ] {
            do {
                try store.setChannelPreference(bad)
                fatalError("Channel details must reject action preference: \(bad)")
            } catch { assert(error.localizedDescription == WritingPreference.rejected) }
        }
        assert(store.channel.preference == "Legacy email note")
        try store.setChannelPreference("Close the paragraph with a summary")
        assert(store.channel.preference == "Close the paragraph with a summary")
        try store.setChannelPreference("Keep the reply to one paragraph")
        assert(store.channel.preference == "Keep the reply to one paragraph")
        try store.setChannelPreference("  Email subject first  ")
        assert(store.channel.preference == "Email subject first" && store.channel.preferenceSource == nil)
        let afterDetailsSave = Store(localFolder: root)
        assert(afterDetailsSave.channel.preference == "Email subject first")

        // Archived channels block new preference writes but still allow forgetting.
        store.channel.archived = true
        do {
            try store.setChannelPreference("Use bullets")
            fatalError("Archived channel must not accept new writing preferences")
        } catch { assert(error is Problem) }
        try store.setChannelPreference("")
        assert(store.channel.preference.isEmpty)
        let afterForget = Store(localFolder: root)
        assert(afterForget.channel.preference.isEmpty)
        store.channel.archived = false
        assert(store.tourRoutine == nil)
        print("Writing preferences stay formatting only and never carry an action")

        // RoutineSummary covers .once, .daily, .weekly, nextRun time zone, and RecurringRevisit qualifiers.
        let draft = "Do this every Friday. Only bother me if something changed."
        let github = RoutineSummary(
            channel: "Studio", repo: "example/studio", draft: draft, frequency: .weekly)
        assert(github.source.contains("example/studio") && github.source.contains("Nothing is read"))
        assert(github.destination.contains("Studio") && github.tap.contains("Studio"))
        assert(github.interruption.hasPrefix("A notification every week, even if nothing changed."))
        assert(github.interruption.contains("can’t tell whether something changed"))
        assert(github.tap.contains("Nothing runs until you do"))
        assert(github.scope.contains("No access or permission to act"))
        let plain = RoutineSummary(
            channel: "Home", repo: nil, draft: "Run this daily at noon", frequency: .daily)
        assert(plain.interruption == "A notification every day, even if nothing changed.")
        assert(!plain.source.contains("GitHub"))
        let once = RoutineSummary(
            channel: "Home", repo: nil, draft: "Do this tomorrow", frequency: .once)
        assert(once.interruption == "One notification, even if nothing changed.")
        assert(RoutineSummary.onlyOnChange(draft) && !RoutineSummary.onlyOnChange("Do this every Friday"))
        assert(RoutineSummary.unattended.contains("can’t run this on its own"))

        let sampleDate = Date(timeIntervalSince1970: 1_800_000_000)
        let ny = TimeZone(identifier: "America/New_York")!
        let utc = TimeZone(secondsFromGMT: 0)!
        let nyRun = RoutineSummary.nextRun(sampleDate, in: ny)
        let utcRun = RoutineSummary.nextRun(sampleDate, in: utc)
        assert(nyRun.hasPrefix("When you tap the reminder after "))
        assert(nyRun.contains("EST") || nyRun.contains("GMT-5") || nyRun.contains("EDT"))
        assert(utcRun.contains("GMT") || utcRun.contains("UTC"))

        let revisit = Revisit(owner: nil, channel: store.channel.id, name: "Studio", turn: turn)
        for phrasing in [
            "Do this every Friday. Only bother me if something changed.",
            "Do this every Friday, only if something changed",
            "Do this every Friday. Only when something changes.",
            "Do this every Friday if something changed",
        ] {
            let proposal = RecurringRevisit(sample: revisit, draft: phrasing)
            assert(proposal != nil, "RecurringRevisit should parse: \(phrasing)")
            assert(RoutineSummary.onlyOnChange(phrasing), "onlyOnChange should match: \(phrasing)")
            let summary = RoutineSummary(
                channel: "Studio", repo: nil, draft: proposal!.draft, frequency: proposal!.frequency)
            assert(summary.interruption.contains("can’t tell whether something changed"))
        }

        // Persisted raw values stay stable across all 5 cases. Display labels
        // keep a completed quiet check distinct from a check that couldn’t run.
        let expectedRawValues: [(CommitCheck.Result, String)] = [
            (.reviewed, "Reviewed by you"),
            (.unchanged, "No new commits"),
            (.filtered, "No matching titles"),
            (.incomplete, "Partial check"),
            (.failed, "Couldn’t check"),
        ]
        for (result, raw) in expectedRawValues {
            assert(result.rawValue == raw, "Raw value drifted for \(result)")
            let encoded = try JSONEncoder().encode(result)
            let decoded = try JSONDecoder().decode(CommitCheck.Result.self, from: encoded)
            assert(decoded == result)
        }
        assert(CommitCheck.Result.unchanged.record == "Checked, no changes")
        assert(CommitCheck.Result.failed.record == "Couldn’t check")
        assert(CommitCheck.Result.unchanged.checked && !CommitCheck.Result.failed.checked)
        assert(!CommitCheck.Result.incomplete.checked && CommitCheck.Result.filtered.checked)
        assert(
            CommitCheck.Result.unchanged.recordDetail == nil && CommitCheck.Result.failed.recordDetail != nil)
        let labels = expectedRawValues.map(\.0.record)
        assert(Set(labels).count == labels.count)
        print("Routine proposals stay reminders and quiet check records stay distinguishable")
        try migrations()
        notifications()
        try reminderRescheduling()
        deferredReminderStaysScheduledOnReturn()
        try await proposalsAndLinks()
        try reminderSubstitution()
        try await alertPolicyAndRepeatPermission()
        try await receiptSurvivesDenial()
        print(
            "D7 RoutineChecks passed: migration, private alerts, quiet hours, receipts, resolved links and proposals"
        )
    }

    nonisolated private static var clock: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    nonisolated private static func at(_ hour: Int, _ minute: Int = 0, day: Int = 4) -> Date {
        clock.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    private static func migrations() throws {
        let id = UUID()
        let owner = UUID()
        for change in [false, true] {
            for failure in [false, true] {
                let allowed: ChannelAlerts =
                    change ? .whenSomethingChanges : (failure ? .whenItNeedsMe : .inBlotOnly)
                assert(
                    ChannelAlerts.migrate(muted: false, changeAlert: change, failureAlert: failure) == allowed
                )
                assert(
                    ChannelAlerts.migrate(muted: true, changeAlert: change, failureAlert: failure)
                        == .inBlotOnly)
            }
        }
        var grant = ReturnCheck(repo: "example/project", owner: owner)
        grant.alert = CheckAlert("Private filter", includeProblems: true)
        let returning = Routine.migrating(returnCheck: grant, channelID: id, muted: false)
        assert(returning.id == grant.id && returning.channelID == id && returning.returnPermission == grant)
        assert(returning.runner == .publicGitHub(repo: grant.repo, owner: owner))
        assert(returning.trigger == .onReturn && !returning.onAppReturn && !returning.backgroundRefresh)
        assert(returning.alerts == .inBlotOnly && returning.honestCaption == "Checks when you return")
        grant.onAppReturn = true
        let optedIn = Routine.migrating(returnCheck: grant, channelID: id, muted: false)
        assert(optedIn.onAppReturn && !optedIn.backgroundRefresh && optedIn.alerts == .whenSomethingChanges)
        assert(optedIn.returnPermission == grant)
        assert(Routine.migrating(returnCheck: grant, channelID: id, muted: true).alerts == .inBlotOnly)
        grant.background = true
        let background = Routine.migrating(returnCheck: grant, channelID: id, muted: true)
        assert(background.trigger == .backgroundRefresh && background.backgroundRefresh)
        assert(background.honestCaption == "Checks when you return, and sometimes before")
        grant.background = nil
        grant.onAppReturn = nil
        grant.weekly = WeeklyCheck(weekday: 6, hour: 9, minute: 0, zone: clock.timeZone, after: at(12))!
        let weekly = Routine.migrating(returnCheck: grant, channelID: id, muted: false)
        assert(weekly.trigger == .schedule(.init(grant.weekly!)))
        assert(!weekly.onAppReturn && !weekly.backgroundRefresh && weekly.alerts == .inBlotOnly)

        let page = try Documentation.Review(
            title: "Guide", url: URL(string: "https://developers.openai.com/api/docs/guides/text")!,
            text: "A saved excerpt for comparison.")
        var watch = DocsWatch(page.excerpts[0], channel: id, owner: owner, now: at(12))!
        for (outcome, receipt): (DocsWatch.Outcome, RoutineReceipt.Outcome?) in [
            (.saved, nil), (.matched, .unchanged), (.failed, .failed), (.missing, .failed),
            (.changed(page.excerpts[0]), .succeeded),
        ] {
            watch.outcome = outcome
            for enabled in [false, true] {
                watch.onAppReturn = enabled ? true : nil
                let docs = Routine.migrating(docsWatch: watch, channelID: id, muted: enabled)
                assert(docs.id == watch.id && docs.runner == .docsWatch && docs.trigger == .onReturn)
                assert(docs.onAppReturn == enabled && !docs.backgroundRefresh && docs.alerts == .inBlotOnly)
                assert(docs.receipts.first?.outcome == receipt)
                assert(docs.receipts.first?.date == (receipt == nil ? nil : watch.attempted))
                assert(docs.honestCaption == "Checks when you return")
            }
        }

        let turn = UUID()
        let reminders = ReminderSchedule.Frequency.allCases.map { frequency in
            Routine.migrating(
                reminder: .init(date: at(9, day: 8), frequency: frequency, zone: clock.timeZone),
                channelID: id, title: "Private title", draft: "Private prompt", turnID: turn)
        }
        for (routine, frequency) in zip(reminders, ReminderSchedule.Frequency.allCases) {
            assert(routine.id == turn && routine.receipts.isEmpty && routine.alerts == .inBlotOnly)
            assert(
                routine.trigger
                    == .manualReminder(.init(date: at(9, day: 8), frequency: frequency, zone: clock.timeZone))
            )
            assert(routine.runner == .reminder(draft: "Private prompt", turnID: turn))
            assert(!routine.onAppReturn && !routine.backgroundRefresh)
            assert(routine.honestCaption == "Opens Blot. Doesn't run by itself.")
        }
        let future: [Routine] = [
            .init(
                channelID: id, title: "Shortcut", trigger: .shortcut(identifier: "check"),
                runner: .shortcut(identifier: "check")),
            .init(
                channelID: id, title: "Scheduled", trigger: .remoteSchedule(jobID: "job-1"),
                runner: .openAIAgent(jobID: "job-1")),
            .init(
                channelID: id, title: "Unconfirmed", trigger: .remoteSchedule(jobID: nil),
                runner: .openAIAgent(jobID: nil)),
        ]
        assert(
            future.map(\.honestCaption) == [
                "Runs when you start the shortcut.", "Scheduled work isn't confirmed.",
                "Scheduled work isn't confirmed.",
            ])
        let local = Routine(
            channelID: id, title: "Agent", trigger: .onReturn, runner: .openAIAgent(jobID: nil))
        assert(local.honestCaption == "Runs while Blot is open")
        let originals = future + reminders + [returning, weekly, local]
        let encoded = try JSONEncoder().encode(originals)
        let decoded = try JSONDecoder().decode([Routine].self, from: encoded)
        assert(decoded == originals)
    }

    private static func notifications() {
        let workers = [
            Worker(
                title: "Private channel", instructions: ["Private prompt"], phase: .finished,
                answer: "Private answer"),
            Worker(
                title: "Other worker", instructions: ["Private prompt"], phase: .finished,
                answer: "Another answer"),
        ]
        let turn = Turn(prompt: "Private prompt", workers: workers)
        let overnight = QuietHours(enabled: true)
        let sameDay = QuietHours(enabled: true, startHour: 13, startMinute: 15, endHour: 15, endMinute: 30)
        func plan(
            _ kind: ProactiveAlertKind, _ policy: ChannelAlerts = .whenSomethingChanges,
            hours: QuietHours = QuietHours(), date: Date = at(12), cause: String? = nil,
            seen: Set<String> = []
        ) -> ProactiveNotification? {
            ProactiveNotification.plan(
                kind: kind, channelAlerts: policy, quietHours: hours, at: date, assignmentID: turn.id,
                causeKey: cause, alreadyAlertedCauses: seen, calendar: clock)
        }
        let examples: [(ProactiveAlertKind, String, String, ProactiveNotification.InterruptionLevel)] = [
            (.needsYou, "assignment", "A channel needs you.", .active),
            (.resultReady, "assignment", "A result is ready in Blot.", .passive),
            (.changeDetected, "routine", "Something changed in Blot.", .passive),
            (.checkFailed, "routine", "A channel needs you.", .active),
        ]
        assert(
            Set([plan(.needsYou)!.identifier, plan(.resultReady)!.identifier]) == ["assignment.\(turn.id)"])
        for (kind, prefix, body, level) in examples {
            let notice = plan(kind, cause: "Private cause")!
            assert(
                notice
                    == .init(
                        identifier: "\(prefix).\(turn.id)", title: "Blot", body: body,
                        interruptionLevel: level))
            assert(workers.allSatisfy { !notice.identifier.contains($0.id.uuidString) })
            assert(plan(kind, .inBlotOnly, cause: "Private cause") == nil)
            assert(
                (plan(kind, .whenItNeedsMe, cause: "Private cause") != nil)
                    == (kind == .needsYou || kind == .checkFailed))
        }
        let reminder = ProactiveNotification.reminder(
            id: turn.id, quietHours: overnight, at: at(12), calendar: clock)
        assert(
            reminder
                == .init(
                    identifier: "reminder.\(turn.id)", title: "Blot", body: "A reminder is ready in Blot.",
                    interruptionLevel: .active))
        assert(
            ProactiveNotification.reminder(id: turn.id, quietHours: overnight, at: at(22), calendar: clock)
                == nil)
        assert(plan(.reminderDue) == nil)
        assert(plan(.checkFailed, cause: "offline") != nil)
        assert(plan(.checkFailed, cause: "offline", seen: ["offline"]) == nil)
        assert(plan(.checkFailed, cause: "expired", seen: ["offline"]) != nil)
        assert(plan(.checkFailed) == nil)
        for (hours, date, quiet) in [
            (sameDay, at(13, 14), false), (sameDay, at(13, 15), true),
            (sameDay, at(15, 29), true), (sameDay, at(15, 30), false),
            (overnight, at(21, 59), false), (overnight, at(22), true),
            (overnight, at(0, day: 5), true), (overnight, at(6, 59, day: 5), true),
            (overnight, at(7, day: 5), false), (QuietHours(), at(22), false),
        ] {
            assert(hours.isQuiet(at: date, calendar: clock) == quiet)
            assert((plan(.resultReady, hours: hours, date: date) == nil) == quiet)
        }
        for (hours, due, expected) in [
            (overnight, at(22), at(7, day: 5)),
            (overnight, at(0, day: 5), at(7, day: 5)),
            (sameDay, at(13, 15), at(15, 30)),
            (sameDay, at(15, 30), at(15, 30)),
            (QuietHours(), at(22), at(22)),
        ] {
            assert(hours.reminderDelivery(after: due, calendar: clock) == expected)
            assert(
                ProactiveNotification.reminder(id: turn.id, quietHours: hours, at: expected, calendar: clock)
                    != nil)
        }
    }

    private static func reminderRescheduling() throws {
        let overnight = QuietHours(enabled: true)
        let edited = QuietHours(enabled: true, endHour: 8)
        let now = at(6)
        for frequency in [ReminderSchedule.Frequency.once, .daily, .weekly] {
            let original = ReminderSchedule(date: at(23), frequency: frequency, zone: clock.timeZone)
            let saved = try JSONEncoder().encode(original)
            let restored = try JSONDecoder().decode(ReminderSchedule.self, from: saved)
            let plan = overnight.reminderDelivery(for: restored, after: now, calendar: clock)
            assert(plan?.due == at(23) && plan?.delivery == at(7, day: 5))
            assert(
                edited.reminderDelivery(for: restored, after: now, calendar: clock)?.delivery == at(8, day: 5)
            )
            assert(
                QuietHours().reminderDelivery(for: restored, after: now, calendar: clock)?.delivery == at(23))
            assert(
                overnight.reminderDelivery(
                    for: restored, after: at(6, day: 5), pending: at(7, day: 5), calendar: clock
                )?.delivery
                    == at(7, day: 5))
            let next = QuietHours().reminderDelivery(for: restored, after: at(6, day: 5), calendar: clock)
            let expected = frequency == .once ? nil : at(23, day: frequency == .daily ? 5 : 11)
            assert(next?.delivery == expected)
            if frequency != .once {
                let afterDelivery = edited.reminderDelivery(
                    for: restored, after: at(7, 30, day: 5), calendar: clock)
                assert(afterDelivery?.due == expected)
            }
        }
    }

    private static func deferredReminderStaysScheduledOnReturn() {
        let due = at(23)
        let delivery = at(7, day: 5)
        let reminder = BriefItem(kind: .commitment, text: "Follow up", due: due)
        var channel = Channel(name: "Work")
        channel.alerts = .whenItNeedsMe
        channel.savedItems = [reminder]
        var workspace = Workspace(channel)
        var scheduler = ProactiveScheduler()
        let hours = QuietHours(enabled: true)
        let plan = scheduler.evaluate(
            workspace: workspace, now: at(21), inBackground: true, quietHours: hours, calendar: clock)
        assert(plan.schedule.count == 1 && plan.schedule[0].deliverAt == delivery)
        let notice = plan.schedule[0]
        let returned = scheduler.evaluate(
            workspace: workspace, now: at(0, day: 5), quietHours: hours, calendar: clock)
        assert(returned.schedule.isEmpty && returned.cancel.isEmpty)
        assert(scheduler.scheduled[notice.identifier] == notice)
        assert(!scheduler.deliveredKeys.contains(notice.deduplicationKey))

        var elapsed = scheduler
        _ = elapsed.evaluate(workspace: workspace, now: delivery, quietHours: hours, calendar: clock)
        assert(elapsed.deliveredKeys.contains(notice.deduplicationKey))

        workspace.channels[0].savedItems?[0].done = true
        let completed = scheduler.evaluate(
            workspace: workspace, now: at(0, day: 5), quietHours: hours, calendar: clock)
        assert(completed.cancel == [notice.identifier])
    }

    private static func result(in store: Store, now: Date) throws -> Turn {
        let repo = "example/project"
        let history = try PublicHistory(repo, until: now.addingTimeInterval(-600))
        let turn = Turn(
            prompt: "Private prompt",
            workers: [
                Worker(
                    title: "Read", instructions: ["Review"], repo: repo, phase: .finished,
                    answer: "Private answer", coverage: history.range, limitedCoverage: false,
                    sourceWindow: history.window)
            ])
        store.channel.repo = repo
        store.channel.turns = [turn]
        return turn
    }

    private static func reminderSubstitution() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        let worker = Worker(
            title: "Reminders", instructions: ["What's due today?"], phase: .finished, answer: "Pack hats")
        let answer = Turn(prompt: "What's due today?", workers: [worker])
        store.channel.turns = [answer]
        let key = SavedReminder.key(for: store)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        store.draft = "Do this every Friday, only bother me if something changed"
        store.sendFromComposer()
        let posted = store.channel.turns.last!
        guard case .reminder(let fallback) = store.reopenComposerProposal(posted) else {
            throw Problem("Expected an offer to substitute a reminder")
        }
        assert(fallback.requiresSubstitution && fallback.weekday == 6)
        let now = at(12)
        let proposal = store.proposal(for: answer.id, now: now, calendar: clock)!
        do {
            try store.startProposal(proposal, now: now, calendar: clock)
            assertionFailure("A change-only request cannot consent to an unconditional reminder")
        } catch { assert(error is Problem) }
        store.closeReminderReview(fallback)
        let cancelled = Store(localFolder: root)
        assert(cancelled.draft.isEmpty && cancelled.savedReminderTarget(for: posted) == nil)
        assert(cancelled.routines(in: cancelled.channel.id).isEmpty)
        guard case .reminder(let accepted) = cancelled.reopenComposerProposal(posted) else {
            throw Problem("Cancelled proposals must be reviewable")
        }
        let schedule = ReminderSchedule(date: at(9, day: 8), frequency: .weekly, zone: clock.timeZone)
        assert(schedule.substitutionTitle == "Set weekly reminder instead")
        let saved = SavedReminder(
            what: "Revisit this answer", schedule: schedule, version: nil,
            proposalID: cancelled.channel.localProposalDraft?.turn)
        SavedReminder.set(saved, id: accepted.id, key: key)
        cancelled.finishRevisitReminder(accepted)
        let restored = Store(localFolder: root)
        assert(restored.savedReminderTarget(for: posted)?.id == answer.id)
        assert(SavedReminder.load(key)[answer.id]?.schedule == schedule)
        restored.draft = "Remind me to do this every Friday"
        assert(restored.recurringRevisit?.requiresSubstitution == false)
        restored.sendFromComposer()
        assert(restored.savedReminderTarget(for: restored.channel.turns.last!) == nil)
        assert(restored.savedReminderTarget(for: posted)?.id == answer.id)
        SavedReminder.set(nil, id: answer.id, key: key)
        assert(restored.savedReminderTarget(for: posted) == nil)
        print("Friday fallback requires substitution, survives cancellation and links the saved reminder")
    }

    private static func proposalsAndLinks() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        let id = store.channel.id
        let now = at(12)
        assert(store.routines(in: id).isEmpty && store.routines(in: UUID()).isEmpty)
        let turn = try result(in: store, now: now)
        let request = "Do this every Friday, only bother me if something changed"
        store.channel.draft = request
        let proposal = store.proposal(for: turn.id, now: now, calendar: clock)!
        assert(store.proposal(for: UUID(), now: now, calendar: clock) == nil)
        assert(proposal.instruction == request && proposal.onlyOnChange)
        assert(proposal.actions.map(\.rawValue) == ["Start", "Change time", "Try once"])
        assert(proposal.routine.honestCaption == "Checks when you return")
        assert(proposal.routine.alerts == .inBlotOnly && !proposal.routine.backgroundRefresh)
        guard case .schedule(let schedule) = proposal.routine.trigger else {
            throw Problem("Expected a weekly public GitHub check")
        }
        assert(
            schedule.weekday == 6 && schedule.hour == 9 && schedule.minute == 0
                && schedule.first == at(9, day: 8))
        assert(proposal.changingTime(to: now, now: now, calendar: clock) == nil)
        let trial = try store.tryProposalOnce(proposal, now: now, calendar: clock) { request in
            (
                Data("[]".utf8),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }
        guard case .open(.check(let channel, let check)) = trial, channel == id else {
            throw Problem("Try once should open its check")
        }
        await store.repositoryJobs[check]?.value
        assert(store.channel.onReturn == nil && store.channel.draft == request)
        assert(store.routines(in: id).isEmpty)
        let trialReceipts = Store(localFolder: root).recentReceipts(in: id)
        assert(trialReceipts.map(\.id) == [check] && trialReceipts.first?.isUnchanged == true)
        store.endRepositoryCheck(check, discard: true)

        let chosen = at(14, 15, day: 22)
        let changed = proposal.changingTime(to: chosen, now: now, calendar: clock)!
        guard case .schedule(let changedTiming) = changed.routine.trigger else {
            throw Problem("Changing the date must keep a weekly schedule")
        }
        assert(changedTiming.first == chosen && changedTiming.weekly(after: now)?.first == chosen)
        assert(changedTiming.weekly(after: chosen) == nil)
        try store.startProposal(changed, now: now, calendar: clock)
        let restored = Store(localFolder: root)
        assert(restored.channel.onReturn?.weekly?.first == chosen)
        assert(restored.channel.onReturn?.weekly?.next(after: at(14, 15, day: 15)) == chosen)
        assert(restored.channel.onReturn?.background == nil && restored.channel.onReturn?.alert == nil)
        assert(restored.channel.draft.isEmpty && restored.channelAlerts(for: id) == .inBlotOnly)
        do {
            try store.startProposal(proposal, now: now, calendar: clock)
            assertionFailure("A stale proposal must not start again")
        } catch { assert(error is Problem) }

        let item = BriefItem(kind: .commitment, text: "Follow up", due: now)
        assert(store.reviseBrief(in: id, replacing: nil, with: item, now: now))
        assert(
            store.resolveDeepLink("reminder.\(item.reminderID)")
                == .open(
                    .followUp(channelID: id, itemID: item.id)))
        var completed = item
        completed.done = true
        assert(store.reviseBrief(in: id, replacing: item, with: completed, now: now))
        assert(
            store.resolveDeepLink("reminder.\(item.reminderID)")
                == .resolved(
                    title: "Completed", detail: "That follow-up is already complete."))
        let assignment = "assignment.\(turn.id)"
        assert(
            store.resolveDeepLink(assignment, kind: .needsYou)
                == .resolved(
                    title: "Decision resolved", detail: "This assignment no longer needs a decision."))
        assert(
            store.resolveDeepLink(assignment, kind: .resultReady)
                == .open(
                    .assignment(channelID: id, turnID: turn.id)))
        assert(store.resolveDeepLink(assignment, channelID: UUID()) == .unavailable)
        assert(store.resolveDeepLink("assignment.invalid") == .unavailable)

        let reviewed = CommitCheck(
            id: UUID(), repo: "example/project", window: DateInterval(start: at(9), end: now),
            result: .reviewed, date: now)
        store.channel.commitChecks = [reviewed]
        assert(
            store.resolveDeepLink("check.\(reviewed.id)")
                == .resolved(
                    title: reviewed.receipt.label, detail: "You reviewed these changes."))
    }

    private static func alertPolicyAndRepeatPermission() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        let defaults = UserDefaults.standard
        let priorHours = defaults.object(forKey: QuietHours.settingsKey)
        defer { defaults.set(priorHours, forKey: QuietHours.settingsKey) }
        store.quietHours = QuietHours()
        let id = store.channel.id
        let now = at(12)
        _ = try result(in: store, now: now)
        let repo = store.channel.repo!
        store.setChannelAlerts(.whenItNeedsMe, for: id)
        store.setCheckOnReturn(true, repo: repo, in: id, now: now)
        let initial = store.channel.onReturn!
        assert(initial.onAppReturn == nil && initial.background == nil)
        assert(initial.alert?.includeProblems == true && initial.alert?.notifyChanges == false)
        let row = Evidence(
            id: "sample", title: "Changed", url: URL(string: "https://github.com/example/project")!)
        let check = RepositoryCheck(
            permission: initial.id, alertID: initial.alert?.id, id: UUID(), repo: repo,
            window: DateInterval(start: at(9), end: now), range: "Sample", stage: .ready, rows: [row])
        store.channel.repositoryCheck = check
        assert(store.channel.publicNotice(owner: nil) == nil)
        store.channel.repositoryCheck?.stage = .failed
        assert(store.channel.publicNotice(owner: nil)?.outcome == .failed)

        store.setChannelAlerts(.whenSomethingChanges, for: id)
        let current = store.channel.onReturn!
        assert(current.background == nil && current.onAppReturn == nil)
        assert(current.alert?.notifyChanges == true && current.alert?.includeProblems == true)
        assert(current.alert?.id == initial.alert?.id)
        store.channel.repositoryCheck?.stage = .ready
        assert(store.channel.publicNotice(owner: nil)?.outcome == .changes)
        assert(Store(localFolder: root).channel.onReturn?.alert == current.alert)

        store.setWorkspaceReturn(true, permission: current, in: id)
        let legacy = CheckAlert("Changed", includeProblems: true, fileUnmatched: true)!
        try await store.setCheckAlert(legacy, permission: store.channel.onReturn!, in: id) { true }
        store.channel.alerts = .whenItNeedsMe
        store.channel.repositoryCheck?.alertID = legacy.id
        let matching = CheckAlert.Notice(check: check.id, rule: legacy.id, outcome: .changes)
        assert(store.allowsPublicNotice(matching, in: id, at: now))
        assert(!store.allowsPublicNotice(matching, in: UUID(), at: now))
        assert(
            !store.allowsPublicNotice(
                .init(check: check.id, rule: UUID(), outcome: .changes), in: id, at: now))
        store.channel.repositoryCheck?.rows = []
        assert(!store.allowsPublicNotice(matching, in: id, at: now))
        store.channel.repositoryCheck?.rows = [row]
        store.channel.alerts = .inBlotOnly
        assert(!store.allowsPublicNotice(matching, in: id, at: now))
        store.setChannelAlerts(.whenSomethingChanges, for: id)
        let explicit = store.channel.onReturn!
        assert(explicit.alert?.id == legacy.id && explicit.alert?.phrase == "Changed")
        assert(explicit.alert?.fileUnmatched == true)
        store.setWorkspaceReturn(false, permission: explicit, in: id)
        assert(store.channel.onReturn?.onAppReturn == nil && store.channel.onReturn?.alert == explicit.alert)

        let turn = Turn(
            prompt: "Question", workers: [Worker(title: "Working", instructions: [], phase: .running)])
        store.channel.turns.append(turn)
        let alert = ResultAlert(channel: store.channel, turn: turn)!
        await store.enableResultAlert(alert) { true }
        assert(store.resultAlerts[turn.id] == alert)
        store.setChannelAlerts(.whenItNeedsMe, for: id)
        assert(store.resultAlerts[turn.id] == alert)
        assert(store.channel.onReturn?.alert?.id == legacy.id)
        assert(store.channel.onReturn?.alert?.notifyChanges == false)
        store.setChannelAlerts(.inBlotOnly, for: id)
        assert(store.resultAlerts[turn.id] == nil)
        assert(
            store.channel.onReturn?.alert?.id == legacy.id
                && store.channel.onReturn?.alert?.fileUnmatched == true)
        assert(store.channel.onReturn?.alert?.includeProblems == nil)
        assert(store.channel.publicNotice(owner: nil) == nil && store.channelAlerts(for: id) == .inBlotOnly)
        store.channel.repositoryCheck = nil

        let recurrence = FollowUpRecurrence(.weekly, starting: now, in: clock.timeZone)
        let repeated = BriefItem(
            kind: .commitment, text: "Repeat", due: now, recurrence: recurrence, alertOnRepeat: true)
        let moved = FollowUpRecurrence(.weekly, starting: at(13, day: 8), in: clock.timeZone)
        var updated = repeated
        updated.due = moved.anchor
        updated.recurrence = moved
        updated.alertOnRepeat = repeated.repeatAlert(for: moved)
        assert(
            updated.alertOnRepeat == true && updated.nextOccurrence(now: moved.anchor)?.alertOnRepeat == true)
        assert(repeated.repeatAlert(for: nil) == nil)
        assert(repeated.repeatAlert(for: .init(.daily, starting: moved.anchor, in: clock.timeZone)) == nil)
        updated.alertOnRepeat = nil
        assert(updated.repeatAlert(for: moved) == nil)
    }

    private static func receiptSurvivesDenial() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        let defaults = UserDefaults.standard
        let quietKey = "Blot.Routines.QuietHours"
        let priorHours = defaults.object(forKey: quietKey)
        defer { defaults.set(priorHours, forKey: quietKey) }
        store.quietHours = QuietHours()
        let now = at(12)
        let origin = store.channel.id
        _ = try result(in: store, now: now)
        store.setCheckOnReturn(true, repo: "example/project", in: origin, now: now)
        store.setWorkspaceReturn(true, permission: store.channel.onReturn!, in: origin)
        assert(store.channel.onReturn?.alert == nil)
        store.setChannelAlerts(.whenItNeedsMe, for: origin)
        let permission = store.channel.onReturn!
        assert(store.channelAlerts(for: origin) == .whenItNeedsMe)
        assert(store.createChannel(named: "Elsewhere"))
        let other = store.channel.id
        var authorizations = 0
        var deliveries = 0
        store.checkAlertAuthorization = {
            authorizations += 1
            return false
        }
        store.postPublicChange = { _ in deliveries += 1 }
        store.checkOnReturn(
            now: now, includingOtherChannels: true,
            read: { request in
                (
                    Data("[]".utf8),
                    HTTPURLResponse(
                        url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                )
            })
        await store.returnPass?.value
        let unchanged = Store(localFolder: root).routines(in: origin).first { $0.id == permission.id }!
            .receipts.first!
        let time = now.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        assert(
            unchanged.date == now && unchanged.isUnchanged
                && unchanged.label == "Checked \(time). No changes.")
        assert(authorizations == 0 && deliveries == 0)
        assert(
            store.resolveDeepLink("receipt.\(unchanged.id)")
                == .resolved(
                    title: unchanged.label, detail: unchanged.summary))
        let tomorrow = at(12, day: 5)
        store.checkOnReturn(
            now: tomorrow, includingOtherChannels: true,
            read: { request in
                (
                    Data(),
                    HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!
                )
            })
        await store.returnPass?.value
        assert(authorizations == 1 && deliveries == 0 && store.channel.id == other)
        let reopened = Store(localFolder: root)
        let source = reopened.state.channels.first { $0.id == origin }!
        let pending = source.repositoryCheck!
        assert(pending.stage == .failed && source.repositoryAttention(owner: reopened.state.owner) != nil)
        let receipts = reopened.routines(in: origin).first { $0.id == permission.id }!.receipts
        assert(receipts.map(\.outcome) == [.failed, .unchanged])
        let failure = receipts[0]
        assert(failure.date == tomorrow && !failure.isUnchanged && failure.label.hasPrefix("Couldn't check"))
        assert(!failure.label.contains("No changes"))
        assert(
            reopened.resolveDeepLink("check.\(pending.id)")
                == .resolved(
                    title: failure.label,
                    detail: "Nothing was read. These dates stay open for the next check."))
        let key =
            "Blot.Routines.\(store.account.slot.key).\(store.state.owner?.uuidString ?? "local").\(origin)"
        defaults.removeObject(forKey: key)
    }
}
