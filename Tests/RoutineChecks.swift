import Foundation

@MainActor
enum RoutineChecks {
    static func run() throws {
        for text in [
            "Only show changes customers can see. Put the screenshots first.", "Use bullets", "Keep it short",
            "Remove internal changes", "Lead with the customer impact", "Write in plain language",
            "Put the order summary first", "Reply in plain language", "Start with the email subject line",
            "Quote the merge request title first",
        ] {
            assert(WritingPreference.action(in: text) == nil, text)
        }
        for (text, word) in [
            ("Send it to the team", "send"), ("Email Pat the summary", "email"),
            ("Post this to Slack", "post this"),
            ("Merge when green", "merge"), ("Open a pull request with the fix", "open a pull request"),
            ("Use bullets, then go ahead and publish", "go ahead and"), ("Delete the old draft", "delete"),
            ("Put the screenshots first and email it to Pat", "email"),
            ("Always forward it to Sam", "forward"),
            ("Start with a summary after you first email Pat the full report", "email"),
        ] {
            assert(WritingPreference.action(in: text) == word, text)
        }
        let route = WorkerRoute(channel: UUID(), turn: UUID(), worker: UUID())
        func review(_ correction: String) -> PreferenceReview {
            PreferenceReview(
                route: route, generation: UUID(), owner: nil, identity: nil, name: "Studio",
                correction: correction,
                previous: "", source: nil)
        }
        assert(review("Put the screenshots first").suggestsStyle)
        assert(!review("Start with a summary. Send it to Pat.").suggestsStyle)
        assert(!review("Publish this").suggestsStyle)
        assert(WritingPreference.scope("Studio").contains("Studio"))
        assert(WritingPreference.limit.contains("no access or permission to act"))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.accountStatus = .enabled("A")
        let worker = Worker(
            title: "Answer", instructions: ["Question", "Put the screenshots first"], phase: .finished,
            answer: "Done")
        let turn = Turn(prompt: "Question", workers: [worker])
        store.channel.turns = [turn]
        let stored = store.preferenceReview(
            WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id))!
        do {
            try store.changePreference(stored, text: "Put the screenshots first and email it to Pat")
            fatalError("A writing preference must not carry an action")
        } catch { assert(error.localizedDescription == WritingPreference.rejected) }
        assert(store.channel.preference.isEmpty)
        try store.changePreference(stored, text: "Put the screenshots first")
        assert(store.channel.preference == "Put the screenshots first")
        assert(store.tourRoutine == nil)
        print("Writing preferences stay formatting only and never carry an action")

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
        assert(RoutineSummary.onlyOnChange(draft) && !RoutineSummary.onlyOnChange("Do this every Friday"))
        assert(RoutineSummary.unattended.contains("can’t run this on its own"))

        // Persisted raw values stay stable. Display labels keep a completed
        // quiet check distinct from a check that couldn’t run.
        assert(CommitCheck.Result.unchanged.rawValue == "No new commits")
        assert(CommitCheck.Result.unchanged.record == "Checked, no changes")
        assert(CommitCheck.Result.failed.record == "Couldn’t check")
        assert(CommitCheck.Result.unchanged.checked && !CommitCheck.Result.failed.checked)
        assert(!CommitCheck.Result.incomplete.checked && CommitCheck.Result.filtered.checked)
        assert(
            CommitCheck.Result.unchanged.recordDetail == nil && CommitCheck.Result.failed.recordDetail != nil)
        let labels = [CommitCheck.Result.reviewed, .unchanged, .filtered, .incomplete, .failed].map(\.record)
        assert(Set(labels).count == labels.count)
        print("Routine proposals stay reminders and quiet check records stay distinguishable")
    }
}
