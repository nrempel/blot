import Foundation

// Optional private sync of non-secret workspace history. Everything here is
// portable. The CloudKit transport lives in CloudSync.swift behind SyncBackend.
// Records carry an allowlist of conversation fields. Credentials live in
// Keychain and never enter Workspace, so they cannot enter a record.

/// Orders concurrent edits. Time is milliseconds, advanced past every stamp seen.
struct SyncStamp: Codable, Hashable, Comparable {
    var time: Int64
    var device: UUID

    static func < (a: SyncStamp, b: SyncStamp) -> Bool {
        a.time != b.time ? a.time < b.time : a.device.uuidString < b.device.uuidString
    }
}

struct SyncRecord: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case channel, turn, worker, brief, savedDraft, draft
    }
    /// Raise only for a change older builds must not rewrite. Added optional
    /// fields keep the same number and survive edits by older builds.
    static let schema = 1

    var kind: Kind
    var id: UUID
    var channel: UUID
    var stamp: SyncStamp
    var schema = SyncRecord.schema
    var deleted = false
    /// A JSON object. Empty once deleted, so a deletion removes the content.
    var payload = Data()

    var name: String { Self.name(kind, id) }
    static func name(_ kind: Kind, _ id: UUID) -> String { kind.rawValue + "-" + id.uuidString }
}

struct SyncChange: Equatable {
    var record: SyncRecord
    /// The stamp this device last saw stored. The backend rejects a save over anything else.
    var base: SyncStamp?
}

struct SyncPage {
    var records: [SyncRecord]
    var cursor: Data?
}

enum SyncFailure: Error, Equatable {
    case noAccount
    case notConfigured
    case offline
    case quota
    /// The saved position is no longer valid. Fetch everything again.
    case expiredCursor
    /// The stored copy was deleted after this device last read it.
    case erased
    case other(String)
}

/// The only surface a transport implements. Tests use InMemorySyncBackend.
protocol SyncBackend: Sendable {
    /// An opaque token for the signed-in storage account, or nil when there is none.
    func account() async throws -> String?
    func changes(since cursor: Data?) async throws -> SyncPage
    /// Returns the stored copy of every record that was not saved because its base was stale.
    func save(_ changes: [SyncChange]) async throws -> [SyncRecord]
    /// Removes every synced record from the account.
    func erase() async throws
}

actor InMemorySyncBackend: SyncBackend {
    private var records = [String: (record: SyncRecord, order: Int)]()
    private var order = 0
    private var epoch = 0
    private var user: String?
    private var failure: SyncFailure?
    private(set) var saves = 0

    init(account: String? = "account") { user = account }

    func set(account: String?) { user = account }
    func set(failure: SyncFailure?) { self.failure = failure }
    var stored: [SyncRecord] { records.values.sorted { $0.order < $1.order }.map(\.record) }

    func account() async throws -> String? {
        if let failure { throw failure }
        return user
    }

    func changes(since cursor: Data?) async throws -> SyncPage {
        if let failure { throw failure }
        guard user != nil else { throw SyncFailure.noAccount }
        var after = 0
        if let cursor {
            let parts = String(decoding: cursor, as: UTF8.self).split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, parts[1] <= order else { throw SyncFailure.expiredCursor }
            guard parts[0] == epoch else { throw SyncFailure.erased }
            after = parts[1]
        }
        let changed = records.values.filter { $0.order > after }.sorted { $0.order < $1.order }
        return SyncPage(
            records: changed.map(\.record), cursor: Data((String(epoch) + ":" + String(order)).utf8))
    }

    func save(_ changes: [SyncChange]) async throws -> [SyncRecord] {
        if let failure { throw failure }
        guard user != nil else { throw SyncFailure.noAccount }
        saves += 1
        var rejected = [SyncRecord]()
        for change in changes {
            let name = change.record.name
            if let existing = records[name]?.record, existing.stamp != change.base {
                rejected.append(existing)
                continue
            }
            order += 1
            records[name] = (change.record, order)
        }
        return rejected
    }

    func erase() async throws {
        if let failure { throw failure }
        records.removeAll()
        epoch += 1
    }
}

/// The fields that leave the device. Adding a field here is a privacy decision:
/// update docs/sync.md and the checks that scan records.
enum SyncFields {
    struct ChannelFields: Codable, Equatable {
        var name: String
        var icon: String?
        var pinned: Bool
        var archived: Bool
        var archivedAt: Int64?
        var archivedBy: UUID?
        /// The person's choice to leave earlier messages out of requests.
        var recentMessages: Bool?
    }
    struct DraftFields: Codable, Equatable {
        var text: String
    }
    struct SavedDraftFields: Codable, Equatable {
        var saved: Date
        var text: String
        var position: Int?
    }
    struct TurnFields: Codable, Equatable {
        var date: Date
        var prompt: String
        var suggestedDate: Date?
        var omitFromContext: Bool?
        var workers: [UUID]
    }
    struct Source: Codable, Equatable {
        var id: String
        var title: String
        var url: URL
        var committed: Date?
    }
    struct WorkerFields: Codable, Equatable {
        var turn: UUID
        var title: String
        var role: String?
        var instructions: [String]
        var answer: String
        var previous: [String]
        var phase: String
        var note: String
        var sources: [Source]
        var coverage: String
        var limitedCoverage: Bool?
        var repo: String?
        var updated: Date?
        var model: String?
        /// Keeps a specialist's task out of ordinary conversation context on every device.
        var specialist: Specialist?
    }
    struct BriefFields: Codable, Equatable {
        var kind: String
        var text: String
        var source: UUID?
        var shared: Bool
        var due: Date?
        var done: Bool
        var calendarCopy: Bool?
        var calendarEnd: Date?
        var answerCopy: Bool?
        var copiedBrief: Bool?
        var recurrence: FollowUpRecurrence?
        var position: Int?
    }

    static let keys: [SyncRecord.Kind: Set<String>] = [
        .channel: ["name", "icon", "pinned", "archived", "archivedAt", "archivedBy", "recentMessages"],
        .draft: ["text"],
        .savedDraft: ["saved", "text", "position"],
        .turn: ["date", "prompt", "suggestedDate", "omitFromContext", "workers"],
        .worker: [
            "turn", "title", "role", "instructions", "answer", "previous", "phase", "note", "sources",
            "coverage", "limitedCoverage", "repo", "updated", "model", "specialist",
        ],
        .brief: [
            "kind", "text", "source", "shared", "due", "done", "calendarCopy", "calendarEnd",
            "answerCopy", "copiedBrief", "recurrence", "position",
        ],
    ]

