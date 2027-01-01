import Foundation

/// Immutable history pages are published together by replacing one small index.
/// A single writer orders autosaves before explicit checkpoints, including on scene exit.
final class Archive: @unchecked Sendable {
    private struct Index: Codable {
        let format: Int
        var workspace: Workspace
        var pages: [[UUID]]
    }
    private struct Page: Codable {
        let channel: UUID
        let offset: Int
        let turns: [Turn]
    }

    let file: URL
    private let directory: URL
    private let queue = DispatchQueue(label: "Blot.storage", qos: .userInitiated)
    private let pageSize = 32
    // Only touched on queue. The cache always describes a committed index.
    private var committed: [UUID: [UUID]] = [:]
    private var cache: [UUID: Page] = [:]

    init(file: URL) {
        self.file = file
        directory = file.appendingPathExtension("pages")
    }

    func load(allowNew: Bool = true) throws -> Workspace {
        try queue.sync {
            // fileExists can also return false for inaccessible protected files.
            // Only initialize a blank workspace after a confirmed missing index
            // and no surviving history pages.
            let data: Data
            do {
                data = try Data(contentsOf: file)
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
            guard Untrusted.withinDepth(data) else { throw CocoaError(.fileReadCorruptFile) }
            let decoder = JSONDecoder()
            var state: Workspace
            var loaded: [UUID: Page] = [:]
            var references: [UUID: [UUID]] = [:]
            if let index = try? decoder.decode(Index.self, from: data) {
                state = index.workspace
                guard index.format == 2, index.pages.count == state.channels.count else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                for i in state.channels.indices {
                    let channel = state.channels[i].id
                    guard state.channels[i].turns.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                    references[channel] = index.pages[i]
                    for id in index.pages[i] {
                        let pageData = try Data(contentsOf: url(id))
                        guard Untrusted.withinDepth(pageData) else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        let page = try decoder.decode(Page.self, from: pageData)
                        guard page.channel == channel, page.offset == state.channels[i].turns.count,
                            !page.turns.isEmpty, loaded[id] == nil
                        else { throw CocoaError(.fileReadCorruptFile) }
                        state.channels[i].turns += page.turns
                        loaded[id] = page
                    }
                }
            } else {
                // The first successful checkpoint migrates the original single-file layout.
                state = try decoder.decode(Workspace.self, from: data)
            }
            try state.restore()
            committed = references
            cache = loaded
            removeOrphans()
            return state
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
        var index = Index(format: 2, workspace: state, pages: [])
        var references: [UUID: [UUID]] = [:]
        var next: [UUID: Page] = [:]
        let encoder = JSONEncoder()
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        var staged = [UUID]()
        do {
            for (i, channel) in state.channels.enumerated() {
                index.workspace.channels[i].turns = []
                var ids = [UUID]()
                let old = committed[channel.id] ?? []
                for offset in stride(from: 0, to: channel.turns.count, by: pageSize) {
                    let end = min(offset + pageSize, channel.turns.count)
                    let slice = channel.turns[offset..<end]
                    if ids.count < old.count, let page = cache[old[ids.count]],
                        page.offset == offset, page.turns.elementsEqual(slice)
                    {
                        let id = old[ids.count]
                        ids.append(id)
                        next[id] = page
                    } else {
                        let id = UUID()
                        let page = Page(channel: channel.id, offset: offset, turns: Array(slice))
                        try encoder.encode(page).write(to: url(id), options: options)
                        staged.append(id)
                        ids.append(id)
                        next[id] = page
                    }
                }
                references[channel.id] = ids
                index.pages.append(ids)
            }
            try encoder.encode(index).write(to: file, options: options)
        } catch {
            for id in staged { try? fs.removeItem(at: url(id)) }
            throw error
        }
        for id in cache.keys where next[id] == nil { try? fs.removeItem(at: url(id)) }
        cache = next
        committed = references
    }

    private func removeOrphans() {
        let fs = FileManager.default
        guard let names = try? fs.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasSuffix(".json") {
            if let id = UUID(uuidString: String(name.dropLast(5))), cache[id] == nil {
                try? fs.removeItem(at: url(id))
            }
        }
    }
}
