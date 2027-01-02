import Foundation

@MainActor func checkVoiceConversation() async throws {
    var buffer = VoiceSentenceBuffer()
    assert(buffer.append("").isEmpty)
    assert(buffer.append("The value is 3.").isEmpty)
    assert(buffer.append("14. Next") == ["The value is 3.14."])
    assert(buffer.append(" sentence! Last") == ["Next sentence!"])
    assert(buffer.finish() == ["Last"])
    assert(buffer.spokenLength == "The value is 3.14. Next sentence! Last".count)
    assert(buffer.finish().isEmpty)
    buffer.reset()
    assert(buffer.spokenLength == 0)
    assert(buffer.append("First line\n続き。") == ["First line", "続き。"])

    var engine = VoiceConversationEngine()
    engine.enter(hasConsented: false, isSignedIn: false, isPlanPaused: false)
    assert(engine.state == .paused(.signedOut))
    engine.end()
    engine.enter(hasConsented: true, isSignedIn: true, isPlanPaused: true)
    assert(engine.state == .paused(.planPaused))
    engine.end()
    engine.enter(hasConsented: false, isSignedIn: true, isPlanPaused: false)
    assert(engine.state == .consent)
    engine.beginListening()
    assert(engine.state == .listening)

    let turn = UUID()
    engine.commitUserUtterance(" \n", turnID: turn)
    assert(engine.turnID == nil && engine.latestUtterance.isEmpty)
    engine.receivePartialTranscript("Tell me")
    assert(engine.partialTranscript == "Tell me")
    engine.discardPartialTranscript()
    assert(engine.partialTranscript.isEmpty && engine.state == .listening)
    engine.commitUserUtterance("Tell me a joke.", turnID: turn)
    assert(engine.state == .thinking && engine.partialTranscript.isEmpty)
    assert(engine.latestUtterance == "Tell me a joke.")
    assert(engine.receiveAssistantDelta("First.", turnID: turn).isEmpty)
    assert(engine.receiveAssistantDelta(" And more", turnID: turn) == ["First."])
    assert(engine.state == .speaking && engine.latestReply == "First. And more")
    engine.bargeIn(partialText: "Actually")
    assert(engine.state == .listening && engine.partialTranscript == "Actually")
    assert(engine.receiveAssistantDelta(" stale", turnID: turn).isEmpty)
    assert(engine.finishAssistantResponse(turnID: turn).isEmpty)

    let second = UUID()
    engine.commitUserUtterance("Actually, thanks.", turnID: second)
    assert(engine.receiveAssistantDelta("You're welcome!", turnID: second).isEmpty)
    assert(engine.finishAssistantResponse(turnID: second) == ["You're welcome!"])
    assert(engine.state == .speaking)
    engine.playbackDrained()
    assert(engine.state == .listening && engine.turnID == nil)
    engine.commitUserUtterance("One more.", turnID: second)
    assert(engine.finishAssistantResponse(turnID: second).isEmpty && engine.state == .listening)
    engine.commitUserUtterance("Spell that.", turnID: second)
    assert(engine.receiveAssistantSnapshot("Cafe", turnID: second) == [])
    assert(engine.receiveAssistantSnapshot("Cafe\u{301}.", turnID: second) == [])
    assert(engine.receiveAssistantSnapshot("Changed.", turnID: second) == nil)
    assert(engine.finishAssistantResponse(turnID: second) == ["Café."])

    engine.pause(.interrupted)
    assert(engine.state == .paused(.interrupted))
    engine.beginListening()
    assert(engine.state == .listening)
    engine.pause(.routeChanged)
    assert(engine.state == .paused(.routeChanged))
    engine.beginListening()
    engine.pause(.offline)
    assert(engine.state == .paused(.offline))
    engine.beginListening()
    assert(engine.state == .listening)
    engine.pause(.permissionDenied(canOpenSettings: true))
    assert(engine.state == .paused(.permissionDenied(canOpenSettings: true)))
    engine.end()
    assert(engine.state == .idle && engine.partialTranscript.isEmpty && engine.latestReply.isEmpty)
    assert(engine.latestUtterance.isEmpty)

    var channel = Channel(name: "Voice")
    channel.draft = "Keep this typed draft."
    channel.parallelReview = true
    assert(channel.appendVoiceTurn("   ") == nil && channel.turns.isEmpty)
    let prompt = "Stop, stop—actually, tell me the time."
    let reply = "It’s 11:08.\nNoted: you said “stop” twice."
    let route = channel.appendVoiceTurn(prompt)!
    assert(!VoiceSafetyPolicy.requiresOnScreenReview(in: channel))
    assert(channel.turns.count == 1 && channel.turns[0].workers.count == 1)
    var workspace = Workspace(channel)
    let worker = route.resolve(in: channel)!
    var waiting = workspace
    assert(waiting.update(route.worker, generation: worker.generation) { $0.phase = .blocked })
    assert(VoiceSafetyPolicy.requiresOnScreenReview(in: waiting.channels[0]))
    assert(
        workspace.update(route.worker, generation: worker.generation) {
            $0.appendStreamText(reply)
            $0.phase = .finished
        })
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let archive = Archive(file: folder.appendingPathComponent("workspace.json"))
    defer { try? FileManager.default.removeItem(at: folder) }
    try archive.save(workspace)
    let restored = try Archive(file: archive.file).load().channels[0]
    assert(restored.draft == channel.draft && restored.parallelReview == true)
    assert(restored.turns[0].prompt == prompt && restored.turns[0].ordinaryAnswer?.answer == reply)
    assert(route.resolve(in: restored)?.instructions == [prompt])
    assert(!VoiceSafetyPolicy.requiresOnScreenReview(in: restored))
    checkVoiceChannelApprovals()
    try await checkVoiceCorrection()
    checkArchivedVoice()
    print("Voice conversation checks passed.")
}

