import Foundation

enum LiveSurfaceChecks {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func check() throws {
        checkLinks()
        try checkAssignment()
        checkDeferredHistory()
        try checkStorage(checkWidget())
        checkStoppedCorrection()
        checkUpcomingFollowUp()
        print("Live surface links, local assignment state, widget snapshot and storage checks passed")
    }

    private static func checkLinks() {
        let channel = UUID()
        let turn = UUID()
        let worker = UUID()
        let item = UUID()
        let links: [BlotLink] = [
            .needsYou, .channel(channel), .turn(channel: channel, turn: turn),
            .worker(channel: channel, turn: turn, worker: worker), .followUp(channel: channel, item: item),
            .repository(channel: channel),
        ]
        for link in links {
            assert(BlotLink(url: link.url) == link)
            assert(BlotLink(url: URL(string: link.url.absoluteString.lowercased())!) == link)
        }
        let invalid = [
            "https://needs-you", "BLOT://needs-you", "blot:needs-you", "blot://unknown",
            "blot:///needs-you", "blot://%6Eeeds-you", "blot://needs-you/", "blot://needs-you?",
            "blot://needs-you#detail", "blot://user@needs-you", "blot://needs-you:123",
            "blot://channel", "blot://channel/not-a-uuid", "blot://channel//\(channel)",
            "blot://channel/\(channel)/\(turn)", "blot://channel/\(channel)%2F\(turn)",
            "blot://worker/\(channel)/\(turn)", "blot://follow-up/\(channel)/",
            "blot://channel/repository", "blot://channel/\(channel)/repository/\(item)",
            "blot://channel/\(channel)/repository?check=\(item)",
        ]
        assert(invalid.allSatisfy { BlotLink(url: URL(string: $0)!) == nil })

        let route = WorkerRoute(channel: channel, turn: turn, worker: worker)
        let result = ResultLink(channel: channel, turn: turn, worker: worker, generation: UUID(), grant: nil)
        assert(BlotLink.forTarget(.task(route, generation: result.generation)) == links[3])
        assert(BlotLink.forTarget(.active(route, generation: result.generation)) == links[3])
        assert(BlotLink.forTarget(.catchUp(result)) == links[3])
        assert(BlotLink.forTarget(.found(result, owner: nil)) == links[3])
        assert(BlotLink.forTarget(.followUp(channel: channel, item: item, due: now)) == links[4])
        assert(BlotLink.forTarget(.browser(channel: channel, job: item)) == links[1])
        assert(
            BlotLink.forTarget(.repository(channel: channel, check: item, stage: .failed, permission: nil))
                == links[5])
    }

    private static func checkAssignment() throws {
        assert(LiveAssignmentState(workspace: Workspace(), now: now) == nil)
        let prompt = String(repeating: "a", count: 125)
        let lead = Worker(
            title: "Review", instructions: [prompt], updated: now.addingTimeInterval(-5),
            note: "Reading notes")
        let check = Worker(
            title: "Compare", instructions: [prompt], updated: now.addingTimeInterval(-1),
            note: "Checking dates")
        let blocked = Worker(title: "Source", instructions: [prompt], phase: .blocked, note: "Needs access")
        let old = Turn(date: now.addingTimeInterval(-60), prompt: "  \(prompt)\n", workers: [lead])
        let newer = Turn(
            date: now.addingTimeInterval(-10), prompt: "Newer request",
            workers: [Worker(title: "New", instructions: ["Newer request"])])
        var workspace = Workspace(Channel(name: "Studio"))
        let channel = workspace.selected
        workspace.channels[0].turns = [old, newer]

        let single = LiveAssignmentState(workspace: workspace, now: now)
        assert(single?.assignmentID == old.id && single?.channelID == channel)
        let encoded = String(decoding: try JSONEncoder().encode(single), as: UTF8.self)
        assert(!encoded.contains("Studio") && !encoded.contains("Reading notes") && !encoded.contains("aaaa"))
        let later = LiveAssignmentState(workspace: workspace, now: now.addingTimeInterval(50))
        assert(later?.staleDate == now.addingTimeInterval(55))
        assert(single?.workerCount == 1 && single?.updatedAt == lead.updated)
        assert(single?.deepLink == BlotLink.worker(channel: channel, turn: old.id, worker: lead.id).url)

        workspace.channels[0].turns[0].workers += [check, blocked]
        let multiple = LiveAssignmentState(workspace: workspace, now: now)
        assert(multiple?.workerCount == 2)
        assert(multiple?.updatedAt == check.updated && multiple?.deepLink == single?.deepLink)

        workspace.channels[0].turns[0].workers[0].phase = .finished
        workspace.channels[0].turns[0].workers[1].phase = .paused
        let newest = LiveAssignmentState(workspace: workspace, now: now)
        assert(newest?.assignmentID == newer.id && newest?.updatedAt == newer.date)
        workspace.channels[0].turns.removeLast()
        assert(LiveAssignmentState(workspace: workspace, now: now) == nil)
    }

