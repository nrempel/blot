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
    let live = state.sidebar(at: now)
    assert(live.active.count == 2 && live.active.allSatisfy { $0.archived })
    let pair = live.active.first { $0.id == work.turns[1].id }!
    assert(pair.tasks.map(\.name) == [b.title, c.title])
    assert(pair.number == 2 && pair.channel == work.name && pair.label.contains("#2"))
    assert(
        pair.tasks[0].id
            == .active(
                WorkerRoute(
                    channel: work.id, turn: work.turns[1].id,
                    worker: b.id), generation: b.generation))
    assert(pair.tasks.allSatisfy { $0.id.available(in: state, now: now) })
    assert(!pair.tasks[0].id.available(in: Workspace(), now: now))
    let single = live.active.first { $0.id == work.turns[0].id }!
    assert(single.tasks[0].name == nil && single.tasks[0].status == a.note)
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
    assert(single.tasks[0].id.available(in: state, now: now))
    let remaining = state.sidebar(at: now)
    assert(remaining.active.count == 1 && remaining.active[0].tasks.map(\.id) == [pair.tasks[0].id])
    assert(remaining.attention.first?.kind == .blocked && state.channels[1].draft == work.draft)
    var replaced = state
    replaced.channels[1].turns[1].workers[0].generation = UUID()
    assert(!pair.tasks[0].id.available(in: replaced, now: now))
    try state.restore()
    assert(state.sidebar(at: now).active.isEmpty)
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
    assert(!single.tasks[0].id.available(in: state, now: now))
    assert(items.allSatisfy { !$0.id.available(in: state, now: now) })
    print(
        "Active threads, attention ordering, muted updates, interrupted and archived work, stale navigation and restore passed"
    )
}
