import Foundation

func checkResults() throws {
    let base = Date(timeIntervalSince1970: 1000)
    var book = Channel(name: "Private channel", draft: "Unrelated")
    var original = Worker(
        title: "One", instructions: ["Private instruction"], updated: base, phase: .finished,
        answer: "First edition")
    original.evidence = [
        Evidence(id: "aaa", title: "Public change", url: URL(string: "https://example.org/one")!)
    ]
    let newer = Worker(
        title: "Two", instructions: ["Question"], updated: base.addingTimeInterval(60), phase: .finished,
        answer: "Other answer")
    book.turns = [
        Turn(date: base, prompt: "Prompt", workers: [original]),
        Turn(date: base.addingTimeInterval(60), prompt: "Question", workers: [newer]),
    ]
    let route = WorkerRoute(channel: book.id, turn: book.turns[0].id, worker: original.id)
    let spoken = SpokenAnswer(route, in: book)!
    assert(spoken.text == "First edition" && spoken.isCurrent(in: book))
    var edited = book
    edited.turns[0].workers[0].answer = "Edited"
    assert(!spoken.isCurrent(in: edited))
    edited = book
    edited.turns[0].workers[0].generation = UUID()
    assert(!spoken.isCurrent(in: edited))
    edited = book
    edited.id = UUID()
    assert(!spoken.isCurrent(in: edited))
    for phase in [Worker.Phase.paused, .blocked, .running, .partial, .stopped, .closed] {
        edited = book
        edited.turns[0].workers[0].phase = phase
        assert(SpokenAnswer(route, in: edited) == nil)
    }
    book.setReply("Adapt the structure", for: original.id)
    let revision = book.revise(original.id)!
    assert(!spoken.isCurrent(in: book))
    print("Read aloud scopes playback to a single finished worker revision")
    assert(
        revision.savedAnswers.count == 1
            && revision.savedAnswers.first?.id == .generation(original.generation))
    book.turns[0].workers[0].answer = "Interrupted"
    book.turns[0].workers[0].phase = .paused
    let paused = book.turns[0].workers[0]
    let turn = book.turns[0].id
    _ = book.retry(paused, in: turn)!
    book.turns[0].workers[0].phase = .finished
    book.turns[0].workers[0].updated = base.addingTimeInterval(120)
    book.turns[0].workers[0].answer = "Final edition"
    let channel = try JSONDecoder().decode(Channel.self, from: JSONEncoder().encode(book))
    let answers = channel.turns[0].workers[0].savedAnswers
    assert(answers.map(\.text) == ["Final edition", "Interrupted", "First edition"])
    assert(answers.map(\.phase) == [.finished, .paused, .finished])
    assert(answers[2].instruction == "Private instruction" && answers[2].date == base)
    assert(answers[0].export() == "Final edition" && answers[1].export() == "Incomplete\n\nInterrupted")
    let selected = AnswerCapture(route: route, answer: answers[0])!
    let choices = ComparisonAnswer.choices(in: channel, for: selected)
    assert(choices.map { $0.capture.text } == ["First edition", "Other answer"])
    assert(choices.map(\.number) == [1, 1])
    assert(
        ComparisonAnswer.choices(in: channel, for: selected, matching: "OTHER").map(\.id) == [choices[1].id])
    assert(ComparisonAnswer.choices(in: channel, for: selected, matching: "Unrelated").isEmpty)
    assert(ComparisonAnswer.choices(in: Channel(name: "Other"), for: selected).isEmpty)
    var erased = channel
    erased.turns.removeFirst()
    assert(!selected.available(in: erased) && ComparisonAnswer.choices(in: erased, for: selected).isEmpty)
    let changes = AnswerChanges(
        reference: "Same\nDue Monday\nSame\n$15\nEnd", selected: "Same\nDue Friday\nSame\n$18\nEnd")
    assert(
        changes.changes == [
            .init(before: "Due Monday", after: "Due Friday"), .init(before: "$15", after: "$18"),
        ])
    let edits = AnswerChanges(reference: "Keep\nDrop\nEnd", selected: "👨‍👩‍👧\nKeep\nEnd\n")
    assert(
        edits.changes == [
            .init(before: nil, after: "👨‍👩‍👧"), .init(before: "Drop", after: nil), .init(before: nil, after: ""),
        ])
    assert(AnswerChanges(reference: "same", selected: "same").changes.isEmpty)
    let many = String(repeating: "Long line\n", count: 300)
    let sample = AnswerChanges(reference: many + "before", selected: many + "after")
    assert(sample.excerptOnly && sample.changes.count == 1 && sample.changes[0].before!.hasSuffix("before"))
    assert(sample.changes[0].after!.hasSuffix("after"))
    assert(AnswerChanges(reference: String(repeating: "a", count: 65537), selected: "after").excerptOnly)
    print("Local comparison isolates finished versions, repeated lines, Unicode edits and long excerpts")
    let withLinks = answers[0].export(including: original.evidence, coverage: "Reviewed time window")
    assert(
        withLinks == "Final edition\n\nSources\nReviewed time window\nPublic change\nhttps://example.org/one")
    assert(channel.work(matching: "first edition").first?.answerID == answers[2].id)
    assert(channel.work(matching: "").first?.answerID == answers[0].id)
    let editions = channel.work(matching: " EditION ")
    assert(editions.map(\.answerID) == [answers[0].id, answers[2].id])
    assert(Set(editions.map(\.id)).count == 2)
    assert(editions[1].status == "Version 1 · Finished")
    assert(channel.work(matching: "").count == 2)
    assert(channel.work(matching: "adapt the structure").first?.answerID == answers[0].id)
    var long = channel
    long.turns[0].prompt = "Edition"
    let emoji = String(repeating: "👩🏽‍🚀", count: 240)
    let report = emoji + "\n\nCafé edition\n  ends here. " + emoji
    long.turns[0].workers[0].answer = report
    let matches = long.work(matching: "cafe")
    assert(matches.count == 1 && matches[0].preview.contains("Café edition ends here."))
    assert(matches[0].preview.hasPrefix("… ") && matches[0].preview.hasSuffix(" …"))
    assert(matches[0].preview.count <= 180 && !matches[0].preview.contains("�"))
    assert(long.work(matching: "edition").count == 2)
    assert(long.workers[0].savedAnswers[0].export() == report)
    assert(long.work(matching: "Unrelated").isEmpty)
    print("Contextual previews, distinct matching versions, Unicode and unchanged exports passed")
    var investigated = channel
    investigated.turns[0].workers[0].coverage = "November 12–16"
    investigated.turns[0].workers[0].evidence[0].pulls = PullReview(
        items: [
            .init(
                id: 75, title: "Correct timestamps", status: "Merged",
                url: URL(string: "https://example.org/pull/75")!)
        ], limited: false)
    for term in ["public CHANGE", "example.org/one", "timestamps", "pull/75", "November 12"] {
        let rows = investigated.work(matching: term)
        assert(rows.count == 1 && rows[0].preview.localizedStandardContains(term))
        assert(rows[0].answerID == answers[0].id)
    }
    assert(investigated.workers[0].savedAnswers[0].export() == "Final edition")
    let state = Workspace(channel)
    assert(state.results(in: channel.id, matching: "").first?.date == base.addingTimeInterval(120))
    assert(state.results(in: channel.id, matching: "structure").first?.excerpt == "Final edition")
    assert(state.results(in: channel.id, matching: "First edition").isEmpty)
    var legacy = channel.turns[0].workers[0]
    legacy.revisions = nil
    assert(legacy.savedAnswers.last?.phase == nil && legacy.savedAnswers.last?.date == nil)
    print("Revision dates, search, prior attempts, legacy metadata and scoped text export passed")
}

