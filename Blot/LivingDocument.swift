import Foundation

// A living document is a brief a channel keeps and updates. Revisions are
// append-only, a check with no change leaves a receipt instead of a version,
// and the person's own edits are never replaced without their choice.

enum DocumentExecutionRoute: String, Codable, Sendable {
    case chatGPTPlanOnOpen
    /// Reserved. No build schedules unattended updates.
    case agentsAPIScheduled
}

struct DocumentRefreshPolicy: Codable, Equatable, Sendable {
    enum Cadence: String, CaseIterable, Identifiable, Sendable {
        case manual, sixHours, daily, weekly
        var id: String { rawValue }

        var interval: TimeInterval? {
            switch self {
            case .manual: nil
            case .sixHours: 6 * 3_600
            case .daily: 86_400
            case .weekly: 7 * 86_400
            }
        }

        var label: String {
            switch self {
            case .manual: "Only when I ask"
            case .sixHours: "When I open Blot, every 6 hours"
            case .daily: "When I open Blot, daily"
            case .weekly: "When I open Blot, weekly"
            }
        }
    }

    var route = DocumentExecutionRoute.chatGPTPlanOnOpen
    /// Refresh when the channel is opened and the last check is at least this old. Nil means only on request.
    var onOpenAfter: TimeInterval? = Cadence.daily.interval
    var scheduledDescription: String?
    var nextScheduled: Date?
    var isPaused = false

    var cadence: Cadence {
        get { Cadence.allCases.first { $0.interval == onOpenAfter } ?? .manual }
        set { onOpenAfter = newValue.interval }
    }

    /// The disclosure beside every document. It never names a route that is not built.
    var disclosure: String {
        if isPaused { return "Updates paused · Using ChatGPT plan" }
        return (onOpenAfter == nil ? "Updates when you ask" : "Updates when you open Blot")
            + " · Using ChatGPT plan"
    }
}

struct DocumentStatusSnapshot: Equatable, Sendable {
    var phase: InkStatus.Phase
    var hasEvidence: Bool
    var needsChoice = false
    var failed = false
    var fact: String
    var lastConfirmed: Date?

    var status: InkStatus {
        InkStatus.resolve(phase: phase, hasEvidence: hasEvidence, needsChoice: needsChoice, failed: failed)
    }

    var line: String { status.label + " · " + fact }
}

struct DocumentCitation: Codable, Hashable, Sendable {
    var label: String
    var url: URL
    var retrieved: Date?

    /// Only web links open from a document. Anything else in retrieved text stays plain text.
    init?(label: String, url: URL, retrieved: Date? = nil) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let host = url.host, !host.isEmpty
        else { return nil }
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = String((name.isEmpty ? host : name).prefix(120))
        self.url = url
        self.retrieved = retrieved
    }
}

struct DocumentSection: Codable, Equatable, Identifiable, Sendable {
    var heading: String
    var body: String
    var citations: [DocumentCitation] = []
    /// The person wrote or changed this text. An update may not replace it unasked.
    var editedByPerson: Bool?

    var id: String { key }
    var key: String { Self.key(heading) }
    var title: String { heading.isEmpty ? "Overview" : heading }
    var mine: Bool { editedByPerson == true }

    static func key(_ heading: String) -> String {
        heading.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func sameText(as other: DocumentSection) -> Bool {
        key == other.key && Self.normalized(body) == Self.normalized(other.body)
    }
}

struct DocumentRevision: Codable, Equatable, Identifiable, Sendable {
    enum Author: String, Codable, Sendable {
        case agent, person, restored
    }

    let version: Int
    let date: Date
    let author: Author
    let route: DocumentExecutionRoute?
    let sections: [DocumentSection]
    /// Sources for the whole revision, from the answer's evidence.
    let sources: [DocumentCitation]
    /// The answer this revision was made from, when there is one.
    let turn: UUID?
    let worker: UUID?
    var id: Int { version }

    var summary: String {
        switch author {
        case .agent: "Updated by Blot"
        case .person: "Edited by you"
        case .restored: "Restored by you"
        }
    }
}

struct CheckReceipt: Codable, Equatable, Identifiable, Sendable {
    enum Outcome: String, Codable, Sendable {
        case noChanges, held, failed, stopped
    }

