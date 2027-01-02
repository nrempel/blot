import Foundation

@MainActor func checkIntents() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let home = Channel(name: "Travel", visited: now)
    var studio = Channel(name: "Studio", visited: now.addingTimeInterval(-20), draft: "Private draft")
    let pinned = Channel(name: "Studio Notes", pinned: true, visited: now.addingTimeInterval(-30))
    let containing = Channel(name: "My Studio", visited: now.addingTimeInterval(-10))
    let archived = Channel(name: "Old work", pinned: true, archived: true)
    let worker = Worker(title: "Private worker", instructions: ["Private request"], answer: "Private answer")
    studio.turns = [Turn(prompt: "Private question", workers: [worker])]
    studio.savedItems = [BriefItem(kind: .fact, text: "Private brief")]
    var workspace = Workspace(home)
    workspace.channels += [studio, pinned, containing, archived]
    let ordered = [pinned.id, home.id, containing.id, studio.id]
    assert(IntentRouting.channels(in: workspace).map(\.id) == ordered)
    assert(IntentRouting.suggestedChannels(in: workspace, matching: " ").map(\.id) == ordered)
    assert(
        IntentRouting.suggestedChannels(in: workspace, matching: " studio ").map(\.id)
            == [studio.id, pinned.id, containing.id])
    assert(IntentRouting.resolveChannel(id: pinned.id, name: "Travel", in: workspace)?.id == pinned.id)
    assert(IntentRouting.resolveChannel(id: nil, name: "  stUDio\n", in: workspace)?.id == studio.id)
    assert(IntentRouting.resolveChannel(id: nil, name: "stu", in: workspace)?.id == pinned.id)
    assert(IntentRouting.resolveChannel(id: nil, name: "notes", in: workspace)?.id == pinned.id)
    assert(IntentRouting.resolveChannel(id: archived.id, name: "Old work", in: workspace) == nil)
    assert(IntentRouting.resolveChannel(id: UUID(), name: "missing", in: workspace) == nil)
    assert(IntentRouting.suggestedChannels(in: workspace, matching: "Old").isEmpty)

    let donations = IntentRouting.spotlightDonations(for: workspace, allowed: true)
    assert(donations.map(\.title) == ["Travel", "Studio", "Studio Notes", "My Studio"])
    assert(
        donations.allSatisfy {
            $0.domainIdentifier == "blot.channels" && $0.contentDescription == "Blot channel"
                && $0.identifier == "blot.channel." + $0.channelID.uuidString
                && SpotlightChannelDonation.channelID(from: $0.identifier) == $0.channelID
        })
    assert(SpotlightChannelDonation.channelID(from: "blot.channel.invalid") == nil)
    assert(SpotlightChannelDonation.channelID(from: studio.id.uuidString) == nil)
    assert(IntentRouting.spotlightDonations(for: workspace, allowed: false).isEmpty)

    assert(IntentRouting.needsMeSummary(for: workspace, at: now) == "Nothing needs you right now.")
    let future = BriefItem(kind: .commitment, text: "Not due", due: now.addingTimeInterval(1))
    workspace.channels[1].savedItems?.append(future)
    assert(IntentRouting.needsMeSummary(for: workspace, at: now) == "Nothing needs you right now.")
    let brief = BriefItem(kind: .commitment, text: "Private follow-up", due: now)
    workspace.channels[1].savedItems?.append(brief)
    assert(IntentRouting.needsMeSummary(for: workspace, at: now) == "1 item needs you.")
    let docs = try Documentation.Review(
        title: "Private docs", url: URL(string: "https://developers.openai.com/api/docs/guides/tools")!,
        text: "Private excerpt")
    let passage = docs.excerpts[0]
    var watch = DocsWatch(passage, channel: studio.id, owner: nil, now: now)!
    watch.outcome = .changed(passage)
    workspace.channels[1].docsWatch = watch
    assert(
        IntentRouting.needsMeSummary(for: workspace, at: now) == "1 item needs you and 1 is ready for review."
    )
    workspace.channels[1].muteResults = true
    assert(IntentRouting.needsMeSummary(for: workspace, at: now) == "1 item needs you.")
    workspace.channels[1].muteResults = nil
    workspace.channels[1].savedItems = nil
    assert(IntentRouting.needsMeSummary(for: workspace, at: now) == "1 item is ready for review.")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    store.state = workspace
    assert(IntentRouting.apply(.openChannel(pinned.id), to: store) && store.state.selected == pinned.id)
    assert(!IntentRouting.apply(.openChannel(archived.id), to: store))
    assert(!IntentRouting.apply(.openChannel(UUID()), to: store))
    assert(!IntentRouting.apply(.askChannel(channelID: archived.id, prompt: "No"), to: store))
    assert(store.state.selected == pinned.id)
    assert(
        IntentRouting.apply(.openChannel(archived.id), to: store, includingArchived: true)
            && store.state.selected == archived.id)
    assert(!IntentRouting.apply(.openChannel(UUID()), to: store, includingArchived: true))
    assert(IntentRouting.apply(.askChannel(channelID: studio.id, prompt: "  Shortcut question\n"), to: store))
    assert(store.state.selected == studio.id && store.channel.draft == "Shortcut question")
    assert(store.channel.savedDrafts?.map(\.text) == ["Private draft"])
    assert(store.channel.turns.map(\.id) == studio.turns.map(\.id))
    let restored = Store(localFolder: root)
    assert(restored.channel.draft == "Shortcut question")
    assert(restored.channel.savedDrafts?.map(\.text) == ["Private draft"])
    assert(IntentRouting.apply(.askChannel(channelID: studio.id, prompt: "Shortcut question"), to: store))
    assert(IntentRouting.apply(.askChannel(channelID: studio.id, prompt: " \n"), to: store))
    assert(store.channel.draft == "Shortcut question" && store.channel.savedDrafts?.count == 1)
    store.channel.address(worker.id)
    store.channel.draft = "Worker reply"
    assert(IntentRouting.apply(.askChannel(channelID: studio.id, prompt: "Shortcut question"), to: store))
    assert(store.channel.target == nil && store.channel.parkedDrafts?[worker.id] == "Worker reply")
    store.channel.passage = try Passage(name: "Private file", bytes: Data("Private contents".utf8))
    assert(!IntentRouting.apply(.askChannel(channelID: studio.id, prompt: "Shortcut question"), to: store))
    assert(!IntentRouting.apply(.askChannel(channelID: studio.id, prompt: "Replace with this"), to: store))
    assert(store.channel.passage != nil && store.channel.draft == "Shortcut question")
    assert(IntentRouting.apply(.whatNeedsMe, to: store))

    // A new task opens the composer where the person last was and changes nothing.
    let before = store.state.selected
    let draft = store.channel.draft
    assert(IntentRouting.newTaskChannel(in: store.state)?.id == studio.id)
    assert(IntentRouting.apply(.newTask, to: store))
    assert(store.state.selected == before && store.channel.draft == draft && store.channel.passage != nil)

    // Only a new task ends an open voice conversation. Ending stops listening and speaking, and the
    // turns already in the channel stay there.
    assert(IntentRoute.newTask.startsComposing)
    let others: [IntentRoute] = [
        .openChannel(studio.id), .askChannel(channelID: studio.id, prompt: "Check"), .whatNeedsMe,
    ]
    assert(others.allSatisfy { !$0.startsComposing })
    var voice = VoiceConversationEngine()
    voice.enter(hasConsented: true, isSignedIn: true, isPlanPaused: false)
    voice.commitUserUtterance("Move the review to Friday", turnID: UUID())
    assert(voice.isActive && voice.turnID != nil)
    let turns = store.channel.turns
    assert(IntentRouting.apply(.newTask, to: store))
    voice.end()
    assert(voice.state == .idle && !voice.isActive && voice.turnID == nil)
    assert(store.channel.turns == turns && store.state.selected == before)
    var stale = workspace
    stale.selected = archived.id
    assert(IntentRouting.newTaskChannel(in: stale) == nil)
    store.state = stale
    assert(!IntentRouting.apply(.newTask, to: store))
}
