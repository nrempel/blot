import AVFoundation
import Speech

/// Microphone and on-device recognition pieces shared by dictation and voice conversations.
enum SpeechInput {
    struct Unavailable: Error {}

    static var access: DictationAccess {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .undetermined
        }
    }

    static func requestAccess() async -> DictationAccess {
        await AVAudioApplication.requestRecordPermission() ? .granted : .denied
    }

    /// Downloads the language file from Apple if this iPhone doesn’t have it.
    @MainActor static func install(
        _ transcriber: any SpeechModule, locale: Locale, progress: (@MainActor (Double) -> Void)? = nil
    ) async throws {
        guard await AssetInventory.status(forModules: [transcriber]) != .installed else { return }
        // iOS limits how many languages an app may hold. Make room only when Blot has reached the limit.
        let held = await AssetInventory.reservedLocales
        if held.count >= AssetInventory.maximumReservedLocales,
            !held.contains(where: { $0.identifier == locale.identifier })
        {
            for other in held { await AssetInventory.release(reservedLocale: other) }
        }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber])
        else { return }
        let updates = Task {
            while let progress, !Task.isCancelled {
                progress(request.progress.fractionCompleted)
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { updates.cancel() }
        try await request.downloadAndInstall()
    }

    /// The tap runs on an audio thread and must not inherit the main actor.
    static func tap(
        _ engine: AVAudioEngine, as format: AVAudioFormat,
        into input: AsyncStream<AnalyzerInput>.Continuation,
        inspect: (@Sendable (AVAudioPCMBuffer) -> Void)? = nil
    ) throws {
        let node = engine.inputNode
        let natural = node.outputFormat(forBus: 0)
        guard natural.channelCount > 0, natural.sampleRate > 0,
            let converter = AVAudioConverter(from: natural, to: format)
        else { throw Unavailable() }
        node.installTap(onBus: 0, bufferSize: 1024, format: natural) { buffer, _ in
            inspect?(buffer)
            guard let output = convert(buffer, using: converter) else { return }
            input.yield(AnalyzerInput(buffer: output))
        }
    }

    static func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter) -> AVAudioPCMBuffer? {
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
}
