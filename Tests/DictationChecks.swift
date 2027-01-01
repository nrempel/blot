import Foundation

@MainActor
private final class ScriptedDictation: DictationService {
    var supported: String? = "English"
    var granted: [DictationPermission: DictationAccess] = [:]
    var answers: [DictationPermission: DictationAccess] = [:]
    var requested = [DictationPermission]()
    var whileRequesting: () -> Void = {}
    var fails = false
    var downloads = false
    var starts = 0
    var cancels = 0
    var finalWords: String?
    var hangs = false
    var report: (@MainActor (DictationEvent) -> Void)?

    func language() async -> String? { supported }
    func access(_ permission: DictationPermission) -> DictationAccess { granted[permission] ?? .undetermined }
    func request(_ permission: DictationPermission) async -> DictationAccess {
        requested.append(permission)
        whileRequesting()
        granted[permission] = answers[permission] ?? .granted
        return granted[permission]!
    }
    func start(_ report: @escaping @MainActor (DictationEvent) -> Void) async throws {
        starts += 1
        if fails { throw CocoaError(.featureUnsupported) }
        self.report = report
        report(downloads ? .downloading(0.5) : .listening)
    }
    func finish() async {
        if hangs { try? await Task.sleep(for: .seconds(5)) }
        if let finalWords { report?(.heard(finalWords, final: true)) }
    }
    func cancel() { cancels += 1 }
}

@MainActor
private final class ScriptedComposer {
    var spot = DictationSpot(owner: UUID(), channel: UUID(), target: nil, text: "")
    var writes = 0
    lazy var composer = Dictation.Composer(
        read: { self.spot },
        write: {
            self.spot.text = $0
            self.writes += 1
        })
}

