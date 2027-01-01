import Foundation

@MainActor
enum RoutineChecks {
    static func run() throws {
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
    }
}