    // Whole milliseconds survive a round trip unchanged, so two devices digest the same bytes.
    static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Int64((date.timeIntervalSince1970 * 1000).rounded()))
        }
        return (try? encoder.encode(value)) ?? Data("{}".utf8)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            Date(timeIntervalSince1970: Double(try decoder.singleValueContainer().decode(Int64.self)) / 1000)
        }
        return try? decoder.decode(type, from: data)
    }

    static func digest(_ data: Data) -> String {
        var a: UInt64 = 0xcbf2_9ce4_8422_2325
        var b: UInt64 = 0x8422_2325_cbf2_9ce4
        for byte in data {
            a = (a ^ UInt64(byte)) &* 0x100_0000_01b3
            b = (b &+ UInt64(byte)) &* 0x9E37_79B9_7F4A_7C15
            b ^= b >> 29
        }
        return String(a, radix: 16) + "-" + String(b, radix: 16) + "-" + String(data.count)
    }

    /// The same two texts always produce the same saved draft on every device.
    static func stableID(_ channel: UUID, _ text: String) -> UUID {
        let hex = digest(Data((channel.uuidString + "\n" + text).utf8)).filter(\.isHexDigit)
        let padded = String((hex + String(repeating: "0", count: 32)).prefix(32))
        var parts = [String]()
        var rest = Substring(padded)
        for length in [8, 4, 4, 4, 12] {
            parts.append(String(rest.prefix(length)))
            rest = rest.dropFirst(length)
        }
        return UUID(uuidString: parts.joined(separator: "-")) ?? channel
    }

    static func unknown(_ payload: Data, kind: SyncRecord.Kind) -> Data? {
        guard var object = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] else {
            return nil
        }
        for key in keys[kind] ?? [] { object[key] = nil }
        guard !object.isEmpty else { return nil }
        return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static func adding(_ extra: Data?, to payload: Data) -> Data {
        guard let extra, var object = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
            let more = (try? JSONSerialization.jsonObject(with: extra)) as? [String: Any]
        else { return payload }
        for (key, value) in more where object[key] == nil { object[key] = value }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? payload
    }
}

struct SyncProjection {
    struct Item {
        var kind: SyncRecord.Kind
        var id: UUID
        var channel: UUID
        var payload: Data
        /// Still changing on this device. Neither upload nor treat as removed.
        var busy = false
    }
    var items = [String: Item]()

    static func fields(_ channel: Channel) -> SyncFields.ChannelFields {
        .init(
            name: channel.name, icon: channel.icon, pinned: channel.pinned,
            archived: channel.archived == true,
            recentMessages: channel.recentMessages)
    }

    static func fields(_ turn: Turn) -> SyncFields.TurnFields {
        .init(
            date: turn.date, prompt: turn.prompt, suggestedDate: turn.suggestedDate,
            omitFromContext: turn.omitFromContext, workers: turn.workers.map(\.id))
    }

    static func fields(_ worker: Worker, turn: UUID) -> SyncFields.WorkerFields {
        .init(
            turn: turn, title: worker.title, role: worker.role, instructions: worker.instructions,
            answer: worker.answer, previous: worker.previous, phase: worker.phase.rawValue,
            note: worker.note,
            sources: worker.evidence.map {
                .init(id: $0.id, title: $0.title, url: $0.url, committed: $0.committed)
            },
            coverage: worker.coverage, limitedCoverage: worker.limitedCoverage, repo: worker.repo,
            updated: worker.updated, model: worker.requestModel, specialist: worker.specialist)
    }

    static func fields(_ item: BriefItem, position: Int) -> SyncFields.BriefFields {
        .init(
            kind: item.kind.rawValue, text: item.text, source: item.source, shared: item.shared,
            due: item.due, done: item.done, calendarCopy: item.calendarCopy,
            calendarEnd: item.calendarEnd, answerCopy: item.answerCopy, copiedBrief: item.copiedBrief,
            recurrence: item.recurrence, position: position)
    }

    static func draft(_ channel: Channel) -> String {
        let text = channel.target == nil ? channel.draft : (channel.parkedDrafts?[channel.id] ?? "")
        return text == channel.localProposalDraft?.text ? "" : text
    }

    init(_ state: Workspace) {
        func add<T: Encodable>(
            _ kind: SyncRecord.Kind, _ id: UUID, _ channel: UUID, _ value: T, busy: Bool = false
        ) {
            items[SyncRecord.name(kind, id)] = Item(
                kind: kind, id: id, channel: channel, payload: SyncFields.encode(value), busy: busy)
        }
        for channel in state.channels {
            add(.channel, channel.id, channel.id, Self.fields(channel))
            add(.draft, channel.id, channel.id, SyncFields.DraftFields(text: Self.draft(channel)))
            for (position, saved) in (channel.savedDrafts ?? []).enumerated() {
                add(
                    .savedDraft, saved.id, channel.id,
                    SyncFields.SavedDraftFields(saved: saved.saved, text: saved.text, position: position))
            }
            for turn in channel.turns where !turn.isComposerProposal {
                // A request leaves with its work, never ahead of it.
                add(
                    .turn, turn.id, channel.id, Self.fields(turn),
                    busy: turn.workers.contains { $0.phase == .running })
                for worker in turn.workers {
                    add(
                        .worker, worker.id, channel.id, Self.fields(worker, turn: turn.id),
                        busy: worker.phase == .running)
                }
            }
            for (position, item) in channel.brief.enumerated() {
                add(.brief, item.id, channel.id, Self.fields(item, position: position))
            }
        }
    }
}

/// What this device knows about each record. Saved beside the workspace, never synced.
struct SyncJournal: Codable {
    struct Entry: Codable, Equatable {
        var kind: SyncRecord.Kind
        var id: UUID
        var channel: UUID
        /// Digest of the local fields this entry describes.
        var digest: String
        var stamp: SyncStamp
        /// The stamp last seen in storage. Nil until the first upload.
        var base: SyncStamp?
        var dirty = false
        var deleted = false
        /// Fields written by a newer build. Sent back unchanged with local edits.
        var extra: Data?
        /// Set when storage holds a format this build must not rewrite.
        var newer: Bool?
        var archived: Bool?
        var archivedAt: Int64?
        var archivedBy: UUID?

