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
        try checkReviewFindings()
        try checkDeferredHistory()
    }

    @MainActor static func runStore() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        defer { try? fs.removeItem(at: root) }
        // Find where this account keeps its index, then replace it with a large workspace.
        let first = Store(localFolder: root)
        first.channel.draft = "Find me"
        assert(first.save())
        let found = fs.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.first { $0.lastPathComponent == "workspace.json" }
        guard let file = found else { fatalError("No workspace index") }
        var ws = Workspace(makeChannel(name: "General", turnCount: 64, draft: "Home"))
        for i in 1..<40 { ws.channels.append(makeChannel(name: "Room \(i)", turnCount: 64)) }
        ws.channels[7].turns[9].workers[0].phase = .blocked
        ws.channels[7].turns[9].workers[0].note = "Approve the plan"
        ws.channels[8].savedItems = [BriefItem(kind: .commitment, text: "Call back", due: Date())]
        ws.channels[9].sharingGrant = UUID()
        try Archive(file: file).save(ws)

        // Launch, the sidebar, previews and a running answer never read deferred history.
        let store = Store(localFolder: root)
        assert(store.state.channels.filter(\.turnsDeferred).count == 37)
        assert(!store.state.channels[7].turnsDeferred && !store.state.channels[8].turnsDeferred)
        let sidebar = store.state.sidebar(at: Date())
        assert(sidebar.attention.contains { $0.id.channelID == ws.channels[7].id })
        assert(sidebar.attention.contains { $0.id.channelID == ws.channels[8].id })
        for channel in store.state.channels { _ = store.sidebarPreview(for: channel) }
        assert(store.sidebarPreview(for: store.state.channels[5]) == "Room 5 answer 63")
        _ = store.state.catchUpCount
        _ = store.state.scheduledReads(at: Date())
        _ = store.state.update(UUID(), generation: UUID()) { $0.note = "Not here" }
        store.draft = "Typing in the open channel"
        assert(store.save() && store.deferredLoads == 0)

        // Opening a deferred channel shows all of it. Asking there keeps every earlier page.
        store.open(ws.channels[5].id)
        assert(store.deferredLoads == 1 && store.channel.turns == ws.channels[5].turns)
        store.state.channels[5].draft = "One more question"
        _ = store.state.channels[5].submit()
        assert(store.save() && store.channel.turns.count == 65)
        // Search reads only channels that allow it.
        store.ensureChannelsLoaded(where: \.allowsSidebarSearch)
        assert(store.deferredLoads == 2)
        assert(!SidebarSearch(store.state, query: "Room 9 answer 12").matches().isEmpty)
        // A reminder for an unopened channel still resolves to its request.
        let reminder = ws.channels[20].turns[4].id
        assert(store.state.reminderDestination(reminder) == .request(channel: ws.channels[20].id))
        // Clearing and deleting report and remove the whole deferred history.
        store.open(ws.channels[30].id)
        assert(store.erase(.delete, in: ws.channels[30].id))
        store.open(ws.channels[31].id)
        assert(store.erase(.clear, in: ws.channels[31].id))
        assert(store.save())

        let saved = try Archive(file: file).load()
        assert(saved.channels.count == 39 && !saved.channels.contains { $0.id == ws.channels[30].id })
        for channel in saved.channels {
            guard let original = ws.channels.first(where: { $0.id == channel.id }) else { fatalError() }
            switch original.name {
            case "Room 5":
                assert(Array(channel.turns.prefix(64)) == original.turns && channel.turns.count == 65)
            case "Room 31": assert(channel.turns.isEmpty)
            case "Room 7": assert(channel.turns.count == 64)
            default: assert(channel.turns == original.turns)
            }
        }
        let pages = try fs.contentsOfDirectory(atPath: file.appendingPathExtension("pages").path)
        assert(pages.count == 38 * 2 + 1)
        print("Store launch, sidebar, search, reminders, clear and delete handle deferred history")
    }

    private static func ok(_ condition: Bool) { assert(condition) }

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
        let indexBeforeRecovery = try Data(contentsOf: file)
        let truncatedBytes = Data(originalPageData.prefix(originalPageData.count / 3))
        try truncatedBytes.write(to: badPageURL)

        let fresh1 = Archive(file: file)
        let res1 = try fresh1.loadRecovering()
        guard let report1 = res1.recovery else { fatalError("Expected recovery report for truncated page") }
        // The damaged page and the index that still named it are both copied first.
        assert(report1.droppedPages == 1 && report1.backups.count == 2)
        let backup1 = try Data(contentsOf: report1.backups[0])
        assert(backup1 == truncatedBytes)
        let indexCopy1 = try Data(contentsOf: report1.backups[1])
        assert(indexCopy1 == indexBeforeRecovery)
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
        assert(report2.droppedPages == 1 && report2.backups.count == 2)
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
        assert(loaded.workspace.channels.filter(\.turnsDeferred).count == 18)
        assert(loaded.workspace.channels[0].turns.count == 64)
        assert(loaded.workspace.channels[3].turns.count == 64)  // eagerly loaded due to saved reply target
        assert(loaded.workspace.channels[5].turnsDeferred && !loaded.workspace.channels[3].turnsDeferred)
        assert(loaded.workspace.channels[5].preview == "Room 5 answer 63")
        assert(lazyArchive.deferredLoads == 0)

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
        let room5 = loaded2.workspace.channels[5]
        assert(room5.turnsDeferred && lazyArchive2.deferredLoads == 0)
        assert(room5.turns == ws.channels[5].turns && lazyArchive2.deferredLoads == 1)
        assert(room5.turns == ws.channels[5].turns && lazyArchive2.deferredLoads == 1)
        assert(lazyArchive2.drainNotices().recovery == nil)

        // Hydrate all remaining channels and verify full equality.
        for i in 1..<20 where i != 3 && i != 5 {
            if i == 6 {
                assert(loaded2.workspace.channels[i].turns.count == 65)
            } else {
                assert(loaded2.workspace.channels[i].turns == ws.channels[i].turns)
            }
        }
        assert(lazyArchive2.deferredLoads == 18)
        // A save of the still-deferred snapshot keeps every page, loaded or not.
        try lazyArchive2.save(loaded2.workspace)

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

    /// Each block reproduces one review finding against the only copy of a person's history.
    private static func checkReviewFindings() throws {
        let fs = FileManager.default
        let base = fs.temporaryDirectory.appendingPathComponent("review-\(UUID().uuidString)")
        defer { try? fs.removeItem(at: base) }
        var failures: [String] = []
        func expect(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }
        func fresh(_ name: String) throws -> URL {
            let root = base.appendingPathComponent(name)
            try fs.createDirectory(at: root, withIntermediateDirectories: true)
            return root.appendingPathComponent("workspace.json")
        }
        func quiet() -> Workspace {
            var ws = Workspace(makeChannel(name: "General", turnCount: 40, draft: "Home"))
            ws.channels.append(makeChannel(name: "Studio", turnCount: 40))
            ws.channels.append(makeChannel(name: "Travel", turnCount: 40))
            return ws
        }
        func pageLists(_ file: URL) throws -> [[String]] {
            let index = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            return index["pages"] as! [[String]]
        }
        func corruptCopies(_ file: URL) throws -> [URL] {
            let folder = file.deletingLastPathComponent()
            return try fs.contentsOfDirectory(atPath: folder.path).filter { $0.contains(".corrupt") }
                .map { folder.appendingPathComponent($0) }
        }
        func answered(_ prompt: String) -> Turn {
            var worker = Worker(title: "Blot", instructions: [prompt])
            worker.phase = .finished
            worker.answer = "Answer to " + prompt
            return Turn(prompt: prompt, workers: [worker])
        }

        // 1. A second save after appending to a deferred channel must keep its earlier pages.
        do {
            let file = try fresh("append-twice")
            let ws = quiet()
            try Archive(file: file).save(ws)
            let archive = Archive(file: file)
            var state = try archive.loadRecovering(lazyThreshold: 1).workspace
            state.channels[2].turns.append(answered("Late question"))
            try archive.save(state)
            let last = state.channels[2].turns.count - 1
            state.channels[2].turns[last].workers[0].answer = "Edited answer"
            try archive.save(state)
            let saved = try Archive(file: file).load()
            expect(saved.channels[2].turns.count == 41, "second save after append dropped deferred history")
            expect(
                Array(saved.channels[2].turns.prefix(40)) == ws.channels[2].turns,
                "append to a deferred channel rewrote its earlier pages")
            expect(
                saved.channels[2].turns.last?.workers[0].answer == "Edited answer", "edited turn not saved")
        }

        // 2. A strict reload on the same archive must not turn deferred channels into empty ones.
        do {
            let file = try fresh("strict-after-lazy")
            let ws = quiet()
            try Archive(file: file).save(ws)
            let archive = Archive(file: file)
            var state = try archive.loadRecovering(lazyThreshold: 1).workspace
            _ = try archive.load()
            state.channels[0].draft = "Typed after a verification reload"
            try archive.save(state)
            let saved = try Archive(file: file).load()
            expect(
                saved.channels[1].turns == ws.channels[1].turns
                    && saved.channels[2].turns == ws.channels[2].turns,
                "saving a lazily loaded workspace after load() erased deferred channels")
        }

        // 3. An index written before summaries existed must keep blocked and running work visible.
        do {
            let file = try fresh("no-summaries")
            var ws = quiet()
            ws.channels[1].turns[5].workers[0].phase = .blocked
            ws.channels[1].turns[5].workers[0].note = "Approve the draft"
            ws.channels[2].turns[7].workers[0].phase = .running
            let writer = Archive(file: file)
            try writer.save(ws)
            var index = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            index.removeValue(forKey: "summaries")
            try JSONSerialization.data(withJSONObject: index).write(to: file)
            try fs.removeItem(at: writer.backupFile)
            let loaded = try Archive(file: file).loadRecovering(lazyThreshold: 1).workspace
            expect(
                loaded.attention(at: Date()).contains { $0.id.channelID == ws.channels[1].id },
                "blocked work in an index without summaries vanished from Needs you")
            expect(
                loaded.channels[2].turns.count == 40
                    && loaded.channels[2].turns[7].workers[0].phase == .paused,
                "running work in an index without summaries was not reconciled at launch")
        }

        // 4. Every reader sees the full history of a deferred channel.
        do {
            let file = try fresh("readers")
            var ws = quiet()
            ws.channels[2].sharingGrant = UUID()
            try Archive(file: file).save(ws)
            let loaded = try Archive(file: file).loadRecovering(lazyThreshold: 1).workspace
            let turn = ws.channels[1].turns[3].id
            expect(
                loaded.reminderDestination(turn) == .request(channel: ws.channels[1].id),
                "a reminder for a deferred channel resolved as unavailable")
            expect(
                loaded.results(in: loaded.channels[0].id, matching: "Travel answer 17").count == 1,
                "shared answers in a deferred channel were not found")
            expect(
                !SidebarSearch(loaded, query: "Travel answer 17").matches().isEmpty,
                "sidebar search skipped a deferred channel")
            expect(loaded.channels[1].workers.count == 40, "workers of a deferred channel were not listed")
            let exported = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(loaded))
            expect(
                exported.channels[1].turns == ws.channels[1].turns,
                "encoding a workspace left out the history of a deferred channel")
            var removing = loaded
            let removed = removing.channels[1].turns
            removing.remove(ws.channels[1].id)
            expect(removed.count == 40, "deleting a deferred channel did not report its turns")
        }

        // 5. Recovery in one channel must not silently drop valid turns elsewhere.
        do {
            let file = try fresh("sanitize")
            var ws = quiet()
            ws.channels[0].turns.insert(Turn(prompt: "A note with no reply", workers: []), at: 3)
            try Archive(file: file).save(ws)
            let bad = file.appendingPathExtension("pages").appendingPathComponent(
                try pageLists(file)[1][1] + ".json")
            try Data("{".utf8).write(to: bad)
            let loaded = try Archive(file: file).loadRecovering()
            expect(loaded.recovery?.droppedPages == 1, "corrupt page was not reported")
            expect(
                loaded.workspace.channels[0].turns == ws.channels[0].turns,
                "recovery removed a valid turn from an undamaged channel")
            let saved = try Archive(file: file).load()
            expect(
                saved.channels[0].turns == ws.channels[0].turns,
                "recovery saved an undamaged channel with a turn missing")
        }

        // 6. A damaged backup index is copied before page rebuild replaces it.
        do {
            let file = try fresh("backup-copy")
            let archive = Archive(file: file)
            try archive.save(quiet())
            let whole = try Data(contentsOf: archive.backupFile)
            let cut = Data(whole.prefix(whole.count / 2))
            try cut.write(to: archive.backupFile)
            try Data("not json".utf8).write(to: file)
            let loaded = try Archive(file: file).loadRecovering()
            expect(loaded.workspace.channels.count == 3, "page rebuild lost a channel")
            let copies = try corruptCopies(file).map { try Data(contentsOf: $0) }
            expect(copies.contains(cut), "damaged workspace.json.backup was replaced without a .corrupt copy")
        }

        // 7. Relaunching while the repaired index cannot be written keeps one copy per damaged file.
        do {
            let file = try fresh("repeat")
            try Archive(file: file).save(quiet())
            let bad = file.appendingPathExtension("pages").appendingPathComponent(
                try pageLists(file)[1][0] + ".json")
            try Data("{".utf8).write(to: bad)
            let before = try Data(contentsOf: file)
            var copies: [Int] = []
            for _ in 0..<3 {
                let full = Archive(file: file) { data, destination, options in
                    guard destination.lastPathComponent.contains(".corrupt") else {
                        throw CocoaError(.fileWriteOutOfSpace)
                    }
                    try data.write(to: destination, options: options)
                }
                let loaded = try full.loadRecovering()
                expect(loaded.recovery?.droppedPages == 1, "damaged page not reported on relaunch")
                copies.append(try corruptCopies(file).count)
            }
            expect(
                copies[0] > 0 && copies[2] == copies[0],
                "each relaunch added another .corrupt copy of the same bytes")
            expect(try Data(contentsOf: file) == before, "failed repair changed the committed index")
        }

        // 8. A deferred channel never shows a draft or notice that no longer exists.
        do {
            let file = try fresh("preview")
            var ws = quiet()
            ws.channels[2].draft = "Half a thought"
            let archive = Archive(file: file)
            try archive.save(ws)
            ws.channels[2].draft = ""
            try archive.save(ws)
            let loaded = try Archive(file: file).loadRecovering(lazyThreshold: 1).workspace
            expect(
                loaded.channels[2].preview == "Travel answer 39",
                "deferred channel showed a stale preview: " + loaded.channels[2].preview)
            expect(
                loaded.channels[1].preview == "Studio answer 39", "deferred channel showed another preview")
        }

        // 9. A backup written by a newer version is never replaced by a rebuild.
        do {
            let file = try fresh("newer-backup")
            let archive = Archive(file: file)
            try archive.save(quiet())
            var index = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            index["format"] = 3
            let newer = try JSONSerialization.data(withJSONObject: index)
            try newer.write(to: archive.backupFile)
            try Data("not json".utf8).write(to: file)
            do {
                _ = try Archive(file: file).loadRecovering()
                expect(false, "a newer backup index was ignored and rebuilt over")
            } catch {}
            expect(try Data(contentsOf: archive.backupFile) == newer, "a newer backup index was overwritten")
        }

        // 10. A page that cannot be read right now is not damage. Refuse to load and change nothing.
        do {
            let file = try fresh("unreadable")
            try Archive(file: file).save(quiet())
            let pages = file.appendingPathExtension("pages")
            let locked = try pageLists(file)[0][0] + ".json"
            let names = Set(try fs.contentsOfDirectory(atPath: pages.path))
            let index = try Data(contentsOf: file)
            let archive = Archive(
                file: file,
                readData: { url in
                    if url.lastPathComponent == locked { throw CocoaError(.fileReadNoPermission) }
                    return try Data(contentsOf: url)
                })
            do {
                _ = try archive.loadRecovering()
                expect(false, "an unreadable page was dropped as if it were corrupt")
            } catch {}
            expect(try corruptCopies(file).isEmpty, "an unreadable page was reported as damaged")
            expect(
                try Data(contentsOf: file) == index
                    && Set(try fs.contentsOfDirectory(atPath: pages.path)) == names,
                "an unreadable page changed the archive")
            let later = try Archive(file: file).load()
            expect(later.channels[0].turns.count == 40, "history was lost after a temporary read failure")
        }

        // 11. Nothing is replaced when the copy of a damaged file cannot be written.
        do {
            let file = try fresh("no-room-for-copy")
            try Archive(file: file).save(quiet())
            let pages = file.appendingPathExtension("pages")
            let bad = pages.appendingPathComponent(try pageLists(file)[1][0] + ".json")
            try Data("{".utf8).write(to: bad)
            let names = Set(try fs.contentsOfDirectory(atPath: pages.path))
            let index = try Data(contentsOf: file)
            let archive = Archive(file: file) { data, destination, options in
                if destination.lastPathComponent.contains(".corrupt") {
                    throw CocoaError(.fileWriteOutOfSpace)
                }
                try data.write(to: destination, options: options)
            }
            do {
                _ = try archive.loadRecovering()
                expect(false, "recovery continued without a copy of the damaged page")
            } catch {}
            expect(
                try Data(contentsOf: file) == index
                    && Set(try fs.contentsOfDirectory(atPath: pages.path)) == names,
                "recovery replaced files without a copy of the damaged page")
        }

        // 12. An index cut inside a multi-byte character is damage, not a reason to lock the workspace.
        do {
            func cut(_ file: URL) throws {
                let data = try Data(contentsOf: file)
                let mark = data.range(of: Data("Caf".utf8))!
                try data.prefix(mark.upperBound + 1).write(to: file)
            }
            let file = try fresh("cut-character")
            var ws = quiet()
            ws.channels[0].draft = "Café at noon"
            try Archive(file: file).save(ws)
            try cut(file)
            let archive = Archive(file: file)
            let result = try? archive.loadRecovering(lazyThreshold: 1)
            expect(
                result?.workspace.channels[0].draft == "Café at noon"
                    && result?.workspace.channels[1].turns == ws.channels[1].turns,
                "an index cut inside a character locked the workspace instead of using the backup")
            expect(
                result?.recovery?.backups.count == 1, "the cut index was not copied before it was replaced")

            let legacy = try fresh("cut-character-legacy")
            var old = quiet()
            old.channels[2].draft = "Café at noon"
            try JSONEncoder().encode(old).write(to: legacy)
            try cut(legacy)
            let salvaged = try? Archive(file: legacy).loadRecovering(lazyThreshold: nil)
            expect(
                salvaged?.workspace.channels.count == 2
                    && salvaged?.workspace.channels[1].turns == old.channels[1].turns,
                "a single-file archive cut inside a character lost its complete channels")

            // Nesting too deep to parse is still refused, and nothing is written.
            let deep = try fresh("too-deep")
            try Archive(file: deep).save(quiet())
            let nested = Data((String(repeating: "[", count: 200) + String(repeating: "]", count: 200)).utf8)
            try nested.write(to: deep)
            let before = Set(try fs.contentsOfDirectory(atPath: deep.deletingLastPathComponent().path))
            do {
                _ = try Archive(file: deep).loadRecovering(lazyThreshold: 1)
                expect(false, "an index nested too deeply was loaded")
            } catch {}
            expect(
                try Data(contentsOf: deep) == nested
                    && Set(try fs.contentsOfDirectory(atPath: deep.deletingLastPathComponent().path))
                        == before,
                "refusing a deeply nested index wrote to disk")
        }

        for failure in failures { FileHandle.standardError.write(Data(("FAILED: " + failure + "\n").utf8)) }
        assert(failures.isEmpty)
        print("Deferred history, recovery copies, read failures and preview checks passed")
    }

    private static func checkDeferredHistory() throws {
        let fs = FileManager.default
        let base = fs.temporaryDirectory.appendingPathComponent("deferred-\(UUID().uuidString)")
        defer { try? fs.removeItem(at: base) }
        func fresh(_ name: String) throws -> URL {
            let root = base.appendingPathComponent(name)
            try fs.createDirectory(at: root, withIntermediateDirectories: true)
            return root.appendingPathComponent("workspace.json")
        }
        func quiet() -> Workspace {
            var ws = Workspace(makeChannel(name: "General", turnCount: 40, draft: "Home"))
            ws.channels.append(makeChannel(name: "Studio", turnCount: 70))
            ws.channels.append(makeChannel(name: "Travel", turnCount: 40))
            return ws
        }
        func pageLists(_ file: URL) throws -> [[String]] {
            let index = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            return index["pages"] as! [[String]]
        }
        final class Gate: @unchecked Sendable {
            private let lock = NSLock()
            private var name: String?
            var blocked: String? {
                get { lock.withLock { name } }
                set { lock.withLock { name = newValue } }
            }
        }

        // A deferred page that cannot be read yet: show what can be read, refuse to save over
        // the rest, and merge once the page is readable again.
        do {
            let file = try fresh("unreadable-later")
            let ws = quiet()
            try Archive(file: file).save(ws)
            let lists = try pageLists(file)
            let gate = Gate()
            gate.blocked = lists[1][1] + ".json"
            let archive = Archive(
                file: file,
                readData: { url in
                    if url.lastPathComponent == gate.blocked { throw CocoaError(.fileReadNoPermission) }
                    return try Data(contentsOf: url)
                })
            var state = try archive.loadRecovering(lazyThreshold: 1).workspace
            assert(state.channels[1].turnsDeferred && state.channels[1].turns.count == 38)
            assert(archive.drainNotices().unreadable && !archive.drainNotices().unreadable)
            // Still deferred: a save keeps the committed pages.
            state.channels[0].draft = "Typed while a page was unreadable"
            try archive.save(state)
            ok(try pageLists(file)[1] == lists[1])
            // A new turn on top of the partial history cannot replace the unread page.
            state.channels[1].draft = "Asked while a page was unreadable"
            _ = state.channels[1].submit()
            assert(!state.channels[1].turnsDeferred && state.channels[1].turns.count == 39)
            let index = try Data(contentsOf: file)
            do {
                try archive.save(state)
                fatalError("Saved over history that could not be read")
            } catch CocoaError.fileReadNoPermission {}
            ok(try Data(contentsOf: file) == index)
            ok(try Archive(file: file).load().channels[1].turns == ws.channels[1].turns)
            gate.blocked = nil
            try archive.save(state)
            let saved = try Archive(file: file).load()
            assert(saved.channels[1].turns.count == 71)
            assert(Array(saved.channels[1].turns.prefix(70)) == ws.channels[1].turns)
            assert(saved.channels[1].turns[70].prompt == "Asked while a page was unreadable")
            // Memory still holds the partial view. Later saves keep merging with the saved pages.
            state.channels[1].turns[38].workers[0].answer = "Answered after the page came back"
            try archive.save(state)
            try archive.save(state)
            let again = try Archive(file: file).load()
            assert(again.channels[1].turns.count == 71)
            assert(Array(again.channels[1].turns.prefix(70)) == ws.channels[1].turns)
            assert(again.channels[1].turns[70].workers[0].answer == "Answered after the page came back")
            // A request added on top of the partial view and then taken back stays gone.
            state.channels[1].draft = "Asked and then taken back"
            _ = state.channels[1].submit()
            try archive.save(state)
            let taken = state.channels[1].turns.removeLast().id
            try archive.save(state)
            try archive.save(state)
            let without = try Archive(file: file).load()
            assert(
                without.channels[1].turns.count == 71
                    && !without.channels[1].turns.contains { $0.id == taken })
            assert(Array(without.channels[1].turns.prefix(70)) == ws.channels[1].turns)
            // Removing a request the person could see removes it. The unseen page stays.
            let removed = state.channels[1].turns.remove(at: 0).id
            try archive.save(state)
            let trimmed = try Archive(file: file).load()
            assert(
                trimmed.channels[1].turns.count == 70
                    && !trimmed.channels[1].turns.contains { $0.id == removed })
            assert(Array(trimmed.channels[1].turns[31..<63]) == Array(ws.channels[1].turns[32..<64]))
            // Clearing the conversation replaces the channel, so nothing is kept.
            state.channels[1] = Channel(id: state.channels[1].id, name: "Studio")
            try archive.save(state)
            let cleared = try Archive(file: file).load()
            assert(cleared.channels[1].turns.isEmpty && cleared.channels[2].turns == ws.channels[2].turns)
            ok(
                try fs.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).allSatisfy {
                    !$0.contains(".corrupt")
                })
        }

        // A damaged deferred page is copied, reported once and dropped without touching the rest.
        do {
            let file = try fresh("damaged-later")
            let ws = quiet()
            try Archive(file: file).save(ws)
            let bad = file.appendingPathExtension("pages").appendingPathComponent(
                try pageLists(file)[1][1] + ".json")
            try Data("{".utf8).write(to: bad)
            let archive = Archive(file: file)
            let state = try archive.loadRecovering(lazyThreshold: 1).workspace
            assert(state.channels[1].turnsDeferred && archive.drainNotices().recovery == nil)
            assert(state.channels[1].turns.count == 38)
            let notices = archive.drainNotices()
            assert(notices.recovery?.droppedPages == 1 && notices.recovery?.backups.count == 1)
            let copy = try Data(contentsOf: notices.recovery!.backups[0])
            assert(copy == Data("{".utf8) && archive.drainNotices().recovery == nil)
            try archive.save(state)
            let saved = try Archive(file: file).load()
            assert(saved.channels[1].turns.count == 38 && saved.channels[2].turns == ws.channels[2].turns)
            assert(saved.channels[1].preview == "Studio answer 69")
        }

        // Readers on other threads and queued saves never deadlock or see partial history.
        do {
            let file = try fresh("threads")
            var ws = quiet()
            for i in 0..<12 { ws.channels.append(makeChannel(name: "Room \(i)", turnCount: 70)) }
            try Archive(file: file).save(ws)
            let archive = Archive(file: file)
            let state = try archive.loadRecovering(lazyThreshold: 1).workspace
            let expected = ws.channels.map(\.turns)
            let done = DispatchSemaphore(value: 0)
            for round in 0..<8 {
                var edited = state
                edited.channels[0].draft = "Draft \(round)"
                archive.enqueue(edited) { success in
                    assert(success)
                    done.signal()
                }
            }
            DispatchQueue.concurrentPerform(iterations: 64) { i in
                let channel = 1 + i % (state.channels.count - 1)
                assert(state.channels[channel].turns == expected[channel])
            }
            for _ in 0..<8 { done.wait() }
            assert(archive.deferredLoads == state.channels.count - 1)
            let saved = try Archive(file: file).load()
            assert(saved.channels[0].draft == "Draft 7" && saved.channels.map(\.turns) == expected)
        }

        // A snapshot taken before a channel was opened and edited cannot roll its pages back.
        do {
            let file = try fresh("stale-snapshot")
            let ws = quiet()
            try Archive(file: file).save(ws)
            let archive = Archive(file: file)
            let stale = try archive.loadRecovering(lazyThreshold: 1).workspace
            var current = stale
            current.channels[2].draft = "A later question"
            _ = current.channels[2].submit()
            try archive.save(current)
            try archive.save(stale)
            let saved = try Archive(file: file).load()
            assert(saved.channels[2].turns.count == 41 && saved.channels[1].turns == ws.channels[1].turns)
            // Another archive reading the same value saves its whole history, not an empty channel.
            let copy = try fresh("copy")
            try Archive(file: copy).save(stale)
            ok(try Archive(file: copy).load().channels[1].turns == ws.channels[1].turns)
        }
        print("Deferred history survives unreadable and damaged pages, threads and stale snapshots")
    }
}
