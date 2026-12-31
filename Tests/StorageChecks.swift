import Foundation

struct StorageChecks {
    static func run() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }
        let file = root.appendingPathComponent("workspace.json")
        let pages = file.appendingPathExtension("pages")
        func names() throws -> Set<String> {
            Set(try fs.contentsOfDirectory(atPath: pages.path))
        }
        var legacy = Workspace()
        for i in 0..<93 {
            legacy.channels[0].draft = "Prompt \(i)"
            _ = legacy.channels[0].submit()
            legacy.channels[0].turns[i].workers[0].answer = "Answer \(i)"
            legacy.channels[0].turns[i].workers[0].phase = .finished
        }
        legacy.channels[0].draft = "Unsent"
        let bytes = try JSONEncoder().encode(legacy)
        try bytes.write(to: file)
        let archive = Archive(file: file)
        var state = try archive.load()
        let prior = try Data(contentsOf: file)
        assert(prior == bytes)
        try archive.save(state)
        let initial = try names()
        assert(initial.count == 3)
        let restored = try archive.load()
        assert(restored.channels[0].turns == legacy.channels[0].turns)
        assert(restored.channels[0].draft == "Unsent")

        state.channels[0].draft = "Older"
        archive.enqueue(state) { success in assert(success) }
        state.channels[0].draft = "Newer"
        try archive.save(state)
        let afterDraft = try names()
        let latest = try archive.load()
        assert(initial == afterDraft && latest.channels[0].draft == "Newer")

        state.channels[0].turns[38].workers[0].answer = "Correction"
        try archive.save(state)
        let revised = try names()
        assert(revised.count == 3 && initial.intersection(revised).count == 2)

        // An interrupted save may leave a staged page with no reference in the committed index.
        let orphan = pages.appendingPathComponent(UUID().uuidString + ".json")
        try bytes.write(to: orphan)
        let recovered = try archive.load()
        assert(!fs.fileExists(atPath: orphan.path))
        assert(recovered.channels[0].turns == state.channels[0].turns)

        // Encoding failure must retain the last index and remove staged replacements.
        var failed = state
        failed.channels[0].turns[0].workers[0].answer = "Staged replacement"
        failed.channels[0].visited = Date(timeIntervalSinceReferenceDate: .infinity)
        do {
            try archive.save(failed)
            fatalError("Bad timestamp saved")
        } catch is EncodingError {}
        let afterFailure = try names()
        let intact = try archive.load()
        assert(afterFailure == revised && intact.channels[0].turns == state.channels[0].turns)

        let indexCopy = root.appendingPathComponent("saved-index")
        try fs.moveItem(at: file, to: indexCopy)
        do {
            _ = try Archive(file: file).load()
            fatalError("Lost index treated as a new workspace")
        } catch CocoaError.fileReadCorruptFile {}
        let preserved = try names()
        assert(preserved == revised && !fs.fileExists(atPath: file.path))
        try fs.moveItem(at: indexCopy, to: file)
        let reclaimed = try Archive(file: file).load()
        assert(reclaimed.channels[0].turns == state.channels[0].turns)
        print("Missing workspace index preserves history pages and blocks empty replacement")

        let page = pages.appendingPathComponent(revised.first!)
        let content = try Data(contentsOf: page)
        try Data("broken".utf8).write(to: page)
        do {
            _ = try archive.load()
            fatalError("Corrupt history was ignored")
        } catch {}
        try content.write(to: page)

        archive.enqueue(state) { success in assert(success) }
        state.channels[0].turns = []
        try archive.save(state)
        let cleared = try archive.load()
        let remaining = try names()
        assert(remaining.isEmpty && cleared.channels[0].turns.isEmpty)
        print("History migration, page reuse, checkpoint ordering, failed save recovery and cleanup passed")
    }
}