        init(kind: SyncRecord.Kind, id: UUID, channel: UUID, digest: String, stamp: SyncStamp) {
            self.kind = kind
            self.id = id
            self.channel = channel
            self.digest = digest
            self.stamp = stamp
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(SyncRecord.Kind.self, forKey: .kind)
            id = try container.decode(UUID.self, forKey: .id)
            channel = try container.decode(UUID.self, forKey: .channel)
            digest = try container.decode(String.self, forKey: .digest)
            stamp = try container.decode(SyncStamp.self, forKey: .stamp)
            base = try container.decodeIfPresent(SyncStamp.self, forKey: .base)
            dirty = try container.decodeIfPresent(Bool.self, forKey: .dirty) ?? false
            deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
            extra = try container.decodeIfPresent(Data.self, forKey: .extra)
            newer = try container.decodeIfPresent(Bool.self, forKey: .newer)
            archived = try container.decodeIfPresent(Bool.self, forKey: .archived)
            archivedAt = try container.decodeIfPresent(Int64.self, forKey: .archivedAt)
            archivedBy = try container.decodeIfPresent(UUID.self, forKey: .archivedBy)
        }
    }

    var device = UUID()
    var clock: Int64 = 0
    var account: String?
    var cursor: Data?
    var entries = [String: Entry]()
    /// Received changes waiting for their turn, channel or for local work to settle.
    var waiting = [String: SyncRecord]()
    /// Set until history that predates sync has been stamped. That history must not
    /// outrank edits other devices made while this one was not syncing.
    var joining: Bool?

    init() {}

