import Foundation

struct LivingDocumentChecks {
    static let answer = """
        # Lisbon trip

        Four nights in May.

        ## Flights
        - Outbound: TP 201 at 09:10
        - Return: TP 204 at 18:40 ([TAP](https://www.flytap.com/booking))

        ## Hotel
        Casa do Rio, two rooms. See https://example.com/hotel.

        ## Hotel
        Backup: Alfama Inn
        """

    static func run() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func later(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3_600) }

        // Creating: sections, title and only web links come from the answer.
        assert(LivingDocument(answer: "  \n", prompt: "Plan", now: start) == nil)
        let evidence = [
            Evidence(id: "a", title: "Itinerary", url: URL(string: "https://example.com/trip")!),
            Evidence(id: "b", title: "Local", url: URL(string: "file:///etc/passwd")!),
        ]
        var doc = LivingDocument(answer: answer, evidence: evidence, prompt: "Plan my trip", now: start)!
        assert(doc.title == "Lisbon trip" && doc.version == 1 && !doc.unread)
        assert(doc.sections.map(\.title) == ["Overview", "Flights", "Hotel", "Hotel (2)"])
        assert(doc.sections[1].citations.map(\.label) == ["TAP"])
        assert(doc.sections[2].citations.map(\.url.absoluteString) == ["https://example.com/hotel"])
        assert(doc.latest.sources.map(\.label) == ["Itinerary"])
        assert(LivingDocument.citations(in: "[x](javascript:alert(1)) ftp://a.b/c", now: start).isEmpty)
        assert(
            LivingDocument(answer: "Plain answer", prompt: "What is the plan?\nMore", now: start)!.title
                == "What is the plan")
        assert(doc.status(now: later(3)).line == "Ready · Updated 3h ago")

        // An outline with no text is a failed update, and a sign is not a list mark.
        var outline = doc
        assert(outline.propose("# Lisbon trip\n## Flights\n## Hotel", now: later(3)) == .failed)
        assert(
            outline.version == 1 && outline.sections == doc.sections && outline.lastChecked == doc.lastChecked
        )
        assert(DocumentDiff.plain("-5") == "-5" && DocumentDiff.plain("  - **Gate** 5") == "Gate 5")
        assert(DocumentDiff.plain("+5") != DocumentDiff.plain("-5"))

        let bold = LivingDocument.parse("**The flight now leaves at 9.**", now: start).sections
        assert(bold.map(\.heading) == [""] && bold.map(\.body) == ["**The flight now leaves at 9.**"])
        assert(
            LivingDocument.citations(in: "**See https://example.com/a.**", now: start).map(
                \.url.absoluteString)
                == ["https://example.com/a"])
        assert(
            LivingDocument.citations(in: "[Any](https://example.com/a*)", now: start).map(
                \.url.absoluteString)
                == ["https://example.com/a*"])
        let mixed = LivingDocument.parse("**Flights**\nTAP 9:00\n\n**Book soon.**", now: start).sections
        assert(mixed.map(\.heading) == ["Flights"] && mixed[0].body == "TAP 9:00\n\n**Book soon.**")

        // No change: a dated receipt, the same version, and a separate checked time.
        assert(doc.propose(" no change. ", now: later(4)) == .noChanges)
        assert(doc.propose(answer, now: later(5)) == .noChanges)
        assert(doc.version == 1 && doc.receipts.map(\.outcome) == [.noChanges, .noChanges])
        assert(doc.receipts[1].date == later(5) && doc.lastChecked == later(5))
        assert(doc.status(now: later(6)).line == "Ready · Updated 6h ago · Checked 1h ago")

        // A real change: a new dated version, the old one untouched, and a readable diff.
        let first = doc.latest
        let update = answer.replacingOccurrences(of: "09:10", with: "10:25")
            .replacingOccurrences(of: "## Hotel\nBackup: Alfama Inn", with: "## Weather\nSunny, 22°")
        assert(doc.propose(update, evidence: evidence, now: later(7)) == .revised(2))
        assert(doc.revisions.count == 2 && doc.revisions[0] == first && doc.latest.date == later(7))
        assert(doc.unread && doc.latest.author == .agent && doc.latest.route == .chatGPTPlanOnOpen)
        let diff = doc.unseenDiff!
        assert(diff.summary == "3 sections changed" && diff.from == 1 && diff.to == 2)
        assert(diff.sections.map(\.kind) == [.changed, .added, .removed])
        assert(diff.sections[0].lines.map(\.kind) == [.changed])
        assert(diff.sections[0].lines[0].earlier == "Outbound: TP 201 at 09:10")
        assert(diff.sections[0].lines[0].text == "Outbound: TP 201 at 10:25")
        assert(diff.sections[1].title == "Weather" && diff.sections[2].title == "Hotel (2)")
        assert(doc.diff(for: 1)!.sections.allSatisfy { $0.kind == .added })
        doc.markViewed()
        assert(!doc.unread && doc.unseenDiff == nil)
        assert(doc.changesSinceViewing(1) == diff)

        // The person's edit is a version of its own and an update may not replace it.
        assert(
            doc.edit(
                "hotel", heading: "Hotel", body: "Casa do Rio, ONE room. I cancelled the other.",
                now: later(8)))
        assert(doc.version == 3 && doc.latest.author == .person && !doc.unread)
        assert(doc.changesSinceViewing(2) == nil)
        assert(doc.edit(nil, heading: "Packing", body: "Adapter, sunscreen", now: later(8)))
        assert(!doc.edit(nil, heading: "packing!", body: "Duplicate", now: later(8)))
        assert(doc.remove("weather", now: later(8)) && doc.version == 5)
        let mine = doc.sections
        let agent = update.replacingOccurrences(of: "two rooms", with: "three rooms")
            .replacingOccurrences(of: "18:40", with: "19:05")
        assert(doc.propose(agent, now: later(9)) == .revised(6))
        assert(doc.sections.first { $0.key == "hotel" } == mine.first { $0.key == "hotel" })
        assert(doc.sections.first { $0.key == "packing" } == mine.first { $0.key == "packing" })
        assert(!doc.sections.contains { $0.key == "weather" })
        assert(doc.sections.first { $0.key == "flights" }!.body.contains("19:05"))
        assert(doc.sections.map(\.key) == ["", "flights", "hotel", "packing"])
        assert(doc.held.map(\.kind) == [.replace, .restore])
        let blocked = doc.status(now: later(9))
        assert(blocked.status == .needsYou && blocked.line == "Needs you · 2 updates are waiting for you")
        assert(!doc.isDue(now: later(900)))
        // The same update again changes nothing and still holds both choices.
        assert(doc.propose(agent, now: later(10)) == .held(2) && doc.version == 6)

        // The person decides. Declining keeps their text. Accepting makes a version.
        let replace = doc.held[0].id
        let restore = doc.held[1].id
        assert(doc.resolve(replace, accept: false, now: later(11)) && doc.version == 6)
        assert(doc.sections.first { $0.key == "hotel" }!.body.contains("ONE room"))
        assert(doc.resolve(restore, accept: true, now: later(11)) && doc.version == 7)
        assert(doc.sections.last?.key == "weather" && doc.held.isEmpty)
        assert(!doc.resolve(restore, accept: true, now: later(11)))
        assert(doc.status(now: later(11)).status == .ready)

        // A failure is never Ready, never a version and never a check.
        let checked = doc.lastChecked
        doc.begin(DocumentRefresh(turn: UUID(), worker: UUID(), started: later(12), base: 7, manual: true))
        assert(doc.status(refreshPhase: .running, now: later(12)).status == .working)
        assert(doc.status(refreshPhase: .paused, now: later(12)).status == .paused)
        assert(
            doc.status(refreshPhase: .blocked, note: "Sign in again", now: later(12)).line
                == "Needs you · Sign in again")
        doc.fail("The update was incomplete, so nothing changed", now: later(13))
        let failed = doc.status(now: later(13))
        assert(failed.status == .stopped && failed.line.hasPrefix("Stopped · The update was incomplete"))
        assert(doc.version == 7 && doc.lastChecked == checked && doc.refresh == nil)
        assert(doc.propose("", now: later(13)) == .failed && doc.status(now: later(13)).status == .stopped)
        assert(
            doc.propose(String(repeating: "x", count: LivingDocument.maximumBytes + 1), now: later(13))
                == .failed)
        assert(doc.version == 7)
        for status in InkStatus.allCases {
            assert(["Working", "Needs you", "Paused", "Ready", "Stopped"].contains(status.label))
        }

        // Restoring appends. History is never rewritten.
        let history = doc.revisions
        assert(doc.restore(1, now: later(14)) && doc.version == 8 && doc.latest.author == .restored)
        assert(doc.changesSinceViewing(7) == nil && doc.diff(for: 8)?.isEmpty == false)
        assert(Array(doc.revisions.prefix(7)) == history && doc.status(now: later(14)).status == .stopped)
        assert(doc.sections.map(\.body) == first.sections.map(\.body) && !doc.restore(8, now: later(14)))
        // Restored text is the person's choice, so a later update may add to it but not replace it.
        assert(
            doc.propose(update, now: later(15)) == .revised(9) && doc.held.map(\.section.key) == ["flights"])
        assert(doc.sections.map(\.key) == ["", "flights", "hotel", "hotel 2", "weather"])
        assert(doc.sections[1].body.contains("09:10"))
        assert(doc.changesSinceViewing(8)?.to == 9)

        // The routine: due only when the cadence says so, never while paused or on request only.
        var routine = LivingDocument(answer: answer, prompt: "Trip", now: start)!
        assert(routine.policy.cadence == .daily && routine.policy.disclosure.hasSuffix("Using ChatGPT plan"))
        assert(!routine.isDue(now: later(23)) && routine.isDue(now: later(24)))
        routine.fail("Offline", now: later(24))
        assert(!routine.isDue(now: later(25)) && routine.isDue(now: later(48)))
        routine.policy.isPaused = true
        assert(!routine.isDue(now: later(480)))
        routine.policy.isPaused = false
        routine.policy.cadence = .manual
        assert(!routine.isDue(now: later(480)) && routine.policy.disclosure.hasPrefix("Updates when you ask"))

        // Export carries only the document.
        let text = doc.markdown()
        assert(
            text.hasPrefix("# Lisbon trip\n") && text.contains("## Flights") && text.contains("## Sources"))
        assert(doc.updateRequest.contains("NO CHANGE") && doc.updateRequest.contains("The person wrote this"))

        try persistence(doc, start: start)
        try channels(start: start)
    }

    /// An archive written before living documents loads unchanged, and documents survive a save.
    static func persistence(_ document: LivingDocument, start: Date) throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("documents-\(UUID().uuidString)")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }
        let file = root.appendingPathComponent("workspace.json")

        var legacy = Workspace()
        for i in 0..<70 {
            legacy.channels[0].draft = "Prompt \(i)"
            _ = legacy.channels[0].submit()
            legacy.channels[0].turns[i].workers[0].answer = "## Plan\nAnswer \(i)"
            legacy.channels[0].turns[i].workers[0].phase = .finished
        }
        legacy.channels.append(Channel(name: "Travel"))
        // The single-file format from before paging and before documents.
        var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        var rows = raw["channels"] as! [[String: Any]]
        assert(rows.allSatisfy { $0["documents"] == nil })
        rows[1]["documents"] = nil
        raw["channels"] = rows
        try JSONSerialization.data(withJSONObject: raw).write(to: file)

        var state = try Archive(file: file).load()
        assert(state.channels.allSatisfy { $0.documents == nil } && state.channels[0].turns.count == 70)
        let turn = state.channels[0].turns[69]
        let kept = state.channels[0].keepUpdated(turn: turn.id, worker: turn.workers[0].id, now: start)!
        assert(
            state.channels[0].keepUpdated(turn: turn.id, worker: turn.workers[0].id, now: start)?.id
                == kept.id)
        assert(state.channels[0].livingDocuments.count == 1)
        state.channels[1].documents = [document]
        try Archive(file: file).save(state)

        // A fresh launch: documents load with the index, before any deferred history is read.
        let reloaded = try Archive(file: file).load()
        assert(reloaded.channels[1].documents == [document])
        assert(
            reloaded.channels[0].documents == [kept]
                && reloaded.channels[0].document(from: turn.workers[0].id) == kept)
        assert(reloaded.channels[0].turns.count == 70)
        let bytes = try JSONEncoder().encode(document)
        let decoded = try JSONDecoder().decode(LivingDocument.self, from: bytes)
        assert(decoded == document)
    }

    /// Update requests settle from the worker's real end state, per channel.
    static func channels(start: Date) throws {
        var channel = Channel(name: "Travel")
        channel.draft = "Plan"
        let worker = channel.submit()!
        let turn = channel.turns[0].id
        assert(channel.keepUpdated(turn: turn, worker: worker.id, now: start) == nil)
        channel.turns[0].workers[0].answer = "## Plan\nLeave at 9"
        channel.turns[0].workers[0].phase = .finished
        let id = channel.keepUpdated(turn: turn, worker: worker.id, now: start)!.id
        var state = Workspace(channel)
        assert(!state.settleDocuments(now: start))

        func request(_ phase: Worker.Phase, _ answer: String) {
            var refresh = Worker(
                title: "Living document", instructions: [state.channels[0].document(id)!.updateRequest])
            refresh.phase = phase
            refresh.answer = answer
            let next = Turn(prompt: "Update", omitFromContext: true, workers: [refresh])
            state.channels[0].turns.append(next)
            state.channels[0].changeDocument(id) {
                $0.begin(
                    DocumentRefresh(
                        turn: next.id, worker: refresh.id, started: start, base: $0.version, manual: true))
            }
        }
        var other = Channel(name: "Other")
        other.documents = state.channels[0].documents
        state.channels.append(other)

        request(.running, "")
        assert(!state.settleDocuments(now: start))
        assert(
            state.channels[0].documentStatus(state.channels[0].document(id)!, now: start).status == .working)
        let running = state.channels[0].turns.count - 1
        state.channels[0].turns[running].workers[0].appendStreamText("## Plan")
        assert(state.channels[0].writingAnswer(in: state.channels[0].turns[running]) == nil)
        state.channels[0].turns[running].workers[0].answer = "## Plan\nLeave at 10"
        state.channels[0].turns[running].workers[0].phase = .finished
        assert(state.settleDocuments(now: start.addingTimeInterval(60)))
        var document = state.channels[0].document(id)!
        assert(document.version == 2 && document.refresh == nil && document.unread)
        assert(document.latest.turn == state.channels[0].turns[running].id)
        // Another channel's copy is untouched.
        assert(state.channels[1].document(id)!.version == 1)

        request(.partial, "## Plan\nLeave at")
        assert(state.settleDocuments(now: start.addingTimeInterval(120)))
        document = state.channels[0].document(id)!
        assert(document.version == 2 && document.receipts.last?.outcome == .failed)
        assert(
            state.channels[0].documentStatus(document, now: start.addingTimeInterval(120)).status == .stopped)

        request(.stopped, "")
        assert(state.settleDocuments(now: start.addingTimeInterval(180)))
        assert(state.channels[0].document(id)!.receipts.last?.outcome == .stopped)

        // A request removed from the channel ends as a failed check.
        request(.running, "")
        state.channels[0].removeRequest(state.channels[0].turns.last!.id)
        assert(state.settleDocuments(now: start.addingTimeInterval(240)))
        assert(state.channels[0].document(id)!.refresh == nil && state.channels[0].document(id)!.version == 2)

        state.channels[0].removeDocument(id)
        assert(state.channels[0].documents == nil)
    }

    /// The store saves documents with the workspace and never sends an update it may not send.
    @MainActor static func store() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("document-store-\(UUID().uuidString)")
        defer { try? fs.removeItem(at: root) }
        let store = Store(localFolder: root)
        store.channel.draft = "Plan"
        let worker = store.channel.submit()!
        let turn = store.channel.turns[0].id
        let route = WorkerRoute(channel: store.channel.id, turn: turn, worker: worker.id)
        assert(store.keepUpdated(route) == nil && store.issue != nil)
        store.issue = nil
        store.channel.turns[0].workers[0].answer = "## Plan\nLeave at 9"
        store.channel.turns[0].workers[0].phase = .finished
        let id = store.keepUpdated(route)!
        assert(store.keepUpdated(route) == id && store.channel.livingDocuments.count == 1)
        assert(store.changeDocument(id) { $0.edit("plan", heading: "Plan", body: "Leave at 8", now: .now) })
        assert(!store.changeDocument(id) { $0.markViewed() })

        // Signed out: no request is made, by the person or by the routine, and nothing is marked checked.
        assert(!store.canRequest)
        let turns = store.channel.turns.count
        store.refreshDocument(id)
        assert(store.issue != nil && store.channel.turns.count == turns)
        store.refreshDueDocuments(now: Date().addingTimeInterval(90 * 86_400))
        assert(store.channel.turns.count == turns && store.channel.document(id)!.refresh == nil)
        assert(store.channel.document(id)!.receipts.isEmpty)

        let reopened = Store(localFolder: root)
        let saved = reopened.channel.document(id)!
        assert(saved == store.channel.document(id)! && saved.version == 2 && saved.sections[0].mine)
        reopened.removeDocument(id)
        assert(Store(localFolder: root).channel.documents == nil)
    }
}
