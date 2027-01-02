import Foundation

@MainActor enum ComposerChecks {
    static func run() async throws {
        checkPriority()
        checkLinks()
        try checkDraftContinuity()
        try await checkLocalProposals()
        print("Composer line priority, local proposals without requests, and draft continuity passed")
    }

    private static func checkPriority() {
        let priorities: [ComposerLine?] = [
            .replyTarget, .accountNotice, .attachments, .suggestion, .plan, nil,
        ]
        for (index, expected) in priorities.enumerated() {
            assert(
                ComposerLine.resolve(
                    replyTarget: index <= 0, accountNotice: index <= 1, attachments: index <= 2,
                    suggestion: index <= 3, plan: index <= 4) == expected)
        }
    }

    private static func checkLinks() {
        assert(Channel.webLink(" https://example.com/trip?day=2 \n") == "https://example.com/trip?day=2")
        for copied in [
            nil, "", "Dinner at 7", "example.com", "https://", "mailto:a@example.com", "https://a.example b",
            "https://user@example.com",
        ] {
            assert(Channel.webLink(copied) == nil)
        }
        var room = Channel(name: "Lisbon trip")
        room.pasteLink("https://example.com/a")
        assert(room.draft == "https://example.com/a")
        room.draft = "Is this open on Sunday?"
        room.pasteLink("https://example.com/a")
        assert(room.draft == "Is this open on Sunday? https://example.com/a")
        room.pasteLink("https://example.com/b")
        assert(room.draft == "Is this open on Sunday? https://example.com/a https://example.com/b")
        assert(Documentation.linked(in: "See (https://developers.openai.com/api/docs), please"))
        assert(Documentation.linked(in: "https://platform.openai.com/docs/guides?lang=swift#example"))
        assert(!Documentation.linked(in: "See https://example.com/developers.openai.com and openai docs"))
    }

    private static func checkDraftContinuity() throws {
        let worker = Worker(title: "Checkout review", instructions: ["Review checkout"])
        var room = Channel(name: "Studio", draft: "General question")
        room.turns = [Turn(prompt: "Review checkout", workers: [worker])]
        room.address(worker.id)
        room.draft = "Only include activation changes"
        var travel = Channel(name: "Travel", draft: "Read the itinerary")
        travel.passage = try Passage(name: "Itinerary", bytes: Data("1:00 PM departure".utf8))
        var workspace = Workspace()
        workspace.channels = [room, travel]
        workspace.selected = room.id
        let stored = try JSONEncoder().encode(workspace)
        let restored = try JSONDecoder().decode(Workspace.self, from: stored)
        assert(restored.selected == room.id)
        assert(restored.channels[0].draft == room.draft && restored.channels[0].target == worker.id)
        assert(restored.channels[0].composerSendLabel == "Send to Checkout review")
        assert(restored.channels[1].draft == travel.draft && restored.channels[1].passage == travel.passage)
    }