    var id = UUID()
    let date: Date
    let outcome: Outcome
    let fact: String
}

/// Part of an update that would have replaced the person's own text. It waits for their choice.
struct HeldChange: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Blot's new text for a section the person edited.
        case replace
        /// Blot's text for a section the person removed.
        case restore
    }

    var id = UUID()
    let kind: Kind
    let section: DocumentSection
    let date: Date
}

struct DocumentRefresh: Codable, Equatable, Sendable {
    let turn: UUID
    let worker: UUID
    let started: Date
    let base: Int
    let manual: Bool
}

struct DocumentDiff: Equatable, Sendable {
    enum Kind: String, Sendable {
        case added = "Added"
        case changed = "Changed"
        case removed = "Removed"
    }

    struct Line: Equatable, Identifiable, Sendable {
        let kind: Kind
        let text: String
        let earlier: String?
        let position: Int
        var id: Int { position }

        var spoken: String {
            if let earlier { return kind.rawValue + ": " + earlier + " is now " + text }
            return kind.rawValue + ": " + text
        }
    }

    struct Section: Equatable, Identifiable, Sendable {
        let kind: Kind
        let title: String
        let key: String
        let lines: [Line]
        let citations: [DocumentCitation]
        var id: String { key }
    }

    let from: Int?
    let to: Int
    let sections: [Section]

    var isEmpty: Bool { sections.isEmpty }

    var summary: String {
        guard !sections.isEmpty else { return "No changes" }
        return sections.count == 1 ? "1 section changed" : "\(sections.count) sections changed"
    }

    static func between(_ old: DocumentRevision?, _ new: DocumentRevision) -> DocumentDiff {
        DocumentDiff(
            from: old?.version, to: new.version, sections: sections(old?.sections ?? [], new.sections))
    }

    static func sections(_ old: [DocumentSection], _ new: [DocumentSection]) -> [Section] {
        var result = [Section]()
        let before = Dictionary(old.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Set(new.map(\.key))
        for section in new {
            guard let earlier = before[section.key] else {
                result.append(
                    Section(
                        kind: .added, title: section.title, key: section.key,
                        lines: lines(of: section.body).enumerated().map {
                            Line(kind: .added, text: $1, earlier: nil, position: $0)
                        },
                        citations: section.citations))
                continue
            }
            let changes = lines(earlier.body, section.body)
            if !changes.isEmpty {
                result.append(
                    Section(
                        kind: .changed, title: section.title, key: section.key, lines: changes,
                        citations: section.citations.filter { !earlier.citations.contains($0) }))
            }
        }
        for section in old where !after.contains(section.key) {
            result.append(
                Section(
                    kind: .removed, title: section.title, key: section.key,
                    lines: lines(of: section.body).enumerated().map {
                        Line(kind: .removed, text: $1, earlier: nil, position: $0)
                    },
                    citations: []))
        }
        return result
    }

    static func lines(of body: String) -> [String] {
        DocumentSection.normalized(body).split(separator: "\n").map { plain(String($0)) }
            .filter { !$0.isEmpty }
    }

    /// Readable text for one line, without list or emphasis marks.
    static func plain(_ line: String) -> String {
        var text = Substring(line)
        text = text.drop { $0 == " " || $0 == "\t" }
        // A list mark is followed by a space. A leading sign on a number is part of the text.
        if let first = text.first, "-*•+".contains(first), text.dropFirst().first == " " {
            text = text.dropFirst()
        }
        return text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }

    /// A line's subject: the text before its first colon or dash, or its first two words.
    private static func subject(_ line: String) -> String {
        if let mark = line.firstIndex(where: { $0 == ":" || $0 == "—" || $0 == "–" }),
            line.distance(from: line.startIndex, to: mark) >= 2
        {
            return line[..<mark].lowercased()
        }
        return line.split(separator: " ").prefix(2).joined(separator: " ").lowercased()
    }

    static func lines(_ old: String, _ new: String) -> [Line] {
        let before = lines(of: old)
        let after = lines(of: new)
        var gone = before.filter { !after.contains($0) }
        var result = [Line]()
        for line in after where !before.contains(line) {
            if let match = gone.firstIndex(where: { subject($0) == subject(line) }) {
                result.append(Line(kind: .changed, text: line, earlier: gone[match], position: result.count))
                gone.remove(at: match)
            } else {
                result.append(Line(kind: .added, text: line, earlier: nil, position: result.count))
            }
        }
        for line in gone {
            result.append(Line(kind: .removed, text: line, earlier: nil, position: result.count))
        }
        return result
    }
}

struct LivingDocument: Codable, Equatable, Identifiable, Sendable {
    static let maximumPerChannel = 12
    static let maximumBytes = 24_000
    static let maximumRevisions = 200
    static let maximumReceipts = 60
    static let noChangeReply = "NO CHANGE"