    private static func checkDeferredHistory() {
        let running = Turn(
            prompt: "Working now", workers: [Worker(title: "Review", instructions: ["Review"])])
        var workspace = Workspace(Channel(name: "Studio"))
        workspace.channels[0].turns = [running]
        let answer = Worker(
            title: "Review", instructions: ["Review"], phase: .finished, answer: "An earlier answer")
        let finished = Turn(prompt: "Earlier work", workers: [answer])
        var cold = Channel(name: "Old work")
        cold.deferTurns(
            History.Deferred(owner: NSObject()) { ([finished], true) }, preview: "An earlier answer")
        workspace.channels.append(cold)
        assert(LiveAssignmentState(workspace: workspace, now: now)?.assignmentID == running.id)
        assert(WidgetSnapshot(workspace: workspace, now: now).lastAnswer == nil)
        assert(workspace.channels[1].turns == [finished])
        assert(WidgetSnapshot(workspace: workspace, now: now).lastAnswer?.excerpt == answer.answer)
    }

    private static func checkWidget() -> WidgetSnapshot {
        let empty = WidgetSnapshot(workspace: Workspace(), now: now)
        assert(empty.needsYouCount == 0 && empty.needsYouLink == BlotLink.needsYou.url)
        assert(empty.needsYouHeadline == nil && empty.needsYouChannel == nil && empty.lastAnswer == nil)

        var studio = Channel(name: "Studio")
        var archived = Channel(name: "Archived", archived: true)
        let answer = Worker(
            title: "Summary", instructions: ["Summarize"], updated: now.addingTimeInterval(-5),
            phase: .finished, answer: "  Clear\n\t skies. \n " + String(repeating: "a", count: 170))
        let earlier = Worker(
            title: "Prior", instructions: ["Check"], updated: now.addingTimeInterval(-20),
            phase: .finished, answer: "Earlier result")
        let blocked = Worker(
            title: "Access", instructions: ["Read the notes"], updated: now - 1, phase: .blocked,
            answer: "Incomplete")
        let whitespace = Worker(
            title: "Empty", instructions: ["Check"], updated: now, phase: .finished, answer: "  \n\t")
        let archivedWorker = Worker(
            title: "Archived", instructions: ["Check"], updated: now,
            phase: .finished, answer: "Not for the widget")
        let turn = Turn(date: now.addingTimeInterval(-60), prompt: "Summarize", workers: [answer])
        let pending = Turn(prompt: "Read the notes", workers: [blocked])
        studio.turns = [turn, Turn(date: now, prompt: "Check", workers: [earlier, whitespace]), pending]
        archived.turns = [Turn(date: now, prompt: "Archive", workers: [archivedWorker])]
        let followUp = BriefItem(kind: .commitment, text: "Review draft", due: now)
        studio.savedItems = [followUp]
        var workspace = Workspace(studio)
        workspace.channels.append(archived)
        let snapshot = WidgetSnapshot(workspace: workspace, now: now)
        assert(snapshot.needsYouCount == 2 && snapshot.needsYouChannel == "Studio")
        assert(snapshot.needsYouHeadline == pending.prompt && snapshot.updatedAt == now)
        assert(
            snapshot.needsYouLink
                == BlotLink.worker(channel: studio.id, turn: pending.id, worker: blocked.id).url)
        assert(
            snapshot.lastAnswer?.excerpt
                == String(("Clear skies. " + String(repeating: "a", count: 170)).prefix(160)))
        assert(snapshot.lastAnswer?.channelID == studio.id && snapshot.lastAnswer?.channelName == "Studio")
        assert(snapshot.lastAnswer?.turnID == turn.id && snapshot.lastAnswer?.workerID == answer.id)
        assert(snapshot.lastAnswer?.date == answer.updated)
        assert(
            snapshot.lastAnswer?.deepLink
                == BlotLink.worker(channel: studio.id, turn: turn.id, worker: answer.id).url)

        workspace.channels[0].turns.removeLast()
        workspace.channels[0].turns[0].workers[0].answer = ""
        workspace.channels[0].turns[0].workers[0].previous = ["Oldest", "Saved summary"]
        let fallback = WidgetSnapshot(workspace: workspace, now: now)
        assert(fallback.needsYouLink == BlotLink.followUp(channel: studio.id, item: followUp.id).url)
        workspace.channels[0].turns.removeLast()
        assert(WidgetSnapshot(workspace: workspace, now: now).lastAnswer?.excerpt == "Saved summary")
        return snapshot
    }

