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

        try checkCorruptionRecovery()
        try checkSchemaMigration()
        try checkAtomicWritesAndLowDiskSpace()
        try checkLazyLoadingAndLargeWorkspaceInvariants()
    }

    private static func makeChannel(name: String, turnCount: Int, draft: String = "") -> Channel {
        var ch = Channel(name: name)
        for i in 0..<turnCount {
            ch.draft = "\(name) prompt \(i)"
            _ = ch.submit()
            ch.turns[i].workers[0].answer = "\(name) answer \(i)"
            ch.turns[i].workers[0].phase = .finished
        }
        ch.draft = draft
        return ch
    }

    private static func checkCorruptionRecovery() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("corrupt-\(UUID().uuidString)")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }

        let file = root.appendingPathComponent("workspace.json")
        let pages = file.appendingPathExtension("pages")

        var ws = Workspace(makeChannel(name: "General", turnCount: 40, draft: "Home draft"))
        ws.channels.append(makeChannel(name: "Studio", turnCount: 70, draft: "Studio draft"))
        ws.channels.append(makeChannel(name: "Travel", turnCount: 35, draft: "Travel draft"))
        let archive = Archive(file: file)
        try archive.save(ws)

        // 1. Truncated page JSON in Studio must recover without losing General or Travel,
        //    and keep a backup of the exact truncated bytes.
        let indexJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let pageLists = indexJSON["pages"] as! [[String]]
        assert(pageLists.count == 3 && pageLists[1].count == 3)
        let badPageID = pageLists[1][1]  // middle page of Studio
        let badPageURL = pages.appendingPathComponent(badPageID + ".json")
        let originalPageData = try Data(contentsOf: badPageURL)
        let truncatedBytes = Data(originalPageData.prefix(originalPageData.count / 3))
        try truncatedBytes.write(to: badPageURL)

        let fresh1 = Archive(file: file)
        let res1 = try fresh1.loadRecovering()
        guard let report1 = res1.recovery else { fatalError("Expected recovery report for truncated page") }
        assert(report1.droppedPages == 1 && report1.backups.count == 1)
        let backup1 = try Data(contentsOf: report1.backups[0])
        assert(backup1 == truncatedBytes)
        assert(res1.workspace.channels.count == 3)
        assert(res1.workspace.channels[0].turns == ws.channels[0].turns)
        assert(res1.workspace.channels[0].draft == "Home draft")
        assert(res1.workspace.channels[2].turns == ws.channels[2].turns)
        assert(res1.workspace.channels[2].draft == "Travel draft")
        assert(res1.workspace.channels[1].turns.count == 38)  // 70 - 32 dropped
        // Recommitted archive now loads strictly without errors.
        let strictAfter1 = try Archive(file: file).load()
        assert(strictAfter1.channels[0].turns == ws.channels[0].turns)
        assert(strictAfter1.channels[2].turns == ws.channels[2].turns)

        // 2. Invalid JSON in a page file must also recover and preserve prior backups.
        let indexJSON2 = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let pageLists2 = indexJSON2["pages"] as! [[String]]
        let invalidPageURL = pages.appendingPathComponent(pageLists2[2][0] + ".json")
        let invalidBytes = Data("{invalid json!!!".utf8)
        try invalidBytes.write(to: invalidPageURL)

        let res2 = try Archive(file: file).loadRecovering()
        guard let report2 = res2.recovery else { fatalError("Expected recovery report for invalid page") }
        assert(report2.droppedPages == 1 && report2.backups.count == 1)
        let backup2 = try Data(contentsOf: report2.backups[0])
        let backup1Still = try Data(contentsOf: report1.backups[0])
        assert(backup2 == invalidBytes && backup1Still == truncatedBytes)
        assert(res2.workspace.channels[0].turns == ws.channels[0].turns)
        assert(res2.workspace.channels[2].turns.count == 3)  // 35 - 32 dropped

        // 3. Truncated workspace.json recovers all channels from backup and keeps corrupt backup.
        let goodBeforeIndexCorrupt = try Archive(file: file).load()
        let fullIndexData = try Data(contentsOf: file)
        let truncatedIndex = Data(fullIndexData.prefix(fullIndexData.count / 2))
        try truncatedIndex.write(to: file)

        let res3 = try Archive(file: file).loadRecovering()
        guard let report3 = res3.recovery else { fatalError("Expected recovery report for truncated index") }
        assert(report3.backups.count == 1)
        let backup3 = try Data(contentsOf: report3.backups[0])
        assert(backup3 == truncatedIndex)
        assert(res3.workspace.channels.count == 3)
        assert(res3.workspace.channels[0].turns == goodBeforeIndexCorrupt.channels[0].turns)
        assert(res3.workspace.channels[1].turns == goodBeforeIndexCorrupt.channels[1].turns)

        // 4. Invalid workspace.json WITHOUT backup rebuilds channels from surviving pages.
        try? fs.removeItem(at: archive.backupFile)
        let garbageIndex = Data("<<<totally broken index>>>".utf8)
        try garbageIndex.write(to: file)

        let res4 = try Archive(file: file).loadRecovering()
        guard let report4 = res4.recovery else { fatalError("Expected page rebuild recovery") }
        assert(report4.salvagedLegacy && report4.recoveredChannels == 3 && report4.backups.count == 1)
        let backup4 = try Data(contentsOf: report4.backups[0])
        assert(backup4 == garbageIndex)
        let recoveredTurnCounts = Set(res4.workspace.channels.map { $0.turns.count })
        assert(recoveredTurnCounts == Set([40, 38, 3]))

        // 5. Truncated legacy single-file v1 JSON salvages complete channels without losing them.
        let legacyRoot = root.appendingPathComponent("legacy-truncated")
        try fs.createDirectory(at: legacyRoot, withIntermediateDirectories: true)
        let legacyFile = legacyRoot.appendingPathComponent("workspace.json")
        var legacyWS = Workspace(makeChannel(name: "General", turnCount: 5, draft: "Keep me"))
        legacyWS.channels.append(makeChannel(name: "Studio", turnCount: 4, draft: "Keep Studio"))
        legacyWS.channels.append(makeChannel(name: "Truncated", turnCount: 10, draft: "Cut off"))
        let fullLegacy = try JSONEncoder().encode(legacyWS)
        // Truncate inside the 3rd channel so General and Studio are complete.
        let cutPoint = fullLegacy.count - 120
        let truncatedLegacy = Data(fullLegacy.prefix(cutPoint))
        try truncatedLegacy.write(to: legacyFile)

        let res5 = try Archive(file: legacyFile).loadRecovering()
        guard let report5 = res5.recovery else { fatalError("Expected legacy salvage recovery") }
        assert(report5.salvagedLegacy && report5.recoveredChannels == 2 && report5.backups.count == 1)
        let backup5 = try Data(contentsOf: report5.backups[0])
        assert(backup5 == truncatedLegacy)
        assert(res5.workspace.channels.map(\.name) == ["General", "Studio"])
        assert(res5.workspace.channels[0].turns.count == 5 && res5.workspace.channels[1].turns.count == 4)
        assert(res5.workspace.channels[0].draft == "Keep me")
        print(
            "Corruption recovery (truncated/invalid pages, index backup, page rebuild, legacy salvage) passed"
        )
    }

    private static func checkSchemaMigration() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("migration-\(UUID().uuidString)")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }

        // 1. Minimal older v0/v1 archive omitting newer optional and default fields.
        let file = root.appendingPathComponent("workspace.json")
        let homeID = UUID()
        let secondID = UUID()
        let turnID = UUID()
        let workerID = UUID()
        let genID = UUID()
        let legacyObject: [String: Any] = [
            "version": 0,
            "selected": homeID.uuidString,
            "channels": [
                [
                    "id": homeID.uuidString,
                    "name": "General",
                    "turns": [
                        [
                            "id": turnID.uuidString,
                            "date": 0.0,
                            "prompt": "Old question",
                            "workers": [
                                [
                                    "id": workerID.uuidString,
                                    "generation": genID.uuidString,
                                    "title": "Blot",
                                    "instructions": ["Old question"],
                                    "answer": "Old answer",
                                    "phase": "Finished",
                                    "note": "",
                                ]
                            ],
                        ]
                    ],
                ],
                [
                    "id": secondID.uuidString,
                    "name": "Archive Room",
                ],
            ],
        ]
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        try legacyData.write(to: file)

        let archive = Archive(file: file)
        let migrated = try archive.load()
        assert(migrated.version == 1 && migrated.channels.count == 2)
        assert(migrated.channels[0].id == homeID && migrated.channels[0].turns.count == 1)
        assert(migrated.channels[0].turns[0].workers[0].answer == "Old answer")
        assert(migrated.channels[1].name == "Archive Room" && migrated.channels[1].turns.isEmpty)
        try archive.save(migrated)
        let reloaded = try Archive(file: file).load()
        assert(reloaded.channels[0].turns == migrated.channels[0].turns)

        // 2. Older format-2 archive without summaries loads cleanly (including lazily).
        var indexObj = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        indexObj.removeValue(forKey: "summaries")
        try JSONSerialization.data(withJSONObject: indexObj).write(to: file)
        let lazyLoaded = try Archive(file: file).loadRecovering(lazyThreshold: 0)
        assert(lazyLoaded.recovery == nil && lazyLoaded.workspace.channels.count == 2)
        assert(lazyLoaded.workspace.channels[0].turns.count == 1)

        // 3. Unsupported future schema version is rejected without overwriting (both strict and recovering).
        let futureFile = root.appendingPathComponent("future.json")
        let futureData = try JSONSerialization.data(withJSONObject: [
            "format": 99,
            "workspace": legacyObject,
            "pages": [[], []],
        ])
        try futureData.write(to: futureFile)
        // Even if a readable format-2 backup exists alongside the newer archive, recovery must NOT overwrite it.
        try Data(contentsOf: file).write(to: Archive(file: futureFile).backupFile)
        do {
            _ = try Archive(file: futureFile).load()
            fatalError("Future format was accepted by load()")
        } catch CocoaError.fileReadCorruptFile {}
        do {
            _ = try Archive(file: futureFile).loadRecovering()
            fatalError("Future format was accepted by loadRecovering()")
        } catch CocoaError.fileReadCorruptFile {}
        let preservedFuture = try Data(contentsOf: futureFile)
        assert(preservedFuture == futureData)
        print("Schema migration (v0/v1 minimal archive, format-2 without summaries, future rejection) passed")
    }

    private static func checkAtomicWritesAndLowDiskSpace() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("atomic-\(UUID().uuidString)")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }

        let file = root.appendingPathComponent("workspace.json")
        let pages = file.appendingPathExtension("pages")

        final class WriteRecorder: @unchecked Sendable {
            var optionsSeen: [Data.WritingOptions] = []
            var failAfter: Int?
            var count = 0
            func write(_ data: Data, to url: URL, options: Data.WritingOptions) throws {
                optionsSeen.append(options)
                count += 1
                if let limit = failAfter, count > limit {
                    throw CocoaError(.fileWriteOutOfSpace)
                }
                try data.write(to: url, options: options)
            }
        }

        let recorder = WriteRecorder()
        let archive = Archive(file: file) { data, url, options in
            try recorder.write(data, to: url, options: options)
        }

        let ws = Workspace(makeChannel(name: "General", turnCount: 40, draft: "Initial"))
        try archive.save(ws)
        assert(!recorder.optionsSeen.isEmpty)
        assert(
            recorder.optionsSeen.allSatisfy { $0.contains(.atomic) && $0.contains(.completeFileProtection) })
        let baselinePages = Set(try fs.contentsOfDirectory(atPath: pages.path))
        let baselineIndex = try Data(contentsOf: file)

        // Simulate low disk space after writing 1 new staged page (before index commit).
        recorder.count = 0
        recorder.failAfter = 1
        var updated = ws
        updated.channels[0].turns[0].workers[0].answer = "Changed page 0"
        updated.channels[0].turns[35].workers[0].answer = "Changed page 1"
        do {
            try archive.save(updated)
            fatalError("Expected out-of-space failure")
        } catch CocoaError.fileWriteOutOfSpace {}

        // Staged page must be cleaned up; committed index and pages remain byte-for-byte intact.
        let afterPageFail = Set(try fs.contentsOfDirectory(atPath: pages.path))
        assert(afterPageFail == baselinePages)
        let indexAfterPageFail = try Data(contentsOf: file)
        assert(indexAfterPageFail == baselineIndex)
        let intactAfterPageFail = try Archive(file: file).load()
        assert(intactAfterPageFail.channels[0].turns == ws.channels[0].turns)

        // Simulate low disk space specifically on the index write (all pages staged, index fails).
        recorder.count = 0
        recorder.failAfter = 2
        do {
            try archive.save(updated)
            fatalError("Expected out-of-space failure on index write")
        } catch CocoaError.fileWriteOutOfSpace {}
        let afterIndexFail = Set(try fs.contentsOfDirectory(atPath: pages.path))
        assert(afterIndexFail == baselinePages)
        let indexAfterIndexFail = try Data(contentsOf: file)
        assert(indexAfterIndexFail == baselineIndex)

        // Async enqueue under low disk space reports false without crashing.
        recorder.count = 0
        recorder.failAfter = 0
        let sem = DispatchSemaphore(value: 0)
        final class BoolBox: @unchecked Sendable { var value = true }
        let resultBox = BoolBox()
        archive.enqueue(updated) { success in
            resultBox.value = success
            sem.signal()
        }
        sem.wait()
        assert(!resultBox.value)

        // Once disk space returns, saving succeeds cleanly.
        recorder.failAfter = nil
        try archive.save(updated)
        let saved = try Archive(file: file).load()
        assert(saved.channels[0].turns[0].workers[0].answer == "Changed page 0")
        assert(saved.channels[0].turns[35].workers[0].answer == "Changed page 1")
        print(
            "Atomic writes and low disk space (page failure, index failure, async enqueue, recovery) passed")
    }

    private static func checkLazyLoadingAndLargeWorkspaceInvariants() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("lazy-\(UUID().uuidString)")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }

        let file = root.appendingPathComponent("workspace.json")
        var ws = Workspace(makeChannel(name: "General", turnCount: 64, draft: "Home"))
        for i in 1..<20 {
            var ch = makeChannel(name: "Room \(i)", turnCount: 64)
            // Room 3 has a saved reply target: lazy launch must eagerly load it so Workspace.restore() succeeds.
            if i == 3 {
                ch.address(ch.turns[0].workers[0].id)
                ch.draft = "Reply to worker"
            }
            ws.channels.append(ch)
        }
        try Archive(file: file).save(ws)

        let lazyArchive = Archive(file: file)
        let loaded = try lazyArchive.loadRecovering(lazyThreshold: 10)
        assert(loaded.recovery == nil)
        assert(lazyArchive.hasUnloadedChannels)
        assert(loaded.workspace.channels[0].turns.count == 64)
        assert(loaded.workspace.channels[3].turns.count == 64)  // eagerly loaded due to saved reply target
        assert(loaded.workspace.channels[5].turns.isEmpty)
        assert(loaded.workspace.channels[5].preview == "Room 5 answer 63")

        // Saving a draft-only edit while channels are unloaded must preserve unloaded pages
        // AND keep workspace.json.backup in sync with the latest draft.
        var edited = loaded.workspace
        edited.channels[0].draft = "Edited while others unloaded"
        try lazyArchive.save(edited)
        let backupData = try Data(contentsOf: lazyArchive.backupFile)
        assert(String(data: backupData, encoding: .utf8)?.contains("Edited while others unloaded") == true)

        // Appending a turn to an unloaded channel (Room 6) must preserve its existing 64 turns.
        var appended = edited
        var newWorker = Worker(title: "Blot", instructions: ["New task"])
        newWorker.phase = .finished
        newWorker.answer = "New answer"
        appended.channels[6].turns.append(Turn(prompt: "New task", workers: [newWorker]))
        try lazyArchive.save(appended)
        let afterAppend = try Archive(file: file).load()
        assert(afterAppend.channels[6].turns.count == 65)
        assert(Array(afterAppend.channels[6].turns.prefix(64)) == ws.channels[6].turns)

        // Duplicate page IDs in a corrupt index must not trap in load() or loadRecovering().
        var dupIndex = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        var dupPages = dupIndex["pages"] as! [[String]]
        dupPages[0].append(dupPages[0][0])
        dupIndex["pages"] = dupPages
        try JSONSerialization.data(withJSONObject: dupIndex).write(to: file)
        do {
            _ = try Archive(file: file).load()
            fatalError("Duplicate page ID was accepted by load()")
        } catch CocoaError.fileReadCorruptFile {}
        let recoveredDup = try Archive(file: file).loadRecovering()
        assert(recoveredDup.recovery?.droppedPages == 1)
        assert(recoveredDup.workspace.channels[0].turns == ws.channels[0].turns)
        assert(recoveredDup.workspace.channels[6].turns.count == 65)

        // Hydrate a single channel on demand from a fresh lazy load.
        let lazyArchive2 = Archive(file: file)
        let loaded2 = try lazyArchive2.loadRecovering(lazyThreshold: 10)
        guard let (room5Turns, room5Report) = lazyArchive2.loadTurns(for: loaded2.workspace.channels[5].id)
        else {
            fatalError("Expected Room 5 to be lazily loaded")
        }
        assert(room5Report == nil && room5Turns == ws.channels[5].turns)
        assert(lazyArchive2.loadTurns(for: loaded2.workspace.channels[5].id) == nil)

        // Hydrate all remaining channels and verify full equality.
        let (rest, restReport) = lazyArchive2.loadAllUnloaded()
        assert(restReport == nil && rest.count == 17 && !lazyArchive2.hasUnloadedChannels)
        for i in 1..<20 where i != 3 && i != 5 {
            if i == 6 {
                assert(rest[ws.channels[i].id]?.count == 65)
            } else {
                assert(rest[ws.channels[i].id] == ws.channels[i].turns)
            }
        }

        // Full strict reload verifies nothing was lost.
        let full = try Archive(file: file).load()
        assert(full.channels[0].draft == "Edited while others unloaded")
        for i in 0..<20 where i != 6 {
            assert(full.channels[i].turns == ws.channels[i].turns)
        }
        print(
            "Lazy channel loading, preview preservation, backup sync, duplicate-page recovery and partial-load saves passed"
        )
    }
}