    // A journal written by an older build may lack newer keys.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        device = try container.decode(UUID.self, forKey: .device)
        clock = try container.decodeIfPresent(Int64.self, forKey: .clock) ?? 0
        account = try container.decodeIfPresent(String.self, forKey: .account)
        cursor = try container.decodeIfPresent(Data.self, forKey: .cursor)
        entries = try container.decodeIfPresent([String: Entry].self, forKey: .entries) ?? [:]
        waiting = try container.decodeIfPresent([String: SyncRecord].self, forKey: .waiting) ?? [:]
        joining = try container.decodeIfPresent(Bool.self, forKey: .joining)
    }

    var pendingUploads: Int { entries.values.filter { $0.dirty && ($0.newer != true || $0.deleted) }.count }
    var needsUpdate: Bool { entries.values.contains { $0.newer == true } }

    private mutating func tick(_ now: Date) -> SyncStamp {
        clock = max(clock + 1, Int64(now.timeIntervalSince1970 * 1000))
        return SyncStamp(time: clock, device: device)
    }

    private mutating func observe(_ stamp: SyncStamp) { clock = max(clock, stamp.time) }

    /// Stamp local edits and removals. One pass shares one stamp.
    mutating func note(_ state: Workspace, now: Date = Date()) {
        let projection = SyncProjection(state)
        var stamp: SyncStamp?
        func next() -> SyncStamp {
            if let stamp { return stamp }
            let made = joining == true ? SyncStamp(time: 0, device: device) : tick(now)
            stamp = made
            return made
        }
        for (name, item) in projection.items where !item.busy {
            let digest = SyncFields.digest(item.payload)
            var entry =
                entries[name]
                ?? Entry(
                    kind: item.kind, id: item.id, channel: item.channel, digest: "",
                    stamp: SyncStamp(time: 0, device: device))
            // A conversation moved to another channel is an edit even when its text is the same.
            guard entry.digest != digest || entry.channel != item.channel || entry.deleted else { continue }
            // A removal is final. The same identifier never returns.
            guard !entry.deleted else { continue }
            entry.digest = digest
            entry.stamp = next()
            entry.dirty = true
            entry.channel = item.channel
            if item.kind == .channel,
                let fields = SyncFields.decode(SyncFields.ChannelFields.self, from: item.payload),
                entry.archived != fields.archived
            {
                entry.archived = fields.archived
                entry.archivedAt = entry.stamp.time
                entry.archivedBy = device
            }
            entries[name] = entry
        }
        for (name, entry) in entries
        where !entry.deleted && !entry.digest.isEmpty && projection.items[name] == nil {
            var removed = entry
            removed.deleted = true
            removed.dirty = true
            removed.stamp = next()
            removed.extra = nil
            entries[name] = removed
        }
        joining = nil
    }

    func outgoing(_ state: Workspace, limit: Int = 200) -> [SyncChange] {
        let projection = SyncProjection(state)
        var changes = [SyncChange]()
        for (name, entry) in entries.sorted(by: { $0.key < $1.key })
        where entry.dirty && (entry.newer != true || entry.deleted) && changes.count < limit {
            var record = SyncRecord(
                kind: entry.kind, id: entry.id, channel: entry.channel, stamp: entry.stamp)
            if entry.deleted {
                record.deleted = true
            } else {
                guard let item = projection.items[name], !item.busy,
                    SyncFields.digest(item.payload) == entry.digest
                else { continue }
                var payload = item.payload
                if entry.kind == .channel,
                    var fields = SyncFields.decode(SyncFields.ChannelFields.self, from: payload)
                {
                    fields.archivedAt = entry.archivedAt
                    fields.archivedBy = entry.archivedBy
                    payload = SyncFields.encode(fields)
                }
                record.payload = SyncFields.adding(entry.extra, to: payload)
            }
            changes.append(SyncChange(record: record, base: entry.base))
        }
        return changes
    }

    mutating func saved(_ changes: [SyncChange], rejected: [SyncRecord]) {
        let refused = Set(rejected.map(\.name))
        for change in changes where !refused.contains(change.record.name) {
            guard var entry = entries[change.record.name] else { continue }
            entry.base = change.record.stamp
            if entry.stamp == change.record.stamp { entry.dirty = false }
            entries[change.record.name] = entry
        }
    }

    struct Outcome {
        var state: Workspace
        var changed = false
        /// Reminder identifiers whose entries were removed by another device.
        var removedReminders = [UUID]()
        /// Scheduled jobs whose channel another device deleted. OpenAI still runs them.
        var strandedJobs = [UUID]()
        var keptDrafts = 0
        /// The result would not reopen. Nothing was applied.
        var refused = false
    }

    /// Apply received records to a workspace. Call note first so local edits are stamped.
    /// Removal always wins. Otherwise the later stamp wins, and a draft that
    /// loses is kept as a saved draft. Nothing here reads or writes storage.
    mutating func merge(_ incoming: [SyncRecord], into current: Workspace) -> Outcome {
        let first = attempt(incoming, into: current)
        guard first.refused else { return first }
        // Something would leave the workspace unreadable. Apply each channel on
        // its own and set aside only the channel that cannot be applied.
        let all = waiting.values.sorted { $0.name < $1.name }
        waiting = [:]
        var outcome = Outcome(state: current)
        let groups = Dictionary(grouping: all, by: \.channel)
        for channel in groups.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            let group = groups[channel] ?? []
            let result = attempt(group, into: outcome.state)
            if result.refused {
                for record in group {
                    waiting[record.name] = nil
                    var entry =
                        entries[record.name]
                        ?? Entry(
                            kind: record.kind, id: record.id, channel: record.channel, digest: "",
                            stamp: record.stamp)
                    entry.base = record.stamp
                    entry.newer = true
                    entries[record.name] = entry
                }
            } else {
                outcome.state = result.state
                outcome.changed = outcome.changed || result.changed
                outcome.removedReminders += result.removedReminders
                outcome.strandedJobs += result.strandedJobs
                outcome.keptDrafts += result.keptDrafts
            }
        }
        return outcome
    }

    private mutating func attempt(_ incoming: [SyncRecord], into current: Workspace) -> Outcome {
        var outcome = Outcome(state: current)
        var state = current
        let before = (entries, clock, waiting)
        var arriving = waiting
        for record in incoming {
            observe(record.stamp)
            if let held = arriving[record.name], held.stamp > record.stamp, !record.deleted { continue }
            arriving[record.name] = record
        }
        waiting = [:]
        var applied = Set<String>()
        var retainedIcons = Set<String>()

        // An older build may already have advanced past the record carrying this icon.
        for i in state.channels.indices {
            let name = SyncRecord.name(.channel, state.channels[i].id)
            guard let entry = entries[name], !entry.deleted, let extra = entry.extra,
                let fields = (try? JSONSerialization.jsonObject(with: extra)) as? [String: Any],
                let icon = fields["icon"] as? String
            else { continue }
            entries[name]?.extra = SyncFields.unknown(extra, kind: .channel)
            guard state.channels[i].icon == nil else { continue }
            state.channels[i].icon = icon
            applied.insert(name)
            outcome.changed = true
        }

        func index(_ channel: UUID) -> Int? { state.channels.firstIndex { $0.id == channel } }
        func location(_ turn: UUID, in channel: Int) -> Int? {
            state.channels[channel].turns.firstIndex { $0.id == turn }
        }
        func busy(_ channel: Channel) -> Bool {
            channel.runningCount > 0 || channel.snapshotJob != nil
                || channel.repositoryCheck?.active == true
        }
        func gone(_ channel: UUID) -> Bool {
            entries[SyncRecord.name(.channel, channel)]?.deleted == true
                || arriving[SyncRecord.name(.channel, channel)]?.deleted == true
        }

        // Decide which records apply. True means the received copy replaces the local one.
        func accept(_ record: SyncRecord) -> Bool {
            let name = record.name
            // This device already holds exactly this stored version.
            if let known = entries[name], known.base == record.stamp, known.newer != true,
                known.deleted == record.deleted, !known.digest.isEmpty || known.deleted
            {
                return false
            }
            var entry =
                entries[name]
                ?? Entry(
                    kind: record.kind, id: record.id, channel: record.channel, digest: "",
                    stamp: record.stamp)
            defer { entries[name] = entry }
            entry.base = record.stamp
            if record.schema > SyncRecord.schema && !record.deleted {
                entry.newer = true
                if entries[name] == nil { entry.dirty = false }
                return false
            }
            entry.newer = nil
            if entry.deleted {
                entry.dirty = !record.deleted
                return false
            }
            if record.deleted { return true }
            guard entries[name] != nil, entry.dirty else { return true }
            if SyncFields.digest(comparable(record)) == entry.digest {
                entry.dirty = false
                entry.stamp = record.stamp
                entry.extra = SyncFields.unknown(record.payload, kind: record.kind)
                return false
            }
            return record.stamp > entry.stamp
        }

        func comparable(_ record: SyncRecord) -> Data {
            switch record.kind {
            case .channel:
                guard var fields = SyncFields.decode(SyncFields.ChannelFields.self, from: record.payload)
                else { return record.payload }
                fields.archivedAt = nil
                fields.archivedBy = nil
                return SyncFields.encode(fields)
            case .draft:
                return SyncFields.decode(SyncFields.DraftFields.self, from: record.payload).map(
                    SyncFields.encode) ?? record.payload
            case .savedDraft:
                return SyncFields.decode(SyncFields.SavedDraftFields.self, from: record.payload).map(
                    SyncFields.encode) ?? record.payload
            case .turn:
                return SyncFields.decode(SyncFields.TurnFields.self, from: record.payload).map(
                    SyncFields.encode) ?? record.payload
            case .worker:
                return SyncFields.decode(SyncFields.WorkerFields.self, from: record.payload).map(
                    SyncFields.encode) ?? record.payload
            case .brief:
                return SyncFields.decode(SyncFields.BriefFields.self, from: record.payload).map(
                    SyncFields.encode) ?? record.payload
            }
        }

        func hold(_ record: SyncRecord) { waiting[record.name] = record }
        func unreadable(_ record: SyncRecord) {
            // Treat an unknown shape like a newer format. Leave storage untouched.
            entries[record.name]?.newer = true
        }
        func finish(_ record: SyncRecord, archivedAt: Int64? = nil, archivedBy: UUID? = nil) {
            applied.insert(record.name)
            var entry = entries[record.name]!
            entry.dirty = false
            entry.deleted = record.deleted
            entry.stamp = record.stamp
            entry.channel = record.channel
            entry.extra = record.deleted ? nil : SyncFields.unknown(record.payload, kind: record.kind)
            if record.kind == .channel {
                entry.archivedAt = archivedAt
                entry.archivedBy = archivedBy
            }
            entries[record.name] = entry
            outcome.changed = true
        }
        func drop(_ record: SyncRecord) {
            // The channel was removed. Remove the stored copy of this record too.
            var entry =
                entries[record.name]
                ?? Entry(
                    kind: record.kind, id: record.id, channel: record.channel, digest: "",
                    stamp: record.stamp)
            entry.base = record.stamp
            if !record.deleted {
                entry.deleted = true
                entry.dirty = true
                entry.stamp = SyncStamp(time: max(clock, record.stamp.time) + 1, device: device)
                clock = entry.stamp.time
            } else {
                entry.deleted = true
                entry.dirty = false
            }
            entries[record.name] = entry
        }

        let order: [SyncRecord.Kind] = [.channel, .turn, .worker, .brief, .savedDraft, .draft]
        func position(_ record: SyncRecord) -> Int {
            switch record.kind {
            case .brief:
                return SyncFields.decode(SyncFields.BriefFields.self, from: record.payload)?.position
                    ?? Int.max
            case .savedDraft:
                return SyncFields.decode(SyncFields.SavedDraftFields.self, from: record.payload)?.position
                    ?? Int.max
            default: return 0
            }
        }
        // Lists fill in their saved order. Everything else applies oldest first.
        let sorted = arriving.values.map { (record: $0, position: position($0)) }.sorted {
            let a = order.firstIndex(of: $0.record.kind)!
            let b = order.firstIndex(of: $1.record.kind)!
            if a != b { return a < b }
            if $0.position != $1.position { return $0.position < $1.position }
            return $0.record.stamp != $1.record.stamp
                ? $0.record.stamp < $1.record.stamp : $0.record.name < $1.record.name
        }.map(\.record)
        var workers = [UUID: SyncRecord]()
        for record in sorted where record.kind == .worker && !record.deleted { workers[record.id] = record }

        func build(_ fields: SyncFields.WorkerFields, id: UUID, onto existing: Worker?) -> Worker {
            var worker = existing ?? Worker(id: id, title: fields.title, instructions: fields.instructions)
            let changed =
                existing == nil || existing?.instructions != fields.instructions
                || existing?.answer != fields.answer || existing?.phase.rawValue != fields.phase
            worker.title = fields.title
            worker.role = fields.role
            worker.instructions = fields.instructions
            worker.answer = fields.answer
            worker.previous = fields.previous
            worker.coverage = fields.coverage
            worker.limitedCoverage = fields.limitedCoverage
            worker.repo = fields.repo
            worker.updated = fields.updated
            worker.requestModel = fields.model
            worker.specialist = fields.specialist
            let known = Dictionary(worker.evidence.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            worker.evidence = fields.sources.map { source in
                var row = known[source.id] ?? Evidence(id: source.id, title: source.title, url: source.url)
                row.title = source.title
                row.url = source.url
                row.committed = source.committed
                return row
            }
            guard changed else { return worker }
            // Another device ran this. Nothing here may resume or repeat it.
            worker.generation = UUID()
            worker.responseStarted = nil
            worker.deviceRetry = nil
            worker.pendingTool = nil
            worker.retryable = nil
            worker.requestWithheld = nil
            worker.revisions = nil
            worker.answerPositions = nil
            switch Worker.Phase(rawValue: fields.phase) {
            case .finished?, .partial?, .closed?:
                worker.phase = Worker.Phase(rawValue: fields.phase)!
                worker.note = fields.note
            default:
                worker.phase = fields.answer.isEmpty ? .closed : .partial
                worker.note = "Not finished on another device. Continue it there or ask again here."
            }
            return worker
        }

        for record in sorted {
            if record.kind != .channel && gone(record.channel) {
                drop(record)
                continue
            }
            // Removed here. Refresh what storage holds so the removal can replace it.
            if !record.deleted, entries[record.name]?.deleted == true {
                _ = accept(record)
                continue
            }
            if record.kind == .worker, !record.deleted,
                let fields = SyncFields.decode(SyncFields.WorkerFields.self, from: record.payload),
                entries[SyncRecord.name(.turn, fields.turn)]?.deleted == true
            {
                drop(record)
                continue
            }
            // Nothing is decided for a channel while work is running in it.
            if let i = index(record.channel), busy(state.channels[i]),
                record.deleted || record.kind == .turn || record.kind == .worker
            {
                hold(record)
                continue
            }
            if record.kind != .channel && index(record.channel) == nil {
                hold(record)
                continue
            }
            switch record.kind {
            case .channel:
                if record.deleted {
                    guard accept(record) else { continue }
                    if let i = index(record.id) {
                        outcome.removedReminders +=
                            state.channels[i].brief.map(\.reminderID) + state.channels[i].turns.map(\.id)
                        // A job on this iPhone keeps billing, so it outlives its channel.
                        let jobs = (state.channels[i].computerSchedules ?? []).map { job in
                            var job = job
                            job.stranded = job.stranded ?? .pending
                            return job
                        }
                        let runs = (state.channels[i].computerTasks ?? []).filter { task in
                            jobs.contains { $0.id == task.schedule }
                        }
                        defer {
                            if !jobs.isEmpty {
                                state.channels[0].computerSchedules =
                                    (state.channels[0].computerSchedules ?? []) + jobs
                                if !runs.isEmpty {
                                    state.channels[0].computerTasks =
                                        (state.channels[0].computerTasks ?? []) + runs
                                }
                                outcome.strandedJobs += jobs.map(\.id)
                            }
                        }
                        if state.channels.count == 1 {
                            let home = Channel(name: "General")
                            state.channels = [home]
                            state.selected = home.id
                        } else if i == 0 {
                            state.channels.remove(at: 0)
                            if state.selected == record.id { state.open(state.channels[0].id) }
                        } else {
                            state.remove(record.id)
                        }
                    }
                    for (name, entry) in entries
                    where entry.channel == record.id && entry.kind != .channel && !entry.deleted {
                        // Moved to a surviving channel in this same batch. It is not part of the removal.
                        if let moved = arriving[name], !moved.deleted, moved.channel != record.id,
                            !gone(moved.channel)
                        {
                            continue
                        }
                        entries[name]?.deleted = true
                        entries[name]?.dirty = entry.base != nil
                    }
                    finish(record)
                    continue
                }
                guard let fields = SyncFields.decode(SyncFields.ChannelFields.self, from: record.payload),
                    !fields.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                // Edited on both sides. Leaving earlier messages out of requests is never undone by the merge.
                let contested = entries[record.name]?.dirty == true
                guard accept(record) else {
                    if contested, fields.recentMessages == false, let i = index(record.id) {
                        state.channels[i].recentMessages = false
                        outcome.changed = true
                    }
                    continue
                }
                if let i = index(record.id) {
                    let optedOut = contested && state.channels[i].recentMessages == false
                    state.channels[i].name = fields.name
                    if let icon = fields.icon {
                        state.channels[i].icon = icon
                    } else if state.channels[i].icon != nil {
                        retainedIcons.insert(record.name)
                    }
                    state.channels[i].pinned = fields.pinned
                    state.channels[i].archived = fields.archived ? true : nil
                    state.channels[i].recentMessages = optedOut ? false : fields.recentMessages
                } else {
                    var channel = Channel(
                        id: record.id, name: fields.name, icon: fields.icon, pinned: fields.pinned)
                    channel.archived = fields.archived ? true : nil
                    channel.recentMessages = fields.recentMessages
                    state.channels.append(channel)
                }
                entries[record.name]?.archived = fields.archived
                finish(record, archivedAt: fields.archivedAt, archivedBy: fields.archivedBy)
            case .turn:
                guard let c = index(record.channel) else { continue }
                if record.deleted {
                    // A device that missed a move still holds the conversation in its old channel.
                    let holder =
                        location(record.id, in: c) != nil
                        ? c : state.channels.indices.first { location(record.id, in: $0) != nil }
                    if let holder, holder != c, busy(state.channels[holder]) {
                        hold(record)
                        continue
                    }
                    guard accept(record) else { continue }
                    if let holder {
                        outcome.removedReminders.append(record.id)
                        state.channels[holder].removeRequest(record.id)
                    }
                    finish(record)
                    continue
                }
                guard let fields = SyncFields.decode(SyncFields.TurnFields.self, from: record.payload),
                    !fields.workers.isEmpty, Set(fields.workers).count == fields.workers.count
                else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                var existing = location(record.id, in: c).map { state.channels[c].turns[$0] }
                // The conversation was moved here from another channel.
                var origin: Int?
                if existing == nil {
                    origin = state.channels.indices.first { $0 != c && location(record.id, in: $0) != nil }
                    existing = origin.flatMap { from in
                        location(record.id, in: from).map { state.channels[from].turns[$0] }
                    }
                    // Wait while the old channel is working or holds an unsent reply to this conversation.
                    if let origin, let moving = existing,
                        busy(state.channels[origin])
                            || moving.workers.contains(where: {
                                $0.id == state.channels[origin].target
                                    || state.channels[origin].parkedDrafts?[$0.id] != nil
                            })
                    {
                        hold(record)
                        continue
                    }
                }
                let local = Dictionary(
                    (existing?.workers ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                var ready = true
                for id in fields.workers where local[id] == nil {
                    guard let source = workers[id], source.channel == record.channel,
                        let detail = SyncFields.decode(SyncFields.WorkerFields.self, from: source.payload),
                        detail.turn == record.id, !detail.instructions.isEmpty,
                        source.schema <= SyncRecord.schema
                    else {
                        ready = false
                        break
                    }
                }
                guard ready else {
                    hold(record)
                    continue
                }
                guard accept(record) else { continue }
                var turn =
                    existing ?? Turn(id: record.id, date: fields.date, prompt: fields.prompt, workers: [])
                turn.date = fields.date
                turn.prompt = fields.prompt
                turn.suggestedDate = fields.suggestedDate
                turn.omitFromContext = fields.omitFromContext
                turn.workers = fields.workers.compactMap { id in
                    if let present = local[id] { return present }
                    guard let source = workers[id],
                        let detail = SyncFields.decode(SyncFields.WorkerFields.self, from: source.payload)
                    else { return nil }
                    _ = accept(source)
                    let made = build(detail, id: id, onto: nil)
                    finish(source)
                    workers[id] = nil
                    return made
                }
                if let origin { state.channels[origin].turns.removeAll { $0.id == record.id } }
                if let at = location(record.id, in: c) {
                    state.channels[c].turns[at] = turn
                } else {
                    let at = state.channels[c].turns.firstIndex { $0.date > turn.date }
                    state.channels[c].turns.insert(turn, at: at ?? state.channels[c].turns.count)
                    if state.selected != state.channels[c].id { state.channels[c].unread = true }
                }
                finish(record)
            case .worker:
                guard !applied.contains(record.name), let c = index(record.channel) else { continue }
                if record.deleted {
                    guard state.channels[c].target != record.id else {
                        hold(record)
                        continue
                    }
                    guard accept(record) else { continue }
                    for t in state.channels[c].turns.indices {
                        guard state.channels[c].turns[t].workers.count > 1 else { continue }
                        state.channels[c].turns[t].workers.removeAll { $0.id == record.id }
                    }
                    finish(record)
                    continue
                }
                guard let fields = SyncFields.decode(SyncFields.WorkerFields.self, from: record.payload),
                    !fields.instructions.isEmpty
                else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                guard let t = location(fields.turn, in: c),
                    let w = state.channels[c].turns[t].workers.firstIndex(where: { $0.id == record.id })
                else {
                    hold(record)
                    continue
                }
                guard accept(record) else { continue }
                state.channels[c].turns[t].workers[w] = build(
                    fields, id: record.id, onto: state.channels[c].turns[t].workers[w])
                finish(record)
            case .brief:
                guard let c = index(record.channel) else { continue }
                var items = state.channels[c].brief
                let at = items.firstIndex { $0.id == record.id }
                if record.deleted {
                    guard accept(record) else { continue }
                    if let at {
                        outcome.removedReminders.append(items[at].reminderID)
                        items.remove(at: at)
                        state.channels[c].savedItems = items.isEmpty ? nil : items
                    }
                    finish(record)
                    continue
                }
                guard let fields = SyncFields.decode(SyncFields.BriefFields.self, from: record.payload),
                    let kind = BriefItem.Kind(rawValue: fields.kind)
                else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                var item = at.map { items[$0] } ?? BriefItem(id: record.id, kind: kind, text: fields.text)
                let before = at.map { items[$0] }
                item.kind = kind
                item.text = fields.text
                item.source = fields.source
                item.shared = fields.shared
                item.due = fields.due
                item.done = fields.done
                item.calendarCopy = fields.calendarCopy
                item.calendarEnd = fields.calendarEnd
                item.answerCopy = fields.answerCopy
                item.copiedBrief = fields.copiedBrief
                item.recurrence = fields.recurrence
                if item.recurrence == nil { item.alertOnRepeat = nil }
                if before?.due != item.due { item.calendarReceipt = nil }
                item.inheritReminder(from: before)
                guard item.valid else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                guard accept(record) else { continue }
                if let before, before.reminderID != item.reminderID || (item.done && !before.done) {
                    outcome.removedReminders.append(before.reminderID)
                }
                if let at { items.remove(at: at) }
                items.insert(item, at: min(max(fields.position ?? at ?? items.count, 0), items.count))
                state.channels[c].savedItems = items
                finish(record)
            case .savedDraft:
                guard let c = index(record.channel) else { continue }
                var drafts = state.channels[c].savedDrafts ?? []
                let at = drafts.firstIndex { $0.id == record.id }
                if record.deleted {
                    guard accept(record) else { continue }
                    if let at { drafts.remove(at: at) }
                    state.channels[c].savedDrafts = drafts.isEmpty ? nil : drafts
                    finish(record)
                    continue
                }
                guard let fields = SyncFields.decode(SyncFields.SavedDraftFields.self, from: record.payload),
                    !fields.text.isEmpty
                else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                guard accept(record) else { continue }
                let made = SavedDraft(
                    id: record.id, saved: fields.saved, text: fields.text,
                    followUps: at.flatMap { drafts[$0].text == fields.text ? drafts[$0].followUps : nil })
                if let at { drafts.remove(at: at) }
                drafts.insert(made, at: min(max(fields.position ?? at ?? drafts.count, 0), drafts.count))
                state.channels[c].savedDrafts = drafts
                finish(record)
            case .draft:
                guard let c = index(record.channel) else { continue }
                if record.deleted {
                    _ = accept(record)
                    continue
                }
                guard let fields = SyncFields.decode(SyncFields.DraftFields.self, from: record.payload) else {
                    _ = accept(record)
                    unreadable(record)
                    continue
                }
                // Defer remote changes while the composer is addressed to a task or holds a local proposal.
                guard state.channels[c].target == nil,
                    state.channels[c].draft != state.channels[c].localProposalDraft?.text
                else {
                    hold(record)
                    continue
                }
                let mine = state.channels[c].draft
                let contested = entries[record.name]?.dirty == true && mine != fields.text
                let takes = accept(record)
                let losing = takes ? mine : fields.text
                if contested, !losing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let id = SyncFields.stableID(record.channel, losing)
                    var drafts = state.channels[c].savedDrafts ?? []
                    let removed = entries[SyncRecord.name(.savedDraft, id)]?.deleted == true
                    if !removed, !drafts.contains(where: { $0.id == id || $0.text == losing }) {
                        drafts.append(SavedDraft(id: id, text: losing))
                        state.channels[c].savedDrafts = drafts
                        outcome.keptDrafts += 1
                        outcome.changed = true
                    }
                }
                guard takes else { continue }
                state.channels[c].draft = fields.text
                finish(record)
            }
        }

        settle(&state)
        var probe = state
        guard (try? probe.restore()) != nil else {
            // Never publish a workspace the app could not reopen. Keep everything for a later build.
            (entries, clock, waiting) = before
            for record in arriving.values { waiting[record.name] = record }
            var refused = Outcome(state: current)
            refused.refused = true
            return refused
        }
        // Record what was synced. An icon retained over an older payload still needs to upload.
        let projection = SyncProjection(state)
        for name in applied {
            guard let item = projection.items[name], entries[name]?.deleted == false else { continue }
            if retainedIcons.contains(name),
                var fields = SyncFields.decode(SyncFields.ChannelFields.self, from: item.payload)
            {
                fields.icon = nil
                entries[name]?.digest = SyncFields.digest(SyncFields.encode(fields))
                continue
            }
            entries[name]?.digest = SyncFields.digest(item.payload)
        }
        outcome.state = state
        return outcome
    }

    /// Rules that need the whole workspace. Every device reaches the same result.
    private func settle(_ state: inout Workspace) {
        for c in state.channels.indices {
            let turns = Set(state.channels[c].turns.map(\.id))
            var items = state.channels[c].brief
            var shared = 0
            var touched = false
            for i in items.indices {
                if let source = items[i].source, !turns.contains(source) {
                    items[i].source = nil
                    touched = true
                }
                if items[i].shared {
                    shared += 1
                    if shared > 12 {
                        items[i].shared = false
                        touched = true
                    }
                }
            }
            if touched { state.channels[c].savedItems = items }
            // Activity after the archive means the person kept working elsewhere.
            if state.channels[c].archived == true {
                let id = state.channels[c].id
                let entry = entries[SyncRecord.name(.channel, id)]
                let archived = entry?.archivedAt ?? Int64.max
                let later = entries.values.contains {
                    $0.channel == id && !$0.deleted && $0.kind == .turn && $0.stamp.time > archived
                        && $0.stamp.device != entry?.archivedBy
                }
                if later { state.channels[c].archived = nil }
            }
        }
        // Two devices can each create a channel with the same name.
        var seen = [String: Int]()
        for id in state.channels.map(\.id).sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let c = state.channels.firstIndex(where: { $0.id == id }) else { continue }
            let key = state.channels[c].name.lowercased()
            let count = (seen[key] ?? 0) + 1
            seen[key] = count
            guard count > 1 else { continue }
            var number = count
            while !state.availableName(state.channels[c].name + " " + String(number)) { number += 1 }
            state.channels[c].name += " " + String(number)
        }
    }
}