@MainActor
private func settle(_ done: () -> Bool) async {
    for _ in 0..<400 {
        if done() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    fatalError("Dictation didn’t reach the expected state")
}

@MainActor
func checkDictation() async {
    var words = DictationTranscript()
    words.hear("Compare the", final: false)
    words.hear("Compare the plans", final: false)
    assert(words.text == "Compare the plans")
    words.hear("Compare the plans.", final: true)
    words.hear("Then", final: false)
    assert(words.text == "Compare the plans. Then")
    words.hear("Then list gaps", final: true)
    assert(words.text == "Compare the plans. Then list gaps" && words.pending.isEmpty)
    assert(DictationTranscript.join("Ready", "?") == "Ready?")
    assert(DictationTranscript.join("Draft\n", "next") == "Draft\nnext")
    assert(DictationTranscript.join("今日は", "晴れ") == "今日は晴れ")
    assert(DictationTranscript.join("오늘은", "맑음") == "오늘은 맑음")
    assert(DictationTranscript.join("", "First") == "First" && DictationTranscript.join("Kept", "") == "Kept")

    func make(_ text: String = "", enabled: Bool = true) -> (ScriptedDictation, ScriptedComposer, Dictation) {
        let service = ScriptedDictation()
        let desk = ScriptedComposer()
        desk.spot.text = text
        let dictation = Dictation(service: service, defaults: nil, patience: .milliseconds(60))
        if enabled { dictation.enable() }
        return (service, desk, dictation)
    }

    // The first tap explains. Nothing is requested until someone opts in and the page closes.
    do {
        let (service, desk, dictation) = make("Draft", enabled: false)
        dictation.toggle(desk.composer)
        assert(dictation.page == .introduction && !dictation.active && service.requested.isEmpty)
        dictation.page = nil
        dictation.pageClosed()
        assert(!dictation.enabled && !dictation.active && service.starts == 0)
        dictation.toggle(desk.composer)
        dictation.enable()
        assert(service.requested.isEmpty && !dictation.active)
        dictation.pageClosed()
        await settle { dictation.phase == .listening }
        assert(service.requested == [.microphone, .speech] && desk.spot.text == "Draft")
        dictation.disable()
        assert(!dictation.enabled && !dictation.active && service.cancels == 1)
        dictation.toggle(desk.composer)
        assert(dictation.page == .introduction && service.starts == 1)
    }

    // Opting in survives a relaunch. Turning it off does too.
    do {
        let suite = "blot-dictation-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        Dictation(service: ScriptedDictation(), defaults: defaults).enable()
        let restored = Dictation(service: ScriptedDictation(), defaults: defaults)
        assert(restored.enabled)
        restored.disable()
        assert(!Dictation(service: ScriptedDictation(), defaults: defaults).enabled)
    }

    for permission in DictationPermission.allCases {
        for refusal in [DictationAccess.denied, .restricted] {
            for asked in [true, false] {
                let (service, desk, dictation) = make("Keep this")
                if asked {
                    service.answers[permission] = refusal
                } else {
                    service.granted = [.microphone: .granted, .speech: .granted]
                    service.granted[permission] = refusal
                }
                dictation.toggle(desk.composer)
                await settle { dictation.page != nil }
                assert(dictation.page == .blocked(permission, restricted: refusal == .restricted))
                assert(!dictation.active && service.starts == 0 && desk.writes == 0)
                if permission == .microphone { assert(!service.requested.contains(.speech)) }
                if !asked { assert(service.requested.isEmpty) }
                // Allowing access in Settings works on the next tap.
                dictation.page = nil
                service.granted = [.microphone: .granted, .speech: .granted]
                dictation.toggle(desk.composer)
                await settle { dictation.phase == .listening }
                dictation.cancel()
            }
        }
    }

    // Leaving the channel while iOS asks must not start the microphone elsewhere.
    do {
        let (service, desk, dictation) = make("Here")
        service.whileRequesting = { desk.spot.channel = UUID() }
        dictation.toggle(desk.composer)
        await settle { !dictation.active }
        assert(service.starts == 0 && desk.writes == 0)
        let (waiting, other, cancelled) = make()
        waiting.whileRequesting = { cancelled.cancel() }
        cancelled.toggle(other.composer)
        await settle { !waiting.requested.isEmpty && !cancelled.active }
        try? await Task.sleep(for: .milliseconds(20))
        assert(waiting.starts == 0 && waiting.requested == [.microphone] && cancelled.page == nil)
    }

    do {
        let (service, desk, dictation) = make("Keep")
        service.supported = nil
        dictation.toggle(desk.composer)
        await settle { dictation.issue != nil }
        assert(service.requested.isEmpty && !dictation.active)
        service.supported = "English"
        service.fails = true
        dictation.toggle(desk.composer)
        assert(dictation.issue == nil)
        await settle { dictation.issue != nil }
        assert(!dictation.active && desk.spot.text == "Keep" && desk.writes == 0)
    }

    // A language download can outlast a channel switch. Typing meanwhile is kept.
    for observed in [true, false] {
        let (service, desk, dictation) = make("Here")
        service.downloads = true
        dictation.toggle(desk.composer)
        await settle { dictation.phase == .downloading(0.5) }
        desk.spot.text = "Here now"
        dictation.composerChanged(to: desk.spot)
        assert(dictation.active)
        desk.spot.channel = UUID()
        if observed {
            dictation.composerChanged(to: desk.spot)
            assert(!dictation.active)
        }
        service.report?(.listening)
        service.report?(.heard("elsewhere", final: true))
        assert(!dictation.active && service.cancels == 1 && desk.writes == 0)
        let (ready, other, started) = make("Here")
        ready.downloads = true
        started.toggle(other.composer)
        await settle { started.phase == .downloading(0.5) }
        other.spot.text = "Here now"
        started.composerChanged(to: other.spot)
        ready.report?(.listening)
        ready.report?(.heard("and more", final: true))
        assert(other.spot.text == "Here now and more")
        started.cancel()
    }

    // Speech follows the draft. Stopping waits for the final words.
    do {
        let (service, desk, dictation) = make("Check iOS.")
        dictation.toggle(desk.composer)
        await settle { dictation.phase == .listening }
        service.report?(.heard("then", final: false))
        assert(desk.spot.text == "Check iOS. then")
        service.report?(.heard("Then Android", final: false))
        assert(desk.spot.text == "Check iOS. Then Android")
        dictation.composerChanged(to: desk.spot)
        assert(dictation.phase == .listening)
        service.finalWords = "Then Android too."
        dictation.toggle(desk.composer)
        assert(dictation.phase == .finishing)
        dictation.toggle(desk.composer)
        await settle { !dictation.active }
        assert(desk.spot.text == "Check iOS. Then Android too." && dictation.issue == nil)
        service.report?(.heard("late", final: true))
        assert(desk.spot.text == "Check iOS. Then Android too.")
    }

    // Typing, sending, replying to a worker, and changing channel or account all win over speech.
    let changes: [(inout DictationSpot) -> Void] = [
        { $0.text = "Edited" }, { $0.text = "" }, { $0.target = UUID() }, { $0.channel = UUID() },
        { $0.owner = UUID() },
    ]
    for change in changes {
        for observed in [true, false] {
            let (service, desk, dictation) = make("Start")
            dictation.toggle(desk.composer)
            await settle { dictation.phase == .listening }
            service.report?(.heard("one", final: false))
            change(&desk.spot)
            let expected = desk.spot
            if observed { dictation.composerChanged(to: desk.spot) }
            service.report?(.heard("one two", final: true))
            assert(desk.spot == expected && !dictation.active && service.cancels == 1)
        }
    }

    do {
        let (service, desk, dictation) = make("Keep")
        dictation.toggle(desk.composer)
        await settle { dictation.phase == .listening }
        dictation.toggle(desk.composer)
        await settle { !dictation.active }
        assert(dictation.issue != nil && desk.writes == 0)
        dictation.toggle(desk.composer)
        await settle { dictation.phase == .listening }
        service.report?(.heard("these words", final: false))
        service.report?(.stopped("Interrupted"))
        assert(!dictation.active && dictation.issue == "Interrupted" && desk.spot.text == "Keep these words")
        dictation.toggle(desk.composer)
        await settle { dictation.phase == .listening }
        service.hangs = true
        dictation.toggle(desk.composer)
        await settle { !dictation.active }
        assert(desk.spot.text == "Keep these words")
    }

    // Dictated “Stop” or a request stays an ordinary unsent draft.
    do {
        let store = Store(
            localFolder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let (service, _, dictation) = make()
        let id = store.channel.id
        dictation.toggle(
            .init(
                read: {
                    DictationSpot(
                        owner: store.state.owner, channel: store.channel.id, target: store.channel.target,
                        text: store.channel.draft)
                }, write: { store.channel.draft = $0 }))
        await settle { dictation.phase == .listening }
        service.finalWords = "Stop and send this now"
        dictation.toggle(.init(read: { fatalError() }, write: { _ in fatalError() }))
        await settle { !dictation.active }
        assert(store.channel.id == id && store.channel.draft == "Stop and send this now")
        assert(store.channel.turns.isEmpty && store.issue == nil)
    }
    print("Dictation asks only after opt-in, recovers from denial and never sends or overwrites a draft")
}
