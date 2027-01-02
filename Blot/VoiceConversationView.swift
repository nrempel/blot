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
        @Published private(set) var muted = false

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
        private var captureID = UUID()
        private var tapped = false
        private var outputTapped = false
        private var activeSession = false
        private var sampleMode = false
        private var interrupted = false
        private let lastVoiceActivity = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        private let inputMeter = VoiceAudioMeter()
        private let outputMeter = VoiceAudioMeter()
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
            if let reason { pause(reason) } else { start() }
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
                guard await SpeechInput.requestAccess() == .granted else {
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
                    try await SpeechInput.install(transcriber, locale: locale)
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
                    monitorPlayback()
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
            guard let locale, let format, conversation.isActive, !muted else { return }
            let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            self.analyzer = analyzer
            let stream = AsyncStream.makeStream(of: AnalyzerInput.self)
            input = stream.continuation
            lastVoiceActivity.withLock { $0 = nil }
            let id = captureID
            capture = Task {
                do {
                    try await analyzer.prepareToAnalyze(in: format)
                    guard captureID == id else { return }
                    let lastVoiceActivity = lastVoiceActivity
                    let inputMeter = inputMeter
                    try SpeechInput.tap(audio, as: format, into: stream.continuation) { buffer in
                        let rms = VoiceAudioMeter.rms(buffer)
                        inputMeter.record(rms)
                        if rms > 0.02 { lastVoiceActivity.withLock { $0 = .now } }
                    }
                    tapped = true
                    if !audio.isRunning { try audio.start() }
                    try await analyzer.start(inputSequence: stream.stream)
                    var finalized = [String]()
                    for try await result in transcriber.results {
                        guard captureID == id else { return }
                        let phrase = String(result.text.characters)
                        if result.isFinal { finalized.append(phrase) }
                        let words = result.isFinal ? finalized : finalized + [phrase]
                        let transcript = words.filter { !$0.isEmpty }.joined(separator: " ")
                        receive(transcript, analyzer: analyzer)
                    }
                    guard captureID == id else { return }
                    stopInput()
                    silence?.cancel()
                    silence = nil
                    submit(finalized.filter { !$0.isEmpty }.joined(separator: " "))
                    listen()
                } catch {
                    if captureID == id {
                        pause(.unavailable("Speech recognition stopped."))
                    }
                }
            }
        }

        private func monitorPlayback() {
            let outputMeter = outputMeter
            audio.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
                outputMeter.record(VoiceAudioMeter.rms(buffer))
            }
            outputTapped = true
        }

        func level(at time: TimeInterval) -> Double {
            switch conversation.state {
            case .listening where !muted:
                sampleMode ? 0.23 + 0.17 * sin(time * 6) : inputMeter.level
            case .speaking:
                sampleMode ? 0.52 + 0.30 * sin(time * 8) : outputMeter.level
            default: 0
            }
        }

        func toggleMute() {
            guard conversation.isActive else { return }
            muted.toggle()
            if muted {
                cancelCapture()
                conversation.discardPartialTranscript()
            } else if !sampleMode {
                listen()
            }
        }

        func preview(_ state: String?) {
            guard sampleMode, conversation.state == .listening else { return }
            let prompt = "Give me a moment to reset."
            if state == "listening" {
                conversation.receivePartialTranscript(prompt)
            } else if state == "thinking" || state == "speaking" {
                let id = UUID()
                conversation.commitUserUtterance(prompt, turnID: id)
                if state == "speaking" {
                    _ = conversation.receiveAssistantDelta(
                        "Of course. Take a breath. What’s one thing you’d like to make space for today?",
                        turnID: id)
                }
            }
        }

        private func receive(_ text: String, analyzer: SpeechAnalyzer) {
            guard input != nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if conversation.state == .speaking || conversation.state == .thinking { interruptSpeech(text) }
            conversation.receivePartialTranscript(text)
            silence?.cancel()
            let id = captureID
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
                    if !Task.isCancelled, captureID == id {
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
                pause(.unavailable("Your message wasn’t sent."))
                return
            }
            route = attempt.route
            generation = attempt.generation
            conversation.commitUserUtterance(text, turnID: attempt.route.turn)
        }

        func sample() {
            guard sampleMode, !muted, conversation.state == .listening else { return }
            submit("Test transcript: What should I review today?")
        }

        func update(_ worker: Worker?) {
            guard let route, conversation.turnID == route.turn, let worker, worker.generation == generation
            else { return }
            if let reason = onAvailability?() {
                pause(reason)
                return
            }
            guard let sentences = conversation.receiveAssistantSnapshot(worker.answer, turnID: route.turn)
            else {
                pause(.unavailable("The reply changed."))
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
                    guard let converter, let output = SpeechInput.convert(buffer, using: converter) else {
                        continue
                    }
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
            muted = false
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
            outputMeter.reset()
        }

        private func cancelCapture() {
            captureID = UUID()
            silence?.cancel()
            silence = nil
            stopInput()
            capture?.cancel()
            capture = nil
            if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
            analyzer = nil
            inputMeter.reset()
        }

        private func stopAudio() {
            attempt = UUID()
            preparing = false
            route = nil
            generation = nil
            startup?.cancel()
            startup = nil
            cancelCapture()
            if outputTapped {
                audio.mainMixerNode.removeTap(onBus: 0)
                outputTapped = false
            }
            stopPlayback()
            audio.stop()
            if activeSession {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                activeSession = false
            }
        }
    }

    private final class VoiceAudioMeter: Sendable {
        private let sample = OSAllocatedUnfairLock<(level: Double, time: ContinuousClock.Instant)>(
            initialState: (0, .now))

        static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
            let stride = buffer.stride
            var sum: Float = 0
            for index in 0..<Int(buffer.frameLength) {
                let value = samples[index * stride]
                sum += value * value
            }
            return sqrt(sum / Float(buffer.frameLength))
        }

        func record(_ rms: Float) {
            let target = min(1, max(0, Double(rms) - 0.008) * 6)
            sample.withLock {
                $0 = ($0.level + (target - $0.level) * (target > $0.level ? 0.65 : 0.22), .now)
            }
        }

        var level: Double {
            sample.withLock {
                let age = $0.time.duration(to: .now).components
                let seconds = Double(age.seconds) + Double(age.attoseconds) / 1e18
                return $0.level * exp(-8 * max(0, seconds - 0.05))
            }
        }

        func reset() { sample.withLock { $0 = (0, .now) } }
    }

    extension VoicePauseReason: Error {}

    extension Conversation {
        @ViewBuilder func coverContent(_ cover: FullScreenCover) -> some View {
            switch cover {
            case .camera: cameraCover
            case .voice(let id): VoiceConversationSheet(channelID: id)
            }
        }
    }

    @available(iOS 26.0, *)
    struct VoiceConversationSheet: View {
        let channelID: UUID
        @EnvironmentObject private var store: Store
        @Environment(\.dismiss) private var dismiss
        @Environment(\.scenePhase) private var phase
        @Environment(\.openURL) private var openURL
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
        @Environment(\.inkContrast) private var contrast
        @Environment(\.inkReduceMotion) private var reduceMotion
        @Environment(\.inkReduceTransparency) private var reduceTransparency
        @AppStorage("hasSeenVoicePrivacy") private var hasSeenPrivacy = false
        @StateObject private var audio = VoiceAudioController()
        @State private var showsPrivacy = false

        static var synthetic: Bool { VoiceTour.enabled }

        private var stillOrb: Bool {
            reduceMotion
                || (Self.synthetic && ProcessInfo.processInfo.arguments.contains("--voice-reduce-motion"))
        }

        private static func reviewReason(in store: Store) -> VoicePauseReason? {
            if VoiceSafetyPolicy.requiresOnScreenReview(in: store.channel)
                || store.pendingReview != nil || store.draftReview != nil || store.direction != nil
            {
                return .reviewRequired
            }
            return store.voicePause
        }

        private var reason: VoicePauseReason? {
            if store.channel.id != channelID || phase == .background { return .interrupted }
            return Self.reviewReason(in: store)
        }

        private var worker: Worker? { audio.route?.resolve(in: store.channel) }
        private var state: VoiceState { audio.conversation.state }

        var body: some View {
            VStack(spacing: 0) {
                GeometryReader { geometry in
                    let diameter = max(
                        0,
                        min(
                            typeSize.isAccessibilitySize ? 156 : 286,
                            geometry.size.width - 48, max(150, geometry.size.height - 350)))
                    ScrollView {
                        VStack(spacing: 16) {
                            header
                            Spacer(minLength: 4)
                            VoiceOrb(
                                mode: orbMode, reduceMotion: stillOrb,
                                highContrast: contrast == .increased, level: audio.level(at:)
                            )
                            .frame(width: diameter, height: diameter)
                            .contentShape(Circle())
                            .onTapGesture {
                                if canInterrupt {
                                    audio.interruptSpeech()
                                } else if canResume {
                                    audio.start()
                                }
                            }
                            .accessibilityHidden(true)
                            status
                            captions
                            Spacer(minLength: 4)
                        }
                        .frame(maxWidth: 540)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 12)
                        .frame(minHeight: geometry.size.height)
                        .frame(maxWidth: .infinity)
                    }
                    .clipped()
                }
                controls
            }
            .background(InkColor.paper.ignoresSafeArea())
            .onAppear {
                if Self.synthetic {
                    showsPrivacy = ProcessInfo.processInfo.arguments.contains("--voice-first-use")
                } else if !hasSeenPrivacy, reason == nil {
                    showsPrivacy = true
                    hasSeenPrivacy = true
                }
                audio.onAvailability = { [weak store] in
                    guard let store, store.channel.id == channelID, !store.wasInBackground else {
                        return .interrupted
                    }
                    return Self.reviewReason(in: store)
                }
                audio.onUtterance = { [weak store] text in store?.sendVoice(text, in: channelID) }
                audio.onInterrupt = { [weak store] route, generation in
                    store?.interruptVoice(route, generation: generation)
                }
                let entry = reason ?? (VoiceTour.state == "paused" ? .interrupted : nil)
                audio.enter(sampleMode: Self.synthetic, reason: entry)
                audio.preview(VoiceTour.state)
            }
            .onDisappear { audio.end() }
            .onChange(of: worker, initial: true) { _, worker in audio.update(worker) }
            .onChange(of: reason) { _, reason in
                if let reason { audio.pause(reason) }
            }
            .onChange(of: statusText) { _, status in
                if voiceOver, state != .idle || audio.preparing {
                    AccessibilityNotification.Announcement(status).post()
                }
            }
            .sensoryFeedback(trigger: state) { _, next in
                switch next {
                case .listening, .thinking, .speaking, .paused: .impact(weight: .light, intensity: 0.55)
                default: nil
                }
            }
            .sensoryFeedback(trigger: audio.muted) { _, _ in
                state == .idle ? nil : .selection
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

        private var header: some View {
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout())
            return layout {
                Text(store.channel.name).font(.inkStatus).foregroundStyle(InkColor.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .center : .leading)
                Button("Show chat") { close() }.font(.inkStatus).foregroundStyle(InkColor.primary)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.top, 4)
        }

        private var status: some View {
            Text(statusText).font(.inkDisplay).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("voice-status")
        }

        private var statusText: String {
            if audio.preparing { return "Preparing" }
            switch state {
            case .idle, .consent: return "Preparing"
            case .listening: return audio.muted ? "Muted" : "Listening"
            case .thinking: return "Thinking"
            case .speaking: return "Speaking"
            case .paused: return "Paused"
            }
        }

        private var orbMode: VoiceOrb.Mode {
            switch state {
            case .thinking, .idle, .consent: .thinking
            case .listening: audio.muted ? .still : .listening
            case .speaking: .speaking
            case .paused: audio.preparing ? .thinking : .still
            }
        }

        private var canInterrupt: Bool { state == .thinking || state == .speaking }

        private var canResume: Bool {
            if case .paused(.permissionDenied(true)) = state, SpeechInput.access != .granted { return false }
            if case .paused = state { return reason == nil && !audio.preparing }
            return false
        }

        private var captions: some View {
            VStack(spacing: 12) {
                if Self.synthetic {
                    Text("Synthetic voice test").font(.inkMeta).foregroundStyle(InkColor.secondary)
                }
                if showsPrivacy {
                    DisclosureGroup {
                        Text("No recordings are saved. Transcripts stay in this channel.")
                    } label: {
                        Text("Audio stays here. Text uses your ChatGPT plan.")
                    }
                    .font(.footnote).foregroundStyle(InkColor.secondary)
                }
                if case .paused(let pause) = state {
                    Text(pause.message).font(.inkBody)
                    if pause == .reviewRequired, reason == .reviewRequired {
                        Button("Review in chat") { close() }.buttonStyle(InkPrimaryButtonStyle())
                    }
                    if case .permissionDenied(true) = pause {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .frame(minHeight: 44)
                    }
                }
                let voice = audio.conversation
                let utterance =
                    voice.partialTranscript.isEmpty ? voice.latestUtterance : voice.partialTranscript
                if !utterance.isEmpty { caption("You", text: utterance, mutedInk: true) }
                if !voice.latestReply.isEmpty { caption("Blot", text: voice.latestReply, mutedInk: false) }
                if canInterrupt {
                    Button("Interrupt") { audio.interruptSpeech() }
                        .font(.inkStatus).frame(minHeight: 44)
                } else if Self.synthetic, state == .listening, !audio.muted {
                    Button("Send sample utterance") { audio.sample() }
                        .font(.inkStatus).frame(minHeight: 44)
                }
            }
            .multilineTextAlignment(.center)
            .tint(InkColor.primary)
            .frame(maxWidth: 420)
        }

        private func caption(_ speaker: String, text: String, mutedInk: Bool) -> some View {
            VStack(spacing: 4) {
                Text(speaker).font(.inkStatus).foregroundStyle(InkColor.secondary)
                Text(text).font(.inkBody).foregroundStyle(mutedInk ? InkColor.secondary : InkColor.primary)
            }
            .accessibilityElement(children: .combine)
        }

        private var controls: some View {
            InkGlassContainer(spacing: 24) {
                HStack(alignment: .top, spacing: 24) {
                    if case .paused = state {
                        control("Resume", symbol: "play.fill", hint: "Resume voice") { audio.start() }
                            .disabled(!canResume)
                    } else {
                        control(
                            audio.muted ? "Unmute" : "Mute",
                            symbol: audio.muted ? "mic.slash.fill" : "mic.fill",
                            hint: audio.muted ? "Turn your microphone back on" : "Turn your microphone off"
                        ) { audio.toggleMute() }
                        .disabled(!audio.conversation.isActive)
                    }
                    control("End", symbol: "xmark", hint: "End voice and return to chat") { close() }
                }
                .padding(.horizontal, 20)
            }
            .padding(.top, 6)
            .padding(.bottom, 12)
        }

        private func control(
            _ label: String, symbol: String, hint: String, action: @escaping () -> Void
        ) -> some View {
            Button(action: action) {
                VStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 23, weight: .semibold))
                        .frame(width: 66, height: 66)
                        .modifier(VoiceControlGlass(reduceTransparency: reduceTransparency))
                    Text(label).font(.inkStatus).multilineTextAlignment(.center)
                }
                .frame(minWidth: 66)
                .foregroundStyle(InkColor.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(label)
            .accessibilityHint(hint)
        }

        private func close() {
            audio.end()
            dismiss()
        }
    }

    private struct VoiceControlGlass: ViewModifier {
        let reduceTransparency: Bool

        func body(content: Content) -> some View {
            if reduceTransparency {
                content.inkGlass(in: Circle())
            } else {
                content.glassEffect(.regular.interactive(), in: .circle)
            }
        }
    }

    private struct VoiceOrb: View {
        enum Mode: Equatable {
            case listening, thinking, speaking, still

            var scale: Double {
                switch self {
                case .listening: 0.93
                case .thinking: 0.86
                case .speaking: 1
                case .still: 0.82
                }
            }
        }

        let mode: Mode
        let reduceMotion: Bool
        let highContrast: Bool
        let level: (TimeInterval) -> Double
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || mode == .still)) {
                timeline in
                let time = reduceMotion || mode == .still ? 0 : timeline.date.timeIntervalSinceReferenceDate
                let energy = reduceMotion ? 0 : level(time)
                Canvas { context, size in
                    draw(context, size: size, time: time, energy: energy)
                }
            }
            .padding(11)
            .inkGlass(in: Circle())
            .scaleEffect(mode.scale)
            .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: mode)
        }

        private func draw(_ context: GraphicsContext, size: CGSize, time: Double, energy: Double) {
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * (0.35 + 0.042 * energy)
            let dark = scheme == .dark
            let drift = sin(time * (mode == .thinking ? 1.6 : 2.1))
            let ink = Color(white: dark ? 0.78 : 0.11)
            let edge = Color(white: dark ? 0.28 : 0.035)
            let halo = Path(ellipseIn: bounds(center, radius: radius * 1.37))
            context.fill(
                halo,
                with: .radialGradient(
                    Gradient(colors: [InkColor.primary.opacity(dark ? 0.26 : 0.20), .clear]),
                    center: center, startRadius: radius * 0.7, endRadius: radius * 1.37))
            for index in 0..<2 {
                let ring = radius * (1.12 + Double(index) * 0.15 + energy * 0.07)
                context.stroke(
                    Path(ellipseIn: bounds(center, radius: ring)),
                    with: .color(InkColor.primary.opacity(highContrast ? 0.83 : (index == 0 ? 0.26 : 0.12))),
                    lineWidth: highContrast ? 2 : 1)
            }

            let globe = Path(ellipseIn: bounds(center, radius: radius))
            context.fill(
                globe,
                with: .radialGradient(
                    Gradient(colors: [ink, edge]),
                    center: CGPoint(x: center.x - radius * 0.5, y: center.y - radius * 0.7),
                    startRadius: 0, endRadius: radius * 1.65))
            var liquid = context
            liquid.clip(to: globe)
            for index in 0..<3 {
                let offset = Double(index) - 1
                let y = center.y + radius * (0.1 + offset * 0.22)
                let amplitude = radius * (0.36 + energy * 0.30)
                let bend = radius * (0.28 * drift + offset * 0.16)
                let left = center.x - radius
                let right = center.x + radius
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: left, y: y + amplitude * 0.5))
                ribbon.addCurve(
                    to: CGPoint(x: right, y: y - amplitude * 0.5),
                    control1: CGPoint(x: center.x - radius * 0.22, y: y - amplitude - bend),
                    control2: CGPoint(x: center.x + radius * 0.24, y: y + amplitude - bend))
                ribbon.addCurve(
                    to: CGPoint(x: left, y: y + amplitude * 0.5),
                    control1: CGPoint(x: center.x + radius * 0.50, y: y + amplitude * 1.46),
                    control2: CGPoint(x: center.x - radius * 0.28, y: y - amplitude * 0.44))
                ribbon.closeSubpath()
                liquid.fill(
                    ribbon,
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(dark ? 0.43 : 0.57), .white.opacity(0.04)]),
                        startPoint: CGPoint(x: center.x - radius * 0.68, y: y - amplitude),
                        endPoint: CGPoint(x: center.x + radius * 0.78, y: y + amplitude)))
            }
            context.stroke(
                globe,
                with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.68), InkColor.primary.opacity(0.22)]),
                    startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                    endPoint: CGPoint(x: center.x + radius, y: center.y + radius)),
                lineWidth: highContrast ? 2 : 1)
        }

        private func bounds(_ center: CGPoint, radius: Double) -> CGRect {
            CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        }
    }

    extension VoicePauseReason {
        fileprivate var message: String {
            switch self {
            case .interrupted: return "Voice was interrupted."
            case .routeChanged: return "Your audio device changed."
            case .offline: return "Reconnect to use your ChatGPT plan."
            case .permissionDenied: return "Allow microphone access in Settings to use voice."
            case .unavailable(let detail): return detail
            case .signedOut: return "Sign in with ChatGPT and allow plan use to start voice."
            case .planPaused: return "Your ChatGPT plan is unavailable."
            case .reviewRequired: return "A decision needs you."
            }
        }
    }
#endif
