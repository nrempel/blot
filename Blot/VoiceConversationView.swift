#if canImport(UIKit)
    import AVFoundation
    import NaturalLanguage
    import Network
    import os
    import Speech
    import SwiftUI
    import UIKit

    @available(iOS 26.0, *)
    @MainActor final class VoiceAudioController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
        @Published private(set) var conversation = VoiceConversationEngine()
        @Published private(set) var preparing = false
        private(set) var hasStarted = false

        var onUtterance: ((String) -> (route: WorkerRoute, generation: UUID)?)?
        var onAvailability: (() -> VoicePauseReason?)?
        var onInterrupt: ((WorkerRoute, UUID) -> Void)?
        private(set) var route: WorkerRoute?
        private var generation: UUID?
        private var monitor: NWPathMonitor?
        private var online = true
        private var startup: Task<Void, Never>?
        private var capture: Task<Void, Never>?
        private var silence: Task<Void, Never>?
        private var synthesis: Task<Void, Never>?
        private var analyzer: SpeechAnalyzer?
        private var input: AsyncStream<AnalyzerInput>.Continuation?
        private var locale: Locale?
        private var format: AVAudioFormat?
        private var attempt = UUID()
        private var tapped = false
        private var activeSession = false
        private var sampleMode = false
        private var interrupted = false
        private let lastVoiceActivity = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        private let audio = AVAudioEngine()
        private let player = AVAudioPlayerNode()
        private let synthesizer = AVSpeechSynthesizer()
        private let playbackFormat = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
        private var playbackID = UUID()
        private var pendingSpeech = [String]()
        private var playingBuffers = 0
        private var synthesisFinished = false
        private var synthesisInput: (ObjectIdentifier, AsyncStream<AVAudioPCMBuffer>.Continuation)?

        override init() {
            super.init()
            audio.attach(player)
            audio.connect(player, to: audio.mainMixerNode, format: playbackFormat)
            synthesizer.delegate = self
        }

        func enter(sampleMode: Bool, reason: VoicePauseReason?) {
            self.sampleMode = sampleMode
            conversation.enter(hasConsented: false, isSignedIn: reason != .signedOut, isPlanPaused: false)
            if let reason { pause(reason) }
            guard !sampleMode else { return }
            let monitor = NWPathMonitor()
            self.monitor = monitor
            monitor.pathUpdateHandler = { [weak self] path in
                let online = path.status == .satisfied
                Task { @MainActor in
                    guard let self else { return }
                    self.online = online
                    if !online, self.conversation.isActive || self.preparing { self.pause(.offline) }
                }
            }
            monitor.start(queue: DispatchQueue(label: "Blot.VoiceNetwork"))
        }

        func start() {
            guard !preparing, !conversation.isActive else { return }
            hasStarted = true
            if let reason = onAvailability?() {
                pause(reason)
                return
            }
            guard online else {
                pause(.offline)
                return
            }
            if sampleMode {
                conversation.beginListening()
                return
            }
            preparing = true
            let id = attempt
            startup = Task {
                defer {
                    if attempt == id {
                        preparing = false
                        startup = nil
                    }
                }
                guard await AVAudioApplication.requestRecordPermission() else {
                    if attempt == id { pause(.permissionDenied(canOpenSettings: true)) }
                    return
                }
                guard attempt == id else { return }
                do {
                    guard SpeechTranscriber.isAvailable,
                        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
                    else {
                        throw VoicePauseReason.unavailable(
                            "On-device speech is unavailable in this language.")
                    }
                    let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
                    if let installer = try await AssetInventory.assetInstallationRequest(supporting: [
                        transcriber
                    ]) {
                        try await installer.downloadAndInstall()
                    }
                    guard attempt == id else { return }
                    if let reason = onAvailability?() {
                        pause(reason)
                        return
                    }
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(
                        .playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
                    do {
                        try session.setActive(true)
                    } catch {
                        if interrupted { throw VoicePauseReason.interrupted }
                        throw error
                    }
                    interrupted = false
                    activeSession = true
                    try audio.inputNode.setVoiceProcessingEnabled(true)
                    let natural = audio.inputNode.outputFormat(forBus: 0)
                    guard
                        let format = await SpeechAnalyzer.bestAvailableAudioFormat(
                            compatibleWith: [transcriber], considering: natural)
                    else { throw VoicePauseReason.unavailable("No compatible on-device speech format.") }
                    guard attempt == id else { return }
                    if let reason = onAvailability?() {
                        pause(reason)
                        return
                    }
                    self.locale = locale
                    self.format = format
                    conversation.beginListening()
                    listen()
                } catch {
                    if attempt == id {
                        pause((error as? VoicePauseReason) ?? .unavailable("Couldn’t start on-device voice."))
                    }
                }
            }
        }

        private func listen() {
            guard let locale, let format, conversation.isActive else { return }
            let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            self.analyzer = analyzer
            let stream = AsyncStream.makeStream(of: AnalyzerInput.self)
            input = stream.continuation
            lastVoiceActivity.withLock { $0 = nil }
            let id = attempt
            capture = Task {
                do {
                    try await analyzer.prepareToAnalyze(in: format)
                    guard attempt == id else { return }
                    try installTap(format: format, input: stream.continuation)
                    if !audio.isRunning { try audio.start() }
                    try await analyzer.start(inputSequence: stream.stream)
                    var finalized = [String]()
                    for try await result in transcriber.results {
                        guard attempt == id else { return }
                        let phrase = String(result.text.characters)
                        if result.isFinal { finalized.append(phrase) }
                        let words = result.isFinal ? finalized : finalized + [phrase]
                        let transcript = words.filter { !$0.isEmpty }.joined(separator: " ")
                        receive(transcript, analyzer: analyzer)
                    }
                    guard attempt == id else { return }
                    silence?.cancel()
                    silence = nil
                    submit(finalized.filter { !$0.isEmpty }.joined(separator: " "))
                    listen()
                } catch {
                    if attempt == id {
                        pause(.unavailable("On-device recognition stopped. Tap Resume to try again."))
                    }
                }
            }
        }

        private func installTap(format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation) throws
        {
            let node = audio.inputNode
            let natural = node.outputFormat(forBus: 0)
            guard natural.channelCount > 0, natural.sampleRate > 0,
                let converter = AVAudioConverter(from: natural, to: format)
            else { throw VoicePauseReason.unavailable("The microphone route is unavailable.") }
            let lastVoiceActivity = self.lastVoiceActivity
            node.installTap(onBus: 0, bufferSize: 1024, format: natural) { buffer, _ in
                if Self.hasVoiceActivity(buffer) { lastVoiceActivity.withLock { $0 = .now } }
                guard let output = Self.convert(buffer, using: converter) else { return }
                input.yield(AnalyzerInput(buffer: output))
            }
            tapped = true
        }

        private nonisolated static func hasVoiceActivity(_ buffer: AVAudioPCMBuffer) -> Bool {
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return false }
            var sum: Float = 0
            let stride = buffer.stride
            for i in 0..<Int(buffer.frameLength) {
                let sample = samples[i * stride]
                sum += sample * sample
            }
            return sum / Float(buffer.frameLength) > 0.0004
        }

        private nonisolated static func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter)
            -> AVAudioPCMBuffer?
        {
            let ratio = converter.outputFormat.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
            guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
            else { return nil }
            var supplied = false
            let status = converter.convert(to: output, error: nil) { _, state in
                if supplied {
                    state.pointee = .noDataNow
                    return nil
                }
                supplied = true
                state.pointee = .haveData
                return buffer
            }
            return status != .error && output.frameLength > 0 ? output : nil
        }

        private func receive(_ text: String, analyzer: SpeechAnalyzer) {
            guard input != nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if conversation.state == .speaking || conversation.state == .thinking { interruptSpeech(text) }
            conversation.receivePartialTranscript(text)
            silence?.cancel()
            let id = attempt
            silence = Task {
                do {
                    let quiet = Duration.milliseconds(950)
                    let limit = ContinuousClock.now.advanced(by: .seconds(3))
                    try await Task.sleep(for: quiet)
                    while let last = lastVoiceActivity.withLock({ $0 }), last.duration(to: .now) < quiet,
                        ContinuousClock.now < limit
                    {
                        try await Task.sleep(until: min(last.advanced(by: quiet), limit), clock: .continuous)
                    }
                    stopInput()
                    try await analyzer.finalizeAndFinishThroughEndOfInput()
                } catch {
                    if !Task.isCancelled, attempt == id {
                        pause(.unavailable("Couldn’t finish recognizing this turn."))
                    }
                }
            }
        }

        private func submit(_ text: String) {
            guard conversation.state == .listening,
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return }
            if let reason = onAvailability?() {
                pause(reason)
                return
            }
            guard let attempt = onUtterance?(text) else {
                conversation.receivePartialTranscript(text)
                pause(.unavailable("The message wasn’t sent. Return to the channel and try again."))
                return
            }
            route = attempt.route
            generation = attempt.generation
            conversation.commitUserUtterance(text, turnID: attempt.route.turn)
        }

        func sample() {
            guard sampleMode, conversation.state == .listening else { return }
            submit("Test transcript: What should I review today?")
        }

        func update(_ worker: Worker?) {
            guard let route, conversation.turnID == route.turn, let worker, worker.generation == generation
            else { return }
            guard let sentences = conversation.receiveAssistantSnapshot(worker.answer, turnID: route.turn)
            else {
                pause(.unavailable("The answer changed. Read it in the channel."))
                return
            }
            enqueue(sentences)
            switch worker.phase {
            case .running: break
            case .finished, .partial:
                enqueue(conversation.finishAssistantResponse(turnID: route.turn))
            case .paused, .blocked, .closed, .stopped:
                pause(onAvailability?() ?? .unavailable("Review this reply in the channel."))
            }
        }

        private func enqueue(_ text: [String]) {
            guard !text.isEmpty, !sampleMode else { return }
            pendingSpeech.append(contentsOf: text)
            playNext()
        }

        private func playNext() {
            guard synthesis == nil else { return }
            guard !pendingSpeech.isEmpty else {
                conversation.playbackDrained()
                return
            }
            let text = pendingSpeech.removeFirst()
            let language = NLLanguageRecognizer.dominantLanguage(for: String(text.prefix(1000)))?.rawValue
            guard
                let voice = AVSpeechSynthesisVoice(language: language)
                    ?? AVSpeechSynthesisVoice(language: nil),
                !voice.voiceTraits.contains(.isPersonalVoice)
            else {
                pause(.unavailable("No compatible speaking voice is installed."))
                return
            }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            let stream = AsyncStream.makeStream(of: AVAudioPCMBuffer.self)
            let id = playbackID
            synthesisFinished = false
            synthesisInput = (ObjectIdentifier(utterance), stream.continuation)
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    stream.continuation.finish()
                    return
                }
                stream.continuation.yield(pcm)
            }
            synthesis = Task {
                var converter: AVAudioConverter?
                for await buffer in stream.stream {
                    guard playbackID == id else { return }
                    if converter == nil {
                        converter = AVAudioConverter(from: buffer.format, to: playbackFormat)
                    }
                    guard let converter, let output = Self.convert(buffer, using: converter) else { continue }
                    playingBuffers += 1
                    player.scheduleBuffer(output, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                        Task { @MainActor in
                            guard let self, self.playbackID == id else { return }
                            self.playingBuffers -= 1
                            self.advancePlayback()
                        }
                    }
                    if !player.isPlaying { player.play() }
                }
                guard playbackID == id else { return }
                synthesisFinished = true
                advancePlayback()
            }
        }

        private func advancePlayback() {
            guard synthesisFinished, playingBuffers == 0 else { return }
            synthesis = nil
            synthesisInput = nil
            playNext()
        }

        nonisolated func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
        ) {
            let key = ObjectIdentifier(utterance)
            Task { @MainActor in
                guard let (utterance, input) = synthesisInput, utterance == key else { return }
                input.finish()
            }
        }

        func interruptSpeech(_ text: String = "") {
            let previous = route
            let attempt = generation
            conversation.bargeIn(partialText: text)
            route = nil
            generation = nil
            stopPlayback()
            if let previous, let attempt { onInterrupt?(previous, attempt) }
        }

        func interruption(_ notification: Notification) {
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            interrupted = type == .began
            if interrupted, conversation.isActive || preparing { pause(.interrupted) }
        }

        func routeChange(_ notification: Notification) {
            guard conversation.isActive || preparing,
                let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                reason == .oldDeviceUnavailable || reason == .newDeviceAvailable
            else { return }
            pause(.routeChanged)
        }

        func pause(_ reason: VoicePauseReason) {
            conversation.pause(reason)
            stopAudio()
        }

        func end() {
            conversation.end()
            hasStarted = false
            stopAudio()
            monitor?.cancel()
            monitor = nil
            onUtterance = nil
            onAvailability = nil
            onInterrupt = nil
        }

        private func stopInput() {
            if tapped {
                audio.inputNode.removeTap(onBus: 0)
                tapped = false
            }
            input?.finish()
            input = nil
        }

        private func stopPlayback() {
            playbackID = UUID()
            pendingSpeech.removeAll()
            playingBuffers = 0
            synthesisFinished = false
            synthesisInput?.1.finish()
            synthesisInput = nil
            synthesis?.cancel()
            synthesis = nil
            synthesizer.stopSpeaking(at: .immediate)
            player.stop()
        }

        private func stopAudio() {
            attempt = UUID()
            preparing = false
            route = nil
            generation = nil
            startup?.cancel()
            startup = nil
            silence?.cancel()
            silence = nil
            stopInput()
            capture?.cancel()
            capture = nil
            if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
            analyzer = nil
            stopPlayback()
            audio.stop()
            if activeSession {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                activeSession = false
            }
        }
    }

    extension VoicePauseReason: Error {}

    @available(iOS 26.0, *)
    struct VoiceConversationSheet: View {
        let channelID: UUID
        @EnvironmentObject private var store: Store
        @Environment(\.dismiss) private var dismiss
        @Environment(\.scenePhase) private var phase
        @Environment(\.openURL) private var openURL
        @StateObject private var audio = VoiceAudioController()

        static var synthetic: Bool {
            #if DEBUG && targetEnvironment(simulator)
                ProcessInfo.processInfo.arguments.contains("--tour")
                    && ProcessInfo.processInfo.arguments.contains("--voice-tour")
            #else
                false
            #endif
        }

        private var reason: VoicePauseReason? {
            if store.channel.id != channelID || phase == .background { return .interrupted }
            return store.voicePause
        }

        private var worker: Worker? { audio.route?.resolve(in: store.channel) }

        var body: some View {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if Self.synthetic { Text("Synthetic voice test").font(.footnote) }
                        Text(store.channel.name).font(.subheadline).foregroundStyle(.secondary)
                        status
                        controls
                        if VoiceSafetyPolicy.requiresOnScreenReview(in: store.channel) {
                            Text("A decision needs you. Close voice mode to review it on screen.")
                                .font(.subheadline)
                        }
                        if !audio.conversation.partialTranscript.isEmpty {
                            LabeledContent("You", value: audio.conversation.partialTranscript)
                        }
                        if !audio.conversation.latestReply.isEmpty {
                            LabeledContent("Blot", value: audio.conversation.latestReply)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
                .navigationTitle("Voice conversation")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
            }
            .onAppear {
                audio.onAvailability = { [weak store] in
                    guard let store, store.channel.id == channelID, !store.wasInBackground else {
                        return .interrupted
                    }
                    return store.voicePause
                }
                audio.onUtterance = { [weak store] text in store?.sendVoice(text, in: channelID) }
                audio.onInterrupt = { [weak store] route, generation in
                    store?.interruptVoice(route, generation: generation)
                }
                audio.enter(sampleMode: Self.synthetic, reason: reason)
            }
            .onDisappear { audio.end() }
            .onChange(of: worker, initial: true) { _, worker in audio.update(worker) }
            .onChange(of: reason) { _, reason in
                if let reason, audio.conversation.isActive || audio.preparing { audio.pause(reason) }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
                    .receive(on: RunLoop.main)
            ) {
                audio.interruption($0)
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                    .receive(on: RunLoop.main)
            ) {
                audio.routeChange($0)
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            ) { _ in
                if audio.conversation.isActive || audio.preparing { audio.pause(.interrupted) }
            }
        }

        private var status: some View {
            Text(statusText).font(.title2).accessibilityAddTraits(.isHeader).accessibilityIdentifier(
                "voice-status")
        }

        private var statusText: String {
            if audio.preparing { return "Preparing on-device voice" }
            switch audio.conversation.state {
            case .idle, .consent: return "Talk with Blot"
            case .listening: return "Listening"
            case .thinking: return "Thinking"
            case .speaking: return "Speaking"
            case .paused: return "Paused"
            }
        }

        @ViewBuilder private var controls: some View {
            switch audio.conversation.state {
            case .consent:
                disclosure
            case .paused(let pause):
                Text(pause.message)
                if case .permissionDenied(let canOpenSettings) = pause, canOpenSettings {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                if audio.hasStarted {
                    Button("Resume") { audio.start() }.disabled(reason != nil || audio.preparing)
                } else if reason == nil {
                    disclosure
                }
            case .listening:
                if Self.synthetic { Button("Send sample utterance") { audio.sample() } }
            case .thinking, .speaking:
                Button("Interrupt") { audio.interruptSpeech() }.buttonStyle(.bordered)
            case .idle: EmptyView()
            }
        }

        private var disclosure: some View {
            VStack(alignment: .leading, spacing: 18) {
                Text(
                    "Blot uses your microphone only during voice mode. Audio stays on this iPhone. Recognized text is sent with normal channel context using your ChatGPT plan; the transcript and replies stay in the channel. Approvals require a tap on screen."
                )
                Button("Start voice") { audio.start() }.buttonStyle(.borderedProminent).disabled(
                    audio.preparing)
            }
        }
    }

    extension VoicePauseReason {
        fileprivate var message: String {
            switch self {
            case .interrupted: return "Audio was interrupted or Blot left the foreground. Resume when ready."
            case .routeChanged: return "Your audio device changed. Resume to use the new route."
            case .offline: return "Reconnect to the internet to use your ChatGPT plan."
            case .permissionDenied: return "Allow microphone access in Settings to use voice."
            case .unavailable(let detail): return detail
            case .signedOut: return "Sign in with ChatGPT and allow plan use to start voice."
            case .planPaused: return "Voice is paused until your ChatGPT plan is available again."
            }
        }
    }
#endif
