import Foundation

enum VoiceState: Equatable {
    case idle, consent, listening, thinking, speaking
    case paused(VoicePauseReason)
}

enum VoicePauseReason: Equatable {
    case interrupted, routeChanged, offline
    case permissionDenied(canOpenSettings: Bool)
    case unavailable(String)
    case signedOut, planPaused, reviewRequired
}

enum VoiceSafetyPolicy {
    static func requiresOnScreenReview(in channel: Channel) -> Bool {
        channel.turns.contains { $0.needsDecision != nil }
            || channel.writes?.contains { $0.channel == channel.id && $0.needsDecision } == true
            || channel.shownComputerTasks.contains { $0.state == .needsYou && !$0.actions.isEmpty }
    }
}

enum VoiceTour {
    static var enabled: Bool {
        #if DEBUG && targetEnvironment(simulator)
            let arguments = ProcessInfo.processInfo.arguments
            return arguments.contains("--tour") && arguments.contains("--voice-tour")
        #else
            false
        #endif
    }

    static var state: String? {
        guard enabled else { return nil }
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--voice-state") else { return nil }
        return arguments.dropFirst(index + 1).first
    }

    static var workspace: Workspace? {
        guard enabled, !ProcessInfo.processInfo.arguments.contains("--dictation-tour") else { return nil }
        var channel = Channel(name: "General")
        if state == "review" {
            let prompt = "Review this fictional request."
            let worker = Worker(
                title: "Sample decision", instructions: [prompt], phase: .blocked, note: "Approval needed")
            channel.turns = [Turn(prompt: prompt, workers: [worker])]
        }
        return Workspace(channel)
    }
}

extension Channel {
    mutating func appendVoiceTurn(_ text: String) -> WorkerRoute? {
        guard archived != true, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let worker = Worker(title: String(text.prefix(48)), instructions: [text])
        let turn = Turn(prompt: text, workers: [worker])
        turns.append(turn)
        return WorkerRoute(channel: id, turn: turn.id, worker: worker.id)
    }
}

struct VoiceSentenceBuffer {
    private var pending = ""
    private(set) var spokenLength = 0

    mutating func append(_ delta: String) -> [String] {
        pending += delta
        var sentences: [String] = []
        while let end = boundary {
            if let text = take(upTo: end) { sentences.append(text) }
        }
        return sentences
    }

    private var boundary: String.Index? {
        for index in pending.indices where ".!?。！？\n".contains(pending[index]) {
            var next = pending.index(after: index)
            if "。！？\n".contains(pending[index]) { return next }
            while next < pending.endIndex, "!?\"'”’)]".contains(pending[next]) {
                next = pending.index(after: next)
            }
            if next < pending.endIndex, pending[next].isWhitespace { return next }
        }
        return nil
    }

    private mutating func take(upTo end: String.Index) -> String? {
        let prefix = pending[..<end]
        spokenLength += prefix.count
        let text = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        pending.removeSubrange(..<end)
        return text.isEmpty ? nil : text
    }

    mutating func finish() -> [String] {
        let end = pending.endIndex
        return take(upTo: end).map { [$0] } ?? []
    }

    mutating func reset() { self = Self() }
}

struct VoiceConversationEngine {
    private(set) var state = VoiceState.idle
    private(set) var partialTranscript = ""
    private(set) var latestUtterance = ""
    private(set) var latestReply = ""
    private(set) var turnID: UUID?
    private var sentences = VoiceSentenceBuffer()
    private var responseFinished = false

    var isActive: Bool { [.listening, .thinking, .speaking].contains(state) }

    mutating func enter(hasConsented: Bool, isSignedIn: Bool, isPlanPaused: Bool) {
        guard state == .idle else { return }
        if !isSignedIn {
            state = .paused(.signedOut)
        } else if isPlanPaused {
            state = .paused(.planPaused)
        } else {
            state = hasConsented ? .listening : .consent
        }
    }

    mutating func beginListening() {
        guard state != .idle else { return }
        state = .listening
    }

    mutating func receivePartialTranscript(_ text: String) {
        guard state == .listening else { return }
        partialTranscript = text
    }

    mutating func commitUserUtterance(_ text: String, turnID: UUID) {
        guard state == .listening, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        self.turnID = turnID
        latestUtterance = text
        partialTranscript = ""
        latestReply = ""
        sentences.reset()
        responseFinished = false
        state = .thinking
    }

    mutating func discardPartialTranscript() { partialTranscript = "" }

    mutating func receiveAssistantDelta(_ text: String, turnID: UUID) -> [String] {
        guard self.turnID == turnID, !responseFinished else { return [] }
        latestReply += text
        let ready = sentences.append(text)
        if !ready.isEmpty { state = .speaking }
        return ready
    }

    mutating func receiveAssistantSnapshot(_ text: String, turnID: UUID) -> [String]? {
        let received = latestReply.utf8
        guard text.utf8.starts(with: received) else { return nil }
        let delta = String(decoding: text.utf8.dropFirst(received.count), as: UTF8.self)
        return delta.isEmpty ? [] : receiveAssistantDelta(delta, turnID: turnID)
    }

    mutating func finishAssistantResponse(turnID: UUID) -> [String] {
        guard self.turnID == turnID, !responseFinished else { return [] }
        responseFinished = true
        let ready = sentences.finish()
        if !ready.isEmpty { state = .speaking } else if state == .thinking { playbackDrained() }
        return ready
    }

    mutating func playbackDrained() {
        guard turnID != nil else { return }
        if responseFinished { turnID = nil }
        state = responseFinished ? .listening : .thinking
    }

    mutating func bargeIn(partialText: String) {
        guard state == .speaking || state == .thinking else { return }
        turnID = nil
        sentences.reset()
        state = .listening
        partialTranscript = partialText
    }

    mutating func pause(_ reason: VoicePauseReason) {
        guard state != .idle else { return }
        turnID = nil
        sentences.reset()
        state = .paused(reason)
    }

    mutating func end() { self = Self() }
}
