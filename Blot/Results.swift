import Foundation

extension Passage {
    var comparisonLink: URL? {
        guard let comparisonAddress, BrowserSource.supports(comparisonAddress) else { return nil }
        return URL(string: comparisonAddress)
    }
}

/// Metadata for outputs retained when a new instruction replaces an answer.
struct RevisionStamp: Codable, Equatable {
    let offset: Int
    let generation: UUID
    let updated: Date?
    let phase: Worker.Phase
    var requestModel: String?
    var requestEffort: ReasoningEffort?
    var effortUnsupported: Bool?
    var autoModelFallback: Bool?
    // Bytes visible at review time. A later delta can extend the last grapheme.
    var reviewedBytes: Int?
    var responseStarted: Date?
    // Only an explicit continuation links this output to the next instruction.
    var continued: Bool?
    var citationEvidence: [Evidence]?
    var citationCoverage: String?
}

enum ModelReceipt {
    static func text(
        model: String?, effort: ReasoningEffort?, effortUnsupported: Bool? = nil, fallback: Bool?,
        answered: Bool
    ) -> String? {
        guard let model else { return nil }
        let label = (answered ? "Answered with " : "Requested model · ") + model
        let detail =
            effortUnsupported == true
            ? " · effort not supported" : effort.map { " · " + $0.rawValue + " effort" } ?? ""
        let note = fallback == true ? " (Auto used the discovered default)" : ""
        return label + detail + note
    }
}

struct SavedAnswer: Identifiable {
    enum Key: Hashable {
        case generation(UUID)
        case legacy(UUID, Int)
    }
    let id: Key
    let date: Date?
    let phase: Worker.Phase?
    let text: String
    let instruction: String?
    let instructionIndex: Int
    var citationEvidence: [Evidence]? = nil
    var citationCoverage: String? = nil

    var label: String {
        switch phase {
        case .finished: return "Finished"
        case .partial: return "Partial result"
        case nil: return "Status unknown"
        default: return "Incomplete"
        }
    }

    func sourceCoverage(fallback: String) -> String {
        citationCoverage ?? (citationEvidence == nil ? fallback : "Original source coverage wasn’t saved.")
    }