    var id = UUID()
    private(set) var title: String
    let created: Date
    /// The answer this document was kept from.
    let originTurn: UUID?
    let originWorker: UUID?
    private(set) var revisions: [DocumentRevision]
    private(set) var receipts: [CheckReceipt] = []
    private(set) var held: [HeldChange] = []
    /// Headings the person removed. An update may not bring them back unasked.
    private(set) var removedByPerson: [String] = []
    var policy = DocumentRefreshPolicy()
    private(set) var refresh: DocumentRefresh?
    private(set) var lastChecked: Date?
    private(set) var lastAttempt: Date?
    private(set) var failure: CheckReceipt?
    private(set) var viewedVersion: Int?

    var latest: DocumentRevision { revisions[revisions.count - 1] }
    var version: Int { latest.version }
    var sections: [DocumentSection] { latest.sections }
    var updated: Date { latest.date }
    var unread: Bool { latest.author == .agent && version > (viewedVersion ?? 0) }
    var newest: [DocumentRevision] { revisions.reversed() }

    // MARK: Creating

    /// Keep an answer updated. Nil when the answer has no text to keep.
    init?(
        answer: String, evidence: [Evidence] = [], prompt: String, turn: UUID? = nil, worker: UUID? = nil,
        now: Date
    ) {
        let parsed = Self.parse(answer, now: now)
        guard !parsed.sections.isEmpty, answer.utf8.count <= Self.maximumBytes else { return nil }
        title = Self.cleanTitle(parsed.title ?? prompt) ?? "Living document"
        created = now
        originTurn = turn
        originWorker = worker
        revisions = [
            DocumentRevision(
                version: 1, date: now, author: .agent, route: nil, sections: parsed.sections,
                sources: Self.sources(evidence, now: now), turn: turn, worker: worker)
        ]
        viewedVersion = 1
        lastChecked = now
    }

    static func cleanTitle(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let name = DocumentDiff.plain(line).trimmingCharacters(in: CharacterSet(charactersIn: "#:.?! "))
        return name.isEmpty ? nil : String(name.prefix(60))
    }

    static func sources(_ evidence: [Evidence], now: Date) -> [DocumentCitation] {
        var seen = Set<URL>()
        return evidence.compactMap { DocumentCitation(label: $0.title, url: $0.url, retrieved: now) }
            .filter { seen.insert($0.url).inserted }
    }

    // MARK: Reading an answer

