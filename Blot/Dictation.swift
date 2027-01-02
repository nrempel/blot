import Foundation

#if canImport(Combine)
    import Combine
#endif

/// Speech recognized so far. The recognizer revises its newest words until it
/// finalizes them, so only the unfinished part may be replaced.
struct DictationTranscript: Equatable {
    private(set) var settled = ""
    private(set) var pending = ""
    var text: String { Self.join(settled, pending) }

    mutating func hear(_ words: String, final: Bool) {
        if final {
            settled = Self.join(settled, words)
            pending = ""
        } else {
            pending = words
        }
    }

    /// Add a space between phrases unless the text or writing system supplies its own boundary.
    static func join(_ first: String, _ second: String) -> String {
        guard let last = first.last, let next = second.first else { return first + second }
        if last.isWhitespace || next.isWhitespace || ",.;:!?)]}%…".contains(next) || "([{".contains(last)
            || unspaced(last) || unspaced(next)
        {
            return first + second
        }
        return first + " " + second
    }

    private static func unspaced(_ character: Character) -> Bool {
        guard let value = character.unicodeScalars.first?.value else { return false }
        // Thai, then CJK punctuation through unified ideographs, compatibility and full-width forms.
        // Korean Hangul is outside these ranges because it uses spaces.
        return [0x0E00...0x0E7F, 0x3000...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF].contains {
            $0.contains(value)
        }
    }
}

/// The exact composer that was open when listening began.
struct DictationSpot: Equatable {
    var owner: UUID?
    var channel: UUID
    var target: UUID?
    var text: String

    func sameDestination(as other: DictationSpot) -> Bool {
        owner == other.owner && channel == other.channel && target == other.target
    }
}

/// Adds speech after the existing draft. Typing, sending or changing the
/// destination makes the draft differ from the last write and ends dictation.
struct DictationDraft {
    private let original: DictationSpot
    private var written: String

    init(_ spot: DictationSpot) {
        original = spot
        written = spot.text
    }

    func accepts(_ spot: DictationSpot) -> Bool {
        spot.sameDestination(as: original) && spot.text == written
    }

    mutating func adding(_ transcript: DictationTranscript, to spot: DictationSpot) -> String? {
        guard accepts(spot) else { return nil }
        written = DictationTranscript.join(original.text, transcript.text)
        return written
    }
}

enum DictationAccess { case undetermined, granted, denied }

enum DictationEvent: Equatable {
    case downloading(Double)
    case listening
    case heard(String, final: Bool)
    case stopped(String?)
}

@MainActor
protocol DictationService: AnyObject {
    /// The name of the language recognized entirely on this device, or nil when unsupported.
    func language() async -> String?
    /// Microphone access. Recognition on this device needs no other permission.
    var access: DictationAccess { get }
    func requestAccess() async -> DictationAccess
    func start(_ report: @escaping @MainActor (DictationEvent) -> Void) async throws
    /// Stop recording and deliver the remaining words before returning.
    func finish() async
    /// Stop recording immediately.
    func cancel()
}

@MainActor
final class Dictation: ObservableObject {
    enum Phase: Equatable {
        case idle, preparing
        case downloading(Double)
        case listening, finishing
    }

    enum Page: Equatable, Identifiable {
        case introduction
        var id: Self { self }
    }

    struct Composer {
        let read: @MainActor () -> DictationSpot
        let write: @MainActor (String) -> Void
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var language: String?
    @Published private(set) var enabled: Bool
    @Published var page: Page?
    @Published var issue: String?
    @Published private(set) var microphoneBlocked = false
    @Published private(set) var emptyStops = 0
    @Published private(set) var completedStops = 0
    var active: Bool { phase != .idle }

    private let service: any DictationService
    private let defaults: UserDefaults?
    private let patience: Duration
    private static let key = "dictation-enabled"
    private var run: UUID?
    private var composer: Composer?
    private var draft: DictationDraft?
    /// Where dictation was requested. Downloads can outlast a channel switch.
    private var origin: DictationSpot?
    private var transcript = DictationTranscript()
    private var startsAfterPage = false

