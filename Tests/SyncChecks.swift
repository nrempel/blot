import Foundation

/// One simulated device: a workspace, its journal file and a shared in-memory store.
@MainActor final class SyncDevice {
    var state: Workspace
    let file: URL
    let backend: InMemorySyncBackend
    var session: SyncSession
    var clock: Date
    var applied = 0
    var cleared = [UUID]()
    var acceptsChanges = true

    init(_ state: Workspace = Workspace(), backend: InMemorySyncBackend, at clock: Date) {
        self.state = state
        self.backend = backend
        self.clock = clock
        file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-sync.json")
        session = SyncSession(file: file, backend: backend)
    }

    func relaunch() { session = SyncSession(file: file, backend: backend) }

    func sync() async {
        await session.sync(
            read: { self.state },
            apply: { outcome in
                guard self.acceptsChanges else { return false }
                self.state = outcome.state
                self.applied += 1
                self.cleared += outcome.removedReminders
                return true
            }, now: { self.clock })
    }

    @discardableResult func ask(_ text: String, in channel: Int = 0, answer: String? = "Done") -> Worker {
        state.channels[channel].draft = text
        let worker = state.channels[channel].submit()!
        if let answer {
            assert(
                state.update(worker.id, generation: worker.generation) {
                    $0.answer = answer
                    $0.phase = .finished
                    $0.note = "Finished"
                })
        }
        return worker
    }

    func channel(_ name: String) -> Channel? { state.channels.first { $0.name == name } }
    func remove() { try? FileManager.default.removeItem(at: file) }
}