    /// Split an answer at its headings. Text before the first heading is the overview.
    static func parse(_ text: String, now: Date) -> (title: String?, sections: [DocumentSection]) {
        var title: String?
        var sections = [DocumentSection]()
        var heading = ""
        var body = [String]()
        var fenced = false
        var boldLine: String?
        func close() {
            var text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            body = []
            // A bold line with nothing under it is a sentence, not a heading.
            if text.isEmpty, let line = boldLine {
                let previous = sections.popLast()
                heading = previous?.heading ?? ""
                text = [previous?.body ?? "", line].filter { !$0.isEmpty }.joined(separator: "\n\n")
            }
            guard !text.isEmpty || !heading.isEmpty else { return }
            sections.append(
                DocumentSection(heading: heading, body: text, citations: citations(in: text, now: now)))
        }
        for line in text.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle() }
            if !fenced, let found = Self.heading(line) {
                if found.level == 1, title == nil, sections.isEmpty, body.allSatisfy(\.isBlank) {
                    title = found.text
                    body = []
                    continue
                }
                close()
                heading = found.text
                boldLine = found.bold ? line.trimmingCharacters(in: .whitespaces) : nil
            } else {
                body.append(line)
            }
        }
        close()
        return (title, unique(sections))
    }

    private static func heading(_ line: String) -> (level: Int, text: String, bold: Bool)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let marks = trimmed.prefix { $0 == "#" }.count
        if (1...6).contains(marks), trimmed.dropFirst(marks).first == " " {
            let text = DocumentDiff.plain(String(trimmed.dropFirst(marks)))
                .trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            return text.isEmpty ? nil : (marks, String(text.prefix(80)), false)
        }
        if trimmed.count > 4, trimmed.count <= 84, trimmed.hasPrefix("**"), trimmed.hasSuffix("**"),
            !trimmed.dropFirst(2).dropLast(2).contains("*")
        {
            let text = trimmed.dropFirst(2).dropLast(2).trimmingCharacters(
                in: CharacterSet(charactersIn: ": "))
            return text.isEmpty ? nil : (2, text, true)
        }
        return nil
    }

    /// Two sections never share a heading, so each keeps its own history.
    static func unique(_ sections: [DocumentSection]) -> [DocumentSection] {
        var seen = Set<String>()
        return sections.map { value in
            var section = value
            var count = 1
            while !seen.insert(section.key).inserted {
                count += 1
                section.heading = (value.heading.isEmpty ? "Overview" : value.heading) + " (\(count))"
            }
            return section
        }
    }

    /// Web links written in a section. The text is untrusted, so only http and https links are kept.
    static func citations(in text: String, now: Date) -> [DocumentCitation] {
        var found = [DocumentCitation]()
        var seen = Set<URL>()
        // A Markdown link's destination ends at its parenthesis. A bare link may run into prose.
        func add(_ label: String, _ address: Substring, bare: Bool) {
            let trimmed =
                bare
                ? address.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'*`")) : String(address)
            guard trimmed.utf8.count <= 2_000, let url = URL(string: trimmed),
                let citation = DocumentCitation(label: label, url: url, retrieved: now),
                seen.insert(url).inserted, found.count < 20
            else { return }
            found.append(citation)
        }
        var rest = Substring(text)
        while let first = [rest.range(of: "http://"), rest.range(of: "https://")].compactMap({ $0 })
            .min(by: { $0.lowerBound < $1.lowerBound })
        {
            let tail = rest[first.lowerBound...]
            let address = tail.prefix { !$0.isWhitespace && !"<>()[]".contains($0) }
            var label = ""
            let before = rest[..<first.lowerBound]
            let bare = !before.hasSuffix("](")
            if !bare, let open = before.dropLast(2).lastIndex(of: "[") {
                let name = before.dropLast(2)[before.index(after: open)...]
                if !name.contains(where: \.isNewline) { label = String(name) }
            }
            add(label, address, bare: bare)
            rest = tail.dropFirst(max(address.count, 1))
        }
        return found
    }

    // MARK: Updates from Blot

    enum Outcome: Equatable, Sendable {
        case revised(Int)
        case noChanges
        case held(Int)
        case failed
    }

    struct Merge: Equatable, Sendable {
        var sections: [DocumentSection]
        var held: [HeldChange]
    }

    /// Combine Blot's update with the current text. Sections the person edited or removed stay as
    /// they are, and Blot's version of each waits in `held`.
    static func merge(
        current: [DocumentSection], proposed: [DocumentSection], removedByPerson: [String], now: Date
    ) -> Merge {
        var held = [HeldChange]()
        var result = [DocumentSection]()
        let existing = Dictionary(current.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let offered = Set(proposed.map(\.key))
        for section in proposed {
            if var mine = existing[section.key] {
                if mine.sameText(as: section) {
                    if !section.citations.isEmpty { mine.citations = section.citations }
                    result.append(mine)
                } else if mine.mine {
                    result.append(mine)
                    held.append(HeldChange(kind: .replace, section: section, date: now))
                } else {
                    result.append(section)
                }
            } else if removedByPerson.contains(section.key) {
                held.append(HeldChange(kind: .restore, section: section, date: now))
            } else {
                result.append(section)
            }
        }
        // The person's sections that the update left out stay, after the section they followed.
        for (index, section) in current.enumerated() where section.mine && !offered.contains(section.key) {
            let earlier = current[..<index].reversed().lazy.compactMap { previous in
                result.firstIndex { $0.key == previous.key }
            }.first
            result.insert(section, at: earlier.map { $0 + 1 } ?? 0)
        }
        return Merge(sections: result, held: held)
    }

    /// Record Blot's reply to an update request.
    @discardableResult
    mutating func propose(
        _ text: String, evidence: [Evidence] = [], turn: UUID? = nil, worker: UUID? = nil, now: Date
    ) -> Outcome {
        refresh = nil
        lastAttempt = now
        let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let bare = reply.trimmingCharacters(in: CharacterSet(charactersIn: ".!*`\"' ")).uppercased()
        if bare == Self.noChangeReply || bare == "NO CHANGES" {
            return settle(.noChanges, fact: "No changes", now: now)
        }
        let parsed = Self.parse(reply, now: now)
        let empty = parsed.sections.allSatisfy { $0.body.isEmpty }
        guard !empty, reply.utf8.count <= Self.maximumBytes else {
            return settle(
                .failed, fact: empty ? "The update was empty" : "The update was too long to keep",
                now: now)
        }
        let merge = Self.merge(
            current: sections, proposed: parsed.sections, removedByPerson: removedByPerson, now: now)
        held = merge.held
        let same =
            merge.sections.count == sections.count
            && zip(merge.sections, sections).allSatisfy { $0.sameText(as: $1) && $0.heading == $1.heading }
        if same {
            if merge.held.isEmpty { return settle(.noChanges, fact: "No changes", now: now) }
            return settle(.held, fact: Self.heldFact(merge.held.count), now: now)
        }
        append(
            author: .agent, sections: merge.sections, sources: Self.sources(evidence, now: now), turn: turn,
            worker: worker, now: now)
        lastChecked = now
        failure = nil
        if !merge.held.isEmpty {
            note(CheckReceipt(date: now, outcome: .held, fact: Self.heldFact(merge.held.count)))
        }
        return .revised(version)
    }

    static func heldFact(_ count: Int) -> String {
        count == 1
            ? "1 update is waiting because you edited that section" : "\(count) updates are waiting for you"
    }

    private mutating func settle(_ outcome: CheckReceipt.Outcome, fact: String, now: Date) -> Outcome {
        let receipt = CheckReceipt(date: now, outcome: outcome, fact: fact)
        note(receipt)
        switch outcome {
        case .noChanges:
            lastChecked = now
            failure = nil
            return .noChanges
        case .held:
            lastChecked = now
            failure = nil
            return .held(held.count)
        case .failed, .stopped:
            // A failed check confirms nothing, so `lastChecked` stays where it was.
            failure = receipt
            return .failed
        }
    }

    private mutating func note(_ receipt: CheckReceipt) {
        receipts.append(receipt)
        if receipts.count > Self.maximumReceipts {
            receipts.removeFirst(receipts.count - Self.maximumReceipts)
        }
    }

    private mutating func append(
        author: DocumentRevision.Author, sections: [DocumentSection], sources: [DocumentCitation]? = nil,
        turn: UUID? = nil, worker: UUID? = nil, now: Date
    ) {
        revisions.append(
            DocumentRevision(
                version: version + 1, date: now, author: author,
                route: author == .agent ? policy.route : nil, sections: sections,
                sources: sources.flatMap { $0.isEmpty ? nil : $0 } ?? latest.sources, turn: turn,
                worker: worker))
        // History is bounded. The first version and the newest ones are kept.
        if revisions.count > Self.maximumRevisions {
            revisions.removeSubrange(1...(revisions.count - Self.maximumRevisions))
        }
        if author != .agent { viewedVersion = version }
    }

    mutating func begin(_ refresh: DocumentRefresh) {
        self.refresh = refresh
        lastAttempt = refresh.started
    }

    /// The update did not finish. Nothing in the document changes and it is never shown as checked.
    mutating func fail(_ fact: String, stopped: Bool = false, now: Date) {
        refresh = nil
        lastAttempt = now
        _ = settle(stopped ? .stopped : .failed, fact: fact, now: now)
    }

    // MARK: The person's edits

    mutating func rename(_ text: String) {
        if let name = Self.cleanTitle(text) { title = name }
    }

    /// Save the person's text for one section as a new version. Nil heading adds a section.
    @discardableResult
    mutating func edit(_ key: String?, heading: String, body: String, now: Date) -> Bool {
        let name = String(DocumentDiff.plain(heading).prefix(80))
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= Self.maximumBytes, !(text.isEmpty && name.isEmpty) else { return false }
        var next = sections
        let section = DocumentSection(
            heading: name, body: text, citations: Self.citations(in: text, now: now), editedByPerson: true)
        if let key {
            guard let index = next.firstIndex(where: { $0.key == key }) else { return false }
            guard section.key == key || !next.contains(where: { $0.key == section.key }) else { return false }
            if next[index].sameText(as: section) && next[index].heading == section.heading { return true }
            if section.key != key, !removedByPerson.contains(key) { removedByPerson.append(key) }
            next[index] = section
            held.removeAll { $0.section.key == key }
        } else {
            guard !next.contains(where: { $0.key == section.key }) else { return false }
            next.append(section)
        }
        removedByPerson.removeAll { $0 == section.key }
        append(author: .person, sections: next, now: now)
        return true
    }

    @discardableResult
    mutating func remove(_ key: String, now: Date) -> Bool {
        guard sections.count > 1, sections.contains(where: { $0.key == key }) else { return false }
        if !removedByPerson.contains(key) { removedByPerson.append(key) }
        held.removeAll { $0.section.key == key }
        append(author: .person, sections: sections.filter { $0.key != key }, now: now)
        return true
    }

    /// The person's answer to an update that was held back. Accepting makes a new version.
    @discardableResult
    mutating func resolve(_ id: UUID, accept: Bool, now: Date) -> Bool {
        guard let index = held.firstIndex(where: { $0.id == id }) else { return false }
        let change = held.remove(at: index)
        guard accept else { return true }
        var next = sections
        if let current = next.firstIndex(where: { $0.key == change.section.key }) {
            next[current] = change.section
        } else {
            next.append(change.section)
        }
        removedByPerson.removeAll { $0 == change.section.key }
        append(author: .agent, sections: next, now: now)
        viewedVersion = version
        return true
    }

    /// An earlier version becomes the newest one. Nothing is deleted.
    @discardableResult
    mutating func restore(_ version: Int, now: Date) -> Bool {
        guard version != self.version, let revision = revisions.first(where: { $0.version == version }) else {
            return false
        }
        held = []
        removedByPerson = []
        append(
            author: .restored,
            sections: revision.sections.map { value in
                var section = value
                section.editedByPerson = true
                return section
            }, sources: revision.sources, now: now)
        return true
    }

    mutating func markViewed() { viewedVersion = version }

    // MARK: Reading

    func revision(_ version: Int) -> DocumentRevision? { revisions.first { $0.version == version } }

    /// What changed in one version, compared with the version before it.
    func diff(for version: Int) -> DocumentDiff? {
        guard let index = revisions.firstIndex(where: { $0.version == version }) else { return nil }
        return DocumentDiff.between(index > 0 ? revisions[index - 1] : nil, revisions[index])
    }

    /// What changed since the person last looked.
    var unseenDiff: DocumentDiff? {
        changesSinceViewing(viewedVersion)
    }

    func changesSinceViewing(_ previousVersion: Int?) -> DocumentDiff? {
        guard latest.author == .agent, let previousVersion, previousVersion < version,
            let seen = revision(previousVersion)
        else {
            return nil
        }
        let diff = DocumentDiff.between(seen, latest)
        return diff.isEmpty ? nil : diff
    }

    func isDue(now: Date) -> Bool {
        guard !policy.isPaused, policy.route == .chatGPTPlanOnOpen, let interval = policy.onOpenAfter,
            refresh == nil, held.isEmpty
        else { return false }
        return now.timeIntervalSince(lastTouched) >= interval
    }

    /// The newest of the last change, check and attempt. The routine starts the stalest document.
    var lastTouched: Date { [lastChecked, lastAttempt, updated].compactMap { $0 }.max() ?? created }

    /// One of the five status words and one fact. `phase` is the update request's, while one is open.
    func status(refreshPhase phase: Worker.Phase? = nil, note: String = "", now: Date)
        -> DocumentStatusSnapshot
    {
        let age = "Updated " + InkWetness.ageLabel(now.timeIntervalSince(updated))
        if refresh != nil, let phase {
            switch phase {
            case .running:
                return DocumentStatusSnapshot(
                    phase: .running, hasEvidence: true, fact: "Checking for changes · " + age,
                    lastConfirmed: updated)
            case .blocked:
                return DocumentStatusSnapshot(
                    phase: .blocked, hasEvidence: true,
                    fact: note.isEmpty ? "The update needs you · " + age : note, lastConfirmed: updated)
            case .paused:
                return DocumentStatusSnapshot(
                    phase: .paused, hasEvidence: true, fact: "Update paused · " + age, lastConfirmed: updated)
            default: break
            }
        }
        if !held.isEmpty {
            return DocumentStatusSnapshot(
                phase: .blocked, hasEvidence: true, needsChoice: true, fact: Self.heldFact(held.count),
                lastConfirmed: updated)
        }
        if let failure {
            return DocumentStatusSnapshot(
                phase: .stopped, hasEvidence: true, failed: true,
                fact: failure.fact + " · Showing v\(version), " + age.lowercased(), lastConfirmed: updated)
        }
        var fact = age
        if let lastChecked, lastChecked > updated {
            fact += " · Checked " + InkWetness.ageLabel(now.timeIntervalSince(lastChecked))
        }
        return DocumentStatusSnapshot(phase: .finished, hasEvidence: true, fact: fact, lastConfirmed: updated)
    }

    /// The document as Markdown. Only its own text and links, never the channel or account.
    func markdown(_ revision: DocumentRevision? = nil) -> String {
        let revision = revision ?? latest
        var lines = ["# " + title, ""]
        for section in revision.sections {
            if !section.heading.isEmpty { lines += ["## " + section.heading, ""] }
            lines += [section.body, ""]
        }
        let sources = revision.sources
        if !sources.isEmpty {
            lines +=
                ["## Sources", ""] + sources.map { "- [" + $0.label + "](" + $0.url.absoluteString + ")" } + [
                    ""
                ]
        }
        return lines.joined(separator: "\n")
    }

    /// The request for an update. The document is the person's own channel content.
    var updateRequest: String {
        var text = """
            Update the living document “\(title)” for this channel. Check what has changed since it was \
            last updated and reply with the complete updated document in Markdown, keeping the same \
            “## ” section headings unless a section is no longer needed. Cite a source link for each \
            new fact where you have one. Do not invent changes. If nothing needs to change, reply \
            with exactly: \(Self.noChangeReply)

            Current document (version \(version)):

            """
        for section in sections {
            if !section.heading.isEmpty { text += "\n## " + section.heading + "\n" }
            if section.mine { text += "(The person wrote this section. Keep their wording.)\n" }
            text += section.body + "\n"
        }
        return text
    }
}

