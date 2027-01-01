import AVFoundation
import Speech
import SwiftUI

extension Notification.Name {
    /// Posted before Blot speaks so the microphone never records an answer.
    static let blotWillSpeak = Notification.Name("blot-will-speak")
}

extension Dictation {
    /// Looks up the language here because a hidden button can’t run its own task.
    static func app() -> Dictation {
        let dictation = make()
        Task { await dictation.refreshLanguage() }
        return dictation
    }

    private static func make() -> Dictation {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--tour") {
                return Dictation(
                    service: ExampleDictation(denied: arguments.contains("--dictation-denied")), defaults: nil
                )
            }
        #endif
        return Dictation(service: DeviceDictation(), defaults: .standard)
    }

    /// The ordinary tour stays free of a microphone it cannot use.
    static var example: Bool {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            return arguments.contains("--tour") && arguments.contains("--dictation-tour")
        #else
            return false
        #endif
    }
}

struct DictationKey: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var scene
    @ObservedObject var dictation: Dictation
    let begin: () -> Void

    private var spot: DictationSpot {
        DictationSpot(
            owner: store.state.owner, channel: store.channel.id, target: store.channel.target,
            text: store.channel.draft)
    }

    private var blocked: Bool { store.identityMismatch || store.readingFile }

    private var label: String {
        switch dictation.phase {
        case .idle: "Dictate"
        case .preparing, .downloading: "Cancel dictation"
        case .listening: "Stop dictation"
        case .finishing: "Finishing dictation"
        }
    }

    var body: some View {
        Group {
            if dictation.language != nil, !store.tour || Dictation.example {
                Button {
                    if !dictation.active { begin() }
                    dictation.toggle(
                        .init(
                            read: { [store] in
                                DictationSpot(
                                    owner: store.state.owner, channel: store.channel.id,
                                    target: store.channel.target, text: store.channel.draft)
                            },
                            write: { [store] in store.channel.draft = $0 }))
                } label: {
                    Image(systemName: dictation.active ? "stop.circle.fill" : "mic")
                        .font(dictation.active ? .title2 : .body.weight(.medium))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(dictation.phase == .finishing || (blocked && !dictation.active))
                .accessibilityLabel(label)
                .accessibilityHint(
                    dictation.active
                        ? "Keeps the words in your draft. Nothing is sent."
                        : "Adds your words to the draft. Nothing is sent."
                )
                // VoiceOver stays quiet so its own speech isn’t transcribed.
                .accessibilityAddTraits(dictation.active ? [] : .startsMediaSession)
                .accessibilityIdentifier("dictate")
                .contextMenu {
                    if !dictation.active {
                        Button("About dictation", systemImage: "info.circle") {
                            dictation.page = .introduction
                        }
                    }
                }
            }
        }
        .sheet(item: $dictation.page, onDismiss: dictation.pageClosed) {
            DictationPage(dictation: dictation, page: $0)
        }
        .onChange(of: spot) { _, value in dictation.composerChanged(to: value) }
        .onChange(of: blocked) { _, value in if value { dictation.cancel() } }
        .onChange(of: scene) { _, value in
            // A permission alert makes the scene inactive before listening starts.
            if value == .background || (value == .inactive && dictation.phase == .listening) {
                dictation.cancel()
            }
        }
        .onChange(of: dictation.phase) { old, value in
            if value == .idle, old == .listening || old == .finishing, dictation.issue == nil {
                AccessibilityNotification.Announcement("Dictation stopped. Your draft hasn’t been sent.")
                    .post()
            }
        }
        .onChange(of: dictation.issue) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .blotWillSpeak)) { _ in dictation.cancel() }
        .onDisappear { dictation.cancel() }
    }
}

