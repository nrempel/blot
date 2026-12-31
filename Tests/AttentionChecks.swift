import Foundation

func checkAttention() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var work = Channel(name: "Any name", archived: true, draft: "Unrelated draft")
    work.muteResults = true
    let a = Worker(title: "Main", instructions: ["First"])
    let b = Worker(title: "Second", instructions: ["Second"])
    let c = Worker(title: "Independent review", instructions: ["Second"])
    work.turns = [Turn(prompt: "First", workers: [a]), Turn(prompt: "Second", workers: [b, c])]
    let late = BriefItem(kind: .commitment, text: "Late", due: now.addingTimeInterval(-1))
    let soon = BriefItem(kind: .commitment, text: "Soon", due: now.addingTimeInterval(100))
    let later = BriefItem(kind: .commitment, text: "Later", due: now.addingTimeInterval(86401))
    let done = BriefItem(kind: .commitment, text: "Done", due: now, done: true)
    work.savedItems = [soon, later, done, late]
    var state = Workspace()
    state.channels.append(work)
    state.update(a.id, generation: a.generation) {
        $0.phase = .finished
        $0.answer = "Finished"
    }
    assert(!state.channels[1].unread && state.channels[1].changes.isEmpty)
    state.update(c.id, generation: c.generation) {
        $0.phase = .blocked
        $0.note = "Access required"
    }
    assert(state.channels[1].unread && state.channels[1].changes.first?.route.worker == c.id)
    try state.restore()
    let items = state.attention(at: now)
    assert(items.map(\.kind) == [.blocked, .overdue, .paused, .upcoming])
    assert(items.allSatisfy { $0.archived && $0.id.available(in: state, now: now) })
    assert(items[0].title.contains(c.title) && items[0].detail == "Access required")
    assert(items[1].title == "Late" && items[3].title == "Soon")
    assert(state.attention(at: now.addingTimeInterval(1)).count == 5)
    let restored = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(state))
    assert(restored.channels[1].muteResults == true)
    assert(restored.attention(at: now).map(\.id) == items.map(\.id))
    state.channels[1].turns[1].workers[1].generation = UUID()
    assert(!items[0].id.available(in: state, now: now))
    state.channels[1].savedItems?[3].done = true
    state.channels[1].savedItems?[0].due = now.addingTimeInterval(500)
    assert(!items[1].id.available(in: state, now: now) && !items[3].id.available(in: state, now: now))
    assert(state.channels[1].draft == "Unrelated draft")
    state.remove(work.id)
    assert(items.allSatisfy { !$0.id.available(in: state, now: now) })
    print(
        "Attention ordering, muted updates, interrupted and archived work, stale navigation and restore passed"
    )
}