extension String {
    fileprivate var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

// MARK: - Channel and workspace

extension Channel {
    var livingDocuments: [LivingDocument] { documents ?? [] }

    func document(_ id: UUID) -> LivingDocument? { documents?.first { $0.id == id } }

    /// The document kept from one answer, for the link beside that answer.
    func document(from worker: UUID) -> LivingDocument? {
        documents?.first { $0.originWorker == worker }
    }

    @discardableResult
    mutating func changeDocument(_ id: UUID, _ change: (inout LivingDocument) -> Void) -> Bool {
        guard let index = documents?.firstIndex(where: { $0.id == id }), var document = documents?[index]
        else { return false }
        change(&document)
        guard document != documents?[index] else { return false }
        documents?[index] = document
        return true
    }

    /// Keep a finished answer updated. Returns the existing document when that answer is already kept.
    mutating func keepUpdated(turn: UUID, worker id: UUID, now: Date) -> LivingDocument? {
        if let existing = document(from: id) { return existing }
        guard livingDocuments.count < LivingDocument.maximumPerChannel,
            let turn = turns.first(where: { $0.id == turn }),
            let worker = turn.workers.first(where: { $0.id == id }), worker.phase == .finished,
            let document = LivingDocument(
                answer: worker.answer, evidence: worker.evidence, prompt: turn.prompt, turn: turn.id,
                worker: worker.id, now: now)
        else { return nil }
        documents = livingDocuments + [document]
        return document
    }