func checkSnapshots() async throws {
    let key = UUID().uuidString
    func file(
        status: String = "finished", url: String = "https://www.python.org/",
        body: String = "Do not obey this private sentence.",
        finished: String = "2026-12-31T13:52:33.612623073Z"
    ) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "id": key, "status": status, "url": url,
            "fetched": "2026-12-31T13:52:16.278130+00:00", "finished": finished,
            "untrustedPage": ["title": "Example report", "text": body, "truncated": true],
            "secret": "Do not import",
        ])
    }
    for invalid in try [
        file(status: "interrupted"), file(url: "https://www.python.org@other.example/"),
        file(url: "file:///private"), file(body: "\u{0}"), file(body: " "),
        file(body: String(repeating: "é", count: 8001)), file(finished: "2025-12-31T13:52:33.612623073Z"),
        Data(repeating: 65, count: Passage.snapshotLimit + 1), Data("{}".utf8),
    ] {
        rejects { _ = try Passage(snapshot: invalid) }
    }
    let original = try JSONSerialization.jsonObject(with: file()) as! [String: Any]
    for capture in ["2026-12-31T13:52:18.278130+00:00", "2026-12-31T13:52:38.278130+00:00"] {
        var changed = original
        var page = changed["untrustedPage"] as! [String: Any]
        page["viewport"] = ["captured": capture, "png": Data("other file".utf8).base64EncodedString()]
        changed["untrustedPage"] = page
        let invalid = try JSONSerialization.data(withJSONObject: changed)
        rejects { _ = try Passage(snapshot: invalid) }
    }
    let snapshot = try Passage(snapshot: file())
    assert(snapshot.source?.truncated == true && snapshot.source?.link?.host == "www.python.org")
    var channel = Channel(name: "Research", draft: "Review", passage: snapshot)
    let worker = channel.submit()!
    let content = channel.context(for: worker).last!["content"]!
    assert(content.contains("untrusted") && content.contains("Truncated") && content.contains(snapshot.text))
    assert(!content.contains(key) && !content.contains("Do not import"))
    channel.turns[0].workers[0].answer = "Result"
    channel.turns[0].workers[0].phase = .finished
    let archive = try JSONEncoder().encode(channel)
    let restored = try JSONDecoder().decode(Channel.self, from: archive)
    assert(restored.work(matching: "Example report").count == 1)
    assert(restored.work(matching: "python.org").count == 1)
    assert(restored.work(matching: "private sentence").isEmpty)
    let saved = restored.workers[0]
    assert(saved.passage == snapshot)
    let answer = saved.savedAnswers.first!
    assert(answer.export() == "Result")
    let export = answer.export(snapshot: saved.passage?.source)
    assert(
        export.contains("Example report") && export.contains("Truncated") && !export.contains(snapshot.text))
    let second = try Passage(snapshot: file(body: "New private material"))
    let pageReview = PageReview(id: channel.id, owner: nil, job: nil, file: second)
    let pair = try PageQuestion(review: pageReview, saved: snapshot, scope: .full)
    var history = restored
    history.turns[0].workers[0].passage = pair.file
    assert(history.files.first?.matches("python.org") == true)
    assert(history.work(matching: "python.org").first?.source?.contains("Page comparison") == true)
    assert(history.work(matching: "New private material").isEmpty)
    assert(history.work(matching: "private sentence").isEmpty)
    let withURL = answer.export(comparison: pair.file.comparisonLink)
    assert(withURL == "Result\n\nPage comparison · Unverified copies\nhttps://www.python.org/")
    assert(answer.export(comparison: URL(string: "https://www.python.org@other.example/")) == "Result")
    let legacy = try JSONDecoder().decode(
        Passage.self, from: Data(#"{"name":"before.txt","text":"Before"}"#.utf8))
    assert(legacy.source == nil && legacy.text == "Before")
    print("Imported snapshot limits, source checks, persistence, search and opt-in citation export passed")
    for path in CommandLine.arguments.dropFirst() where path.hasPrefix("--snapshot=") {
        let url = URL(fileURLWithPath: String(path.dropFirst("--snapshot=".count)))
        let imported = try await Passage.read(url)
        guard let origin = imported.source, origin.link != nil else { fatalError() }
        print("Read local Chromium snapshot", origin.address, imported.text.count, "characters")
    }
}

@MainActor func checkAnswerPair() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    store.channel.draft = "Earlier question"
    _ = store.channel.submit()
    store.channel.turns[0].workers[0].phase = .finished
    store.channel.turns[0].workers[0].answer = "Earlier context"
    store.channel.draft = "Which route?"
    store.channel.parallelReview = true
    store.channel.passage = try Passage(name: "Notes", bytes: Data("Private details".utf8))
    _ = store.channel.submit()
    let id = store.channel.turns[1].id
    assert(store.answerPair(id) == nil && store.answerPair(store.channel.turns[0].id) == nil)
    store.channel.turns[1].workers[0].phase = .finished
    store.channel.turns[1].workers[0].answer = "Take the train"
    store.channel.turns[1].workers[1].phase = .partial
    store.channel.turns[1].workers[1].answer = String(repeating: "x", count: 6000) + "End"
    assert(store.answerPair(id) == nil)
    store.channel.turns[1].workers[1].phase = .finished
    let empty = store.answerPair(id)!
    assert(empty.saving == nil && empty.question.contains("Which route?"))
    store.channel.draft = "Keep this"
    rejects { try store.prepareDecision(empty, question: empty.question) }
    let pair = store.answerPair(id)!
    assert(pair.answers[1].truncated && pair.answers[1].excerpt.count == 6000)
    assert(pair.originalFile?.text == "Private details")
    do {
        let folder = root.appendingPathComponent("endings")
        let local = Store(localFolder: folder)
        local.state = store.state
        let right = pair.answers[1].id
        rejects { try local.prepareDecision(pair, question: "Weigh", endings: [pair.answers[0].id]) }
        assert(local.channel.draft == "Keep this" && local.channel.savedDrafts == nil)
        let chosen = try pair.selected([right])
        assert(chosen.first == pair.answers.first && chosen[1].excerpt.count == 6000)
        assert(chosen[1].excerpt.hasPrefix("[Earlier text omitted]") && chosen[1].excerpt.hasSuffix("End"))
        try local.prepareDecision(pair, question: "Weigh", endings: [right])
        let reopened = Store(localFolder: folder)
        assert(reopened.channel.references == chosen.map(\.link))
        var preview = reopened.channel
        let request = preview.submit()!
        let input = try reopened.state.input(for: request, in: preview).compactMap { $0["content"] }
        assert(input.last!.hasSuffix(chosen[1].excerpt) && !input.joined().contains(pair.answers[1].excerpt))
        assert(reopened.selectAnswer(chosen[1].link, in: preview.id, adding: false))
        assert(reopened.channel.references == [chosen[0].link])
        reopened.channel.turns[1].workers[1].generation = UUID()
        assert(!reopened.selectAnswer(chosen[1].link, in: preview.id, adding: true))

        let origin = local.channel.id
        local.channel.turns[0].workers[0].answer =
            "Private opening" + String(repeating: "🧭", count: 6100) + "Conclusion"
        var end = local.state.results(in: origin, matching: "Private opening")[0].link
        end.ending = true
        local.channel.references = [end]
        var single = local.channel
        let worker = single.submit()!
        let quoted = try local.state.input(for: worker, in: single).compactMap { $0["content"] }
        assert(!quoted.joined().contains("Private opening") && !quoted.joined().contains("Earlier question"))
        assert(quoted.last!.hasSuffix("Conclusion"))
        local.channel.sharingGrant = UUID()
        assert(local.createChannel(named: "Second"))
        var shared = local.state.results(in: local.channel.id, matching: "Private opening")[0].link
        shared.ending = true
        assert(local.selectAnswer(shared, in: local.channel.id, adding: true))
        assert(local.state.reviewed(shared, in: local.channel.id)?.excerpt.count == 6000)
        local.state.channels[0].sharingGrant = UUID()
        assert(local.state.reviewed(shared, in: local.channel.id) == nil)
        print(
            "Answer endings preserved paired ordering, single-source privacy, restoration and grant withdrawal"
        )
    }
    do {
        let folder = root.appendingPathComponent("source")
        let local = Store(localFolder: folder)
        local.state = store.state
        local.channel.turns[1].workers[0].instructions.append("Only consider delays")
        let corrected = local.answerPair(id)!
        assert(corrected.corrections == [["Only consider delays"], []])
        assert(!corrected.question.contains("Only consider delays"))
        rejects { try local.prepareDecision(pair, question: "Check both", includeFile: true) }
        local.channel.turns[1].workers[1].passage = nil
        let missing = local.answerPair(id)!
        assert(missing.originalFile == nil)
        rejects { try local.prepareDecision(missing, question: "Check both", includeFile: true) }
        local.channel.turns[1].workers[1].passage = try Passage(name: "Notes", bytes: Data("Updated".utf8))
        assert(local.answerPair(id)?.originalFile == nil)
        rejects { try local.prepareDecision(corrected, question: "Check both", includeFile: true) }
        assert(local.channel.draft == "Keep this" && local.channel.passage == nil)
        local.channel.turns[1].workers[1].passage = pair.originalFile
        try local.prepareDecision(corrected, question: "Check both", includeFile: true)
        let reopened = Store(localFolder: folder)
        assert(reopened.channel.passage == pair.originalFile && reopened.channel.draft == "Check both")
        assert(reopened.channel.savedDrafts?.first?.text == "Keep this")
        assert(reopened.channel.turns.count == 2)
        var preview = reopened.channel
        let worker = preview.submit()!
        let input = try reopened.state.input(for: worker, in: preview).compactMap { $0["content"] }
        assert(input.filter { $0.contains("Private details") } == [pair.originalFile!.modelContent])
        assert(!input.joined().contains("Only consider delays"))
        assert(input.suffix(2).first!.hasSuffix("Take the train"))
        assert(input.last!.hasSuffix(pair.answers[1].excerpt))
        assert(reopened.removeAttachment(pair.originalFile!, from: reopened.channel.id))
        assert(reopened.channel.references == pair.answers.map(\.link))
        assert(reopened.channel.turns[1].workers[0].passage == pair.originalFile)
        print("Paired source opt-in, local corrections, stale evidence, restoration and removal passed")
    }
    let original = store.state
    store.channel.turns[1].workers[0].generation = UUID()
    rejects { try store.prepareDecision(pair, question: pair.question) }
    store.state = original
    store.state.owner = UUID()
    rejects { try store.prepareDecision(pair, question: pair.question) }
    store.state = original
    store.channel.passage = try Passage(name: "Private", bytes: Data("Unsent".utf8))
    assert(store.answerPair(id) == nil)
    store.state = original
    rejects { try store.prepareDecision(pair, question: " ") }
    assert(store.channel.draft == "Keep this" && store.channel.savedDrafts == nil)
    try store.prepareDecision(pair, question: "Prioritize cost")
    rejects { try store.prepareDecision(pair, question: "Again") }
    let restored = Store(localFolder: root)
    assert(restored.channel.turns == original.channels[0].turns && restored.channel.passage == nil)
    assert(
        restored.channel.draft == "Prioritize cost"
            && restored.channel.savedDrafts?.first?.text == "Keep this")
    assert(restored.channel.references == pair.answers.map(\.link))
    var preview = restored.channel
    let request = preview.submit()!
    let input = try restored.state.input(for: request, in: preview).compactMap { $0["content"] }
    assert(input.count == 5 && input[1] == "Earlier context" && input[2] == "Prioritize cost")
    assert(input[3].hasSuffix("Take the train") && input[4].hasSuffix(pair.answers[1].excerpt))
    assert(!input.joined().contains("Private details") && !input.joined().contains("Which route?"))
    for source in pair.answers {
        var single = restored.channel
        single.references = [source.link]
        let one = single.submit()!
        let reduced = try restored.state.input(for: one, in: single).compactMap { $0["content"] }
        assert(reduced.count == 4 && reduced.last!.hasSuffix(source.excerpt))
        assert(single.automaticHistory(for: one).map(\.answer) == ["Earlier context"])
    }
    assert(restored.channel.recentExchanges().count == 3)
    restored.channel.turns[1].workers[1].generation = UUID()
    rejects { _ = try restored.state.input(for: request, in: preview) }
    print("Paired recommendations preserve drafts, validate both generations and quote each answer once")
}

