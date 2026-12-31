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
    book.setReply("Adapt the structure", for: original.id)
    let revision = book.revise(original.id)!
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
    let withLinks = answers[0].export(including: original.evidence, coverage: "Reviewed time window")
    assert(
        withLinks == "Final edition\n\nSources\nReviewed time window\nPublic change\nhttps://example.org/one")
    assert(channel.work(matching: "first edition").first?.answerID == answers[2].id)
    assert(channel.work(matching: "").first?.answerID == answers[0].id)
    let state = Workspace(channel)
    assert(state.results(in: channel.id, matching: "").first?.date == base.addingTimeInterval(120))
    assert(state.results(in: channel.id, matching: "structure").first?.excerpt == "Final edition")
    assert(state.results(in: channel.id, matching: "First edition").isEmpty)
    var legacy = channel.turns[0].workers[0]
    legacy.revisions = nil
    assert(legacy.savedAnswers.last?.phase == nil && legacy.savedAnswers.last?.date == nil)
    print("Revision dates, search, prior attempts, legacy metadata and scoped text export passed")
}