@MainActor enum SyncChecks {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func object(_ record: SyncRecord) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: record.payload)) as? [String: Any] ?? [:]
    }

    static func pair(_ first: Workspace = Workspace()) async throws -> (
        SyncDevice, SyncDevice, InMemorySyncBackend
    ) {
        let backend = InMemorySyncBackend()
        let a = SyncDevice(first, backend: backend, at: start)
        let b = SyncDevice(backend: backend, at: start.addingTimeInterval(10))
        try await a.session.enable()
        try await b.session.enable()
        await a.sync()
        await b.sync()
        await a.sync()
        return (a, b, backend)
    }

    static func settle(_ devices: SyncDevice...) async {
        for _ in 0..<3 {
            for device in devices {
                device.clock.addTimeInterval(1)
                await device.sync()
            }
        }
    }

    static func run() async throws {
        try await optIn()
        try await history()
        try await secrets()
        try await drafts()
        try await deletions()
        try await archive()
        try await evolution()
        try await legacyChannelIcons()
        try await offline()
        try await ownership()
        try await turningOff()
        try await integrity()
        try await boundaries()
        try await convergence()
    }

    static func legacyChannelIcons() async throws {
        var first = Workspace()
        let channel = Channel(name: "Notes")
        first.channels.append(channel)
        let (a, b, backend) = try await pair(first)
        defer {
            a.remove()
            b.remove()
        }
        let name = SyncRecord.name(.channel, channel.id)
        let indexA = a.state.channels.firstIndex { $0.id == channel.id }!
        let indexB = b.state.channels.firstIndex { $0.id == channel.id }!
        a.state.channels[indexA].icon = "leaf.fill"

        // The rename won from a build that had never received the icon edit.
        var renamed = await backend.stored.first { $0.name == name }!
        let base = renamed.stamp
        var fields = object(renamed)
        assert(fields["icon"] == nil)
        fields["name"] = "Garden notes"
        renamed.payload = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        renamed.stamp = SyncStamp(time: Int64(a.clock.timeIntervalSince1970 * 1000) + 100_000, device: UUID())
        let rejected = try await backend.save([SyncChange(record: renamed, base: base)])
        assert(rejected.isEmpty)
        await settle(a, b)
        assert(a.channel("Garden notes")?.icon == "leaf.fill")
        assert(b.channel("Garden notes")?.icon == "leaf.fill")
        let stored = await backend.stored.first { $0.name == name }!
        assert(object(stored)["icon"] as? String == "leaf.fill")

        // Simulate an older device whose cursor and base already cover the stored icon.
        var legacy = b.session.journal!
        b.state.channels[indexB].icon = nil
        let payload = SyncProjection(b.state).items[name]!.payload
        legacy.entries[name]?.digest = SyncFields.digest(payload)
        legacy.entries[name]?.extra = Data(#"{"color":"ink","icon":"leaf.fill"}"#.utf8)
        try JSONEncoder().encode(legacy).write(to: b.file)
        b.relaunch()
        let saves = await backend.saves
        await b.sync()
        assert(b.channel("Garden notes")?.icon == "leaf.fill")
        assert(b.session.journal?.entries[name]?.extra == Data(#"{"color":"ink"}"#.utf8))
        let savesAfterUpgrade = await backend.saves
        assert(savesAfterUpgrade == saves && b.session.pendingUploads == 0)
        print("Channel icons survive older-client renames and restore from upgraded journals")
    }

    static func boundaries() async throws {
        let (a, b, backend) = try await pair()
        defer {
            a.remove()
            b.remove()
        }
        await settle(a, b)
        let home = a.state.channels[0].id
        func onB(_ id: UUID) -> Int { b.state.channels.firstIndex { $0.id == id }! }

        // A request stays on the device until its work settles.
        let running = a.ask("Plan the launch", answer: nil)
        await settle(a, b)
        var stored = await backend.stored
        assert(!stored.contains { $0.kind == .turn || $0.kind == .worker })
        assert(b.state.channels[onB(home)].turns.isEmpty)
        assert(
            a.state.update(running.id, generation: running.generation) {
                $0.answer = "Launch plan"
                $0.phase = .finished
            })

        // A specialist's task and a history opt-out keep their meaning on the other device.
        let apart = a.ask("Review the contract")
        let t = a.state.channels[0].turns.firstIndex { $0.workers.contains { $0.id == apart.id } }!
        a.state.channels[0].turns[t].workers[0].specialist = Specialist(
            name: "Counsel", role: "Review contracts")
        a.state.channels[0].recentMessages = false
        await settle(a, b)
        let received = b.state.channels[onB(home)]
        assert(received.turns.count == 2 && received.recentMessages == false && !received.usesRecentMessages)
        let copy = received.turns.flatMap(\.workers).first { $0.id == apart.id }!
        assert(copy.specialist?.name == "Counsel" && copy.phase == .finished && !copy.isConversationContext)

        // A conversation moved to a new channel moves on the other device too.
        let moved = a.state.channels[0].turns.remove(at: 0)
        var side = Channel(name: "Launch", icon: "briefcase.fill")
        side.turns = [moved]
        a.state.channels.append(side)
        await settle(a, b)
        assert(b.state.channels[onB(home)].turns.map(\.id) == [a.state.channels[0].turns[0].id])
        assert(b.state.channels[onB(side.id)].turns.map(\.id) == [moved.id])
        assert(b.state.channels[onB(side.id)].turns[0].workers[0].answer == "Launch plan")
        assert(b.state.channels[onB(side.id)].icon == "briefcase.fill")
        b.state.channels[onB(side.id)].icon = "checklist"
        await settle(a, b)
        assert(a.channel("Launch")?.icon == "checklist")
        var probe = b.state
        try probe.restore()

        // A removes a message while B, offline, changes its answer. The removal still reaches storage.
        let doomed = moved.workers[0].id
        let at = onB(side.id)
        b.state.channels[at].turns[0].workers[0].answer = "Edited elsewhere"
        b.clock.addTimeInterval(1)
        await b.sync()
        a.state.channels[a.state.channels.firstIndex { $0.id == side.id }!].removeRequest(moved.id)
        await settle(a, b)
        stored = await backend.stored
        assert(stored.first { $0.kind == .worker && $0.id == doomed }?.deleted == true)
        assert(stored.first { $0.kind == .turn && $0.id == moved.id }?.deleted == true)
        assert(b.state.channels[onB(side.id)].turns.isEmpty)
        assert(a.session.pendingUploads == 0 && b.session.pendingUploads == 0)

        // Completing a follow-up elsewhere clears its alert here.
        let due = start.addingTimeInterval(86_400)
        let item = BriefItem(kind: .commitment, text: "Send the invoice", due: due)
        a.state.channels[0].savedItems = [item]
        await settle(a, b)
        b.cleared = []
        a.state.channels[0].savedItems?[0].done = true
        await settle(a, b)
        assert(b.state.channels[onB(home)].brief.first?.done == true && b.cleared.contains(item.reminderID))

        // Both devices complete the same repeating follow-up while apart. One successor remains.
        let weekly = BriefItem(
            kind: .commitment, text: "Water the plants", due: due,
            recurrence: FollowUpRecurrence(.weekly, starting: due))
        a.state.channels[0].savedItems = [weekly]
        await settle(a, b)
        for device in [a, b] {
            let at = device.state.channels.firstIndex { $0.id == home }!
            var done = device.state.channels[at].brief.first { $0.id == weekly.id }!
            done.done = true
            var successor: BriefItem?
            assert(device.state.channels[at].recordBrief(done, now: start, successor: &successor))
        }
        await settle(a, b)
        for device in [a, b] {
            let items = device.state.channels.first { $0.id == home }!.brief
            assert(items.filter { $0.text == "Water the plants" && !$0.done }.count == 1)
        }

        // Completing a reopened repeat again keeps the earlier successor.
        do {
            let at = a.state.channels.firstIndex { $0.id == home }!
            var again = a.state.channels[at].brief.first { $0.id == weekly.id }!
            again.recurrence = FollowUpRecurrence(.weekly, starting: due)
            var successor: BriefItem?
            assert(a.state.channels[at].recordBrief(again, now: start, successor: &successor))
            assert(a.state.channels[at].brief.filter { $0.text == "Water the plants" }.count == 3)
        }

        // B, offline, renames a channel that A has since set to leave earlier messages out.
        let quiet = Channel(name: "Quiet")
        a.state.channels.append(quiet)
        await settle(a, b)
        a.state.channels[a.state.channels.firstIndex { $0.id == quiet.id }!].recentMessages = false
        a.clock.addTimeInterval(1)
        await a.sync()
        b.clock.addTimeInterval(50)
        b.state.channels[onB(quiet.id)].name = "Quiet room"
        await settle(a, b)
        for device in [a, b] {
            let channel = device.state.channels.first { $0.id == quiet.id }!
            assert(channel.name == "Quiet room" && channel.recentMessages == false)
        }

        // B misses a move, then receives the removal of the moved conversation.
        let late = a.ask("Pack list", in: a.state.channels.firstIndex { $0.id == quiet.id }!)
        await settle(a, b)
        let from = a.state.channels.firstIndex { $0.id == quiet.id }!
        var annex = Channel(name: "Annex")
        annex.turns = [a.state.channels[from].turns.removeFirst()]
        a.state.channels.append(annex)
        a.clock.addTimeInterval(1)
        await a.sync()
        a.state.channels[a.state.channels.count - 1].removeRequest(annex.turns[0].id)
        a.clock.addTimeInterval(1)
        await a.sync()
        assert(b.state.channels[onB(quiet.id)].turns.map(\.workers[0].id) == [late.id])
        await settle(a, b)
        assert(b.state.channels[onB(quiet.id)].turns.isEmpty && b.state.channels[onB(annex.id)].turns.isEmpty)

        // A move waits on a device that holds an unsent reply to that conversation.
        let held = a.ask("Book the van", in: a.state.channels.firstIndex { $0.id == quiet.id }!)
        await settle(a, b)
        b.state.channels[onB(quiet.id)].setReply("Make it Friday", for: held.id)
        var depot = Channel(name: "Depot")
        let source = a.state.channels.firstIndex { $0.id == quiet.id }!
        depot.turns = [a.state.channels[source].turns.removeFirst()]
        a.state.channels.append(depot)
        await settle(a, b)
        assert(b.state.channels[onB(quiet.id)].reply(to: held.id) == "Make it Friday")
        assert(b.state.channels[onB(depot.id)].turns.isEmpty)
        b.state.channels[onB(quiet.id)].setReply("", for: held.id)
        await settle(a, b)
        assert(b.state.channels[onB(quiet.id)].turns.isEmpty)
        assert(b.state.channels[onB(depot.id)].turns.map(\.workers[0].id) == [held.id])
        assert(a.state.channels.first { $0.id == depot.id }!.turns.map(\.workers[0].id) == [held.id])

        // Turning sync back on does not let old history outrank edits made elsewhere meanwhile.
        try await b.session.disable(eraseStored: false)
        let ai = a.state.channels.firstIndex { $0.id == home }!
        a.state.channels[ai].name = "Renamed while away"
        await settle(a)
        b.clock.addTimeInterval(600)
        try await b.session.enable()
        await settle(a, b)
        assert(a.state.channels[ai].name == "Renamed while away")
        assert(b.state.channels[onB(home)].name == "Renamed while away")
        print(
            "Running requests, specialist tasks, history opt-outs, moves and late removals keep their boundaries"
        )
    }

    /// Random edits on three devices in random sync order always settle to the same history.
    static func convergence() async throws {
        var seed: UInt64 = 0x5EED
        func roll(_ limit: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(limit))
        }
        for round in 0..<12 {
            let backend = InMemorySyncBackend()
            let devices = (0..<3).map {
                SyncDevice(backend: backend, at: start.addingTimeInterval(Double($0)))
            }
            defer { for device in devices { device.remove() } }
            for device in devices { try await device.session.enable() }
            for step in 0..<60 {
                let device = devices[roll(3)]
                device.clock.addTimeInterval(Double(roll(90)))
                let c = roll(device.state.channels.count)
                switch roll(12) {
                case 0:
                    let name = "Channel \(round)-\(step)"
                    if device.state.availableName(name) { device.state.channels.append(Channel(name: name)) }
                case 1: device.ask("Question \(step)", in: c, answer: "Answer \(step)")
                case 2:
                    let turns = device.state.channels[c].turns
                    if !turns.isEmpty, roll(2) == 0 {
                        let turn = turns[roll(turns.count)].id
                        device.state.channels[c].removeRequest(turn)
                    }
                case 3:
                    var items = device.state.channels[c].brief
                    items.insert(
                        BriefItem(kind: roll(2) == 0 ? .decision : .fact, text: "Entry \(step)"),
                        at: roll(items.count + 1))
                    device.state.channels[c].savedItems = items
                case 4:
                    if !device.state.channels[c].brief.isEmpty {
                        let i = roll(device.state.channels[c].brief.count)
                        device.state.channels[c].savedItems?.remove(at: i)
                    }
                case 5: device.state.channels[c].draft = roll(3) == 0 ? "" : "Draft \(step)"
                case 6: device.state.channels[c].archived = roll(2) == 0 ? true : nil
                case 7:
                    if c != 0, device.state.channels.count > 2 {
                        device.state.remove(device.state.channels[c].id)
                    }
                case 8:
                    let name = "Renamed \(round)-\(step)"
                    if device.state.availableName(name) { device.state.channels[c].name = name }
                case 9: device.state.channels[c].pinned.toggle()
                case 10:
                    if !device.state.channels[c].brief.isEmpty {
                        let i = roll(device.state.channels[c].brief.count)
                        device.state.channels[c].savedItems?[i].text = "Edited \(step)"
                    }
                default: break
                }
                if roll(3) == 0 { await devices[roll(3)].sync() }
            }
            for _ in 0..<6 {
                for device in devices {
                    device.clock.addTimeInterval(1)
                    await device.sync()
                }
            }
            let views = devices.map { device in
                SyncProjection(device.state).items.mapValues { String(decoding: $0.payload, as: UTF8.self) }
            }
            assert(views[0] == views[1] && views[1] == views[2], "Devices diverged in round \(round)")
            for device in devices {
                assert(device.session.pendingUploads == 0)
                guard case .ready = device.session.status else { fatalError("Sync did not settle") }
                var probe = device.state
                try probe.restore()
            }
            let names = devices[0].state.channels.map { $0.name.lowercased() }
            assert(Set(names).count == names.count)
        }
        print("Three devices with random offline edits and deletions settle to identical history")
    }

    static func optIn() async throws {
        let backend = InMemorySyncBackend()
        let device = SyncDevice(backend: backend, at: start)
        defer { device.remove() }
        device.ask("Private question")
        assert(!device.session.enabled && device.session.status == .off)
        await device.sync()
        var saves = await backend.saves
        var stored = await backend.stored
        assert(saves == 0 && stored.isEmpty && !FileManager.default.fileExists(atPath: device.file.path))

        // No storage account. Nothing turns on and nothing is written.
        await backend.set(account: nil)
        do {
            try await device.session.enable()
            fatalError("Enabled without an account")
        } catch SyncFailure.noAccount {}
        assert(!device.session.enabled)
        await backend.set(account: "account")
        try await device.session.enable()
        saves = await backend.saves
        assert(device.session.enabled && saves == 0)
        await device.sync()
        stored = await backend.stored
        assert(stored.contains { $0.kind == .turn } && device.applied == 0)
        device.relaunch()
        assert(device.session.enabled)
        // The setup guide states the same lines the person reads before turning sync on.
        let guide = try String(contentsOfFile: "docs/sync.md", encoding: .utf8)
        for line in SyncDisclosure.synced + SyncDisclosure.local + SyncDisclosure.rules {
            assert(guide.contains("- " + line), "docs/sync.md is missing: " + line)
        }
        assert(guide.contains("has not been verified") && SyncDisclosure.protection.contains("not a promise"))
        print("Sync is off until enabled, needs a storage account and survives relaunch")
    }

    static func history() async throws {
        var studio = Channel(name: "Studio", pinned: true)
        studio.savedItems = [
            BriefItem(kind: .decision, text: "Ship the smaller onboarding"),
            BriefItem(kind: .commitment, text: "Check trial starts", due: start.addingTimeInterval(86400)),
        ]
        studio.savedDrafts = [SavedDraft(text: "Saved for later")]
        studio.draft = "Unsent thought"
        var first = Workspace()
        first.channels.append(studio)
        let (a, b, backend) = try await pair(first)
        defer {
            a.remove()
            b.remove()
        }
        let remote = b.channel("Studio")!
        assert(remote.id == studio.id && remote.pinned && remote.draft == "Unsent thought")
        assert(remote.brief.map(\.text) == studio.brief.map(\.text) && remote.brief[0].kind == .decision)
        assert(
            remote.brief[1].due == studio.brief[1].due
                && remote.savedDrafts?.map(\.text) == ["Saved for later"])
        // Each device made its own first channel. Both keep one, with distinct names.
        assert(Set(a.state.channels.map(\.name)) == ["General", "General 2", "Studio"])
        await settle(a, b)
        assert(a.state.channels.map(\.name).sorted() == b.state.channels.map(\.name).sorted())
        assert(Set(a.state.channels.map(\.id)) == Set(b.state.channels.map(\.id)))

        // Running work is not uploaded. The other device receives the finished turn.
        let studioIndex = a.state.channels.firstIndex { $0.id == studio.id }!
        let running = a.ask("Why are trials down?", in: studioIndex, answer: nil)
        await settle(a, b)
        var stored = await backend.stored
        assert(!stored.contains { $0.kind == .worker && $0.id == running.id })
        assert(b.channel("Studio")!.turns.isEmpty)
        assert(
            a.state.update(running.id, generation: running.generation) {
                $0.answer = "Checkout changed on Tuesday."
                $0.phase = .finished
                $0.evidence = [
                    Evidence(
                        id: "abc", title: "Change checkout", url: URL(string: "https://example.com/c/abc")!)
                ]
            })
        await settle(a, b)
        let turn = b.channel("Studio")!.turns[0]
        assert(
            turn.prompt == "Why are trials down?" && turn.workers[0].answer == "Checkout changed on Tuesday.")
        assert(turn.workers[0].phase == .finished && turn.workers[0].evidence.first?.id == "abc")
        assert(turn.workers[0].id == running.id && turn.workers[0].generation != running.generation)
        assert(b.channel("Studio")!.unread)

        let both = a.ask("Check my calendar and reminders today.", in: studioIndex, answer: nil)
        assert(
            a.state.update(both.id, generation: both.generation) { worker in
                worker.recordResponseStart(start)
                for kind in DeviceDataKind.allCases {
                    worker.recordTool(
                        start, data: .init(kind: kind, containers: ["Private"], count: 0, truncated: false))
                    worker.completeToolResponse()
                }
                worker.answer = "Nothing due."
                worker.phase = .finished
            })
        await settle(a, b)
        let received = b.channel("Studio")!.turns.first { $0.workers.first?.id == both.id }!.workers[0]
        assert(received.readings == nil && received.responseStarted == nil)
        assert(received.deviceGaps.isEmpty && WorkStatus(worker: received).word == .ready)
        var incomplete = received
        incomplete.phase = .partial
        assert(incomplete.deviceGaps.isEmpty && WorkStatus(worker: incomplete).word == .needsYou)

        // Applying a received change is not an edit. Nothing echoes back.
        let before = await backend.saves
        await settle(a, b)
        let after = await backend.saves
        stored = await backend.stored
        assert(before == after && a.session.pendingUploads == 0 && b.session.pendingUploads == 0)
        assert(Set(stored.map(\.name)).count == stored.count)
        var probe = b.state
        try probe.restore()
        print("Channels, messages, drafts, briefs and decisions reach a second device without echoes")
    }

    static func secrets() async throws {
        let marker = "LOCAL-ONLY-7f3a"
        var studio = Channel(name: "Studio")
        studio.specialists = [Specialist(name: "Reviewer", role: marker, preferences: marker)]
        studio.repo = marker + "/repo"
        studio.sharingGrant = UUID()
        var first = Workspace()
        first.owner = UUID()
        first.preferredModel = marker
        first.channels.append(studio)
        let backend = InMemorySyncBackend()
        let a = SyncDevice(first, backend: backend, at: start)
        defer { a.remove() }
        let worker = a.ask("Summarize the attached plan", in: 1)
        for c in a.state.channels.indices {
            for t in a.state.channels[c].turns.indices {
                for w in a.state.channels[c].turns[t].workers.indices
                where a.state.channels[c].turns[t].workers[w].id == worker.id {
                    a.state.channels[c].turns[t].workers[w].passage = try Passage(
                        name: "plan.txt", bytes: Data(("Attachment " + marker).utf8))
                    a.state.channels[c].turns[t].workers[w].requestModel = "model-x"
                }
            }
        }
        try await a.session.enable()
        await a.sync()
        let stored = await backend.stored
        assert(stored.contains { $0.kind == .worker })
        let envelope: Set<String> = ["kind", "id", "channel", "stamp", "schema", "deleted", "payload"]
        let forbidden = [
            "token", "secret", "password", "bearer", "authorization", "cookie", "credential", "refresh",
            "owner", "grant",
        ]
        for record in stored {
            let whole = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as! [String: Any]
            assert(Set(whole.keys) == envelope)
            let fields = object(record)
            assert(Set(fields.keys).isSubset(of: SyncFields.keys[record.kind]!))
            let text = String(decoding: record.payload, as: UTF8.self)
            assert(!text.contains(marker))
            assert(!text.contains(first.owner!.uuidString) && !text.contains(studio.sharingGrant!.uuidString))
            for key in fields.keys { assert(!forbidden.contains { key.lowercased().contains($0) }) }
        }
        // The journal stays on the device and holds no content or account name.
        let journal = String(decoding: try Data(contentsOf: a.file), as: UTF8.self)
        assert(
            !journal.contains(marker) && !journal.contains("Summarize")
                && !journal.contains("\"account\":\"account\""))
        // Every field a record may carry is declared, so a new one fails here first.
        let declared = SyncFields.keys.values.reduce(0) { $0 + $1.count }
        assert(declared == 43)
        print("Records carry only declared conversation fields and no credentials, grants or attachments")
    }

    static func drafts() async throws {
        let (a, b, _) = try await pair()
        defer {
            a.remove()
            b.remove()
        }
        await settle(a, b)
        let home = a.state.channels[0].id
        func index(_ device: SyncDevice) -> Int { device.state.channels.firstIndex { $0.id == home }! }

        // Only one device edits. The other simply receives it.
        a.state.channels[index(a)].draft = "Draft from the phone"
        await settle(a, b)
        assert(b.state.channels[index(b)].draft == "Draft from the phone")
        assert(b.state.channels[index(b)].savedDrafts == nil)

        // Both edit while offline. The newer text stays in the composer, the older is kept.
        a.clock.addTimeInterval(100)
        a.state.channels[index(a)].draft = "Phone version"
        await a.sync()
        b.clock.addTimeInterval(200)
        b.state.channels[index(b)].draft = "Tablet version, written later"
        await settle(b, a)
        for device in [a, b] {
            let channel = device.state.channels[index(device)]
            assert(channel.draft == "Tablet version, written later")
            assert(channel.savedDrafts?.map(\.text) == ["Phone version"])
        }
        assert(
            a.state.channels[index(a)].savedDrafts?.map(\.id)
                == b.state.channels[index(b)].savedDrafts?.map(\.id))

        // The older edit arrives second. It still ends up saved, never lost or duplicated.
        b.clock.addTimeInterval(100)
        a.clock = b.clock.addingTimeInterval(-50)
        a.state.channels[index(a)].draft = "Older phone edit"
        b.state.channels[index(b)].draft = "Newer tablet edit"
        await b.sync()
        await settle(a, b)
        for device in [a, b] {
            let channel = device.state.channels[index(device)]
            assert(channel.draft == "Newer tablet edit")
            assert(channel.savedDrafts?.map(\.text).sorted() == ["Older phone edit", "Phone version"])
        }

        // The same text on both devices is not a conflict.
        a.state.channels[index(a)].draft = "Same"
        b.state.channels[index(b)].draft = "Same"
        await settle(a, b)
        assert(
            a.state.channels[index(a)].savedDrafts?.count == 2 && b.state.channels[index(b)].draft == "Same")

        // A draft addressed to a task is left alone until the composer returns to the channel.
        let worker = a.ask("Plan the week")
        await settle(a, b)
        b.state.channels[index(b)].draft = ""
        b.state.channels[index(b)].address(worker.id)
        assert(b.state.channels[index(b)].target == worker.id)
        b.state.channels[index(b)].draft = "Only weekdays"
        a.state.channels[index(a)].draft = "Channel note from the phone"
        await settle(a, b)
        assert(b.state.channels[index(b)].draft == "Only weekdays")
        b.state.channels[index(b)].address(nil)
        b.state.channels[index(b)].address(worker.id)
        await settle(a, b)
        assert(b.state.channels[index(b)].draft == "Only weekdays")
        print("Draft edits on two devices keep both texts and converge in either arrival order")
    }

    static func deletions() async throws {
        var trip = Channel(name: "Trip")
        trip.savedItems = [
            BriefItem(kind: .fact, text: "Window seat"), BriefItem(kind: .decision, text: "Take the train"),
        ]
        var first = Workspace()
        first.channels.append(trip)
        first.channels.append(Channel(name: "Errands"))
        let (a, b, backend) = try await pair(first)
        defer {
            a.remove()
            b.remove()
        }
        let tripA = a.state.channels.firstIndex { $0.id == trip.id }!
        let kept = a.ask("Book the hotel", in: tripA)
        let erased = a.ask("Passport number is private", in: tripA)
        await settle(a, b)
        assert(b.channel("Trip")!.turns.count == 2)

        // One message and one brief entry removed on A.
        let erasedTurn = a.state.channels[tripA].turns[1].id
        a.state.channels[tripA].removeRequest(erasedTurn)
        a.state.channels[tripA].savedItems?.removeAll { $0.text == "Window seat" }
        await settle(a, b)
        assert(b.channel("Trip")!.turns.map(\.prompt) == ["Book the hotel"])
        assert(b.channel("Trip")!.brief.map(\.text) == ["Take the train"])
        var stored = await backend.stored
        let marker = stored.first { $0.kind == .worker && $0.id == erased.id }!
        assert(marker.deleted && marker.payload.isEmpty)
        assert(!stored.contains { String(decoding: $0.payload, as: UTF8.self).contains("Passport") })
        assert(b.cleared.contains(erasedTurn))

        // A removed record never returns, even if another device edits it later.
        b.clock.addTimeInterval(500)
        let errands = b.state.channels.firstIndex { $0.name == "Errands" }!
        let errandsID = b.state.channels[errands].id
        a.state.remove(errandsID)
        b.ask("Buy stamps", in: errands)
        b.state.channels[errands].name = "Errands today"
        await settle(a, b)
        assert(
            a.channel("Errands") == nil && b.channel("Errands today") == nil && b.channel("Errands") == nil)
        stored = await backend.stored
        assert(stored.filter { $0.channel == errandsID }.allSatisfy { $0.deleted && $0.payload.isEmpty })
        assert(!stored.contains { String(decoding: $0.payload, as: UTF8.self).contains("stamps") })
        assert(a.session.pendingUploads == 0 && b.session.pendingUploads == 0)

        // Deletion waits while work is running in that channel on the receiving device.
        let tripB = b.state.channels.firstIndex { $0.id == trip.id }!
        let active = b.ask("Compare fares", in: tripB, answer: nil)
        a.state.remove(trip.id)
        await settle(a, b)
        assert(a.channel("Trip") == nil && b.channel("Trip")?.runningCount == 1)
        assert(
            b.state.update(active.id, generation: active.generation) {
                $0.answer = "The morning train is cheaper."
                $0.phase = .finished
            })
        await settle(a, b)
        assert(b.channel("Trip") == nil && a.channel("Trip") == nil)
        stored = await backend.stored
        assert(!stored.contains { String(decoding: $0.payload, as: UTF8.self).contains("morning train") })
        _ = kept

        // The first channel can be removed by another device. A channel always remains.
        let homeB = b.state.channels[0].id
        if let i = a.state.channels.firstIndex(where: { $0.id == homeB }), i != 0 {
            a.state.remove(homeB)
            await settle(a, b)
            assert(!b.state.channels.contains { $0.id == homeB } && !b.state.channels.isEmpty)
            assert(b.state.channels.contains { $0.id == b.state.selected })
        } else {
            fatalError("Expected a distinct first channel on each device")
        }
        var probe = b.state
        try probe.restore()

        // A missing record is never a deletion. Only a deletion marker removes history.
        let count = b.state.channels.count
        try await backend.erase()
        await settle(b)
        assert(b.state.channels.count == count && !b.session.enabled)
        guard case .stopped = b.session.status else { fatalError("Expected sync to stop") }
        print(
            "Deletion markers remove content everywhere, wait for running work and never come from missing data"
        )
    }

    static func archive() async throws {
        var first = Workspace()
        first.channels.append(Channel(name: "Garden"))
        first.channels.append(Channel(name: "Taxes"))
        let (a, b, _) = try await pair(first)
        defer {
            a.remove()
            b.remove()
        }
        func index(_ device: SyncDevice, _ name: String) -> Int {
            device.state.channels.firstIndex { $0.name == name }!
        }
        // B writes offline, then A archives later. The message is kept and the channel stays archived.
        b.clock = a.clock.addingTimeInterval(20)
        b.ask("Order seeds", in: index(b, "Garden"))
        a.clock.addTimeInterval(300)
        a.state.channels[index(a, "Garden")].archived = true
        a.state.channels[index(a, "Garden")].pinned = false
        await a.sync()
        await settle(b, a)
        for device in [a, b] {
            let garden = device.channel("Garden")!
            assert(garden.archived == true && garden.turns.map(\.prompt) == ["Order seeds"])
        }

        // A archives first. B keeps working afterwards without knowing. The channel reopens on both.
        a.clock.addTimeInterval(100)
        a.state.channels[index(a, "Taxes")].archived = true
        await a.sync()
        b.clock = a.clock.addingTimeInterval(600)
        b.ask("Find the receipt", in: index(b, "Taxes"))
        await settle(b, a)
        for device in [a, b] {
            let taxes = device.channel("Taxes")!
            assert(taxes.archived != true && taxes.turns.map(\.prompt) == ["Find the receipt"])
        }

        // Work that finishes on the archiving device does not reopen its own archive.
        let local = a.ask("Long task", in: index(a, "Garden"), answer: nil)
        a.state.channels[index(a, "Garden")].archived = nil
        await settle(a, b)
        a.state.channels[index(a, "Garden")].archived = true
        await settle(a, b)
        assert(
            a.state.update(local.id, generation: local.generation) {
                $0.phase = .finished
                $0.answer = "Ok"
            })
        await settle(a, b)
        assert(a.channel("Garden")!.archived == true && b.channel("Garden")!.archived == true)
        assert(b.channel("Garden")!.turns.count == 2)

        // Restoring is an ordinary edit.
        b.state.channels[index(b, "Garden")].archived = nil
        await settle(b, a)
        assert(a.channel("Garden")!.archived != true)
        print("Archived channels keep late messages and reopen only for newer work from another device")
    }

    static func evolution() async throws {
        var first = Workspace()
        first.channels.append(Channel(name: "Notes"))
        let (a, b, backend) = try await pair(first)
        defer {
            a.remove()
            b.remove()
        }
        let notes = a.channel("Notes")!.id
        func index(_ device: SyncDevice) -> Int { device.state.channels.firstIndex { $0.id == notes }! }
        func storedRecord(_ kind: SyncRecord.Kind, _ id: UUID) async -> SyncRecord {
            await backend.stored.first { $0.kind == kind && $0.id == id }!
        }
        func rewrite(_ record: SyncRecord, _ change: (inout SyncRecord, inout [String: Any]) -> Void)
            async throws
        {
            var next = record
            var fields = object(record)
            change(&next, &fields)
            next.payload = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            next.stamp = SyncStamp(time: record.stamp.time + 5000, device: UUID())
            let rejected = try await backend.save([SyncChange(record: next, base: record.stamp)])
            assert(rejected.isEmpty)
        }

        // A newer build adds an optional field. This build keeps it through its own edit.
        try await rewrite(await storedRecord(.channel, notes)) { _, fields in
            fields["color"] = "ink"
            fields["name"] = "Notebook"
        }
        await settle(a, b)
        assert(a.state.channels[index(a)].name == "Notebook")
        a.clock.addTimeInterval(9000)
        a.state.channels[index(a)].pinned = true
        await settle(a, b)
        var record = await storedRecord(.channel, notes)
        assert(object(record)["color"] as? String == "ink" && object(record)["pinned"] as? Bool == true)
        assert(b.state.channels[index(b)].pinned && !a.session.needsUpdate)

        // A record in a newer format is left alone and never overwritten by an older build.
        let item = BriefItem(kind: .fact, text: "Original note")
        a.state.channels[index(a)].savedItems = [item]
        await settle(a, b)
        try await rewrite(await storedRecord(.brief, item.id)) { next, fields in
            next.schema = SyncRecord.schema + 1
            fields["text"] = ["rich": "Future note"]
        }
        await settle(a, b)
        assert(a.state.channels[index(a)].brief.map(\.text) == ["Original note"] && a.session.needsUpdate)
        a.clock.addTimeInterval(9000)
        a.state.channels[index(a)].savedItems?[0].text = "Edited by the older build"
        await settle(a, b)
        record = await storedRecord(.brief, item.id)
        assert(
            record.schema == SyncRecord.schema + 1
                && (object(record)["text"] as? [String: String])?["rich"] == "Future note")
        assert(a.state.channels[index(a)].brief[0].text == "Edited by the older build")
        guard case .ready = a.session.status else { fatalError("A newer record must not stop sync") }

        // An explicit deletion still goes through.
        a.state.channels[index(a)].savedItems = nil
        await settle(a, b)
        record = await storedRecord(.brief, item.id)
        assert(record.deleted && record.payload.isEmpty)

        // An unreadable payload and an unknown kind of entry are skipped, not fatal.
        let other = BriefItem(kind: .fact, text: "Second note")
        a.state.channels[index(a)].savedItems = [other]
        await settle(a, b)
        try await rewrite(await storedRecord(.brief, other.id)) { _, fields in fields["kind"] = "Mood" }
        await settle(a, b)
        assert(a.state.channels[index(a)].brief.map(\.text) == ["Second note"])
        a.ask("Still works", in: index(a))
        await settle(a, b)
        assert(b.state.channels[index(b)].turns.map(\.prompt) == ["Still works"])

        // A journal written before a field existed still loads.
        var journal = try JSONSerialization.jsonObject(with: Data(contentsOf: a.file)) as! [String: Any]
        journal["waiting"] = nil
        journal["later"] = true
        try JSONSerialization.data(withJSONObject: journal).write(to: a.file)
        a.relaunch()
        assert(a.session.enabled)
        a.ask("After the upgrade", in: index(a))
        await settle(a, b)
        assert(b.state.channels[index(b)].turns.count == 2)
        // An unreadable journal turns sync off rather than guessing. History stays.
        try Data("not a journal".utf8).write(to: a.file)
        a.relaunch()
        guard case .stopped = a.session.status, !a.session.enabled else { fatalError() }
        assert(a.state.channels[index(a)].turns.count == 2)
        print("Added fields survive older builds, newer formats are left untouched and deletions still apply")
    }

    static func offline() async throws {
        let (a, b, backend) = try await pair()
        defer {
            a.remove()
            b.remove()
        }
        await settle(a, b)
        await backend.set(failure: .offline)
        a.ask("Written on a plane")
        a.state.channels[0].draft = "Unsent on a plane"
        await a.sync()
        guard case .waiting(let message) = a.session.status, message.contains("Offline") else {
            fatalError("Expected an offline notice")
        }
        assert(a.session.enabled && a.state.channels[0].turns.count == 1)
        // The edit was stamped when it happened, so a later edit elsewhere still wins.
        a.relaunch()
        assert(a.session.enabled)
        await backend.set(failure: nil)
        b.clock = a.clock.addingTimeInterval(3600)
        let home = a.state.channels[0].id
        let onB = b.state.channels.firstIndex { $0.id == home }!
        b.state.channels[onB].draft = "Typed later on the tablet"
        await b.sync()
        a.clock = b.clock.addingTimeInterval(60)
        await settle(a, b)
        assert(b.state.channels[onB].turns.map(\.prompt) == ["Written on a plane"])
        assert(a.state.channels[0].draft == "Typed later on the tablet")
        assert(a.state.channels[0].savedDrafts?.map(\.text) == ["Unsent on a plane"])

        // Full storage and a signed-out account pause sync without touching history.
        await backend.set(failure: .quota)
        a.ask("Kept locally")
        await a.sync()
        guard case .waiting(let full) = a.session.status, full.contains("full") else { fatalError() }
        await backend.set(failure: nil)
        await backend.set(account: nil)
        await a.sync()
        guard case .waiting(let signedOut) = a.session.status, signedOut.contains("Sign in to iCloud") else {
            fatalError()
        }
        assert(a.state.channels[0].turns.count == 2 && a.session.enabled)
        await backend.set(account: "account")
        await settle(a, b)
        assert(b.state.channels[onB].turns.count == 2)

        // A lost position fetches everything again without duplicating anything.
        var journal = try JSONDecoder().decode(SyncJournal.self, from: Data(contentsOf: a.file))
        journal.cursor = Data("0:999999".utf8)
        try JSONEncoder().encode(journal).write(to: a.file)
        a.relaunch()
        let before = a.state.channels.map { $0.turns.count }
        await settle(a, b)
        assert(a.state.channels.map { $0.turns.count } == before)
        guard case .ready = a.session.status else { fatalError() }

        // A storage failure on the device keeps the change for the next pass.
        b.ask("From the tablet", in: onB)
        await b.sync()
        a.acceptsChanges = false
        await a.sync()
        guard case .waiting = a.session.status else { fatalError() }
        assert(a.state.channels[0].turns.count == 2)
        a.acceptsChanges = true
        await settle(a, b)
        assert(a.state.channels[0].turns.count == 3)
        print("Offline edits keep their order, upload later and survive relaunch, quota and sign-out")
    }

    static func ownership() async throws {
        let (a, b, backend) = try await pair()
        defer {
            a.remove()
            b.remove()
        }
        await settle(a, b)
        let home = a.state.channels[0].id
        let onB = b.state.channels.firstIndex { $0.id == home }!
        let worker = a.ask("Draft the announcement", answer: nil)
        a.state.channels[0].pauseRunning()
        await settle(a, b)
        // A keeps the interrupted task. B sees that it is unfinished elsewhere and cannot resume it.
        let copy = b.state.channels[onB].turns[0].workers[0]
        assert(a.state.channels[0].turns[0].workers[0].phase == .paused)
        assert(copy.phase == .closed && copy.note.contains("another device") && !copy.canRetry)
        let saves = await backend.saves
        await settle(a, b)
        let later = await backend.saves
        assert(saves == later && a.state.channels[0].turns[0].workers[0].phase == .paused)
        assert(a.state.channels[0].turns[0].workers[0].generation == worker.generation)

        // A finishes it. B receives the answer.
        let current = a.state.channels[0].turns[0].workers[0]
        a.state.channels[0].turns[0].workers[0].phase = .running
        assert(
            a.state.update(current.id, generation: current.generation) {
                $0.answer = "Announcement text"
                $0.phase = .finished
            })
        await settle(a, b)
        assert(b.state.channels[onB].turns[0].workers[0].answer == "Announcement text")
        assert(b.state.channels[onB].turns[0].workers[0].phase == .finished)
        print("Unfinished work stays with the device that ran it")
    }

    static func turningOff() async throws {
        let (a, b, backend) = try await pair()
        defer {
            a.remove()
            b.remove()
        }
        a.ask("Before turning off")
        await settle(a, b)
        let count = await backend.stored.count
        try await b.session.disable()
        assert(!b.session.enabled && b.session.status == .off)
        assert(!FileManager.default.fileExists(atPath: b.file.path))
        assert(b.state.channels.flatMap(\.turns).map(\.prompt) == ["Before turning off"])
        b.ask("Only on this device")
        a.ask("Only on the other device")
        await settle(a, b)
        var stored = await backend.stored
        assert(
            !stored.contains { String(decoding: $0.payload, as: UTF8.self).contains("Only on this device") })
        assert(b.state.channels.flatMap(\.turns).count == 2 && stored.count > count)
        b.relaunch()
        assert(!b.session.enabled)

        // Turning on again merges both histories. Nothing is lost on either side.
        try await b.session.enable()
        await settle(b, a)
        for device in [a, b] {
            assert(
                Set(device.state.channels.flatMap(\.turns).map(\.prompt)) == [
                    "Before turning off", "Only on this device", "Only on the other device",
                ])
        }

        // Deleting the stored copy leaves every device's history in place and stops the others.
        try await a.session.disable(eraseStored: true)
        stored = await backend.stored
        assert(stored.isEmpty && a.state.channels.flatMap(\.turns).count == 3)
        await settle(b)
        assert(!b.session.enabled && b.state.channels.flatMap(\.turns).count == 3)
        stored = await backend.stored
        assert(stored.isEmpty)

        // A different storage account never receives this history without a new decision.
        try await b.session.enable()
        await settle(b)
        await backend.set(account: "someone else")
        let saves = await backend.saves
        b.ask("After the account changed")
        await settle(b)
        let after = await backend.saves
        guard case .stopped(let notice) = b.session.status, notice.contains("account changed") else {
            fatalError("Expected sync to stop for a new account")
        }
        assert(saves == after && !b.session.enabled && b.state.channels.flatMap(\.turns).count == 4)
        print("Turning sync off, deleting the stored copy or changing accounts keeps local history")
    }

    static func integrity() async throws {
        let (a, b, backend) = try await pair()
        defer {
            a.remove()
            b.remove()
        }
        a.ask("Real question")
        await settle(a, b)
        let original = a.state.channels[0].turns[0]
        // A damaged record puts this message's task under a second message in another channel.
        // Applying it would leave a workspace that cannot reopen, so only that channel is set aside.
        let stored = await backend.stored
        let turn = stored.first { $0.kind == .turn && $0.id == original.id }!
        let worker = stored.first { $0.kind == .worker && $0.id == original.workers[0].id }!
        let other = stored.first { $0.kind == .channel && $0.id != turn.channel }!
        var changes = [SyncChange]()
        var second = turn
        second.id = UUID()
        second.channel = other.id
        second.stamp = SyncStamp(time: turn.stamp.time + 10, device: UUID())
        changes.append(SyncChange(record: second, base: nil))
        var claimed = worker
        claimed.channel = other.id
        claimed.stamp = second.stamp
        var detail = SyncFields.decode(SyncFields.WorkerFields.self, from: worker.payload)!
        detail.turn = second.id
        claimed.payload = SyncFields.encode(detail)
        changes.append(SyncChange(record: claimed, base: worker.stamp))
        let rejected = try await backend.save(changes)
        assert(rejected.isEmpty)
        let onB = b.state.channels.firstIndex { $0.id == turn.channel }!
        b.state.channels[onB].draft = "Valid edit in the same batch"
        await b.sync()
        let before = a.state.channels.map { $0.turns.map(\.id) }
        await settle(a, b)
        assert(a.state.channels.map { $0.turns.map(\.id) } == before && a.session.needsUpdate)
        assert(a.state.channels[0].draft == "Valid edit in the same batch")
        var probe = a.state
        try probe.restore()
        guard case .ready = a.session.status else { fatalError("One damaged record must not stop sync") }
        // Valid changes still arrive afterwards.
        b.ask("Next question", in: onB)
        await settle(b, a)
        assert(a.state.channels[0].turns.map(\.prompt) == ["Real question", "Next question"])
        print("A damaged record cannot corrupt local history or block later changes")
    }
}