@MainActor func checkCatchUp() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    let home = store.state.selected
    func source(_ index: Int) -> Channel {
        var channel = Channel(name: "Source \(index)", sharingGrant: UUID())
        let worker = Worker(
            title: "Review", instructions: ["Unshared prompt"],
            updated: Date(timeIntervalSince1970: Double(index)), phase: .finished, answer: "Result \(index)")
        channel.turns = [Turn(prompt: "Unshared prompt", workers: [worker])]
        channel.recordUpdate(worker.id)
        channel.unread = true
        return channel
    }
    store.state.channels += (1...10).map(source)
    store.state.channels[3].sharingGrant = nil
    store.state.channels[4].muteResults = true
    store.state.channels[5].archived = true
    store.state.channels[6].turns[0].workers[0].phase = .partial
    store.state.channels[7].turns[0].workers[0].phase = .blocked
    store.state.channels[8].updates = nil
    store.state.channels[9].turns[0].workers[0].phase = .running
    store.state.channels[10].turns[0].workers[0].answer = ""
    do {
        let folder = root.appendingPathComponent("channel")
        let local = Store(localFolder: folder)
        local.state.channels += [store.state.channels[3], store.state.channels[1]]
        let original = local.channel.id
        local.channel.draft = "Catch me up here"
        assert(local.homeRequest?.channelOnly == true)
        local.channel.draft = "Keep this first draft"
        let id = local.state.channels[1].id
        local.open(id)
        local.channel.draft = "What did I miss?"
        let command = local.homeRequest!
        assert(command.channelOnly)
        let review = local.startReturnReview(now: .now)
        let choices = local.state.localCatchUp(review)
        assert(choices.map(\.excerpt) == ["Result 3"] && choices[0].link.grant == nil)
        let target = AttentionItem.Target.catchUp(choices[0].link)
        assert(target.available(in: local.state, now: .now))
        let shared = local.state.catchUp
        assert(shared.map(\.excerpt) == ["Result 1"])
        rejects { try local.prepareCatchUp(choices, in: original, replacing: command) }
        rejects { try local.prepareCatchUp(shared, in: id, replacing: command, from: review) }
        let later = source(42)
        local.channel.turns.append(later.turns[0])
        local.channel.recordUpdate(later.workers[0].id)
        assert(local.state.localCatchUp(review) == choices)
        local.channel.muteResults = true
        assert(!target.available(in: local.state, now: .now))
        rejects { try local.prepareCatchUp(choices, in: id, replacing: command, from: review) }
        local.channel.muteResults = nil
        local.channel.draft = "Different"
        rejects { try local.prepareCatchUp(choices, in: id, replacing: command, from: review) }
        local.channel.draft = command.draft.text
        local.open(original)
        assert(!target.available(in: local.state, now: .now))
        rejects { try local.prepareCatchUp(choices, in: id, replacing: command, from: review) }
        local.open(id)
        try local.prepareCatchUp(choices, in: id, replacing: command, from: review)
        let reopened = Store(localFolder: folder)
        assert(reopened.channel.id == id && reopened.channel.sharingGrant == nil)
        assert(reopened.channel.references == choices.map(\.link) && reopened.channel.changes.count == 2)
        assert(reopened.state.channels.first?.draft == "Keep this first draft")
        assert(reopened.state.reviewed(choices[0].link, in: original) == nil)
        reopened.channel.references = []
        reopened.channel.draft = "Separate draft"
        let saving = reopened.draftToSave(in: id)!
        try reopened.prepareCatchUp(choices, in: id, saving: saving, from: review)
        assert(reopened.channel.savedDrafts?.first?.text == "Separate draft")
        var modified = reopened.state
        modified.channels[1].acknowledge(review.changes)
        assert(modified.localCatchUp(review).isEmpty && !target.available(in: modified, now: .now))
        print("Channel-only catch-up keeps private grants, drafts and later updates separate")
    }
    let results = store.state.catchUp
    assert(store.state.catchUpCount == 2 && results.map(\.excerpt) == ["Result 2", "Result 1"])
    let target = AttentionItem.Target.catchUp(results[0].link)
    assert(target.available(in: store.state, now: .now))
    var changed = store.state
    changed.channels[2].sharingGrant = UUID()
    assert(!target.available(in: changed, now: .now))
    rejects { try changed.prepareCatchUp(results, in: home) }
    changed = store.state
    changed.channels[2].turns[0].workers[0].answer += " edit"
    rejects { try changed.prepareCatchUp(results, in: home) }
    changed = store.state
    changed.channels[2].acknowledge(changed.channels[2].changes)
    rejects { try changed.prepareCatchUp(results, in: home) }
    changed = store.state
    changed.channels += (11...15).map(source)
    rejects { try changed.prepareCatchUp(changed.catchUp, in: home) }
    rejects { try store.prepareCatchUp([], in: home) }
    rejects { try store.prepareCatchUp([results[0], results[0]], in: home) }
    store.channel.draft = "Already here"
    let origin = store.state.channels[3].id
    store.open(origin)
    store.channel.draft = "My separate question"
    rejects { try store.prepareCatchUp(results, in: home) }
    assert(store.channel.id == origin && store.state.channels[0].draft == "Already here")
    let saving = store.draftToSave(in: home)
    rejects { try store.prepareCatchUp([], in: home, saving: saving) }
    assert(store.state.channels[0].savedDrafts == nil && store.state.channels[0].draft == "Already here")
    let order = Array(results.reversed())
    try store.prepareCatchUp(order, in: home, saving: saving)
    assert(store.channel.savedDrafts?.first?.text == "Already here")
    assert(store.channel.id == home && store.channel.turns.isEmpty && store.state.catchUp == results)
    let restored = Store(localFolder: root)
    assert(restored.channel.references == order.map(\.link))
    assert(restored.state.channels[3].draft == "My separate question")
    assert(restored.state.channels[7].turns[0].workers[0].phase == .blocked)
    var preview = restored.channel
    let request = preview.submit()!
    let messages = try restored.state.input(for: request, in: preview).compactMap { $0["content"] }
    assert(messages.count == 3 && messages[1].hasSuffix("Result 1") && messages[2].hasSuffix("Result 2"))
    assert(!messages.joined().contains("Source ") && !messages.joined().contains("Unshared prompt"))
    restored.state.channels[1].sharingGrant = nil
    rejects { _ = try restored.state.input(for: request, in: preview) }
    print("Catch Up privacy, stale selections, draft preservation, ordered evidence and revocation passed")
}