    private static func checkStoppedCorrection() {
        let finishedAt = now.addingTimeInterval(-30)
        var worker = Worker(
            title: "Summary", instructions: ["Summarize", "Make it shorter"], updated: now,
            phase: .paused, answer: "Incomplete correction", previous: ["Finished summary"])
        worker.revisions = [
            RevisionStamp(offset: 0, generation: UUID(), updated: finishedAt, phase: .finished)
        ]
        let turn = Turn(prompt: "Summarize", workers: [worker])
        var workspace = Workspace(Channel(name: "Studio"))
        workspace.channels[0].turns = [turn]
        let answer = WidgetSnapshot(workspace: workspace, now: now).lastAnswer
        assert(answer?.excerpt == "Finished summary" && answer?.date == finishedAt)
        assert(
            answer?.deepLink
                == BlotLink.worker(channel: workspace.selected, turn: turn.id, worker: worker.id).url)
        workspace.channels[0].turns[0].workers[0].revisions = [
            RevisionStamp(offset: 0, generation: UUID(), updated: finishedAt, phase: .partial)
        ]
        assert(WidgetSnapshot(workspace: workspace, now: now).lastAnswer == nil)
    }

    private static func checkUpcomingFollowUp() {
        let activation = now.addingTimeInterval(60)
        let later = BriefItem(kind: .commitment, text: "Send notes", due: now.addingTimeInterval(120))
        let next = BriefItem(kind: .commitment, text: "Review draft", due: activation)
        let done = BriefItem(
            kind: .commitment, text: "Done", due: now.addingTimeInterval(30), done: true)
        var workspace = Workspace(Channel(name: "Studio"))
        assert(WidgetSnapshot(workspace: workspace, now: now).followUps.isEmpty)
        workspace.channels[0].savedItems = [later, next, done]
        let answer = Worker(
            title: "Notes", instructions: ["Summarize"], updated: now, phase: .finished, answer: "Notes")
        workspace.channels[0].turns = [Turn(date: now, prompt: "Notes", workers: [answer])]
        let snapshot = WidgetSnapshot(workspace: workspace, now: now)
        let link = BlotLink.followUp(channel: workspace.selected, item: next.id).url
        assert(
            snapshot.needsYouCount == 0
                && snapshot.followUps.map(\.activationDate) == [activation, later.due])
        assert(snapshot.lastAnswer?.excerpt == answer.answer)
        assert(snapshot.includingDueFollowUps(at: now) == snapshot)
        assert(snapshot.includingDueFollowUps(at: activation - 1) == snapshot)
        let activated = snapshot.includingDueFollowUps(at: activation)
        assert(activated.needsYouCount == 1 && activated.needsYouHeadline == next.text)
        assert(activated.needsYouChannel == "Studio" && activated.needsYouLink == link)
        assert(activated.followUps.map(\.activationDate) == [later.due])
        assert(activated.includingDueFollowUps(at: activation) == activated)
        let bothActivated = activated.includingDueFollowUps(at: later.due!)
        assert(bothActivated == snapshot.includingDueFollowUps(at: later.due!))
        assert(bothActivated.needsYouCount == 2 && bothActivated.needsYouLink == link)
        assert(bothActivated.followUps.isEmpty)

        let due = BriefItem(kind: .commitment, text: "Check the notes", due: now)
        workspace.channels[0].savedItems?.append(due)
        let pending = WidgetSnapshot(workspace: workspace, now: now)
        let both = pending.includingDueFollowUps(at: activation)
        assert(pending.needsYouCount == 1 && pending.needsYouHeadline == due.text)
        assert(both.needsYouCount == 2 && both.needsYouHeadline == due.text)
        assert(both.needsYouLink == pending.needsYouLink)
        assert(pending.includingDueFollowUps(at: later.due!).needsYouCount == 3)
    }

    private static func checkStorage(_ snapshot: WidgetSnapshot) throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let directory = SurfaceStorage.resolvedDirectory(
            appGroup: nil, fileManager: files, fallbackBase: base)
        assert(directory == base.appendingPathComponent("BlotSurface", isDirectory: true))
        defer { try? files.removeItem(at: base) }
        let store = SurfaceStorage(directory: directory)
        assert(store.read() == nil)
        try store.write(snapshot)
        assert(store.read() == snapshot)
        let file = directory.appendingPathComponent("snapshot.json")
        let data = try Data(contentsOf: file)
        assert(!String(decoding: data, as: UTF8.self).contains("\"prompt\""))
        var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var answer = legacy["lastAnswer"] as! [String: Any]
        answer["prompt"] = "Private question"
        legacy["lastAnswer"] = answer
        try JSONSerialization.data(withJSONObject: legacy).write(to: file)
        assert(store.read() == snapshot)
        try store.write(store.read()!)
        let rewritten = try Data(contentsOf: file)
        assert(!String(decoding: rewritten, as: UTF8.self).contains("Private question"))
        let empty = WidgetSnapshot(workspace: Workspace(), now: now)
        try store.write(empty)
        assert(store.read() == empty)

        try Data("invalid JSON".utf8).write(to: file)
        assert(store.read() == nil)
        do {
            try SurfaceStorage(directory: file).write(snapshot)
            assertionFailure("A non-directory storage location should not accept snapshots")
        } catch let error as CocoaError {
            assert(error.code == .fileWriteFileExists || error.code == .fileWriteUnknown)
        }
    }
}