/// What the person is told before turning sync on. The settings screen and
/// docs/sync.md both use these lines.
enum SyncDisclosure {
    static let synced = [
        "Channel names, icons, pins, archive state and whether a channel uses earlier messages",
        "Messages: your requests, answers, task notes and source links",
        "The unsent draft in each channel and saved drafts",
        "Channel briefs, including decisions and follow-ups",
    ]
    static let local = [
        "ChatGPT sign-in and every connection credential",
        "Attached files, pages and browser snapshots",
        "Device tool results, permissions, checks and reminders",
        "Work that is still running on this iPhone",
    ]
    static let rules = [
        "Off by default. Turning it off keeps everything on this iPhone.",
        "Deleting a channel, message or brief entry deletes it on your other devices.",
        "If a draft changed on two devices, the newer one stays in the composer and the other is kept in saved drafts.",
        "Changes made offline upload the next time Blot is open and online.",
    ]
    static let protection =
        "Stored in your private iCloud database under your Apple Account, in encrypted record fields. Blot has no server and cannot read it. This is not a promise of end-to-end encryption. That depends on your iCloud settings."
}

/// Owns the journal for one local workspace and runs one pass at a time.
@MainActor final class SyncSession {
    enum Status: Equatable {
        case off
        case ready(Date?)
        case syncing
        /// Sync stays on. Changes wait on this device.
        case waiting(String)
        /// Sync turned itself off. Local history is unchanged.
        case stopped(String)
    }