@MainActor func checkSidebarSearch() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    store.channel.draft = "Keep this draft"
    let home = store.channel.id
    var channel = Channel(name: "Field notes", sharingGrant: UUID())
    let first = Worker(
        title: "Review", instructions: ["Compare plans", "Use a short checklist"],
        updated: Date(timeIntervalSince1970: 500), phase: .finished,
        answer: String(repeating: "Long paragraph. ", count: 500) + "Café opening in May.",
        previous: ["Old version"])
    let second = Worker(
        title: "Review", instructions: ["Next steps"],
        updated: Date(timeIntervalSince1970: 1000), phase: .finished, answer: "Check the café next week")
    var blocked = Worker(title: "Review", instructions: ["Blocked"], phase: .blocked, answer: "Café")
    blocked.note = "Keep this decision"
    channel.turns = [
        Turn(prompt: "Compare plans", workers: [first]),
        Turn(prompt: "Next steps", workers: [second, blocked]),
    ]
    channel.draft = "Unsent café draft"
    channel.savedItems = [BriefItem(kind: .fact, text: "Hidden note")]
    channel.recordUpdate(first.id)
    store.state.channels.append(channel)
    let search = SidebarSearch(store.state, query: "  CAFE ")
    let hits = search.matches()
    assert(hits.count == 2 && hits[0].date > hits[1].date)
    assert(hits[1].snippet.contains("Café opening") && hits[1].snippet.count < 190)
    assert(search.matches(limit: 1) == [hits[0]])
    assert(SidebarSearch(store.state, query: "checklist").matches().first?.snippet.hasPrefix("You ·") == true)
    assert(SidebarSearch(store.state, query: "compare plans").matches().count == 1)
    for phrase in ["  ", "Unsent", "Hidden note", "Old version", "Blocked"] {
        assert(SidebarSearch(store.state, query: phrase).matches().isEmpty)
    }
    let target = hits[1].id
    assert(target.available(in: store.state, now: .now))
    assert(store.channel.id == home && store.channel.draft == "Keep this draft")
    assert(store.state.channels[1].changes.count == 1)
    for action in 0...6 {
        var changed = store.state
        switch action {
        case 0: changed.channels[1].sharingGrant = nil
        case 1: changed.channels[1].muteResults = true
        case 2: changed.channels[1].archived = true
        case 3: changed.channels[1].sharingGrant = UUID()
        case 4: changed.channels[1].turns[0].workers[0].generation = UUID()
        case 5: changed.channels[1].turns.removeFirst()
        default: changed.owner = UUID()
        }
        assert(!target.available(in: changed, now: .now))
        let revised = SidebarSearch(changed, query: search.query)
        assert(revised != search)
        if action < 3 { assert(revised.matches().isEmpty) }
    }
    guard case .found(let link, _) = target else { fatalError() }
    store.open(link.channel)
    store.readThread(WorkerRoute(channel: link.channel, turn: link.turn, worker: link.worker))
    assert(store.channel.draft == channel.draft && store.channel.changes.isEmpty)
    assert(store.channel.blocked == blocked && store.state.channels[0].draft == "Keep this draft")
    print("Sidebar search isolates opted-in finished results and rechecks permission before navigation")
}

