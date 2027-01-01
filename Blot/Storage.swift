import Foundation

/// Immutable history pages are published together by replacing one small index.
/// A single writer orders autosaves before explicit checkpoints, including on scene exit.
final class Archive: @unchecked Sendable {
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

    typealias Writer = @Sendable (Data, URL, Data.WritingOptions) throws -> Void
    typealias Reader = @Sendable (URL) throws -> Data

    let file: URL
    let backupFile: URL
    private let directory: URL
    private let queue = DispatchQueue(label: "Blot.storage", qos: .userInitiated)
    private let pageSize = 32
    private let writeData: Writer
    private let readData: Reader
    // Only touched on queue. The cache always describes a committed index.
    private var committed: [UUID: [UUID]] = [:]
    private var committedTurns: [UUID: [Turn]] = [:]
    private var unloaded: [UUID: [UUID]] = [:]
    private var summaries: [UUID: ChannelSummary] = [:]
    private var cache: [UUID: Page] = [:]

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
    }

    var hasUnloadedChannels: Bool {
        queue.sync { !unloaded.isEmpty }
    }

    func load(allowNew: Bool = true) throws -> Workspace {
        try queue.sync {
            try loadStrict(allowNew: allowNew)
        }
    }

    /// Loads the workspace, recovering from truncated or invalid JSON when intact channels
    /// or pages survive. Corrupt files are copied to a `.corrupt` backup before recovery.
    /// When `lazyThreshold` is set and total pages exceed it, quiet background channels keep
    /// their turns unloaded until requested via `loadTurns(for:)` or `loadAllUnloaded()`.
    func loadRecovering(allowNew: Bool = true, lazyThreshold: Int? = nil) throws -> LoadResult {
        try queue.sync {
            try loadWithRecovery(allowNew: allowNew, lazyThreshold: lazyThreshold)
        }
    }

    /// Hydrates turns for a single lazily-unloaded channel. Returns nil if already loaded.
    func loadTurns(for channelID: UUID) -> ([Turn], RecoveryReport?)? {
        queue.sync {
            guard let pageIDs = unloaded[channelID] else { return nil }
            let decoded = decodePagesParallel(pageIDs)
            var turns: [Turn] = []
            var loadedIDs: [UUID] = []
            var backups: [URL] = []
            var dropped = 0
            var seen = Set<UUID>()
            for (id, result) in decoded {
                switch result {
                case .success(let page)
                where page.channel == channelID && !page.turns.isEmpty && seen.insert(id).inserted:
                    turns += page.turns
                    cache[id] = page
                    loadedIDs.append(id)
                case .success, .failure:
                    dropped += 1
                    if let saved = preserveCorrupt(url(id)) { backups.append(saved) }
                }
            }
            unloaded[channelID] = nil
            committed[channelID] = loadedIDs
            committedTurns[channelID] = turns
            let report: RecoveryReport? =
                dropped > 0
                ? RecoveryReport(
                    backups: backups, droppedPages: dropped, recoveredChannels: 1, salvagedLegacy: false)
                : nil
            return (turns, report)
        }
    }

    /// Hydrates all remaining lazily-unloaded channels.
    func loadAllUnloaded() -> ([UUID: [Turn]], RecoveryReport?) {
        queue.sync {
            guard !unloaded.isEmpty else { return ([:], nil) }
            let pending = unloaded
            let allIDs = pending.values.flatMap { $0 }
            let decodedMap = Dictionary(
                decodePagesParallel(allIDs), uniquingKeysWith: { first, _ in first })
            var hydrated: [UUID: [Turn]] = [:]
            var backups: [URL] = []
            var dropped = 0
            for (channelID, pageIDs) in pending {
                var turns: [Turn] = []
                var loadedIDs: [UUID] = []
                var seen = Set<UUID>()
                for id in pageIDs {
                    switch decodedMap[id] {
                    case .success(let page)
                    where page.channel == channelID && !page.turns.isEmpty && seen.insert(id).inserted:
                        turns += page.turns
                        cache[id] = page
                        loadedIDs.append(id)
                    default:
                        dropped += 1
                        if let saved = preserveCorrupt(url(id)) { backups.append(saved) }
                    }
                }
                unloaded[channelID] = nil
                committed[channelID] = loadedIDs
                committedTurns[channelID] = turns
                hydrated[channelID] = turns
            }
            let report: RecoveryReport? =
                dropped > 0
                ? RecoveryReport(
                    backups: backups, droppedPages: dropped, recoveredChannels: hydrated.count,
                    salvagedLegacy: false)
                : nil
            return (hydrated, report)
        }
    }

    func save(_ state: Workspace) throws {
        try queue.sync { try write(state) }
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

    private func loadStrict(allowNew: Bool) throws -> Workspace {
        // fileExists can also return false for inaccessible protected files.
        // Only initialize a blank workspace after a confirmed missing index
        // and no surviving history pages.
        let data: Data
        do {
            data = try readData(file)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            guard allowNew else { throw CocoaError(.fileReadNoSuchFile) }
            do {
                let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
                guard !names.contains(where: { $0.hasSuffix(".json") }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
                // Fresh installation or account.
            }
            return Workspace()
        }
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
            let decodedMap = Dictionary(
                decodePagesParallel(allPageIDs), uniquingKeysWith: { first, _ in first })
            for i in state.channels.indices {
                let channel = state.channels[i].id
                guard state.channels[i].turns.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                references[channel] = index.pages[i]
                for id in index.pages[i] {
                    guard case .success(let page) = decodedMap[id],
                        page.channel == channel, page.offset == state.channels[i].turns.count,
                        !page.turns.isEmpty, loaded[id] == nil
                    else { throw CocoaError(.fileReadCorruptFile) }
                    state.channels[i].turns += page.turns
                    loaded[id] = page
                }
                turnsCache[channel] = state.channels[i].turns
            }
            loadedSummaries = index.summaries ?? [:]
        } else {
            // The first successful checkpoint migrates the original single-file layout.
            state = try decodeLegacyWorkspace(from: data)
        }
        try state.restore()
        committed = references
        committedTurns = turnsCache
        unloaded = [:]
        summaries = loadedSummaries
        cache = loaded
        removeOrphans()
        return state
    }

    private func loadWithRecovery(allowNew: Bool, lazyThreshold: Int?) throws -> LoadResult {
        let data: Data
        do {
            data = try readData(file)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            guard allowNew else { throw CocoaError(.fileReadNoSuchFile) }
            let hasPages: Bool = {
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
                    return false
                }
                return names.contains(where: { $0.hasSuffix(".json") })
            }()
            if !hasPages && !FileManager.default.fileExists(atPath: backupFile.path) {
                return LoadResult(workspace: Workspace(), recovery: nil)
            }
            // Index disappeared while backup or pages survive: attempt recovery.
            return try recoverFromCorruptIndex(badData: nil, lazyThreshold: lazyThreshold)
        }

        let decoder = JSONDecoder()
        if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let format = raw["format"] as? Int, format > 2 {
                throw CocoaError(.fileReadCorruptFile)
            }
            if raw["format"] == nil, let version = raw["version"] as? Int, version > 1 {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        if let index = try? decoder.decode(Index.self, from: data) {
            if index.format > 2 { throw CocoaError(.fileReadCorruptFile) }
            guard index.format == 2, index.pages.count == index.workspace.channels.count else {
                return try recoverFromCorruptIndex(badData: data, lazyThreshold: lazyThreshold)
            }
            return try loadIndexWithRecovery(index, lazyThreshold: lazyThreshold, extraBackups: [])
        }

        if var legacy = try? decodeLegacyWorkspace(from: data) {
            try legacy.restore()
            committed = [:]
            committedTurns = [:]
            unloaded = [:]
            summaries = [:]
            cache = [:]
            removeOrphans()
            return LoadResult(workspace: legacy, recovery: nil)
        }

        return try recoverFromCorruptIndex(badData: data, lazyThreshold: lazyThreshold)
    }

    private func loadIndexWithRecovery(
        _ index: Index, lazyThreshold: Int?, extraBackups: [URL]
    ) throws -> LoadResult {
        var state = index.workspace
        let totalPages = index.pages.reduce(0) { $0 + $1.count }
        let useLazy = lazyThreshold.map { totalPages > $0 } ?? false
        var eagerIndices = Set<Int>()
        for i in state.channels.indices {
            let ch = state.channels[i]
            if !useLazy || ch.id == state.selected || ch.unread || ch.updates?.isEmpty == false
                || ch.target != nil || ch.parkedDrafts?.isEmpty == false
                || ch.repositoryCheck != nil || ch.snapshotJob != nil
                || index.summaries?[ch.id]?.hasActiveOrAttention == true
            {
                eagerIndices.insert(i)
            }
        }

        var eagerPageIDs: [UUID] = []
        for i in eagerIndices {
            eagerPageIDs.append(contentsOf: index.pages[i])
        }
        let decodedMap = Dictionary(
            decodePagesParallel(eagerPageIDs), uniquingKeysWith: { first, _ in first })

        var loaded: [UUID: Page] = [:]
        var references: [UUID: [UUID]] = [:]
        var turnsCache: [UUID: [Turn]] = [:]
        var nextUnloaded: [UUID: [UUID]] = [:]
        var backups = extraBackups
        var dropped = 0

        for i in state.channels.indices {
            let channelID = state.channels[i].id
            if !state.channels[i].turns.isEmpty {
                state.channels[i].turns = []
            }
            if !eagerIndices.contains(i) {
                references[channelID] = index.pages[i]
                nextUnloaded[channelID] = index.pages[i]
                if let summary = index.summaries?[channelID] {
                    state.channels[i].cachedPreview = summary.preview
                }
                continue
            }
            var validIDs: [UUID] = []
            for id in index.pages[i] {
                if case .success(let page) = decodedMap[id],
                    page.channel == channelID, !page.turns.isEmpty, loaded[id] == nil
                {
                    state.channels[i].turns += page.turns
                    loaded[id] = page
                    validIDs.append(id)
                } else {
                    dropped += 1
                    if let saved = preserveCorrupt(url(id)) { backups.append(saved) }
                }
            }
            references[channelID] = validIDs
            turnsCache[channelID] = state.channels[i].turns
        }

        let recovered = dropped > 0 || !extraBackups.isEmpty
        if recovered {
            sanitizeRecovered(&state)
        }
        try state.restore()
        committed = references
        committedTurns = turnsCache
        unloaded = nextUnloaded
        summaries = index.summaries ?? [:]
        cache = loaded
        if !recovered {
            removeOrphans()
            return LoadResult(workspace: state, recovery: nil)
        }
        try? write(state)
        return LoadResult(
            workspace: state,
            recovery: RecoveryReport(
                backups: backups, droppedPages: dropped,
                recoveredChannels: state.channels.count, salvagedLegacy: false))
    }

    private func recoverFromCorruptIndex(badData: Data?, lazyThreshold: Int?) throws -> LoadResult {
        var backups: [URL] = []

        // 1. Try last-known-good index backup if available.
        if let backupData = try? Data(contentsOf: backupFile),
            let backupIndex = try? JSONDecoder().decode(Index.self, from: backupData),
            backupIndex.format == 2, backupIndex.pages.count == backupIndex.workspace.channels.count
        {
            if badData != nil, let saved = preserveCorrupt(file) { backups.append(saved) }
            return try loadIndexWithRecovery(backupIndex, lazyThreshold: lazyThreshold, extraBackups: backups)
        }

        // 2. Try rebuilding channels from surviving page files on disk.
        let pageNames =
            (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?
            .filter { $0.hasSuffix(".json") } ?? []
        if !pageNames.isEmpty {
            let pageIDs = pageNames.compactMap { UUID(uuidString: String($0.dropLast(5))) }
            let decoded = decodePagesParallel(pageIDs)
            var byChannel: [UUID: [(UUID, Page)]] = [:]
            var dropped = 0
            var pageBackups: [URL] = []
            for (id, result) in decoded {
                switch result {
                case .success(let page) where !page.turns.isEmpty:
                    byChannel[page.channel, default: []].append((id, page))
                default:
                    dropped += 1
                    if let saved = preserveCorrupt(url(id)) { pageBackups.append(saved) }
                }
            }
            if !byChannel.isEmpty {
                if badData != nil, let saved = preserveCorrupt(file) { backups.append(saved) }
                backups.append(contentsOf: pageBackups)
                let sortedChannels = byChannel.keys.sorted { $0.uuidString < $1.uuidString }
                var channels: [Channel] = []
                var loaded: [UUID: Page] = [:]
                var references: [UUID: [UUID]] = [:]
                var turnsCache: [UUID: [Turn]] = [:]
                for (idx, channelID) in sortedChannels.enumerated() {
                    let entries = byChannel[channelID]!.sorted { $0.1.offset < $1.1.offset }
                    var ch = Channel(id: channelID, name: idx == 0 ? "General" : "Recovered \(idx)")
                    var ids: [UUID] = []
                    for (pid, page) in entries {
                        ch.turns += page.turns
                        loaded[pid] = page
                        ids.append(pid)
                    }
                    channels.append(ch)
                    references[channelID] = ids
                    turnsCache[channelID] = ch.turns
                }
                var state = Workspace(channels[0])
                state.channels = channels
                state.selected = channels[0].id
                sanitizeRecovered(&state)
                try state.restore()
                committed = references
                committedTurns = turnsCache
                unloaded = [:]
                summaries = [:]
                cache = loaded
                try? write(state)
                return LoadResult(
                    workspace: state,
                    recovery: RecoveryReport(
                        backups: backups, droppedPages: dropped,
                        recoveredChannels: state.channels.count, salvagedLegacy: true))
            }
        }

        // 3. Try salvaging complete Channel JSON objects from a truncated single-file archive.
        if let badData {
            let salvaged = salvageChannels(from: badData)
            if !salvaged.isEmpty {
                if let saved = preserveCorrupt(file) { backups.append(saved) }
                var state = Workspace(salvaged[0])
                state.channels = salvaged
                state.selected = salvaged[0].id
                sanitizeRecovered(&state)
                try state.restore()
                committed = [:]
                committedTurns = [:]
                unloaded = [:]
                summaries = [:]
                cache = [:]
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
        guard let text = String(data: data, encoding: .utf8),
            let keyRange = text.range(of: "\"channels\"")
        else { return [] }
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
            if let sliceData = slice.data(using: .utf8),
                let channel = try? decoder.decode(Channel.self, from: sliceData)
            {
                salvaged.append(channel)
            }
        }
        return salvaged
    }

    /// Repairs dangling references in a recovered workspace so `restore()` succeeds
    /// without losing any intact channels or turns.
    private func sanitizeRecovered(_ state: inout Workspace) {
        if state.channels.isEmpty {
            let home = Channel(name: "General")
            state.channels = [home]
            state.selected = home.id
            return
        }
        if !state.channels.contains(where: { $0.id == state.selected }) {
            state.selected = state.channels[0].id
        }
        var seenChannels = Set<UUID>()
        var seenTurns = Set<UUID>()
        var seenWorkers = Set<UUID>()
        state.channels = state.channels.filter { seenChannels.insert($0.id).inserted }
        for i in state.channels.indices {
            var validTurns: [Turn] = []
            for var turn in state.channels[i].turns {
                guard seenTurns.insert(turn.id).inserted else { continue }
                turn.workers = turn.workers.filter {
                    !$0.instructions.isEmpty && seenWorkers.insert($0.id).inserted
                }
                if !turn.workers.isEmpty { validTurns.append(turn) }
            }
            state.channels[i].turns = validTurns
            if let target = state.channels[i].target, state.channels[i].recipient == nil {
                state.channels[i].target = nil
                _ = target
            }
            if let anchor = state.channels[i].anchor,
                !state.channels[i].turns.contains(where: { $0.id == anchor })
            {
                state.channels[i].anchor = nil
            }
        }
        if !state.channels.contains(where: { $0.id == state.selected }) {
            state.selected = state.channels[0].id
        }
    }

    /// Copies a corrupt file to a sibling `.corrupt` backup (never overwriting prior backups).
    private func preserveCorrupt(_ source: URL) -> URL? {
        let fs = FileManager.default
        guard fs.fileExists(atPath: source.path) else { return nil }
        let parent = file.deletingLastPathComponent()
        let baseName = source.lastPathComponent + ".corrupt"
        var candidate = parent.appendingPathComponent(baseName)
        var counter = 1
        while fs.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(baseName).\(counter)")
            counter += 1
        }
        do {
            try fs.copyItem(at: source, to: candidate)
            return candidate
        } catch {
            return nil
        }
    }

    private func decodePagesParallel(_ ids: [UUID]) -> [(UUID, Result<Page, Error>)] {
        guard !ids.isEmpty else { return [] }
        if ids.count <= 4 {
            let decoder = JSONDecoder()
            return ids.map { id in
                (id, Result { try decoder.decode(Page.self, from: readData(url(id))) })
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
        let readData = readData
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let id = ids[index]
            let pageURL = dir.appendingPathComponent(id.uuidString).appendingPathExtension("json")
            let decoder = JSONDecoder()
            let result = Result { try decoder.decode(Page.self, from: readData(pageURL)) }
            base.advanced(by: index).pointee = (id, result)
        }
        return slots.compactMap { $0 }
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

    private static func summarize(_ channel: Channel) -> ChannelSummary {
        var hasActiveOrAttention = false
        for turn in channel.turns {
            for worker in turn.workers {
                if worker.phase == .running || worker.phase == .blocked || worker.phase == .paused {
                    hasActiveOrAttention = true
                    break
                }
            }
            if hasActiveOrAttention { break }
        }
        return ChannelSummary(
            turnCount: channel.turns.count,
            preview: channel.preview,
            hasActiveOrAttention: hasActiveOrAttention)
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
        var nextUnloaded: [UUID: [UUID]] = [:]
        var nextSummaries: [UUID: ChannelSummary] = [:]
        let encoder = JSONEncoder()
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        var staged = [UUID]()
        do {
            for (i, channel) in state.channels.enumerated() {
                index.workspace.channels[i].turns = []
                index.workspace.channels[i].cachedPreview = nil
                // Preserve untouched unloaded channels without touching disk.
                var turnsToWrite = channel.turns
                var old = committed[channel.id] ?? []
                if let pendingIDs = unloaded[channel.id] {
                    if turnsToWrite.isEmpty {
                        references[channel.id] = pendingIDs
                        nextUnloaded[channel.id] = pendingIDs
                        index.pages.append(pendingIDs)
                        if let existing = summaries[channel.id] {
                            nextSummaries[channel.id] = existing
                        }
                        continue
                    }
                    // Defensive merge: if a caller appended turns before hydrating an unloaded channel,
                    // load its pending pages first so unloaded history is never erased.
                    let decodedPending = decodePagesParallel(pendingIDs)
                    var existingTurns: [Turn] = []
                    var existingIDs: [UUID] = []
                    for (id, result) in decodedPending {
                        if case .success(let page) = result, page.channel == channel.id, !page.turns.isEmpty {
                            existingTurns += page.turns
                            cache[id] = page
                            existingIDs.append(id)
                        }
                    }
                    let existingTurnIDs = Set(existingTurns.map(\.id))
                    turnsToWrite = existingTurns + turnsToWrite.filter { !existingTurnIDs.contains($0.id) }
                    old = existingIDs
                }
                if let prevTurns = committedTurns[channel.id],
                    Self.turnsUnchanged(turnsToWrite, prevTurns)
                {
                    references[channel.id] = old
                    nextTurns[channel.id] = prevTurns
                    for id in old {
                        if let page = cache[id] { next[id] = page }
                    }
                    index.pages.append(old)
                    nextSummaries[channel.id] = summaries[channel.id] ?? Self.summarize(channel)
                    continue
                }
                var ids = [UUID]()
                for offset in stride(from: 0, to: turnsToWrite.count, by: pageSize) {
                    let end = min(offset + pageSize, turnsToWrite.count)
                    let slice = turnsToWrite[offset..<end]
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
                nextTurns[channel.id] = turnsToWrite
                index.pages.append(ids)
                var summarizedChannel = channel
                summarizedChannel.turns = turnsToWrite
                nextSummaries[channel.id] = Self.summarize(summarizedChannel)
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
        let retainedUnloaded = Set(nextUnloaded.values.flatMap { $0 })
        for id in cache.keys where next[id] == nil && !retainedUnloaded.contains(id) {
            try? fs.removeItem(at: url(id))
        }
        // Also remove pages for channels that were deleted while unloaded.
        let retainedAll = Set(references.values.flatMap { $0 })
        for ids in unloaded.values {
            for id in ids where !retainedAll.contains(id) {
                try? fs.removeItem(at: url(id))
            }
        }
        cache = next
        committed = references
        committedTurns = nextTurns
        unloaded = nextUnloaded
        summaries = nextSummaries
    }

    private func removeOrphans() {
        let fs = FileManager.default
        guard let names = try? fs.contentsOfDirectory(atPath: directory.path) else { return }
        let retainedUnloaded = Set(unloaded.values.flatMap { $0 })
        for name in names where name.hasSuffix(".json") {
            if let id = UUID(uuidString: String(name.dropLast(5))),
                cache[id] == nil && !retainedUnloaded.contains(id)
            {
                try? fs.removeItem(at: url(id))
            }
        }
    }
}