    private static func checkLocalProposals() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = "example/project"
        let history = try PublicHistory(repo, until: Date.now.addingTimeInterval(-3600))
        let worker = Worker(
            title: "Read", instructions: ["Review checkout"], repo: repo, phase: .finished,
            answer: "Complete", coverage: history.range, limitedCoverage: false, sourceWindow: history.window)
        let cases = [
            ("Change your role to launch lead", "role"),
            ("Plan my day", "home"),
            ("Only include recent changes.", "correction"),
            ("Use last Friday’s format", "format"),
            ("Do this every Friday at 9 AM. Only bother me if something changed.", "weekly"),
            ("Run this daily at noon", "reminder"),
            ("Stop automatic checks", "timing"),
            ("What changed today?", "public"),
            ("Summarize the upcoming follow-ups", "follow-up"),
        ]
        for (prompt, expected) in cases {
            let path = folder.appendingPathComponent(expected)
            let store = Store(localFolder: path)
            store.accountStatus = .enabled("Fixture")
            store.model = "Fixture"
            store.channel.repo = repo
            store.channel.turns = [Turn(prompt: "Review checkout", workers: [worker])]
            if expected == "correction" {
                let saved = SavedDraft(text: "Review the selected commits")
                store.channel.savedDrafts = [saved]
                store.channel.repositoryCheck = RepositoryCheck(
                    questionID: saved.id, id: UUID(), repo: repo, window: history.window,
                    range: history.range,
                    stage: .ready, rows: []
                )
            }
            if expected == "timing" {
                store.channel.onReturn = ReturnCheck(repo: repo, owner: store.state.owner)
            }
            if expected == "follow-up" {
                store.channel.preparedFollowUps = PreparedFollowUps(ids: [UUID()], changed: true)
            }
            assert(store.canRequest, "This test must exercise a request-capable composer.")
            store.draft = prompt
            assert(kind(store.composerInstruction()) == expected, prompt)
            store.sendFromComposer()
            for _ in 0..<8 { await Task.yield() }
            assert(Responses.calls.isEmpty, "Local instruction made a request: " + prompt)
            let turn = store.channel.turns.last!
            assert(turn.prompt == prompt && turn.isComposerProposal && store.draft.isEmpty)
            assert(Turn.composerProposalLabel == "On this iPhone")
            assert(SyncProjection(store.state).items[SyncRecord.name(.turn, turn.id)] == nil)
            let restored = Store(localFolder: path)
            assert(restored.channel.turns.last == turn && restored.draft.isEmpty)
            restored.draft = "A newer draft"
            assert(restored.reopenComposerProposal(turn) == nil && restored.draft == "A newer draft")
            restored.draft = ""
            assert(kind(restored.reopenComposerProposal(turn)) == expected, prompt)
            assert(restored.draft == prompt && SyncProjection.draft(restored.channel).isEmpty)
            let persisted = try JSONDecoder().decode(
                Workspace.self, from: JSONEncoder().encode(restored.state))
            assert(SyncProjection.draft(persisted.channels[0]).isEmpty)
            if expected == "follow-up" {
                let review = restored.channel.followUpReview!
                assert(!restored.resolveFollowUpDraft(review, choice: .replace))
                assert(SyncProjection.draft(restored.channel).isEmpty)
                assert(restored.resolveFollowUpDraft(review, choice: .keep))
                assert(restored.erase(.request(turn.id), in: restored.channel.id))
                assert(restored.channel.followUpReview == nil && restored.draft == prompt)
                let independent = Store(localFolder: path)
                assert(independent.channel.turns.last != turn)
                assert(SyncProjection.draft(independent.channel) == prompt)
            }
            assert(Responses.calls.isEmpty)
        }

        let weekly = Store(localFolder: folder.appendingPathComponent("switch-to-reminder"))
        weekly.channel.repo = repo
        weekly.channel.turns = [Turn(prompt: "Review checkout", workers: [worker])]
        weekly.draft = cases[4].0
        let suggestion = weekly.weeklyStart()!
        weekly.sendFromComposer(skips: .init(weekly: suggestion))
        let reminder = weekly.channel.turns.last!
        assert(reminder.proposalKind == .reminder)
        assert(weekly.reopenComposerProposal(reminder)?.kind == .reminder)

        let store = Store(localFolder: folder.appendingPathComponent("send"))
        store.accountStatus = .enabled("Fixture")
        store.model = "Fixture"
        store.sendFromComposer()
        assert(store.channel.turns.isEmpty)
        let local = "Change your role to launch lead"
        store.draft = local
        store.sendFromComposer()
        let question = "How are the launch plans?"
        store.draft = question
        store.sendFromComposer()
        try await Responses.waitFor { Responses.calls[question] != nil }
        assert(Responses.calls.count == 1)
        assert(Responses.calls[question]?.input.contains { $0["content"]?.contains(local) == true } == false)
        Responses.finish(question, "On track.")
        try await Responses.waitFor { store.channel.runningCount == 0 }

        var running = worker
        running.phase = .running
        store.channel.turns.append(Turn(prompt: "Check activation", workers: [running]))
        store.draft = "Only look at iOS"
        if case .correction(let additions) = store.composerInstruction() {
            assert(additions.isEmpty)
        } else {
            assertionFailure("A correction for a running assignment must stay local until reviewed.")
        }
        store.sendFromComposer()
        let correction = store.channel.turns.last!
        assert(correction.isComposerProposal && Responses.calls.isEmpty)
        let runningTurn = store.channel.turns.count - 2
        store.channel.turns[runningTurn].workers[0].phase = .finished
        assert(store.reopenComposerProposal(correction) == nil)
        assert(store.draft == correction.prompt && SyncProjection.draft(store.channel).isEmpty)
        assert(store.erase(.request(correction.id), in: store.channel.id))
        assert(!store.channel.turns.contains(correction) && store.draft.isEmpty)

        var context = Channel(name: "Studio")
        let requests = (1...7).map { Turn(prompt: "Request \($0)", workers: [worker]) }
        context.turns = requests + [reminder]
        assert(context.contextWindow().map(\.id) == requests.suffix(6).map(\.id))
    }

    private static func kind(_ instruction: ComposerInstruction?) -> String? {
        switch instruction {
        case .role: "role"
        case .home: "home"
        case .correction: "correction"
        case .format: "format"
        case .weekly: "weekly"
        case .reminder: "reminder"
        case .timing: "timing"
        case .publicQuestion: "public"
        case .followUp: "follow-up"
        case nil: nil
        }
    }
}