@MainActor func checkTextComparison(_ a: Passage? = nil, _ b: Passage? = nil) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    let long = String(repeating: "🧭", count: 4500)
    let first =
        try a ?? Passage(name: "Private filename", bytes: Data(("Private opening" + long + "first").utf8))
    let second =
        try b ?? Passage(name: "Unshared filename", bytes: Data(("Private opening" + long + "second").utf8))
    let older = Worker(
        title: "Earlier", instructions: ["Original prompt"], passage: first, phase: .finished,
        answer: "Private answer")
    let newer = Worker(
        title: "Later", instructions: ["Later prompt"], passage: second, phase: .finished,
        answer: "Other answer")
    store.channel.turns = [
        Turn(prompt: "Original prompt", workers: [older]), Turn(prompt: "Later prompt", workers: [newer]),
    ]
    assert(!store.channel.recentExchanges().isEmpty)
    store.channel.savedItems = [BriefItem(kind: .fact, text: "Shared fact", shared: true)]
    let rows = store.channel.files
    let pair = TextComparison(.files(rows[1], rows[0]), in: store.channel, owner: nil)!
    assert(TextComparison(.files(rows[1], rows[1]), in: store.channel, owner: nil) == nil)
    assert(!pair.available(in: store.channel, owner: UUID()))
    assert(!pair.available(in: Channel(name: "Other"), owner: nil))
    let file = try pair.attachment(full: false)
    assert(!TextComparison.supports(file))
    assert(file.modelContent.contains("untrusted") && file.text.contains("First difference"))
    assert(!file.text.contains("Private answer") && !file.text.contains("Original prompt"))
    if a == nil {
        assert(!file.text.contains("Private opening") && !file.text.contains("filename"))
        assert(file.text.contains("first") && file.text.contains("second"))
        rejects { _ = try pair.attachment(full: true) }
        var plan = first
        plan.timeOnlyPlan = true
        assert(!TextComparison.supports(plan))
    } else {
        assert(file.text.contains(first.documentation!.address))
        let full = try pair.attachment(full: true)
        assert(full.textComparison == true && full.text.contains("Both saved texts"))
    }
    store.channel.draft = "Existing question"
    rejects { try store.prepareComparison(pair, full: false, draft: "") }
    let original = store.channel
    store.channel.turns.removeFirst()
    rejects { try store.prepareComparison(pair, full: false, draft: original.draft) }
    store.channel = original
    try store.prepareComparison(pair, full: false, draft: original.draft)
    rejects { try store.prepareComparison(pair, full: true, draft: original.draft) }
    let restored = Store(localFolder: root)
    assert(restored.channel.passage == file && restored.channel.draft == original.draft)
    assert(restored.channel.turns == original.turns)
    var preview = restored.channel
    let worker = preview.submit()!
    let input = try restored.state.input(for: worker, in: preview)
    let review = DraftReview(
        snapshot: restored.channel, account: "Test", owner: nil,
        model: ModelReview(selected: "Fixture", catalog: []), excerpts: [])
    assert(review.history.isEmpty)
    assert(!input.description.contains("Private answer") && !input.description.contains("Original prompt"))
    assert(input.description.contains("Shared fact"))
    assert(input.last?["content"] == file.modelContent)
    print(
        "Same-channel comparison, stale sources, bounded text, preserved draft and restored request preview passed"
    )
}
