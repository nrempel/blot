import Foundation

enum ArchiveCompatibilityChecks {
    static func run() throws {
        try migrateConnections()
        for fixture in ["testflight-pr80", "d1"] {
            let source = URL(fileURLWithPath: "Tests/Fixtures/Archives/\(fixture)", isDirectory: true)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.copyItem(at: source, to: folder)

            let file = folder.appendingPathComponent("workspace.json")
            let pages = file.appendingPathExtension("pages")
            let index = try object(at: file)
            var expected = index["workspace"] as! [String: Any]
            var channels = expected["channels"] as! [[String: Any]]
            let pageIDs = index["pages"] as! [[String]]
            assert(pageIDs.count == channels.count)
            for i in channels.indices {
                channels[i]["turns"] = try pageIDs[i].flatMap { id in
                    try object(at: pages.appendingPathComponent(id).appendingPathExtension("json"))["turns"]
                        as! [[String: Any]]
                }
            }
            expected["channels"] = channels

            // Do not use recovery: an omitted required key must fail, not salvage a subset.
            let archive = Archive(file: file)
            let workspace = try archive.load(allowNew: false)
            try checkContent(workspace, against: expected, at: fixture)

            // Check a fresh save so history pages have to be encoded, not just reused.
            let roundTrip = Archive(file: folder.appendingPathComponent("round-trip.json"))
            try roundTrip.save(workspace)
            let reloaded = try roundTrip.load(allowNew: false)
            try checkContent(reloaded, against: expected, at: "\(fixture) after round trip")

            let page = try FileManager.default.contentsOfDirectory(atPath: pages.path).first!
            try FileManager.default.removeItem(at: pages.appendingPathComponent(page))
            do {
                _ = try Archive(file: file).load(allowNew: false)
                fatalError("\(fixture): missing history page was ignored")
            } catch let error as CocoaError where error.code == .fileReadCorruptFile {}
            print(
                "Historical archive \(fixture): preserved workspace and history through reload and fresh save"
            )
        }
    }

    private static func object(at file: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    }

    private static func checkContent(
        _ workspace: Workspace, against expected: [String: Any], at fixture: String
    ) throws {
        assert(workspace.channels.map(\.name) == ["Design", "Finance"], fixture)
        let design = workspace.channels[0]
        let finance = workspace.channels[1]
        assert(design.turns.isEmpty && design.draft == "Prepare the critique", fixture)
        assert(workspace.selected == finance.id, fixture)
        assert(finance.turns.map(\.prompt) == ["Draft a note to the landlord about the lease."], fixture)
        assert(
            finance.workers.map(\.answer) == ["Hi Alex, could you confirm the monthly rate for the studio?"],
            fixture)
        assert(finance.draft == "Compare the monthly rate with the annual renewal", fixture)
        assert(finance.savedDrafts?.map(\.text) == ["Ask about the notice period"], fixture)
        assert(finance.brief.count == 2 && finance.routines?.map(\.name) == ["Morning"], fixture)
        assert(workspace.deviceData?.calendars == ["fixture-studio-calendar"], fixture)
        assert(finance.deviceData == nil && finance.microsoft == nil, fixture)
        assert(finance.pinned && !finance.usesRecentMessages, fixture)
        assert(workspace.preferredModel == "fixture-preferred-model", fixture)

        var migrated = expected
        var channels = expected["channels"] as! [[String: Any]]
        migrated["deviceData"] = channels[1].removeValue(forKey: "deviceData")
        migrated["microsoft"] = channels[1].removeValue(forKey: "microsoft")
        migrated["channels"] = channels
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(workspace))
        preserves(migrated, in: encoded, at: fixture)
    }

    private static func migrateConnections() throws {
        let first = UUID()
        let second = UUID()
        let sentry = URL(string: "https://mcp.sentry.dev")!
        let linear = URL(string: "https://mcp.linear.app/mcp")!
        var legacy = Channel(name: "Legacy")
        legacy.deviceData = DeviceDataGrant(calendars: ["personal", "work"], lists: ["weekly"])
        legacy.google = first
        legacy.gmail = first
        legacy.microsoft = second
        legacy.connections = [.init(id: first, endpoint: sentry)]
        var other = Channel(name: "Other")
        other.deviceData = DeviceDataGrant(calendars: ["work"], lists: ["errands", "weekly"])
        other.google = second
        other.gmail = first
        other.connections = [.init(id: first, endpoint: sentry), .init(id: second, endpoint: linear)]
        other.connectionsDisabled = true
        var workspace = Workspace(legacy)
        workspace.channels.append(other)
        workspace.deviceData = DeviceDataGrant(calendars: ["work"], lists: ["today"])
        workspace.microsoft = first
        workspace.bind(first, at: sentry)

        var restored = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(workspace))
        try restored.restore()
        assert(
            restored.deviceData
                == DeviceDataGrant(calendars: ["work", "personal"], lists: ["today", "weekly", "errands"]))
        assert(restored.connections?.map(\.id) == [first, second])
        assert(restored.gmail == first && restored.microsoft == first && restored.google == nil)
        assert(restored.connectorChannel(legacy.id) != nil && restored.connectorChannel(other.id) == nil)
        assert(
            restored.channels.allSatisfy { $0.deviceData == nil && $0.connections == nil && $0.gmail == nil })
        restored.deviceData = nil
        restored.gmail = nil
        restored.unbind(first)
        try restored.restore()
        assert(
            restored.deviceData == nil && restored.gmail == nil && restored.connections?.map(\.id) == [second]
        )

        var empty = Workspace()
        try empty.restore()
        assert(empty.deviceData == nil && empty.connections == nil && empty.microsoft == nil)
        workspace.selected = UUID()
        do {
            try workspace.restore()
            fatalError("Invalid workspace restored")
        } catch let error as CocoaError where error.code == .fileReadCorruptFile {}
        assert(workspace.channels.first?.deviceData == legacy.deviceData)
        print("Legacy connector grants migrate once, without selecting a conflicting account")
    }

    private static func preserves(_ old: Any, in current: Any, at path: String) {
        if let old = old as? [String: Any], let current = current as? [String: Any] {
            // Allow newly added defaults, but never silently drop or replace saved values.
            for (key, value) in old {
                guard let saved = current[key] else { fatalError("Missing \(path).\(key)") }
                preserves(value, in: saved, at: "\(path).\(key)")
            }
        } else if let old = old as? [Any], let current = current as? [Any] {
            assert(old.count == current.count, "Changed count at \(path)")
            for (i, pair) in zip(old, current).enumerated() {
                preserves(pair.0, in: pair.1, at: "\(path)[\(i)]")
            }
        } else {
            assert((old as? NSObject)?.isEqual(current) == true, "Changed value at \(path)")
        }
    }
}
