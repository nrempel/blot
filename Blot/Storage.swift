import Foundation

/// Immutable history pages are published together by replacing one small index.
/// A single writer orders autosaves before explicit checkpoints, including on scene exit.
///
/// A quiet channel in a large workspace can stay on disk as deferred history. Its `turns`
/// load on first read, and a save keeps the committed pages of any channel that is still
/// deferred. Nothing here treats a channel with no turns in memory as an empty channel.
final class Archive: @unchecked Sendable {
    /// `backups` are copies of files as they were before recovery replaced anything.
    struct RecoveryReport: Equatable, Sendable {
        let backups: [URL]
        let droppedPages: Int
        let recoveredChannels: Int
        let salvagedLegacy: Bool
    }

    struct LoadResult: Sendable {
        let workspace: Workspace
        let recovery: RecoveryReport?
    }

    struct ChannelSummary: Codable, Equatable, Sendable {
        let turnCount: Int
        let preview: String
        let hasActiveOrAttention: Bool
    }

    private struct Index: Codable {
        let format: Int
        var workspace: Workspace
        var pages: [[UUID]]
        var summaries: [UUID: ChannelSummary]?
    }

    private struct Page: Codable {
        let channel: UUID
        let offset: Int
        let turns: [Turn]
    }

    private struct Gathered {
        var turns: [Turn] = []
        var ids: [UUID] = []
        var pages: [UUID: Page] = [:]
        var damaged: [UUID] = []
        var dropped = 0
        var unreadable = false
    }

    typealias Writer = @Sendable (Data, URL, Data.WritingOptions) throws -> Void
    typealias Reader = @Sendable (URL) throws -> Data

    let file: URL
    let backupFile: URL
    private let directory: URL
    private let queue = DispatchQueue(label: "Blot.storage", qos: .userInitiated)
    private static let current = DispatchSpecificKey<ObjectIdentifier>()
    private let pageSize = 32
    private let writeData: Writer
    private let readData: Reader
    // Only touched on queue. `committed` names the pages of every channel in the last index
    // that was read or written. `committedTurns` and `cache` hold the ones already in memory.
    private var committed: [UUID: [UUID]] = [:]
    private var committedTurns: [UUID: [Turn]] = [:]
    private var summaries: [UUID: ChannelSummary] = [:]
    private var cache: [UUID: Page] = [:]
    // Channels that lost a page. Their remaining pages are renumbered by the next save.
    private var ragged = Set<UUID>()
    /// Turns a partly read channel has handed to a save. Leaving one out later removes it.
    private var witnessed: [UUID: Set<UUID>] = [:]
    private var pendingRecovery: RecoveryReport?
    private var readFailed = false
    private var loads = 0

    init(
        file: URL,
        writeData: @escaping Writer = { data, destination, options in
            try data.write(to: destination, options: options)
        },
        readData: @escaping Reader = { try Data(contentsOf: $0) }
    ) {
        self.file = file
        backupFile = file.appendingPathExtension("backup")
        directory = file.appendingPathExtension("pages")
        self.writeData = writeData
        self.readData = readData
        queue.setSpecific(key: Self.current, value: ObjectIdentifier(self))
    }