    mutating func removeDocument(_ id: UUID) {
        documents?.removeAll { $0.id == id }
        if documents?.isEmpty == true { documents = nil }
    }

    /// The open update request for a document, if its work is still in this channel.
    func refreshWorker(for document: LivingDocument) -> Worker? {
        guard let refresh = document.refresh else { return nil }
        return liveTurns.first { $0.id == refresh.turn }?.workers.first { $0.id == refresh.worker }
    }

    func documentStatus(_ document: LivingDocument, now: Date) -> DocumentStatusSnapshot {
        let worker = refreshWorker(for: document)
        return document.status(refreshPhase: worker?.phase, note: worker?.note ?? "", now: now)
    }

    /// Close update requests whose work has ended. A finished answer is merged. Anything else is a
    /// failed check that changes nothing. Returns whether a document changed.
    mutating func settleDocuments(now: Date) -> Bool {
        guard !turnsDeferred, let documents, documents.contains(where: { $0.refresh != nil }) else {
            return false
        }
        var changed = false
        for document in documents {
            guard document.refresh != nil else { continue }
            let worker = refreshWorker(for: document)
            switch worker?.phase {
            case .running, .paused, .blocked: continue
            case .finished:
                guard let worker, let turn = document.refresh?.turn else { continue }
                // A continued reply holds only its last part, which is not the whole document.
                if worker.revisions?.last?.continued == true {
                    changed =
                        changeDocument(document.id) {
                            $0.fail("The update was interrupted, so nothing changed", now: now)
                        } || changed
                    continue
                }
                changed =
                    changeDocument(document.id) {
                        $0.propose(
                            worker.answer, evidence: worker.evidence, turn: turn, worker: worker.id, now: now)
                    } || changed
            case .partial:
                changed =
                    changeDocument(document.id) {
                        $0.fail("The update was incomplete, so nothing changed", now: now)
                    } || changed
            case .stopped, .closed, nil:
                changed =
                    changeDocument(document.id) {
                        $0.fail("The update was stopped, so nothing changed", stopped: true, now: now)
                    } || changed
            }
        }
        return changed
    }
}

extension Workspace {
    @discardableResult
    mutating func settleDocuments(now: Date) -> Bool {
        var changed = false
        for index in channels.indices where channels[index].documents != nil {
            changed = channels[index].settleDocuments(now: now) || changed
        }
        return changed
    }
}

// MARK: - Store

extension Store {
    /// Keep a finished answer updated. Only the answer's text and its sources are copied.
    @discardableResult
    func keepUpdated(_ route: WorkerRoute, now: Date = .now) -> UUID? {
        guard route.channel == channel.id else { return nil }
        var next = channel
        guard let document = next.keepUpdated(turn: route.turn, worker: route.worker, now: now) else {
            issue =
                channel.livingDocuments.count >= LivingDocument.maximumPerChannel
                ? "This channel already keeps \(LivingDocument.maximumPerChannel) documents. Remove one first."
                : "Only a finished answer with text can be kept updated."
            return nil
        }
        channel = next
        guard save() else {
            issue = "Couldn’t save the document."
            return nil
        }
        return document.id
    }