    let file: URL
    let backend: any SyncBackend
    private(set) var journal: SyncJournal?
    private(set) var status = Status.off { didSet { if status != oldValue { changed() } } }
    var changed: () -> Void = {}
    private var running = false
    private var closing = false

    var enabled: Bool { journal != nil }
    var pendingUploads: Int { journal?.pendingUploads ?? 0 }
    var needsUpdate: Bool { journal?.needsUpdate ?? false }

    init(file: URL, backend: any SyncBackend) {
        self.file = file
        self.backend = backend
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode(SyncJournal.self, from: data) {
            journal = saved
            status = .ready(nil)
        } else {
            // Never guess. Without its journal this device cannot tell edits from removals.
            try? FileManager.default.removeItem(at: file)
            status = .stopped(
                "Sync settings on this iPhone couldn’t be read, so sync turned off. History on this iPhone is unchanged. Turn sync on again to merge it."
            )
        }
    }

    static func message(_ error: Error) -> String {
        switch error as? SyncFailure {
        case .noAccount?: return "Sign in to iCloud in Settings to sync. Your history stays on this iPhone."
        case .notConfigured?: return "This build of Blot has no iCloud container. See docs/sync.md."
        case .offline?: return "Offline. Changes stay on this iPhone and upload later."
        case .quota?: return "iCloud storage is full. Changes stay on this iPhone."
        default: return "iCloud is unavailable right now. Changes stay on this iPhone."
        }
    }