    /// History reads can start inside a load or save that already holds the queue.
    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: Self.current) == ObjectIdentifier(self) { return try body() }
        return try queue.sync(execute: body)
    }

    /// How many channels had their deferred history read from disk.
    var deferredLoads: Int { sync { loads } }

    /// Damage found or a failed read while loading deferred history, reported once.
    func drainNotices() -> (recovery: RecoveryReport?, unreadable: Bool) {
        sync {
            defer {
                pendingRecovery = nil
                readFailed = false
            }
            return (pendingRecovery, readFailed)
        }
    }

    func load(allowNew: Bool = true) throws -> Workspace {
        try sync { try loadStrict(allowNew: allowNew) }
    }

    /// Loads the workspace, recovering from truncated or invalid JSON when intact channels
    /// or pages survive. Every file that recovery replaces is first copied to a `.corrupt`
    /// file beside the index. A file that cannot be read right now is not damage: the load
    /// fails and nothing changes. When `lazyThreshold` is set and the index names more pages
    /// than that, quiet channels keep their history deferred.
    func loadRecovering(allowNew: Bool = true, lazyThreshold: Int? = nil) throws -> LoadResult {
        try sync { try loadWithRecovery(allowNew: allowNew, lazyThreshold: lazyThreshold) }
    }

    func save(_ state: Workspace) throws {
        try sync { try write(state) }
    }

    func enqueue(_ state: Workspace, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            do {
                try self.write(state)
                completion(true)
            } catch { completion(false) }
        }
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private static func missing(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            return error.code == CocoaError.fileReadNoSuchFile.rawValue
                || error.code == CocoaError.fileNoSuchFile.rawValue
        }
        return error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)
    }

    /// A newer version wrote this. Refuse before recovery can replace anything.
    private static func refuseNewer(_ data: Data) throws {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let format = raw["format"] as? Int, format > 2 { throw CocoaError(.fileReadCorruptFile) }
        let workspace = raw["workspace"] as? [String: Any] ?? raw
        if let version = workspace["version"] as? Int, version > 1 {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    private func pageIDs() throws -> [UUID] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: directory.path)
                .filter { $0.hasSuffix(".json") }.compactMap { UUID(uuidString: String($0.dropLast(5))) }
        } catch let error where Self.missing(error) {
            return []
        }
    }

    private func reset() {
        committed = [:]
        committedTurns = [:]
        summaries = [:]
        cache = [:]
        ragged = []
        witnessed = [:]
    }

    private func deferred(_ channel: UUID) -> History.Deferred {
        History.Deferred(owner: self) { self.turns(for: channel) }
    }

    /// The committed history of a channel. After an incomplete read, `History` remembers
    /// which turns it was given, so a later save merges with the pages on disk.
    private func turns(for channel: UUID) -> (turns: [Turn], complete: Bool) {
        sync {
            if let known = committedTurns[channel] { return (known, true) }
            guard let ids = committed[channel] else { return ([], true) }
            loads += 1
            let found = gather(ids, channel: channel, from: decode(ids))
            var copies: [URL] = []
            var failed = found.unreadable
            if !failed {
                do {
                    for id in found.damaged {
                        if let copy = try preserve(url(id)) { copies.append(copy) }
                    }
                } catch { failed = true }
            }
            guard !failed else {
                readFailed = true
                return (found.turns, false)
            }
            committedTurns[channel] = found.turns
            for (id, page) in found.pages { cache[id] = page }
            if found.dropped > 0 {
                committed[channel] = found.ids
                summaries[channel] = nil
                ragged.insert(channel)
                let earlier = pendingRecovery
                pendingRecovery = RecoveryReport(
                    backups: (earlier?.backups ?? []) + copies,
                    droppedPages: (earlier?.droppedPages ?? 0) + found.dropped,
                    recoveredChannels: (earlier?.recoveredChannels ?? 0) + 1, salvagedLegacy: false)
            }
            return (found.turns, true)
        }
    }

    private func decode(_ ids: [UUID]) -> [UUID: Result<Page, Error>] {
        Dictionary(decodePagesParallel(ids), uniquingKeysWith: { first, _ in first })
    }

    /// Sorts the pages of one channel into intact, damaged, missing and unreadable.
    /// Only a page that decodes as something else is damage. Any other failed read of an
    /// existing file may succeed later, for example once the device is unlocked.
    private func gather(_ ids: [UUID], channel: UUID, from decoded: [UUID: Result<Page, Error>]) -> Gathered {
        var found = Gathered()
        for id in ids {
            guard found.pages[id] == nil else {
                found.dropped += 1
                continue
            }
            switch decoded[id] {
            case .success(let page)? where page.channel == channel && !page.turns.isEmpty:
                found.turns += page.turns
                found.pages[id] = page
                found.ids.append(id)
            case .success?:
                found.damaged.append(id)
                found.dropped += 1
            case .failure(let error)?:
                if error is DecodingError {
                    found.damaged.append(id)
                    found.dropped += 1
                } else if Self.missing(error) {
                    found.dropped += 1
                } else {
                    found.unreadable = true
                }
            case nil:
                found.dropped += 1
            }
        }
        return found
    }

    private func loadStrict(allowNew: Bool) throws -> Workspace {
        // fileExists can also return false for inaccessible protected files.
        // Only initialize a blank workspace after a confirmed missing index
        // and no surviving history pages.
        let data: Data
        do {
            data = try readData(file)
        } catch let error where Self.missing(error) {
            guard allowNew else { throw CocoaError(.fileReadNoSuchFile) }
            guard try pageIDs().isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            reset()
            return Workspace()
        }
        guard Untrusted.withinDepth(data) else { throw CocoaError(.fileReadCorruptFile) }
        let decoder = JSONDecoder()
        var state: Workspace
        var loaded: [UUID: Page] = [:]
        var references: [UUID: [UUID]] = [:]
        var turnsCache: [UUID: [Turn]] = [:]
        var loadedSummaries: [UUID: ChannelSummary] = [:]
        if let index = try? decoder.decode(Index.self, from: data) {
            state = index.workspace
            guard index.format == 2, index.pages.count == state.channels.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let allPageIDs = index.pages.flatMap { $0 }
            guard Set(allPageIDs).count == allPageIDs.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let decoded = decode(allPageIDs)
            for i in state.channels.indices {
                let channel = state.channels[i].id
                guard state.channels[i].turns.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                state.channels[i].cachedPreview = nil
                var turns: [Turn] = []
                references[channel] = index.pages[i]
                for id in index.pages[i] {
                    guard case .success(let page) = decoded[id],
                        page.channel == channel, page.offset == turns.count,
                        !page.turns.isEmpty, loaded[id] == nil
                    else { throw CocoaError(.fileReadCorruptFile) }
                    turns += page.turns
                    loaded[id] = page
                }
                state.channels[i].turns = turns
                turnsCache[channel] = turns
            }
            loadedSummaries = index.summaries ?? [:]
        } else {
            // The first successful checkpoint migrates the original single-file layout.
            state = try decodeLegacyWorkspace(from: data)
        }
        try state.restore()
        reset()
        committed = references
        committedTurns = turnsCache
        summaries = loadedSummaries
        cache = loaded
        removeOrphans()
        return state
    }

    private func loadWithRecovery(allowNew: Bool, lazyThreshold: Int?) throws -> LoadResult {
        let data: Data
        do {
            data = try readData(file)
        } catch let error where Self.missing(error) {
            guard allowNew else { throw CocoaError(.fileReadNoSuchFile) }
            var hasBackup = true
            do { _ = try readData(backupFile) } catch let error where Self.missing(error) {
                hasBackup = false
            }
            if try pageIDs().isEmpty && !hasBackup {
                reset()
                return LoadResult(workspace: Workspace(), recovery: nil)
            }
            // Index disappeared while backup or pages survive: attempt recovery.
            return try recoverIndex(damaged: nil, lazyThreshold: lazyThreshold)
        }

        guard Untrusted.withinDepth(data) else {
            // Bytes that are not text are damage, such as a cut inside a character. Recover
            // without decoding them. Text nested too deeply is refused and nothing is written.
            guard String(data: data, encoding: .utf8) == nil || data.contains(0) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return try recoverIndex(damaged: data, lazyThreshold: lazyThreshold)
        }
        try Self.refuseNewer(data)
        if let index = try? JSONDecoder().decode(Index.self, from: data) {
            guard index.format == 2, index.pages.count == index.workspace.channels.count else {
                return try recoverIndex(damaged: data, lazyThreshold: lazyThreshold)
            }
            return try loadIndex(index, from: file, lazyThreshold: lazyThreshold, copies: [], repair: false)
        }

        if var legacy = try? decodeLegacyWorkspace(from: data) {
            try legacy.restore()
            reset()
            removeOrphans()
            return LoadResult(workspace: legacy, recovery: nil)
        }

        return try recoverIndex(damaged: data, lazyThreshold: lazyThreshold)
    }

    /// `source` is the file `index` was read from. `copies` are copies already made of files
    /// this load will replace. `repair` asks for the index to be written again.
    private func loadIndex(
        _ index: Index, from source: URL, lazyThreshold: Int?, copies: [URL], repair: Bool
    ) throws -> LoadResult {
        var state = index.workspace
        let totalPages = index.pages.reduce(0) { $0 + $1.count }
        let useLazy = lazyThreshold.map { totalPages > $0 } ?? false
        // Defer only history that a summary proves quiet. An index written before summaries
        // existed, and any channel with work, a reply or a follow-up in progress, loads now.
        var quiet: [Int: ChannelSummary] = [:]
        var eagerPageIDs: [UUID] = []
        for i in state.channels.indices {
            let channel = state.channels[i]
            if useLazy, let summary = index.summaries?[channel.id], !summary.hasActiveOrAttention,
                !index.pages[i].isEmpty, channel.id != state.selected, !channel.unread,
                channel.updates?.isEmpty != false, channel.target == nil,
                channel.parkedDrafts?.isEmpty != false, channel.repositoryCheck == nil,
                channel.snapshotJob == nil, channel.brief.isEmpty
            {
                quiet[i] = summary
            } else {
                eagerPageIDs.append(contentsOf: index.pages[i])
            }
        }
        let decoded = decode(eagerPageIDs)

        var loaded: [UUID: Page] = [:]
        var references: [UUID: [UUID]] = [:]
        var turnsCache: [UUID: [Turn]] = [:]
        var listed: [UUID: [UUID]] = [:]
        var damaged: [UUID] = []
        var dropped = 0
        var gaps = Set<UUID>()
        for i in state.channels.indices {
            let channel = state.channels[i].id
            state.channels[i].turns = []
            state.channels[i].cachedPreview = nil
            listed[channel, default: []] += index.pages[i]
            if let summary = quiet[i] {
                references[channel] = index.pages[i]
                state.channels[i].deferTurns(deferred(channel), preview: summary.preview)
                continue
            }
            let found = gather(index.pages[i], channel: channel, from: decoded)
            guard !found.unreadable else { throw CocoaError(.fileReadNoPermission) }
            state.channels[i].turns = found.turns
            references[channel] = found.ids
            turnsCache[channel] = found.turns
            loaded.merge(found.pages) { first, _ in first }
            damaged += found.damaged
            dropped += found.dropped
            if found.dropped > 0 { gaps.insert(channel) }
        }

        guard dropped > 0 || repair || !copies.isEmpty else {
            try state.restore()
            reset()
            committed = references
            committedTurns = turnsCache
            summaries = index.summaries ?? [:]
            cache = loaded
            removeOrphans()
            return LoadResult(workspace: state, recovery: nil)
        }

        // Copy everything this repair is about to replace before anything is written.
        var backups = copies
        for id in damaged {
            if let copy = try preserve(url(id)) { backups.append(copy) }
        }
        let repaired = sanitizeRecovered(&state)
        if dropped > 0 || !repaired.isEmpty {
            // The index being replaced still names every page, damaged or not.
            if let copy = try preserve(source) { backups.append(copy) }
        }
        for channel in repaired {
            for id in listed[channel] ?? [] {
                if let copy = try preserve(url(id)) { backups.append(copy) }
            }
        }
        try state.restore()
        reset()
        committed = references
        committedTurns = turnsCache
        summaries = index.summaries ?? [:]
        cache = loaded
        ragged = gaps
        // Orphans stay until a clean launch. A failed write is retried by the next save.
        try? write(state)
        return LoadResult(
            workspace: state,
            recovery: RecoveryReport(
                backups: backups, droppedPages: dropped,
                recoveredChannels: state.channels.count, salvagedLegacy: false))
    }

    private func recoverIndex(damaged: Data?, lazyThreshold: Int?) throws -> LoadResult {
        // 1. Try the last index written beside the primary one.
        var backupData: Data?
        do { backupData = try readData(backupFile) } catch let error where Self.missing(error) {}
        if let backupData, Untrusted.withinDepth(backupData) {
            try Self.refuseNewer(backupData)
            if let index = try? JSONDecoder().decode(Index.self, from: backupData),
                index.format == 2, index.pages.count == index.workspace.channels.count
            {
                var copies: [URL] = []
                if damaged != nil, let copy = try preserve(file) { copies.append(copy) }
                return try loadIndex(
                    index, from: backupFile, lazyThreshold: lazyThreshold, copies: copies, repair: true)
            }
        }

        // 2. Try rebuilding channels from surviving page files on disk.
        var byChannel: [UUID: [(id: UUID, page: Page)]] = [:]
        var damagedPages: [UUID] = []
        var dropped = 0
        for (id, result) in decodePagesParallel(try pageIDs()) {
            switch result {
            case .success(let page) where !page.turns.isEmpty:
                byChannel[page.channel, default: []].append((id, page))
            case .success:
                damagedPages.append(id)
                dropped += 1
            case .failure(let error):
                if error is DecodingError {
                    damagedPages.append(id)
                    dropped += 1
                } else if Self.missing(error) {
                    dropped += 1
                } else {
                    throw error
                }
            }
        }
        if !byChannel.isEmpty {
            var backups: [URL] = []
            if damaged != nil, let copy = try preserve(file) { backups.append(copy) }
            if backupData != nil, let copy = try preserve(backupFile) { backups.append(copy) }
            for id in damagedPages {
                if let copy = try preserve(url(id)) { backups.append(copy) }
            }
            var channels: [Channel] = []
            var loaded: [UUID: Page] = [:]
            var references: [UUID: [UUID]] = [:]
            var turnsCache: [UUID: [Turn]] = [:]
            for (position, channelID) in byChannel.keys.sorted(by: { $0.uuidString < $1.uuidString })
                .enumerated()
            {
                // A stale page can share an offset with its replacement. Both are kept in
                // order, and a repeated turn keeps the first copy seen.
                let entries = byChannel[channelID]!.sorted {
                    $0.page.offset == $1.page.offset
                        ? $0.id.uuidString < $1.id.uuidString : $0.page.offset < $1.page.offset
                }
                var channel = Channel(
                    id: channelID, name: position == 0 ? "General" : "Recovered \(position)")
                var turns: [Turn] = []
                for entry in entries {
                    turns += entry.page.turns
                    loaded[entry.id] = entry.page
                }
                channel.turns = turns
                channels.append(channel)
                references[channelID] = entries.map(\.id)
                turnsCache[channelID] = turns
            }
            var state = Workspace(channels[0])
            state.channels = channels
            state.selected = channels[0].id
            _ = sanitizeRecovered(&state)
            try state.restore()
            reset()
            committed = references
            committedTurns = turnsCache
            cache = loaded
            ragged = Set(references.keys)
            try? write(state)
            return LoadResult(
                workspace: state,
                recovery: RecoveryReport(
                    backups: backups, droppedPages: dropped,
                    recoveredChannels: state.channels.count, salvagedLegacy: true))
        }

        // 3. Try salvaging complete Channel JSON objects from a truncated single-file archive.
        if let damaged {
            let salvaged = salvageChannels(from: damaged)
            if !salvaged.isEmpty {
                var backups: [URL] = []
                if let copy = try preserve(file) { backups.append(copy) }
                if backupData != nil, let copy = try preserve(backupFile) { backups.append(copy) }
                var state = Workspace(salvaged[0])
                state.channels = salvaged
                state.selected = salvaged[0].id
                _ = sanitizeRecovered(&state)
                try state.restore()
                reset()
                try? write(state)
                return LoadResult(
                    workspace: state,
                    recovery: RecoveryReport(
                        backups: backups, droppedPages: 0,
                        recoveredChannels: state.channels.count, salvagedLegacy: true))
            }
        }

        throw CocoaError(.fileReadCorruptFile)
    }

    /// Normalizes older single-file v0/v1 JSON archives where newer non-optional fields
    /// may have been omitted, while rejecting unsupported future schema versions.
    private func decodeLegacyWorkspace(from data: Data) throws -> Workspace {
        let decoder = JSONDecoder()
        if let direct = try? decoder.decode(Workspace.self, from: data) {
            return direct
        }
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let format = object["format"] as? Int, format != 1 {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let wrapped = object["workspace"] as? [String: Any] {
            object = wrapped
        }
        if let version = object["version"] as? Int {
            guard version <= 1 else { throw CocoaError(.fileReadCorruptFile) }
            object["version"] = 1
        } else {
            object["version"] = 1
        }
        guard var rawChannels = object["channels"] as? [[String: Any]], !rawChannels.isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for i in rawChannels.indices {
            if rawChannels[i]["id"] == nil { rawChannels[i]["id"] = UUID().uuidString }
            if rawChannels[i]["name"] == nil { rawChannels[i]["name"] = i == 0 ? "General" : "Channel \(i)" }
            if rawChannels[i]["pinned"] == nil { rawChannels[i]["pinned"] = false }
            if rawChannels[i]["unread"] == nil { rawChannels[i]["unread"] = false }
            if rawChannels[i]["visited"] == nil { rawChannels[i]["visited"] = 0.0 }
            if rawChannels[i]["draft"] == nil { rawChannels[i]["draft"] = "" }
            if rawChannels[i]["preference"] == nil { rawChannels[i]["preference"] = "" }
            if var rawTurns = rawChannels[i]["turns"] as? [[String: Any]] {
                for t in rawTurns.indices {
                    if rawTurns[t]["date"] == nil { rawTurns[t]["date"] = 0.0 }
                    if var rawWorkers = rawTurns[t]["workers"] as? [[String: Any]] {
                        for w in rawWorkers.indices {
                            if rawWorkers[w]["generation"] == nil {
                                rawWorkers[w]["generation"] = UUID().uuidString
                            }
                            if rawWorkers[w]["phase"] == nil {
                                rawWorkers[w]["phase"] = Worker.Phase.finished.rawValue
                            }
                            if rawWorkers[w]["note"] == nil { rawWorkers[w]["note"] = "" }
                            if rawWorkers[w]["answer"] == nil { rawWorkers[w]["answer"] = "" }
                            if rawWorkers[w]["previous"] == nil { rawWorkers[w]["previous"] = [] }
                            if rawWorkers[w]["evidence"] == nil { rawWorkers[w]["evidence"] = [] }
                            if rawWorkers[w]["coverage"] == nil { rawWorkers[w]["coverage"] = "" }
                        }
                        rawTurns[t]["workers"] = rawWorkers
                    }
                }
                rawChannels[i]["turns"] = rawTurns
            } else {
                rawChannels[i]["turns"] = []
            }
        }
        object["channels"] = rawChannels
        if object["selected"] == nil, let firstID = rawChannels[0]["id"] {
            object["selected"] = firstID
        }
        let normalized = try JSONSerialization.data(withJSONObject: object)
        return try decoder.decode(Workspace.self, from: normalized)
    }

    /// Extracts complete JSON objects inside a truncated `"channels":[{...},{...` array.
    private func salvageChannels(from data: Data) -> [Channel] {
        // A cut can land inside a character. Every complete channel before it is still text.
        let text = String(decoding: data, as: UTF8.self)
        guard let keyRange = text.range(of: "\"channels\"") else { return [] }
        let afterKey = text[keyRange.upperBound...]
        guard let arrayStart = afterKey.firstIndex(of: "[") else { return [] }
        let decoder = JSONDecoder()
        var salvaged: [Channel] = []
        var cursor = text.index(after: arrayStart)
        while cursor < text.endIndex {
            let ch = text[cursor]
            if ch == "]" { break }
            if ch != "{" {
                cursor = text.index(after: cursor)
                continue
            }
            let objStart = cursor
            var depth = 0
            var inString = false
            var escaped = false
            var objEnd: String.Index?
            while cursor < text.endIndex {
                let c = text[cursor]
                if inString {
                    if escaped {
                        escaped = false
                    } else if c == "\\" {
                        escaped = true
                    } else if c == "\"" {
                        inString = false
                    }
                } else {
                    if c == "\"" {
                        inString = true
                    } else if c == "{" {
                        depth += 1
                    } else if c == "}" {
                        depth -= 1
                        if depth == 0 {
                            objEnd = cursor
                            cursor = text.index(after: cursor)
                            break
                        }
                    }
                }
                cursor = text.index(after: cursor)
            }
            guard let end = objEnd else { break }
            let slice = String(text[objStart...end])
            if let sliceData = slice.data(using: .utf8), Untrusted.withinDepth(sliceData),
                let channel = try? decoder.decode(Channel.self, from: sliceData)
            {
                salvaged.append(channel)
            }
        }
        return salvaged
    }

    /// Removes only what `restore()` would reject, so one damaged page never costs an
    /// intact turn elsewhere. Returns the channels whose history changed.
    private func sanitizeRecovered(_ state: inout Workspace) -> Set<UUID> {
        if state.channels.isEmpty {
            let home = Channel(name: "General")
            state.channels = [home]
            state.selected = home.id
            return []
        }
        var repaired = Set<UUID>()
        var seenChannels = Set<UUID>()
        var seenTurns = Set<UUID>()
        var seenWorkers = Set<UUID>()
        state.channels = state.channels.filter {
            if seenChannels.insert($0.id).inserted { return true }
            repaired.insert($0.id)
            return false
        }
        for i in state.channels.indices where !state.channels[i].turnsDeferred {
            var kept: [Turn] = []
            var changed = false
            for var turn in state.channels[i].turns {
                guard seenTurns.insert(turn.id).inserted else {
                    changed = true
                    continue
                }
                let workers = turn.workers.filter {
                    !$0.instructions.isEmpty && seenWorkers.insert($0.id).inserted
                }
                if workers.count != turn.workers.count {
                    changed = true
                    if workers.isEmpty { continue }
                    turn.workers = workers
                }
                kept.append(turn)
            }
            if changed {
                state.channels[i].turns = kept
                repaired.insert(state.channels[i].id)
            }
            if state.channels[i].target != nil, state.channels[i].recipient == nil {
                state.channels[i].target = nil
            }
            if let anchor = state.channels[i].anchor, !kept.contains(where: { $0.id == anchor }) {
                state.channels[i].anchor = nil
            }
        }
        if !state.channels.contains(where: { $0.id == state.selected }) {
            state.selected = state.channels[0].id
        }
        return repaired
    }

    /// Copies a file to a `.corrupt` file beside the index before recovery replaces it.
    /// Identical bytes are kept once, so repeated launches cannot fill the disk. Throws when
    /// the file exists but no copy could be made, so the caller replaces nothing.
    private func preserve(_ source: URL) throws -> URL? {
        let data: Data
        do { data = try readData(source) } catch let error where Self.missing(error) { return nil }
        let parent = file.deletingLastPathComponent()
        let name = source.lastPathComponent + ".corrupt"
        var candidate = parent.appendingPathComponent(name)
        var counter = 1
        while true {
            do {
                if try readData(candidate) == data { return candidate }
            } catch let error where Self.missing(error) {
                break
            }
            candidate = parent.appendingPathComponent("\(name).\(counter)")
            counter += 1
        }
        try writeData(data, candidate, [.atomic, .completeFileProtection])
        return candidate
    }

    private func decodePagesParallel(_ ids: [UUID]) -> [(UUID, Result<Page, Error>)] {
        guard !ids.isEmpty else { return [] }
        if ids.count <= 4 {
            let decoder = JSONDecoder()
            return ids.map { id in
                (id, Result { try Self.page(readData(url(id)), decoder) })
            }
        }
        let count = ids.count
        let slots = UnsafeMutableBufferPointer<(UUID, Result<Page, Error>)?>.allocate(capacity: count)
        slots.initialize(repeating: nil)
        defer {
            slots.deinitialize()
            slots.deallocate()
        }
        guard let base = slots.baseAddress else { return [] }
        let dir = directory
        let read = readData
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let id = ids[index]
            let pageURL = dir.appendingPathComponent(id.uuidString).appendingPathExtension("json")
            let decoder = JSONDecoder()
            let result = Result { try Self.page(read(pageURL), decoder) }
            base.advanced(by: index).pointee = (id, result)
        }
        return slots.compactMap { $0 }
    }

    /// Nesting past the limit is damage, found before the decoder can recurse into it.
    private static func page(_ data: Data, _ decoder: JSONDecoder) throws -> Page {
        guard Untrusted.withinDepth(data) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Nested too deeply"))
        }
        return try decoder.decode(Page.self, from: data)
    }

    private static func turnsUnchanged(_ current: [Turn], _ previous: [Turn]) -> Bool {
        guard current.count == previous.count else { return false }
        if current.isEmpty { return true }
        return current.withUnsafeBufferPointer { lhs in
            previous.withUnsafeBufferPointer { rhs in
                lhs.baseAddress == rhs.baseAddress
            }
        }
    }
    private static func summarize(_ turns: [Turn]) -> ChannelSummary {
        let active = turns.contains { turn in
            turn.workers.contains { $0.phase == .running || $0.phase == .blocked || $0.phase == .paused }
        }
        // Only the line that history alone decides. A draft or notice is read live.
        return ChannelSummary(
            turnCount: turns.count, preview: String((Channel.lastLine(turns) ?? "").prefix(240)),
            hasActiveOrAttention: active)
    }

    private func write(_ state: Workspace) throws {
        let fs = FileManager.default
        #if os(iOS)
            var folder = file.deletingLastPathComponent()
            try fs.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
        #endif
        try fs.createDirectory(at: directory, withIntermediateDirectories: true)
        var index = Index(format: 2, workspace: state, pages: [], summaries: [:])
        var references: [UUID: [UUID]] = [:]
        var nextTurns: [UUID: [Turn]] = [:]
        var next: [UUID: Page] = [:]
        var nextSummaries: [UUID: ChannelSummary] = [:]
        var nextWitnessed: [UUID: Set<UUID>] = [:]
        let encoder = JSONEncoder()
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        var staged = [UUID]()
        do {
            for (i, channel) in state.channels.enumerated() {
                index.workspace.channels[i].dropTurns()
                let old = committed[channel.id] ?? []
                let renumber = ragged.contains(channel.id)
                if let source = channel.$turns, source.owner === self,
                    !renumber || committedTurns[channel.id] == nil
                {
                    // Still deferred: the committed pages are this channel's history.
                    references[channel.id] = old
                    index.pages.append(old)
                    for id in old {
                        if let page = cache[id] { next[id] = page }
                    }
                    if let known = committedTurns[channel.id] { nextTurns[channel.id] = known }
                    nextSummaries[channel.id] =
                        summaries[channel.id] ?? committedTurns[channel.id].map(Self.summarize)
                    continue
                }
                var turns: [Turn]
                if let source = channel.$turns, source.owner === self, let known = committedTurns[channel.id]
                {
                    turns = known
                } else {
                    turns = channel.turns
                }
                if let first = channel.partialHistory, committed[channel.id] != nil {
                    let seen = first.union(witnessed[channel.id] ?? [])
                    nextWitnessed[channel.id] = seen.union(turns.map(\.id))
                    // Memory began as an incomplete read. Keep every saved turn it never saw,
                    // drop the ones it saw and removed, or fail and leave the pages alone.
                    var saved = committedTurns[channel.id]
                    if saved == nil {
                        let found = gather(old, channel: channel.id, from: decode(old))
                        guard !found.unreadable else { throw CocoaError(.fileReadNoPermission) }
                        for id in found.damaged { _ = try preserve(url(id)) }
                        for (id, page) in found.pages { cache[id] = page }
                        saved = found.turns
                    }
                    let current = Dictionary(
                        turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    let known = Set((saved ?? []).map(\.id))
                    turns =
                        (saved ?? []).compactMap { current[$0.id] ?? (seen.contains($0.id) ? nil : $0) }
                        + turns.filter { !known.contains($0.id) }
                } else if !renumber, let previous = committedTurns[channel.id],
                    Self.turnsUnchanged(turns, previous)
                {
                    references[channel.id] = old
                    nextTurns[channel.id] = previous
                    for id in old {
                        if let page = cache[id] { next[id] = page }
                    }
                    index.pages.append(old)
                    nextSummaries[channel.id] = summaries[channel.id] ?? Self.summarize(turns)
                    continue
                }
                var ids = [UUID]()
                for offset in stride(from: 0, to: turns.count, by: pageSize) {
                    let end = min(offset + pageSize, turns.count)
                    let slice = turns[offset..<end]
                    if ids.count < old.count, let page = cache[old[ids.count]],
                        page.offset == offset, page.turns.elementsEqual(slice)
                    {
                        let id = old[ids.count]
                        ids.append(id)
                        next[id] = page
                    } else {
                        let id = UUID()
                        let page = Page(channel: channel.id, offset: offset, turns: Array(slice))
                        try writeData(encoder.encode(page), url(id), options)
                        staged.append(id)
                        ids.append(id)
                        next[id] = page
                    }
                }
                references[channel.id] = ids
                nextTurns[channel.id] = turns
                index.pages.append(ids)
                nextSummaries[channel.id] = Self.summarize(turns)
            }
            index.summaries = nextSummaries
            let indexData = try encoder.encode(index)
            try writeData(indexData, file, options)
            do {
                try writeData(indexData, backupFile, options)
            } catch {
                // Never leave a stale backup behind that could roll back newer drafts or point to deleted pages.
                try? fs.removeItem(at: backupFile)
            }
        } catch {
            for id in staged { try? fs.removeItem(at: url(id)) }
            throw error
        }
        // Remove only pages the previous index named and the new one does not.
        let retained = Set(references.values.joined())
        var replaced = Set(cache.keys)
        for ids in committed.values { replaced.formUnion(ids) }
        for id in replaced where !retained.contains(id) {
            try? fs.removeItem(at: url(id))
        }
        cache = next
        committed = references
        committedTurns = nextTurns
        summaries = nextSummaries
        ragged = []
        witnessed = nextWitnessed
    }

    /// Only a clean load calls this. Pages of deferred channels are named by `committed`.
    private func removeOrphans() {
        let fs = FileManager.default
        guard let names = try? fs.contentsOfDirectory(atPath: directory.path) else { return }
        let retained = Set(committed.values.joined())
        for name in names where name.hasSuffix(".json") {
            if let id = UUID(uuidString: String(name.dropLast(5))), !retained.contains(id) {
                try? fs.removeItem(at: url(id))
            }
        }
    }
}