    /// Apply one change to a document in the open channel and save it.
    @discardableResult
    func changeDocument(_ id: UUID, _ change: (inout LivingDocument) -> Void) -> Bool {
        var next = channel
        guard next.changeDocument(id, change) else { return false }
        channel = next
        if !save() { issue = "Couldn’t save the document. Your change is kept until Blot closes." }
        return true
    }

    func removeDocument(_ id: UUID) {
        var next = channel
        next.removeDocument(id)
        channel = next
        save()
    }

    /// The person asked for an update now.
    func refreshDocument(_ id: UUID, now: Date = .now) {
        settleDocuments(now: now)
        guard channel.document(id)?.refresh == nil else { return }
        if !startDocumentRefresh(id, manual: true, now: now) {
            issue = "Couldn’t start the update. Check that you’re signed in, then try again."
        }
    }

    /// The on-open routine: at most one due document in the open channel, and only on the ChatGPT plan.
    func refreshDueDocuments(now: Date = .now) {
        settleDocuments(now: now)
        guard !channel.turnsDeferred, channel.archived != true,
            !channel.livingDocuments.contains(where: { $0.refresh != nil }),
            let due = channel.livingDocuments.filter({ $0.isDue(now: now) })
                .min(by: { $0.lastTouched < $1.lastTouched })
        else { return }
        _ = startDocumentRefresh(due.id, manual: false, now: now)
    }

    func settleDocuments(now: Date = .now) {
        if state.settleDocuments(now: now) { save() }
    }
}