struct DictationNotice: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var dictation: Dictation

    private var status: String {
        switch dictation.phase {
        case .idle: ""
        case .preparing: "Getting ready…"
        case .downloading: "Downloading \(dictation.language ?? "language") from Apple…"
        case .listening: Dictation.example ? "Example · Microphone off" : "Listening…"
        case .finishing: "Finishing…"
        }
    }

    var body: some View {
        if dictation.active {
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text(status).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "waveform")
                        .symbolEffect(
                            .variableColor.iterative, isActive: dictation.phase == .listening && !reduceMotion
                        )
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("dictation-status")
                if case .downloading(let fraction) = dictation.phase {
                    ProgressView(value: fraction).tint(.primary).accessibilityLabel("Language download")
                }
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 8)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
        } else if let issue = dictation.issue {
            HStack {
                Text(issue).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dictation-issue")
                Spacer(minLength: 8)
                Button {
                    dictation.issue = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("Dismiss")
            }
            .font(.subheadline).padding(.horizontal, 8)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

private struct DictationPage: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var dictation: Dictation
    let page: Dictation.Page

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch page {
                    case .introduction: introduction
                    case .blocked(let permission, let restricted): blocked(permission, restricted: restricted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(22)
                // A pinned button would cover the explanation at the largest sizes.
                if typeSize.isAccessibilitySize {
                    actions.controlSize(.large).padding(.horizontal, 22).padding(.bottom, 22)
                }
            }
            .safeAreaBar(edge: .bottom) {
                if !typeSize.isAccessibilitySize {
                    actions.controlSize(.large).padding(.horizontal, 22).padding(.vertical, 12)
                }
            }
            .navigationTitle("Dictation").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents(
            page == .introduction || typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    @ViewBuilder private var introduction: some View {
        Text("Speak into your draft").font(.title2.bold()).accessibilityAddTraits(.isHeader)
        fact(
            "iphone",
            "Your voice stays on this iPhone. Blot recognizes \(dictation.language ?? "speech") here and saves no audio."
        )
        fact("square.and.pencil", "Words go into the draft for you to edit. Blot never sends them for you.")
        fact(
            "arrow.up.circle",
            "When you tap Send, the text goes to OpenAI like any other message.")
        fact("arrow.down.circle", "Your iPhone may first download a language file from Apple.")
        if !dictation.enabled {
            Text("iOS will ask for the microphone and speech recognition the first time.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func blocked(_ permission: DictationPermission, restricted: Bool) -> some View {
        let name = permission == .microphone ? "Microphone" : "Speech recognition"
        Text(name + (restricted ? " is restricted" : " is off for Blot"))
            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("dictation-blocked")
        Text(
            restricted
                ? "Screen Time or device management controls this permission."
                : "Turn on \(name) for Blot in Settings, then tap the microphone again.")
        Text("Your draft is unchanged. You can keep typing.").foregroundStyle(.secondary)
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actions: some View {
        switch page {
        case .introduction:
            if dictation.enabled {
                Button("Turn off dictation") { dictation.disable() }.buttonStyle(.glass)
            } else {
                Button {
                    dictation.enable()
                } label: {
                    Text("Turn on dictation").foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.glassProminent).accessibilityIdentifier("enable-dictation")
            }
        case .blocked(_, let restricted):
            if !restricted, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button {
                    openURL(settings)
                } label: {
                    Text("Open Settings").foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.glassProminent)
            }
        }
    }
}

/// Apple’s on-device dictation model. There is no server fallback: an
/// unsupported language leaves the button out.
@MainActor
private final class DeviceDictation: DictationService {
    private struct Unavailable: Error {}
    private var session: UUID?
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?
    private var observers = [NSObjectProtocol]()

    /// Blot’s own localization doesn’t limit what someone speaks.
    private static func locale() async -> Locale? {
        let preferred = Locale.preferredLanguages.first.map(Locale.init(identifier:)) ?? .current
        return await DictationTranscriber.supportedLocale(equivalentTo: preferred)
    }

    func language() async -> String? {
        guard let locale = await Self.locale() else { return nil }
        return Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    func access(_ permission: DictationPermission) -> DictationAccess {
        switch permission {
        case .microphone:
            switch AVAudioApplication.shared.recordPermission {
            case .granted: .granted
            case .denied: .denied
            default: .undetermined
            }
        case .speech: Self.access(SFSpeechRecognizer.authorizationStatus())
        }
    }

    private nonisolated static func access(_ status: SFSpeechRecognizerAuthorizationStatus) -> DictationAccess
    {
        switch status {
        case .authorized: .granted
        case .restricted: .restricted
        case .notDetermined: .undetermined
        default: .denied
        }
    }

    func request(_ permission: DictationPermission) async -> DictationAccess {
        switch permission {
        case .microphone: await AVAudioApplication.requestRecordPermission() ? .granted : .denied
        case .speech: await Self.requestSpeech()
        }
    }

    // The system answers on a background queue, so this callback can’t inherit the main actor.
    private nonisolated static func requestSpeech() async -> DictationAccess {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: access($0)) }
        }
    }

    func start(_ report: @escaping @MainActor (DictationEvent) -> Void) async throws {
        cancel()
        let id = UUID()
        session = id
        do {
            guard let locale = await Self.locale() else { throw Unavailable() }
            let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
            try await install(transcriber, locale: locale, in: id, report: report)
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            else { throw Unavailable() }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)
            try check(id)
            self.analyzer = analyzer
            let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
            self.input = input
            results = Task {
                do {
                    for try await result in transcriber.results {
                        report(.heard(String(result.text.characters), final: result.isFinal))
                    }
                } catch {
                    report(.stopped("Dictation stopped. Check the words in your draft."))
                }
            }
            try await analyzer.start(inputSequence: stream)
            try check(id)
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(
                .playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            let engine = AVAudioEngine()
            self.engine = engine
            try Self.capture(engine, as: format, into: input)
            engine.prepare()
            try engine.start()
            observe(engine, report: report)
            report(.listening)
        } catch {
            if session == id { cancel() }
            throw error
        }
    }

    private func check(_ id: UUID) throws {
        if session != id { throw CancellationError() }
    }

    private func install(
        _ transcriber: DictationTranscriber, locale: Locale, in id: UUID,
        report: @escaping @MainActor (DictationEvent) -> Void
    ) async throws {
        guard await AssetInventory.status(forModules: [transcriber]) != .installed else {
            return try check(id)
        }
        // iOS limits how many languages an app may hold. Blot only needs the current one.
        for other in await AssetInventory.reservedLocales where other.identifier != locale.identifier {
            await AssetInventory.release(reservedLocale: other)
        }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber])
        else { return try check(id) }
        try check(id)
        let progress = Task {
            while !Task.isCancelled {
                report(.downloading(request.progress.fractionCompleted))
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { progress.cancel() }
        try await request.downloadAndInstall()
        try check(id)
    }

    // The tap runs on an audio thread and must not inherit the main actor.
    private nonisolated static func capture(
        _ engine: AVAudioEngine, as format: AVAudioFormat, into input: AsyncStream<AnalyzerInput>.Continuation
    ) throws {
        let source = engine.inputNode.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
            let converter = AVAudioConverter(from: source, to: format)
        else { throw Unavailable() }
        converter.primeMethod = .none
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            let capacity = Double(buffer.frameLength) * format.sampleRate / source.sampleRate
            guard
                let output = AVAudioPCMBuffer(
                    pcmFormat: format, frameCapacity: AVAudioFrameCount(capacity.rounded(.up)) + 16)
            else { return }
            var supplied = false
            var problem: NSError?
            converter.convert(to: output, error: &problem) { _, status in
                status.pointee = supplied ? .noDataNow : .haveData
                defer { supplied = true }
                return supplied ? nil : buffer
            }
            if problem == nil, output.frameLength > 0 { input.yield(AnalyzerInput(buffer: output)) }
        }
    }

    private func observe(_ engine: AVAudioEngine, report: @escaping @MainActor (DictationEvent) -> Void) {
        for (name, object) in [
            (AVAudioSession.interruptionNotification, nil),
            (AVAudioSession.mediaServicesWereResetNotification, nil),
            (NSNotification.Name.AVAudioEngineConfigurationChange, engine as AnyObject?),
        ] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in
                    MainActor.assumeIsolated {
                        report(.stopped("The microphone was interrupted. Check the words in your draft."))
                    }
                })
        }
    }

    private func stopRecording() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        input?.finish()
        input = nil
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        // Return to the default so reading answers aloud behaves as it did before.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        try? audio.setCategory(.soloAmbient)
    }

    func finish() async {
        stopRecording()
        guard let analyzer else { return }
        let results = results
        do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch {
            await analyzer.cancelAndFinishNow()
        }
        await results?.value
        if self.analyzer === analyzer {
            self.analyzer = nil
            self.results = nil
            session = nil
        }
    }

    func cancel() {
        session = nil
        stopRecording()
        results?.cancel()
        results = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }
}

#if DEBUG
    /// Fictional words for the offline tour. This never opens the microphone.
    @MainActor
    private final class ExampleDictation: DictationService {
        private let denied: Bool
        private var speaking: Task<Void, Never>?
        init(denied: Bool) { self.denied = denied }

        func language() async -> String? { "English (United States)" }
        func access(_ permission: DictationPermission) -> DictationAccess { denied ? .denied : .granted }
        func request(_ permission: DictationPermission) async -> DictationAccess { access(permission) }

        func start(_ report: @escaping @MainActor (DictationEvent) -> Void) async throws {
            report(.listening)
            speaking = Task {
                let words = ["Only", "compare", "the", "iPhone", "numbers"]
                for count in 1...words.count {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled else { return }
                    report(.heard(words.prefix(count).joined(separator: " "), final: count == words.count))
                }
            }
        }

        func finish() async { await speaking?.value }
        func cancel() { speaking?.cancel() }
    }
#endif