    /// Pass no defaults to keep the choice in memory.
    init(service: any DictationService, defaults: UserDefaults?, patience: Duration = .seconds(4)) {
        self.service = service
        self.defaults = defaults
        self.patience = patience
        enabled = defaults?.bool(forKey: Self.key) ?? false
    }

    func refreshLanguage() async { language = await service.language() }

    /// The microphone button. The first tap only explains dictation.
    func toggle(_ composer: Composer) {
        issue = nil
        microphoneBlocked = false
        switch phase {
        case .idle:
            self.composer = composer
            if enabled { start() } else { page = .introduction }
        case .preparing, .downloading: cancel()
        case .listening: finish()
        case .finishing: break
        }
    }

    /// Wait for the explanation to close before iOS presents a permission alert.
    func enable() {
        enabled = true
        defaults?.set(true, forKey: Self.key)
        startsAfterPage = composer != nil
        page = nil
    }

    func pageClosed() {
        guard startsAfterPage else { return }
        startsAfterPage = false
        start()
    }

    func disable() {
        cancel()
        enabled = false
        defaults?.removeObject(forKey: Self.key)
        page = nil
    }

    private func start() {
        guard enabled, phase == .idle, let composer else { return }
        let id = UUID()
        let spot = composer.read()
        run = id
        origin = spot
        phase = .preparing
        transcript = DictationTranscript()
        draft = nil
        Task {
            guard let language = await service.language() else {
                return fail("Dictation on this iPhone doesn’t support your language.", in: id)
            }
            guard run == id else { return }
            self.language = language
            var access = service.access
            if access == .undetermined { access = await service.requestAccess() }
            guard run == id else { return }
            guard access == .granted else {
                end()
                microphoneBlocked = true
                issue = "Microphone is off for Blot. You can keep typing."
                return
            }
            guard composer.read().sameDestination(as: spot) else { return cancel() }
            do {
                try await service.start { [weak self] event in self?.receive(event, in: id) }
            } catch is CancellationError {
                if run == id { end() }
            } catch {
                fail("Dictation couldn’t start. Your draft is unchanged.", in: id)
            }
        }
    }

    private func receive(_ event: DictationEvent, in id: UUID) {
        guard run == id, let composer else { return }
        switch event {
        case .downloading(let fraction):
            phase = .downloading(min(1, max(0, fraction)))
        case .listening:
            let spot = composer.read()
            guard let origin, spot.sameDestination(as: origin) else { return cancel() }
            draft = DictationDraft(spot)
            phase = .listening
        case .heard(let words, let final):
            guard phase == .listening || phase == .finishing else { return }
            transcript.hear(words, final: final)
            guard let text = draft?.adding(transcript, to: composer.read()) else { return cancel() }
            if text != composer.read().text { composer.write(text) }
        case .stopped(let reason):
            cancel()
            issue = reason
        }
    }

    private func finish() {
        guard let id = run else { return }
        phase = .finishing
        let patience = patience
        Task {
            try? await Task.sleep(for: patience)
            completeStop(in: id, timedOut: true)
        }
        Task {
            await service.finish()
            completeStop(in: id, timedOut: false)
        }
    }

    private func completeStop(in id: UUID, timedOut: Bool) {
        guard run == id else { return }
        let heard = !transcript.text.isEmpty
        if timedOut { service.cancel() }
        end()
        if heard { completedStops += 1 } else { emptyStops += 1 }
    }

    /// Check after every composer change, including Send and a channel switch.
    func composerChanged(to spot: DictationSpot) {
        // Typing is fine until listening starts. Changing the destination isn’t.
        guard let origin, !(draft?.accepts(spot) ?? spot.sameDestination(as: origin)) else { return }
        cancel()
    }

    /// Stops listening. Words already in the draft stay there.
    func cancel() {
        guard run != nil else { return }
        service.cancel()
        end()
    }

    private func fail(_ reason: String, in id: UUID) {
        guard run == id else { return }
        cancel()
        issue = reason
    }

    private func end() {
        run = nil
        draft = nil
        origin = nil
        transcript = DictationTranscript()
        phase = .idle
    }
}