    /// Only the visible output and explicitly selected citations. Never append the
    /// original instruction, account, file, channel brief or another worker's text.
    func export(
        including evidence: [Evidence] = [], coverage: String = "", snapshot: BrowserSource? = nil,
        comparison: URL? = nil, earlierParts: [String] = []
    )
        -> String
    {
        var lines = [String]()
        if phase != .finished { lines.append(label + "\n") }
        for part in earlierParts {
            lines.append(part)
            lines.append("\n[Answer interrupted · Continued below]\n")
        }
        lines.append(text)
        if let snapshot { lines.append("\n" + snapshot.citation) }
        if let comparison, BrowserSource.supports(comparison.absoluteString) {
            lines.append("\nPage comparison · Unverified copies\n" + comparison.absoluteString)
        }
        if !evidence.isEmpty {
            lines.append("\nSources")
            let coverage = sourceCoverage(fallback: coverage)
            if !coverage.isEmpty { lines.append(coverage) }
            for item in evidence {
                lines.append(item.title)
                lines.append(item.url.absoluteString)
                if let pulls = item.pulls {
                    lines.append(pulls.summary)
                    for pull in pulls.items {
                        lines += [pull.label, pull.url.absoluteString]
                    }
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension Worker {
    /// Describe the attached GitHub response independently of the generated answer.
    /// An absent selection or legacy record cannot establish an empty result.
    var sourceSummary: String? {
        guard let repo, !coverage.isEmpty else { return nil }
        let detail: String
        if limitedCoverage == true {
            detail = "Partial coverage"
        } else if limitedCoverage == nil || (sourceWindow?.duration ?? 0) <= 0 {
            detail = "Coverage unknown"
        } else if evidence.isEmpty {
            detail = "No commits returned"
        } else {
            detail = evidence.count == 1 ? "1 commit" : String(evidence.count) + " commits"
        }
        let known = evidence.filter { $0.reviewedBefore == true }.count
        return repo + " · " + detail + (known > 0 ? " · \(known) reviewed before" : "")
    }

    /// Search only the reviewed source metadata. Attachment bodies and
    /// the contents of other channels stay outside this index.
    func matchingSource(_ query: String) -> String? {
        guard !query.isEmpty else { return nil }
        let page = passage?.source
        let fields = [
            sourceSummary, coverage, page?.title, page?.address, passage?.comparisonLink?.absoluteString,
        ].compactMap { $0 }
        if let field = fields.first(where: { $0.localizedStandardContains(query) }) { return field }
        for item in evidence {
            if let field = [item.title, item.url.absoluteString].first(where: {
                $0.localizedStandardContains(query)
            }) {
                return field
            }
            for pull in item.pulls?.items ?? [] {
                if let field = [pull.label, pull.url.absoluteString].first(where: {
                    $0.localizedStandardContains(query)
                }) {
                    return field
                }
            }
        }
        return nil
    }

    // Do not infer continuation from prompt wording, retries or nearby
    // answers. Legacy records without the explicit marker stay separate.
    private var continuedParts: [Int: String] {
        guard let positions = answerPositions, positions.count == previous.count,
            let revisions
        else { return [:] }
        var parts = [Int: String]()
        for stamp in revisions where stamp.continued == true {
            guard positions.indices.contains(stamp.offset),
                stamp.phase == .paused || stamp.phase == .blocked,
                stamp.reviewedBytes == nil, !previous[stamp.offset].isEmpty
            else { return [:] }
            let prior = positions[stamp.offset]
            guard instructions.indices.contains(prior), instructions.indices.contains(prior + 1),
                parts[prior + 1] == nil
            else { return [:] }
            parts[prior + 1] = previous[stamp.offset]
        }
        return parts
    }

    func earlierParts(before answer: SavedAnswer) -> [String] {
        guard answer.phase == .finished, case .generation(let key) = answer.id,
            instructions.indices.contains(answer.instructionIndex)
        else { return [] }
        if key == generation {
            guard phase == .finished, answer.instructionIndex == instructions.count - 1,
                answer.text == self.answer
            else { return [] }
        } else {
            guard let stamp = stamp(beforeRevisionAt: answer.instructionIndex),
                stamp.generation == key, stamp.phase == .finished,
                answer.text == self.answer(beforeRevisionAt: answer.instructionIndex)
            else { return [] }
        }
        let parts = continuedParts
        var index = answer.instructionIndex
        var earlier = [String]()
        while let part = parts[index] {
            earlier.append(part)
            index -= 1
        }
        return earlier.reversed()
    }

    func reusableInstructions(through last: Int) -> [String] {
        let parts = continuedParts
        return instructions.indices.compactMap {
            $0 <= last && parts[$0] == nil ? instructions[$0] : nil
        }
    }

    var reusableInstructions: [String] { reusableInstructions(through: instructions.count - 1) }

    var latestCorrection: String? {
        guard instructions.count > 1, continuedParts[instructions.count - 1] == nil else { return nil }
        return instructions.last
    }

    var savedAnswers: [SavedAnswer] {
        let positions = answerPositions ?? legacyPositions
        var answers = [(index: Int, order: Int, answer: SavedAnswer)]()
        func add(
            _ key: SavedAnswer.Key, _ index: Int, _ updated: Date?, _ phase: Phase?, _ text: String,
            citationEvidence: [Evidence]?, citationCoverage: String? = nil
        ) {
            guard !text.isEmpty else { return }
            let answer = SavedAnswer(
                id: key, date: updated, phase: phase, text: text,
                instruction: instructions.indices.contains(index) ? instructions[index] : nil,
                instructionIndex: index, citationEvidence: citationEvidence,
                citationCoverage: citationCoverage)
            answers.append((index, answers.count, answer))
        }
        for attempt in attempts ?? [] {
            add(
                .generation(attempt.id), attempt.instruction, attempt.updated, attempt.phase, attempt.answer,
                citationEvidence: archivedCitationEvidence(nil))
        }
        for offset in previous.indices {
            let stamp = revisions?.first { $0.offset == offset }
            let key = stamp.map { SavedAnswer.Key.generation($0.generation) } ?? .legacy(id, offset)
            add(
                key, positions.indices.contains(offset) ? positions[offset] : -1, stamp?.updated,
                stamp?.phase, previous[offset], citationEvidence: archivedCitationEvidence(stamp),
                citationCoverage: stamp?.citationCoverage)
        }
        if phase != .running {
            add(
                .generation(generation), instructions.count - 1, updated, phase, answer,
                citationEvidence: investigationCitationEvidence,
                citationCoverage: investigationCitationCoverage)
        }
        return answers.sorted { ($0.index, $0.order) > ($1.index, $1.order) }.map(\.answer)
    }
}

struct WorkMatch: Identifiable {
    struct Key: Hashable {
        let route: WorkerRoute
        let version: SavedAnswer.Key?
    }

    let route: WorkerRoute
    let title: String
    let date: Date
    let status: String
    let answerID: SavedAnswer.Key?
    let preview: String
    let source: String?
    let search: String
    var id: Key { Key(route: route, version: answerID) }

    /// Keep the match near the start of a two-line preview, including when
    /// the answer contains many paragraphs or extended emoji sequences.
    static func excerpt(_ text: String, matching query: String) -> String {
        guard !query.isEmpty, let range = text.localizedStandardRange(of: query) else {
            return String(text.prefix(180))
        }
        let start = text.index(range.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex
        let slice = text[start...].prefix(176)
        let compact = slice.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return (start == text.startIndex ? "" : "… ") + compact
            + (slice.endIndex == text.endIndex ? "" : " …")
    }
}

extension Channel {
    func work(matching query: String) -> [WorkMatch] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows = [WorkMatch]()
        for turn in turns {
            for worker in turn.workers {
                if Task.isCancelled { return [] }
                let page = worker.passage?.source
                let comparison = worker.passage?.comparisonLink.map {
                    "Page comparison · " + $0.absoluteString
                }
                let source = [worker.sourceSummary, page.map { $0.summary + " · " + $0.address }, comparison]
                    .compactMap { $0 }.joined(separator: " · ")
                let versions = worker.savedAnswers
                let title = turn.workers.count == 1 ? turn.prompt : worker.title + " · " + turn.prompt
                func append(_ selected: SavedAnswer?, preview: String, version: Int? = nil) {
                    let status =
                        selected.map { answer in
                            if let version { return "Version " + String(version) + " · " + answer.label }
                            return (answer.id == .generation(worker.generation) ? "" : "Earlier · ")
                                + answer.label
                        } ?? worker.phase.rawValue
                    rows.append(
                        WorkMatch(
                            route: WorkerRoute(channel: id, turn: turn.id, worker: worker.id),
                            title: String(title.prefix(160)),
                            date: selected?.date ?? (selected == nil ? worker.updated : nil) ?? turn.date,
                            status: status, answerID: selected?.id, preview: preview,
                            source: source.isEmpty ? nil : source, search: search))
                }

                // Browse one row per worker. A search can uncover several
                // versions even when the original prompt also matches.
                if !search.isEmpty {
                    let before = rows.count
                    for (index, answer) in versions.enumerated() {
                        if Task.isCancelled { return [] }
                        guard answer.text.localizedStandardContains(search) else { continue }
                        append(
                            answer, preview: WorkMatch.excerpt(answer.text, matching: search),
                            version: versions.count > 1 ? versions.count - index : nil)
                    }
                    if rows.count > before { continue }
                    if let match = worker.instructions.last(where: { $0.localizedStandardContains(search) }) {
                        let answer = versions.first { $0.instruction == match }
                        append(answer, preview: WorkMatch.excerpt(match, matching: search))
                        continue
                    }
                    if let field = worker.matchingSource(search) {
                        append(versions.first, preview: WorkMatch.excerpt(field, matching: search))
                        continue
                    }
                    guard title.localizedStandardContains(search) || source.localizedStandardContains(search)
                    else { continue }
                }
                append(versions.first, preview: String((versions.first?.text ?? worker.note).prefix(180)))
            }
        }
        return rows.sorted { $0.date > $1.date }
    }
}

/// Keep the original single-answer key readable in existing local archives.
/// Additional selections are addresses, never copies of another channel's text.
protocol AnswerSelection {
    var reference: ResultLink? { get set }
    var additionalReferences: [ResultLink]? { get set }
}

extension Worker: AnswerSelection {}
extension Channel: AnswerSelection {}

extension AnswerSelection {
    var references: [ResultLink] {
        get { (reference.map { [$0] } ?? []) + (additionalReferences ?? []) }
        set {
            reference = newValue.first
            additionalReferences = newValue.count > 1 ? Array(newValue.dropFirst()) : nil
        }
    }

    var validReferences: Bool {
        let links = references
        return (reference != nil || links.isEmpty) && links.count <= ResultLink.limit
            && Set(links.map(\.id)).count == links.count
    }
}

extension ResultLink {
    static let limit = 4
}

/// Snapshot both answers in assignment order. The shared source is available
/// for explicit reuse only. Follow-up instructions stay in the local review.
struct AnswerPair: Identifiable, Equatable {
    let id: UUID
    let channel: UUID
    let name: String
    let owner: UUID?
    let question: String
    let answers: [ResultSummary]
    let titles: [String]
    let corrections: [[String]]
    let endings: [UUID: ResultSummary]

    func selected(_ ids: Set<UUID>) throws -> [ResultSummary] {
        guard ids.isSubset(of: endings.keys) else {
            throw Problem("Check the selected answer endings again.")
        }
        return try answers.map { answer in
            guard ids.contains(answer.id) else { return answer }
            guard let ending = endings[answer.id] else { throw Problem.invalid }
            return ending
        }
    }
    let originalFile: Passage?
    let saving: DraftToSave?

    init?(_ turn: Turn, in origin: Channel, owner: UUID?) {
        guard origin.acceptsShare, turn.canWeighAnswers,
            origin.draft.isEmpty || origin.draftToSave(owner: owner) != nil
        else { return nil }
        id = turn.id
        channel = origin.id
        name = origin.name
        self.owner = owner
        question = """
            Weigh Answer 1 and Answer 2. Recommend one next step and explain why. Identify any disagreement or missing evidence that could change the decision. Refer to each answer by number. Don’t take any actions.

            If a source is attached, check both answers against it. Separate what the source supports from what the answers assume.

            Original question:
            """ + "\n" + turn.prompt
        corrections = turn.workers.map { Array($0.reusableInstructions.dropFirst()) }
        let file = turn.workers[0].passage
        originalFile = file == turn.workers[1].passage ? file : nil
        titles = turn.workers.map(\.title)
        answers = turn.workers.map { ResultSummary(origin: origin, turn: turn, worker: $0, local: true) }
        var alternatives = [UUID: ResultSummary]()
        for (worker, answer) in zip(turn.workers, answers) where answer.truncated {
            alternatives[answer.id] = ResultSummary(
                origin: origin, turn: turn, worker: worker, local: true, ending: true)
        }
        endings = alternatives
        saving = origin.draftToSave(owner: owner)
    }
}

extension Turn {
    var canWeighAnswers: Bool {
        workers.count == 2 && workers[0].generation != workers[1].generation
            && workers.allSatisfy {
                $0.phase == .finished && !$0.answer.isEmpty && !$0.isolatesContext
            }
    }
}

extension Workspace {
    func quotes(for worker: Worker, in channel: UUID, reselected: [ResultSummary] = []) throws
        -> [ResultSummary]
    {
        guard worker.validReferences else { throw Problem("Review the selected answers again.") }
        if worker.instructions.count != 1 {
            // Correction consent lives only for this request. Resolve the
            // original links again before each model round, never by title.
            let chosen = Set(reselected.map(\.link))
            let current = worker.references.filter(chosen.contains).compactMap { reviewed($0, in: channel) }
            guard current == reselected else { throw Problem("Review the selected answers again.") }
            return current
        }
        return try worker.references.map { link in
            guard let summary = reviewed(link, in: channel) else {
                throw Problem("A selected answer changed or is no longer shared. Review the selection.")
            }
            return summary
        }
    }
}

/// Keep one entry per distinct attachment in an assignment. Parallel workers
/// often share the same input. No additional archive or search index is kept.
struct ChannelFile: Identifiable {
    let id: WorkerRoute
    let date: Date
    let request: String
    let file: Passage

    var title: String {
        if let link = file.comparisonLink { return file.name + " · " + link.absoluteString }
        guard let source = file.source else { return file.name }
        return source.title.isEmpty ? source.address : source.title
    }

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty
            || [title, file.name, file.source?.address ?? "", request].contains {
                $0.localizedStandardContains(term)
            }
    }
}

extension Channel {
    var files: [ChannelFile] {
        turns.reversed().flatMap { turn -> [ChannelFile] in
            var rows = [ChannelFile]()
            for worker in turn.workers {
                guard let file = worker.passage, !rows.contains(where: { $0.file == file }) else { continue }
                let route = WorkerRoute(channel: id, turn: turn.id, worker: worker.id)
                rows.append(ChannelFile(id: route, date: turn.date, request: turn.prompt, file: file))
            }
            return rows
        }
    }
}

extension Workspace {
    /// Outstanding completed work only. Reading the list never acknowledges a
    /// result, clears a decision, or copies answer text into another channel.
    private func visitCatchUp(_ visit: (Channel, Turn, Worker) -> Void) {
        for origin in channels.dropFirst() {
            guard origin.sharingGrant != nil, origin.muteResults != true, origin.archived != true,
                let updates = origin.updates, !updates.isEmpty
            else { continue }
            let pending = Set(updates)
            for turn in origin.turns {
                for worker in turn.workers
                where pending.contains(worker.id)
                    && worker.phase == .finished && !worker.answer.isEmpty
                {
                    visit(origin, turn, worker)
                }
            }
        }
    }

    // Local navigation only. These items are never candidates for prepareCatchUp.
    // Future commitments belong in Plan my day until the deadline passes.
    func catchUpActions(at now: Date) -> [AttentionItem] {
        let visible = Set(channels.filter { $0.archived != true && $0.muteResults != true }.map(\.id))
        return attention(at: now).filter { visible.contains($0.id.channelID) && $0.kind != .upcoming }
    }

    var catchUpCount: Int {
        var count = 0
        visitCatchUp { _, _, _ in count += 1 }
        return count
    }

    var catchUp: [ResultSummary] {
        var results = [ResultSummary]()
        visitCatchUp { origin, turn, worker in
            results.append(ResultSummary(origin: origin, turn: turn, worker: worker, local: false))
        }
        return results.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    /// A local review is pinned to the generations visible when it opened.
    /// It neither requires nor issues permission to use answers elsewhere.
    func localCatchUp(_ review: ReturnReview) -> [ResultSummary] {
        guard review.owner == owner, review.channel == selected,
            let channel = channels.first(where: { $0.id == selected }),
            channel.archived != true, channel.muteResults != true,
            let updates = channel.updates
        else { return [] }
        let pending = Set(updates)
        let links = Set(
            review.changes.filter { $0.phase == .finished }.map {
                ResultLink(
                    channel: $0.route.channel, turn: $0.route.turn, worker: $0.route.worker,
                    generation: $0.generation, grant: nil)
            })
        var answers = [ResultSummary]()
        for turn in channel.turns {
            for worker in turn.workers
            where pending.contains(worker.id)
                && worker.phase == .finished && !worker.answer.isEmpty
            {
                let answer = ResultSummary(origin: channel, turn: turn, worker: worker, local: true)
                if links.contains(answer.link) { answers.append(answer) }
            }
        }
        return answers.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    mutating func prepareCatchUp(
        _ selectedResults: [ResultSummary], in destination: UUID,
        from review: ReturnReview? = nil
    ) throws {
        guard (review?.channel ?? channels.first?.id) == destination,
            let index = channels.firstIndex(where: { $0.id == destination }),
            channels[index].emptyComposer, channels[index].preparedFollowUps == nil
        else { throw Problem("Check the destination and finish the draft before preparing a catch-up.") }
        let links = selectedResults.map(\.link)
        guard (1...ResultLink.limit).contains(links.count), Set(links.map(\.id)).count == links.count else {
            throw Problem("Choose up to four different answers.")
        }
        let available = review.map { localCatchUp($0) } ?? catchUp
        guard selectedResults.allSatisfy(available.contains) else {
            throw Problem("A result changed or is no longer shared. Check the selection again.")
        }
        open(destination)
        channels[index].references = links
        channels[index].draft =
            links.count == 1
            ? "Catch me up on this result. What needs my attention, and what can wait?"
            : "Catch me up on these results. Lead with what needs my attention, flag anything uncertain, and refer to each answer by number."
    }
}

/// A playback session stays local to one finished revision.
struct SpokenAnswer: Identifiable, Equatable {
    let id: UUID
    let route: WorkerRoute
    let text: String

    init?(_ route: WorkerRoute, in channel: Channel) {
        guard let worker = route.resolve(in: channel), worker.phase == .finished,
            !worker.answer.isEmpty
        else { return nil }
        id = worker.generation
        self.route = route
        text = worker.answer
    }

    func isCurrent(in channel: Channel) -> Bool {
        Self(route, in: channel) == self
    }
}

/// An in-memory snapshot for a single sidebar query. Only opted-in, finished
/// threads participate. No file contents, private notes or older versions.
struct SidebarSearch: Equatable {
    struct Match: Identifiable, Equatable {
        let id: AttentionItem.Target
        let channel: String
        let title: String
        let snippet: String
        let date: Date
    }

    private struct Candidate: Equatable {
        let link: ResultLink
        let channel: String
        let prompt: String
        let instructions: [String]
        let answer: String
        let date: Date
    }

    let query: String
    private let owner: UUID?
    private var candidates: [Candidate] = []

    init(_ workspace: Workspace, query: String) {
        self.query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        owner = workspace.owner
        guard !self.query.isEmpty else { return }
        for channel in workspace.channels where channel.allowsSidebarSearch {
            for turn in channel.turns {
                for worker in turn.workers where worker.phase == .finished && !worker.answer.isEmpty {
                    let link = ResultLink(
                        channel: channel.id, turn: turn.id, worker: worker.id, generation: worker.generation,
                        grant: channel.sharingGrant)
                    let label =
                        turn.workers.count == 1 && worker.specialist == nil
                        ? turn.prompt : worker.title + " · " + turn.prompt
                    candidates.append(
                        Candidate(
                            link: link, channel: channel.name, prompt: label,
                            instructions: worker.instructions, answer: worker.answer,
                            date: worker.updated ?? turn.date))
                }
            }
        }
    }

    func matches(limit: Int = 30) -> [Match] {
        guard limit > 0, !query.isEmpty, !Task.isCancelled else { return [] }
        let ordered = candidates.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.link.id.uuidString < $1.link.id.uuidString
        }
        var rows = [Match]()
        for candidate in ordered {
            if Task.isCancelled { return [] }
            let snippet: String
            if candidate.answer.localizedStandardContains(query) {
                snippet = WorkMatch.excerpt(candidate.answer, matching: query)
            } else if candidate.prompt.localizedStandardContains(query) {
                snippet = WorkMatch.excerpt(candidate.answer, matching: "")
            } else if let instruction = candidate.instructions.last(where: {
                $0.localizedStandardContains(query)
            }) {
                snippet = "You · " + WorkMatch.excerpt(instruction, matching: query)
            } else {
                continue
            }
            rows.append(
                Match(
                    id: .found(candidate.link, owner: owner), channel: candidate.channel,
                    title: WorkMatch.excerpt(candidate.prompt, matching: query), snippet: snippet,
                    date: candidate.date))
            if rows.count == limit { break }
        }
        return rows
    }
}

extension Channel {
    var allowsSidebarSearch: Bool {
        sharingGrant != nil && archived != true && muteResults != true
    }
}

/// A comparison stays within the channel and the two selected saved versions.
/// Never read a running answer, attachments, or automatic request context.
struct ComparisonAnswer: Identifiable {
    let capture: AnswerCapture
    let title: String
    let number: Int
    let date: Date?
    var id: WorkMatch.Key { .init(route: capture.route, version: capture.version) }

    static func choices(in channel: Channel, for selected: AnswerCapture, matching search: String = "")
        -> [Self]
    {
        guard selected.available(in: channel) else { return [] }
        var thread = [Self]()
        var others = [Self]()
        for turn in channel.turns.reversed() {
            for worker in turn.workers {
                if Task.isCancelled { return [] }
                let route = WorkerRoute(channel: channel.id, turn: turn.id, worker: worker.id)
                let versions = worker.savedAnswers
                for (index, answer) in versions.enumerated() {
                    guard let capture = AnswerCapture(route: route, answer: answer),
                        route != selected.route || answer.id != selected.version
                    else { continue }
                    let title = turn.workers.count > 1 ? worker.title + " · " + turn.prompt : turn.prompt
                    guard
                        search.isEmpty || title.localizedStandardContains(search)
                            || answer.text.localizedStandardContains(search)
                    else { continue }
                    let row = Self(
                        capture: capture, title: title, number: versions.count - index,
                        date: answer.date)
                    if route == selected.route { thread.append(row) } else { others.append(row) }
                }
            }
        }
        return thread + others
    }
}

struct AnswerChanges: Equatable {
    struct PassageChange: Equatable {
        let before: String?
        let after: String?
    }
    let changes: [PassageChange]
    let excerptOnly: Bool

    init(reference: String, selected: String) {
        guard reference != selected else {
            changes = []
            excerptOnly = false
            return
        }
        // Bound the edit search on unrelated reports. Large answers get
        // a clearly labelled first difference instead of a truncated diff.
        let lines = { (text: String) in
            text.split(maxSplits: 256, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        }
        let old = lines(reference)
        let new = lines(selected)
        if old.count > 256 || new.count > 256 || max(reference.utf8.count, selected.utf8.count) > 65536 {
            let sample = PageComparison.Change(reference, selected)
            changes = [.init(before: sample?.before, after: sample?.after)]
            excerptOnly = true
            return
        }
        excerptOnly = false
        let difference = new.difference(from: old)
        var removed = Set<Int>()
        var added = Set<Int>()
        for edit in difference {
            switch edit {
            case .insert(let index, _, _): added.insert(index)
            case .remove(let index, _, _): removed.insert(index)
            }
        }
        var result = [PassageChange]()
        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            let start = i
            let next = j
            while removed.contains(i) { i += 1 }
            while added.contains(j) { j += 1 }
            if start != i || next != j {
                result.append(
                    .init(
                        before: start == i ? nil : old[start..<i].joined(separator: "\n"),
                        after: next == j ? nil : new[next..<j].joined(separator: "\n")))
            }
            // Both cursors now point to the same unchanged line, or the end.
            i += 1
            j += 1
        }
        changes = result
    }
}

/// A request for a particular weekday is scoped to one local calendar day
/// and one plain draft. Never use the request date as an answer timestamp.
struct FormatRequest: Identifiable, Equatable {
    let draft: DraftToSave
    let name: String
    let day: DateInterval
    let zone: TimeZone
    var id: UUID { draft.channel }

    init?(_ channel: Channel, owner: UUID?, now: Date, calendar: Calendar) {
        guard channel.archived != true, channel.preparedFollowUps == nil,
            channel.draft.utf8.count <= 4096
        else { return nil }
        let start = channel.draft.prefix(80).lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let match = start.prefixMatch(
                of:
                    #/use last (sunday|monday|tuesday|wednesday|thursday|friday|saturday)'s format(?:$|[.,:!] |[.,:!]$|\n| for )/#
            ),
            let draft = channel.draftToSave(owner: owner)
        else { return nil }
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        guard let weekday = names.firstIndex(of: String(match.1)) else { return nil }
        let distance = (calendar.component(.weekday, from: now) - 1 - weekday + 7) % 7
        guard let date = calendar.date(byAdding: .day, value: distance == 0 ? -7 : -distance, to: now),
            let day = calendar.dateInterval(of: .day, for: date)
        else { return nil }
        self.draft = draft
        self.name = channel.name
        self.day = day
        zone = calendar.timeZone
    }

    struct Match: Identifiable, Equatable {
        let sample: ResultSummary
        let version: Int
        var id: UUID { sample.id }
    }

    func matches(in channel: Channel) -> [Match] {
        guard channel.id == id else { return [] }
        var results = [Match]()
        for turn in channel.turns {
            if Task.isCancelled { return [] }
            for worker in turn.workers {
                let versions = worker.savedAnswers
                for (index, answer) in versions.enumerated() {
                    guard answer.phase == .finished, answer.instruction != nil,
                        case .generation = answer.id, let date = answer.date,
                        date >= day.start, date < day.end
                    else { continue }
                    let sample = ResultSummary(
                        origin: channel, turn: turn, worker: worker, local: true, sample: answer)
                    results.append(Match(sample: sample, version: versions.count - index))
                }
            }
        }
        let counts = Dictionary(grouping: results, by: \.id)
        return results.filter { counts[$0.id]?.count == 1 }.sorted { $0.sample.date > $1.sample.date }
    }
}

/// Two local, explicitly selected sources. The destination, original question,
/// file names and worker identities never enter the comparison attachment.
struct TextComparison {
    enum Origin {
        case watch(DocsWatch)
        case files(ChannelFile, ChannelFile)
    }

    let origin: Origin
    let owner: UUID?
    let channel: UUID
    let first: Passage
    let second: Passage

    static let question =
        "Compare these two texts. What differences matter, what remains uncertain, and what should I check next? Cite A and B. Don’t take any actions."

    static func supports(_ file: Passage) -> Bool {
        file.dayPlan != true && file.timeOnlyPlan != true && file.comparisonAddress == nil
            && file.textComparison != true && file.sharedKind != .link && file.source == nil
            && file.cameraImage == nil && file.text.utf8.count <= Passage.limit
    }

    init?(_ origin: Origin, in home: Channel, owner: UUID?) {
        self.origin = origin
        self.owner = owner
        channel = home.id
        switch origin {
        case .watch(let watch):
            guard let pending = watch.pending, let link = watch.baseline.documentation?.link,
                link == pending.documentation?.link
            else { return nil }
            first = watch.baseline
            second = pending
        case .files(let left, let right):
            guard left.id != right.id else { return nil }
            first = left.file
            second = right.file
        }
        guard Self.supports(first), Self.supports(second), available(in: home, owner: owner)
        else { return nil }
    }

    func available(in home: Channel, owner: UUID?) -> Bool {
        guard home.id == channel, self.owner == owner, home.archived != true else { return false }
        switch origin {
        case .watch(let watch):
            return watch.channel == home.id && watch.owner == owner && home.docsWatch == watch
        case .files(let left, let right):
            return left.id.resolve(in: home)?.passage == first
                && right.id.resolve(in: home)?.passage == second
        }
    }

    var difference: PageComparison.Change? { PageComparison.Change(first.text, second.text) }

    func attachment(full: Bool) throws -> Passage {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        func block(_ label: String, _ file: Passage, _ text: String?) throws -> String {
            var lines = [label]
            if let docs = file.documentation, let link = docs.link {
                lines += [
                    link.absoluteString,
                    docs.scope + " · " + ISO8601DateFormatter().string(from: docs.fetched),
                ]
            } else if file.pdfPages != nil {
                lines.append("Selected PDF text. Layout and images may be missing.")
            } else if file.photoText == true {
                lines.append("Recognized photo text. Check for reading errors.")
            } else if file.sharedKind == .excerpt {
                lines.append("Partial shared article text.")
            }
            if let text { lines.append(String(decoding: try encoder.encode(text), as: UTF8.self)) }
            return lines.joined(separator: "\n")
        }
        let change = difference
        let scope =
            full
            ? "Both saved texts. Original sources may be incomplete."
            : (change == nil
                ? "Saved text matches. Only source details included."
                : "First difference only. Other changes may be omitted.")
        let a = try block("A", first, full ? first.text : change?.before)
        let b = try block("B", second, full ? second.text : change?.after)
        let bytes = Data([scope, a, b].joined(separator: "\n\n").utf8)
        guard bytes.count <= Passage.limit else {
            throw Problem("This comparison exceeds 32 KB. Choose the first difference or shorter texts.")
        }
        var file = try Passage(name: "Text comparison", bytes: bytes)
        file.textComparison = true
        return file
    }
}
