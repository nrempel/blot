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
            if Store.isTourLaunch(arguments) {
                return Dictation(
                    service: ExampleDictation(
                        denied: arguments.contains("--dictation-denied"),
                        silent: arguments.contains("--dictation-silent")), defaults: nil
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
        .sheet(item: $dictation.page, onDismiss: dictation.pageClosed) { _ in
            DictationPage(dictation: dictation)
        }
        .onChange(of: spot) { _, value in dictation.composerChanged(to: value) }
        .onChange(of: blocked) { _, value in if value { dictation.cancel() } }
        .onChange(of: scene) { _, value in
            // A permission alert makes the scene inactive before listening starts.
            if value == .background || (value == .inactive && dictation.phase == .listening) {
                dictation.cancel()
            }
        }
        .onChange(of: dictation.completedStops) {
            AccessibilityNotification.Announcement("Dictation stopped. Your draft hasn’t been sent.").post()
        }
        .onChange(of: dictation.issue) { _, issue in
            if let issue { AccessibilityNotification.Announcement(issue).post() }
        }
        .inkHaptic(.dictationEmpty, trigger: dictation.emptyStops)
        .onReceive(NotificationCenter.default.publisher(for: .blotWillSpeak)) { _ in dictation.cancel() }
        .onDisappear { dictation.cancel() }
    }
}

extension EnvironmentValues {
    @Entry var dictating = false
}

extension ContainerValues {
    /// For a row whose tasks must outlive dictation. It hides its own content instead.
    @Entry var staysWhileDictating = false
}

/// Keeps at most one line above the field while dictating. The status replaces
/// every other row, including the reply target, until dictation ends.
struct ComposerStack<Rows: View>: View {
    @ObservedObject var dictation: Dictation
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 10) {
            Group(subviews: rows.environment(\.dictating, dictation.active)) { rows in
                ForEach(
                    rows.dropLast().filter { !dictation.active || $0.containerValues.staysWhileDictating }
                ) { $0 }
                if dictation.active {
                    DictationStatus(dictation: dictation)
                } else if let issue = dictation.issue {
                    dictationNotice(issue)
                }
                // The field stays in place so it keeps its focus and dictation keeps running.
                rows.last
            }
        }
    }

    private func dictationNotice(_ issue: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(issue)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(
                        dictation.microphoneBlocked ? "dictation-blocked" : "dictation-issue")
                if dictation.microphoneBlocked,
                    let settings = URL(string: UIApplication.openSettingsURLString)
                {
                    Link("Open Settings", destination: settings).frame(minHeight: 44)
                }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            Button {
                dictation.issue = nil
            } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss dictation message")
            .accessibilityIdentifier("dismiss-dictation-issue")
        }
        .padding(.horizontal, 8)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dictation-notice")
    }
}

private struct DictationStatus: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var dictation: Dictation

    private var status: String {
        switch dictation.phase {
        case .idle: ""
        case .preparing: "Getting ready…"
        case .downloading(let fraction):
            "Downloading \(dictation.language ?? "language") · "
                + fraction.formatted(.percent.precision(.fractionLength(0)))
        case .listening: Dictation.example ? "Example · Microphone off" : "Listening…"
        case .finishing: "Finishing…"
        }
    }

    var body: some View {
        Label {
            Text(status)
        } icon: {
            Image(systemName: "waveform")
                .symbolEffect(
                    .variableColor.iterative, isActive: dictation.phase == .listening && !reduceMotion)
        }
        .font(.subheadline.weight(.medium))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dictation-status")
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 8)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct DictationPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var dictation: Dictation

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    introduction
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
        .presentationDetents([.large])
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
            Text("iOS will ask for the microphone the first time.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actions: some View {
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
    }
}

/// Apple’s on-device dictation model. There is no server fallback: an
/// unsupported language leaves the button out.
@MainActor
private final class DeviceDictation: DictationService {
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

    var access: DictationAccess { SpeechInput.access }
    func requestAccess() async -> DictationAccess { await SpeechInput.requestAccess() }

    func start(_ report: @escaping @MainActor (DictationEvent) -> Void) async throws {
        cancel()
        let id = UUID()
        session = id
        do {
            guard let locale = await Self.locale() else { throw SpeechInput.Unavailable() }
            let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
            try await SpeechInput.install(transcriber, locale: locale) { report(.downloading($0)) }
            try check(id)
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            else { throw SpeechInput.Unavailable() }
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
            try SpeechInput.tap(engine, as: format, into: input)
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
        private let silent: Bool
        private var speaking: Task<Void, Never>?
        init(denied: Bool, silent: Bool) {
            self.denied = denied
            self.silent = silent
        }

        func language() async -> String? { "English (United States)" }
        var access: DictationAccess { denied ? .denied : .granted }
        func requestAccess() async -> DictationAccess { access }

        func start(_ report: @escaping @MainActor (DictationEvent) -> Void) async throws {
            report(.listening)
            guard !silent else { return }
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
