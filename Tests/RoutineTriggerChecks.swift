import Foundation

@MainActor func checkRoutineTriggers() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    let home = store.channel.id
    var other = Channel(name: "Studio")
    var old = Channel(name: "Old", archived: true)
    let hidden = SavedRoutine(name: "Hidden", instructions: "Never offered")
    old.routines = [hidden]
    other.routines = [SavedRoutine(name: "Standup", instructions: "Summarize yesterday")]
    store.state.channels += [other, old]

    // Saving validates and never sends.
    rejects { try store.editRoutine(SavedRoutine(name: " ", instructions: "x"), replacing: nil, in: home) }
    rejects { try store.editRoutine(SavedRoutine(name: "A", instructions: ""), replacing: nil, in: home) }
    rejects { try store.editRoutine(SavedRoutine(name: "A", instructions: "x"), replacing: nil, in: old.id) }
    rejects { try store.editRoutine(SavedRoutine(name: "A", instructions: "x"), replacing: UUID(), in: home) }
    let long = String(repeating: "a", count: SavedRoutine.instructionLimit + 1)
    assert(!SavedRoutine(name: "A", instructions: long).valid)
    let morning = SavedRoutine(name: " Morning ", instructions: " Summarize my day\n")
    assert(morning.name == "Morning" && morning.instructions == "Summarize my day")
    try store.editRoutine(morning, replacing: nil, in: home)
    rejects {
        try store.editRoutine(SavedRoutine(name: "morning", instructions: "x"), replacing: nil, in: home)
    }
    assert(store.channel.routines == [morning] && store.channel.turns.isEmpty && store.channel.draft.isEmpty)
    assert(store.channel.routineRuns == nil)

    // Shortcuts is offered routines from open channels only.
    let offered = IntentRouting.routines(in: store.state)
    assert(Set(offered.map(\.name)) == ["Morning", "Standup"])
    assert(IntentRouting.routines(in: store.state, matching: " studio ").map(\.name) == ["Standup"])
    assert(IntentRouting.routines(in: store.state, matching: "Hidden").isEmpty)

    // Missing, archived or mismatched routines change nothing.
    let untouched = store.state
    assert(!IntentRouting.apply(.runRoutine(channelID: home, routineID: UUID()), to: store))
    assert(!IntentRouting.apply(.runRoutine(channelID: old.id, routineID: hidden.id), to: store))
    assert(!IntentRouting.apply(.runRoutine(channelID: other.id, routineID: morning.id), to: store))
    assert(store.state.selected == untouched.selected && store.channel.routineRuns == nil)
    assert(store.channel.draft.isEmpty && store.state.channels.count == untouched.channels.count)

    // Signed out: the instructions wait in the composer and the record says nothing was sent.
    store.channel.draft = "My own draft"
    assert(IntentRouting.apply(.runRoutine(channelID: home, routineID: morning.id), to: store))
    var run = store.channel.routineRuns!.last!
    assert(run.outcome == .draft && run.turn == nil && run.trigger == .shortcuts)
    assert(run.status(in: store.channel) == .needsYou && run.reason!.contains("Nothing was sent"))
    assert(run.dialog(in: store.channel).hasPrefix("Needs you."))
    assert(store.channel.draft == "Summarize my day" && store.channel.turns.isEmpty)
    assert(store.channel.savedDrafts?.map(\.text) == ["My own draft"])
    assert(Store(localFolder: root).channel.routineRuns == [run])

    // Signed in, Shortcuts still only drafts until the person allows sending for this routine.
    store.accountStatus = .enabled("Fixture")
    store.model = "Fixture"
    store.issue = nil
    assert(store.canRequest)
    run = store.startRoutine(morning.id, in: home, trigger: .shortcuts)!
    assert(run.outcome == .draft && store.channel.turns.isEmpty && store.issue == run.reason)

    // An attachment or selected answer in the composer holds the run.
    store.channel.parallelReview = true
    run = store.startRoutine(morning.id, in: home, trigger: .manual)!
    assert(run.outcome == .held && store.channel.turns.isEmpty && run.status(in: store.channel) == .needsYou)
    store.channel.parallelReview = nil

    // Instructions that read as a stop command are never submitted for the person.
    let halt = SavedRoutine(name: "Halt", instructions: "Stop that", shortcutsMaySend: true)
    try store.editRoutine(halt, replacing: nil, in: home)
    run = store.startRoutine(halt.id, in: home, trigger: .shortcuts)!
    assert(run.outcome == .draft && store.channel.draft == "Stop that" && store.channel.turns.isEmpty)
    try store.editRoutine(nil, replacing: halt.id, in: home)
    store.channel.draft = ""

    var allowed = morning
    allowed.shortcutsMaySend = true
    try store.editRoutine(allowed, replacing: morning.id, in: home)
    run = store.startRoutine(morning.id, in: home, trigger: .shortcuts)!
    assert(run.outcome == .sent && store.channel.draft.isEmpty && store.channel.turns.count == 1)
    assert(store.channel.turns[0].id == run.turn && store.channel.turns[0].prompt == "Summarize my day")
    assert(run.dialog(in: store.channel) == "Started Morning in \(store.channel.name). Blot is working.")
    assert(store.channel.routineRuns?.count == 5)
    // Each start is its own request with its own record.
    let evening = SavedRoutine(name: "Evening", instructions: "Plan tomorrow", shortcutsMaySend: true)
    try store.editRoutine(evening, replacing: nil, in: home)
    let again = store.startRoutine(evening.id, in: home, trigger: .manual)!
    assert(again.outcome == .sent && again.turn != run.turn && store.channel.turns.count == 2)

    // Status comes from the saved work. Only a finished answer is Ready.
    func status(_ phase: Worker.Phase, answer: String = "") -> RoutineStatus {
        var worker = Worker(title: "T", instructions: ["Summarize my day"], answer: answer)
        worker.phase = phase
        var channel = Channel(name: "C")
        channel.turns = [Turn(prompt: "Summarize my day", workers: [worker])]
        var sent = RoutineRun(
            routine: morning.id, name: "Morning", trigger: .shortcuts, date: .now, outcome: .sent)
        sent.turn = channel.turns[0].id
        return sent.status(in: channel)
    }
    assert(status(.running) == .working && status(.blocked) == .needsYou && status(.paused) == .paused)
    assert(status(.finished, answer: "Done") == .ready)
    assert(status(.finished) == .stopped && status(.stopped, answer: "Half") == .stopped)
    assert(status(.closed, answer: "x") == .stopped && status(.partial, answer: "Half") == .needsYou)
    var lost = RoutineRun(routine: morning.id, name: "Morning", trigger: .manual, date: .now, outcome: .sent)
    lost.turn = UUID()
    assert(lost.status(in: store.channel) == .stopped)
    for outcome in [RoutineRun.Outcome.draft, .held] {
        let waiting = RoutineRun(
            routine: morning.id, name: "M", trigger: .shortcuts, date: .now, outcome: outcome)
        assert(waiting.status(in: store.channel) == .needsYou)
    }

    // Only the most recent records are kept, and removing a routine keeps its history.
    var crowded = Channel(name: "C")
    for _ in 0..<(RoutineRun.kept + 5) {
        crowded.record(
            RoutineRun(routine: morning.id, name: "M", trigger: .manual, date: .now, outcome: .held))
    }
    assert(crowded.routineRuns?.count == RoutineRun.kept)
    try store.editRoutine(nil, replacing: morning.id, in: home)
    assert(store.channel.routines == [evening] && store.channel.routineRuns?.isEmpty == false)
    assert(store.startRoutine(morning.id, in: home, trigger: .shortcuts) == nil)

    // Older saved channels without routines still load, and a saved record holds no instructions.
    let data = try JSONEncoder().encode(store.state)
    let decoded = try JSONDecoder().decode(Workspace.self, from: data)
    assert(decoded.channels[0].routineRuns?.count == 6)
    let records = String(decoding: try JSONEncoder().encode(store.channel.routineRuns), as: UTF8.self)
    assert(!records.contains("Summarize my day"))
    print("Routine triggers passed")
}