    /// Turn sync on for this workspace. Nothing uploads until the first pass.
    func enable() async throws {
        guard journal == nil else { return }
        guard let account = try await backend.account() else { throw SyncFailure.noAccount }
        var fresh = SyncJournal()
        fresh.joining = true
        fresh.account = SyncFields.digest(Data(account.utf8))
        try persist(fresh)
        journal = fresh
        status = .ready(nil)
    }

    /// Turn sync off. Local history is never touched. Optionally delete the stored copy first.
    func disable(eraseStored: Bool = false) async throws {
        // Let a pass in flight finish first, so a late upload cannot put the copy back.
        closing = true
        defer { closing = false }
        while running {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        if eraseStored { try await backend.erase() }
        stop(.off)
    }

    private func stop(_ next: Status) {
        journal = nil
        try? FileManager.default.removeItem(at: file)
        status = next
    }

    private func persist(_ journal: SyncJournal) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(journal).write(to: file, options: [.atomic, .completeFileProtection])
    }

    /// One full exchange. `read` returns nil while the workspace cannot accept changes.
    /// `apply` must store the merged workspace and report whether it did.
    func sync(
        read: () -> Workspace?, apply: (SyncJournal.Outcome) -> Bool, now: () -> Date = { Date() }
    ) async {
        guard journal != nil else { return }
        guard !running, !closing else { return }
        running = true
        defer { running = false }
        status = .syncing
        // Stamp local edits before any network call, so offline edits keep their real order.
        if var stamped = journal, let state = read() {
            stamped.note(state, now: now())
            try? persist(stamped)
            journal = stamped
        }
        do {
            guard let account = try await backend.account() else { throw SyncFailure.noAccount }
            guard var working = journal else { return }
            guard working.account == SyncFields.digest(Data(account.utf8)) else {
                stop(
                    .stopped(
                        "The iCloud account changed, so sync turned off. History on this iPhone is unchanged. Turn sync on again to merge it with this account."
                    ))
                return
            }
            var rounds = 0
            while true {
                rounds += 1
                let page: SyncPage
                do {
                    page = try await backend.changes(since: working.cursor)
                } catch SyncFailure.expiredCursor {
                    working.cursor = nil
                    page = try await backend.changes(since: nil)
                }
                guard journal != nil else { return }
                guard let state = read() else {
                    status = .waiting("Waiting for this workspace to be ready.")
                    return
                }
                working.note(state, now: now())
                let saved = working
                let outcome = working.merge(page.records, into: state)
                if outcome.changed {
                    guard apply(outcome) else {
                        working = saved
                        try? persist(working)
                        journal = working
                        status = .waiting("Couldn’t save synced changes on this iPhone. Check storage.")
                        return
                    }
                }
                working.cursor = page.cursor
                let current = outcome.changed ? (read() ?? outcome.state) : state
                working.note(current, now: now())
                let changes = working.outgoing(current)
                try persist(working)
                journal = working
                if changes.isEmpty {
                    if outcome.refused {
                        status = .waiting(
                            "A change from another device couldn’t be applied here. Update Blot on this iPhone."
                        )
                        return
                    }
                    if page.records.isEmpty || rounds > 1 { break }
                    continue
                }
                guard !closing else { return }
                let rejected = try await backend.save(changes)
                guard journal != nil else { return }
                working.saved(changes, rejected: rejected)
                try persist(working)
                journal = working
                if rounds >= 50 { break }
            }
            status = .ready(now())
        } catch SyncFailure.erased {
            stop(
                .stopped(
                    "The iCloud copy was deleted, so sync turned off. History on this iPhone is unchanged. Turn sync on again to upload it."
                ))
        } catch {
            if journal != nil { status = .waiting(Self.message(error)) }
        }
    }
}

extension SyncSession {
    /// True when this workspace holds edits that have not been uploaded. Touches nothing.
    func hasLocalChanges(_ state: Workspace) -> Bool {
        guard var copy = journal else { return false }
        copy.note(state)
        return copy.pendingUploads > 0
    }
}