private func checkVoiceChannelApprovals() {
    var channel = Channel(name: "Voice approvals")
    var publication = WriteProposal(
        channel: channel.id, adapter: "github.issue-comment",
        identity: .init(account: UUID(), provider: "GitHub", login: "example"),
        target: ["repo": "example/studio", "number": "1"], content: ["body": "Draft"])
    channel.writes = [publication]
    assert(VoiceSafetyPolicy.requiresOnScreenReview(in: channel))
    publication.phase = .unconfirmed
    channel.writes = [publication]
    assert(VoiceSafetyPolicy.requiresOnScreenReview(in: channel))
    publication.phase = .completed
    channel.writes = [publication]
    assert(!VoiceSafetyPolicy.requiresOnScreenReview(in: channel))

    var task = ComputerTask(prompt: "Read a page")
    channel.computerTasks = [task]
    assert(!VoiceSafetyPolicy.requiresOnScreenReview(in: channel))
    task.apply(.requiresAction([ComputerAction(id: "site", kind: .origin, origin: "https://example.org")]))
    channel.computerTasks = [task]
    assert(channel.turns.isEmpty && VoiceSafetyPolicy.requiresOnScreenReview(in: channel))
    task.apply(.turnCancelled("turn"))
    channel.computerTasks = [task]
    assert(!VoiceSafetyPolicy.requiresOnScreenReview(in: channel))
}

@MainActor private func checkArchivedVoice() {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(localFolder: folder)
    store.accountStatus = .enabled("Fictional")
    store.model = "Fixture"
    assert(store.voicePause == nil)
    store.channel.archived = true
    guard case .unavailable? = store.voicePause else {
        fatalError("Archived voice should pause before capture")
    }
    assert(store.sendVoice("Not sent", in: store.channel.id) == nil && store.channel.turns.isEmpty)
    store.channel.archived = false
    assert(store.voicePause == nil)
}

@MainActor private func checkVoiceCorrection() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(localFolder: folder)
    store.accountStatus = .enabled("Fictional")
    store.model = "Fixture"
    let channel = store.channel.id
    for partial in ["", "Take the train from "] {
        let prompt = "How do I get to the pier?"
        let correction = "Actually, I meant the other pier."
        let first = store.sendVoice(prompt, in: channel)!
        try await Responses.waitFor { Responses.calls[prompt] != nil }
        Responses.calls[prompt]?.deliver(partial)
        store.interruptVoice(first.route, generation: UUID())
        assert(first.route.resolve(in: store.channel)?.phase == .running)
        store.interruptVoice(first.route, generation: first.generation)
        assert(first.route.resolve(in: store.channel)?.phase == .stopped)
        Responses.finish(prompt, "A late delta")
        assert(first.route.resolve(in: store.channel)?.answer == partial)

        let next = store.sendVoice(correction, in: channel)!
        try await Responses.waitFor { Responses.calls[correction] != nil }
        var expected = [["role": "user", "content": prompt]]
        if !partial.isEmpty { expected.append(["role": "assistant", "content": partial]) }
        expected.append(["role": "user", "content": correction])
        assert(Responses.calls[correction]?.input.suffix(expected.count).elementsEqual(expected) == true)
        Responses.finish(correction, "Got it.")
        try await Responses.waitFor { next.route.resolve(in: store.channel)?.phase == .finished }
        store.channel.recentMessages = false
        assert(store.channel.automaticHistory(for: next.route.resolve(in: store.channel)!).isEmpty)
        store.channel.recentMessages = true
    }
}
