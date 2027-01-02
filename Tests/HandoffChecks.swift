import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Stubbed HTTP only. Nothing here can reach GitHub or start a real task.
@MainActor enum HandoffChecks {
    typealias Wire = WriteChecks.Wire
    typealias Box = WriteChecks.Box

    final class Gate: WriteAuthorizer, WriteAccounts {
        var lease: WriteLease?
        var asked = 0
        func account(provider: String, destination: String) -> WriteProposal.Identity? {
            lease?.destinations.contains(destination) == true ? lease?.identity : nil
        }
        func writeLease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease? {
            asked += 1
            return lease
        }
    }

    static let repo = WriteChecks.repo
    static let secret = WriteChecks.secret
    static let page = "https://github.com/example-studio/checkout/copilot/tasks/task-1"
    static let prompt = "Restore the one-tap trial label."

    static func started(_ id: String = "task-1", repo: String = "example-studio/checkout") -> String {
        #"{"id":"\#(id)","html_url":"https://github.com/\#(repo)/copilot/tasks/\#(id)","state":"queued"}"#
    }

    static func task(_ state: String, pull: Int? = nil, head: String? = "copilot/trial-label") -> String {
        let artifact = pull.map { #"{"provider":"github","type":"pull","data":{"id":\#($0)}}"# } ?? ""
        let session =
            #"{"prompt":"\#(prompt)","base_ref":"main""# + (head.map { #","head_ref":"\#($0)""# } ?? "") + "}"
        return #"{"id":"task-1","html_url":"\#(page)","state":"\#(state)","artifacts":[\#(artifact)],"#
            + #""sessions":[\#(session)]}"#
    }

    static func setup(granted: Bool = true) -> (Box, Wire, Gate, WriteDesk) {
        let box = Box()
        box.state.channels[0].repo = repo
        let wire = Wire()
        let gate = Gate()
        if granted {
            gate.lease = WriteLease(
                identity: WriteChecks.me, destinations: [CodingHandoff.destination(repo)],
                secret: WriteSecret(secret), clock: WriteChecks.start)
        }
        let desk = WriteDesk(
            capability: WriteCapability(
                authorizer: gate, transport: wire, adapters: GitHubWrite.all + [CodingHandoff.CopilotTask()]),
            read: { box.state }, change: { box.state.changeWrite($0, $1) },
            persist: {
                box.saves += 1
                return true
            })
        desk.now = { WriteChecks.start }
        return (box, wire, gate, desk)
    }

    static func propose(_ box: Box, _ desk: WriteDesk) throws -> UUID {
        let item = try desk.handoff(from: box.state.channels[0], base: "main", task: prompt)
        assert(box.state.addWrite(item))
        return item.id
    }

    static func sent(_ box: Box, _ wire: Wire, _ desk: WriteDesk) async throws -> UUID {
        let id = try propose(box, desk)
        wire.replies = [.status(201, started())]
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        assert(desk.proposal(id)!.phase == .completed)
        return id
    }

    static func run() async throws {
        try await approve()
        try await statuses()
        try await evidence()
        try await revoked()
        try await unconfirmed()
        try await refused()
        try await foreground()
        try gates()
        print("Coding hand-off approval, status, evidence, recheck and gate checks passed")
    }

    static func approve() async throws {
        let (box, wire, gate, desk) = setup()
        let id = try propose(box, desk)
        let item = desk.proposal(id)!
        // The card shows exactly what will be sent and where. Nothing is sent by proposing.
        assert(item.phase == .pending && wire.requests.isEmpty && gate.asked == 0)
        assert(item.target == ["agent": CodingHandoff.agent, "repo": repo, "base": "main"])
        assert(item.content == ["prompt": prompt] && item.identity == WriteChecks.me)
        let adapter = desk.adapter(for: item)!
        assert(adapter.targetFields.map(\.label) == ["To", "Repository", "Branch"])
        assert(adapter.effect(target: item.target, identity: item.identity).contains("bills finn-example"))

        wire.replies = [.status(201, started())]
        await desk.approve(id, revision: item.revision)
        await desk.approve(id, revision: item.revision)
        let done = desk.proposal(id)!
        assert(done.phase == .completed && done.receipt?.url.absoluteString == page && gate.asked == 1)
        assert(wire.requests.count == 1)
        let request = wire.requests[0]
        assert(request.httpMethod == "POST")
        assert(
            request.url?.absoluteString == "https://api.github.com/agents/repos/example-studio/checkout/tasks"
        )
        assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + secret)
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        assert(
            body.count == 3 && body["prompt"] as? String == prompt && body["base_ref"] as? String == "main")
        assert(body["create_pull_request"] as? Bool == true)
        // Sent is not ready, and the credential is never saved.
        assert(done.progress == nil && desk.follows(done))
        let saved = String(decoding: try JSONEncoder().encode(box.state), as: UTF8.self)
        assert(!saved.contains(secret))
        let copy = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(box.state))
        assert(copy.write(id) == done)
    }

    static func statuses() async throws {
        let expected: [(String, WriteProgress.Status)] = [
            ("queued", .working), ("in_progress", .working), ("waiting_for_user", .needsYou),
            ("idle", .paused), ("failed", .stopped), ("timed_out", .stopped), ("cancelled", .stopped),
            ("something_new", .paused), ("completed", .needsYou),
        ]
        for (state, status) in expected {
            let (box, wire, _, desk) = setup()
            let id = try await sent(box, wire, desk)
            wire.replies = [.status(200, task(state))]
            await desk.track(id)
            let progress = desk.proposal(id)!.progress!
            // A failure is never ready, and finished without a confirmed pull request is not ready.
            assert(progress.status == status && progress.evidence == nil, state)
            assert(wire.posts.count == 1 && wire.requests.last?.httpMethod == "GET")
            assert(
                wire.requests.last?.url?.absoluteString
                    == "https://api.github.com/agents/repos/example-studio/checkout/tasks/task-1")
            // A settled task is not asked about again.
            let count = wire.requests.count
            await desk.track(id)
            assert(progress.settled == (wire.requests.count == count))
        }
        // A failed look leaves the hand-off as it was, paused, and sends nothing again.
        let (box, wire, _, desk) = setup()
        let id = try await sent(box, wire, desk)
        for reply in [
            Wire.Reply.status(500, "{}"), .fail(.timedOut), .status(200, "not json"), .status(403, "{}"),
        ] {
            wire.replies = [reply]
            await desk.track(id)
            assert(desk.proposal(id)!.progress?.status == .paused && desk.proposal(id)!.phase == .completed)
        }
        assert(wire.posts.count == 1)
    }

    static func evidence() async throws {
        let pulls =
            #"[{"id":7,"html_url":"https://github.com/example-studio/checkout/pull/3"},"#
            + #"{"id":42,"html_url":"https://github.com/example-studio/checkout/pull/8"}]"#
        let (box, wire, _, desk) = setup()
        let id = try await sent(box, wire, desk)
        wire.replies = [.status(200, task("in_progress", pull: 42)), .status(200, pulls)]
        await desk.track(id)
        var progress = desk.proposal(id)!.progress!
        assert(progress.status == .working && progress.evidence?.absoluteString.hasSuffix("/pull/8") == true)
        let lookup = wire.requests.last!.url!.absoluteString
        assert(lookup.hasPrefix("https://api.github.com/repos/example-studio/checkout/pulls?"))
        assert(lookup.contains("head=example-studio:copilot/trial-label"))
        wire.replies = [.status(200, task("completed", pull: 42)), .status(200, pulls)]
        await desk.track(id)
        progress = desk.proposal(id)!.progress!
        assert(progress.status == .ready && progress.evidence?.absoluteString.hasSuffix("/pull/8") == true)
        assert(!desk.follows(desk.proposal(id)!) && wire.posts.count == 1)

        // A link outside the approved repository, or a pull that is not the task's, is not evidence.
        let wrong = [
            #"[{"id":42,"html_url":"https://github.com/other/place/pull/8"}]"#,
            #"[{"id":42,"html_url":"https://evil.example/example-studio/checkout/pull/8"}]"#,
            #"[{"id":41,"html_url":"https://github.com/example-studio/checkout/pull/8"}]"#, "[]",
        ]
        for body in wrong {
            let (box, wire, _, desk) = setup()
            let id = try await sent(box, wire, desk)
            wire.replies = [.status(200, task("completed", pull: 42)), .status(200, body)]
            await desk.track(id)
            let progress = desk.proposal(id)!.progress!
            assert(progress.status == .needsYou && progress.evidence == nil, body)
        }
        // A branch name from the service that is not a plain name is never put in a request.
        let (other, line, _, second) = setup()
        let next = try await sent(other, line, second)
        line.replies = [.status(200, task("completed", pull: 42, head: "a b&state=x"))]
        await second.track(next)
        assert(line.requests.count == 2 && second.proposal(next)!.progress?.status == .needsYou)
    }

    static func revoked() async throws {
        // Access lost between review and approval: nothing is sent.
        let (box, wire, gate, desk) = setup()
        let id = try propose(box, desk)
        gate.lease = nil
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        assert(wire.requests.isEmpty && desk.proposal(id)!.phase != .completed)
        assert(desk.proposal(id)!.receipt == nil)

        // Access for another repository does not cover this one.
        gate.lease = WriteLease(
            identity: WriteChecks.me, destinations: [CodingHandoff.destination("example-studio/other")],
            secret: WriteSecret(secret))
        let again = desk.proposal(id)!
        if again.phase == .notSent { desk.reviewAgain(id) }
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        assert(wire.requests.isEmpty)

        // Access lost after sending: the check is not made and the task is not called failed or ready.
        let (late, line, door, second) = setup()
        let sentID = try await sent(late, line, second)
        door.lease = nil
        await second.track(sentID)
        let progress = second.proposal(sentID)!.progress!
        assert(
            progress.status == .paused && progress.detail.contains("Reconnect") && line.requests.count == 1)
    }

    static func unconfirmed() async throws {
        let (box, wire, _, desk) = setup()
        let id = try propose(box, desk)
        wire.replies = [.fail(.timedOut)]
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        assert(desk.proposal(id)!.phase == .unconfirmed && !desk.follows(desk.proposal(id)!))
        // The check lists this repository's recent tasks, then reads each one. It never sends again.
        let list =
            #"{"tasks":[{"id":"task-0","created_at":"\#(WriteChecks.created)"},"#
            + #"{"id":"task-1","created_at":"\#(WriteChecks.created)"}]}"#
        wire.replies = [.status(200, list), .status(404, "{}"), .status(200, task("in_progress"))]
        await desk.reconcile(id)
        let found = desk.proposal(id)!
        assert(
            found.phase == .completed && found.receipt?.url.absoluteString == page && wire.posts.count == 1)
        assert(
            wire.requests[1].url!.absoluteString.hasPrefix(
                "https://api.github.com/agents/repos/example-studio/checkout/tasks?"))

        // No match, or more than one, settles nothing and points at GitHub. Never sent again.
        for (answers, word) in [
            ([.status(200, #"{"tasks":[]}"#)], "no matching task"),
            (
                [
                    .status(200, list),
                    .status(200, task("in_progress").replacingOccurrences(of: "task-1", with: "task-0")),
                    .status(200, task("in_progress")),
                ], "More than one"
            ),
        ] as [([WriteChecks.Wire.Reply], String)] {
            let (box, wire, _, desk) = setup()
            let id = try propose(box, desk)
            wire.replies = [.fail(.timedOut)]
            await desk.approve(id, revision: desk.proposal(id)!.revision)
            wire.replies = answers
            await desk.reconcile(id)
            let item = desk.proposal(id)!
            assert(item.phase == .unconfirmed && item.receipt == nil && wire.posts.count == 1)
            assert(item.note?.contains(word) == true)
            assert(item.lookup?.absoluteString == "https://github.com/example-studio/checkout/copilot/tasks")
        }

        // Without GitHub's time of sending, one small read asks GitHub for its clock first.
        // The phone's clock, here set a day fast, never filters results.
        let (blind, cable, door, third) = setup()
        door.lease?.clock = nil
        let late = try propose(blind, third)
        cable.replies = [.fail(.timedOut)]
        await third.approve(late, revision: third.proposal(late)!.revision)
        cable.clock = { WriteChecks.start.addingTimeInterval(30) }
        third.now = { WriteChecks.start.addingTimeInterval(30) }
        cable.replies = [
            .status(200, #"{"tasks":[]}"#), .status(200, list), .status(404, "{}"),
            .status(200, task("in_progress")),
        ]
        await third.reconcile(late)
        assert(third.proposal(late)!.phase == .completed && cable.posts.count == 1)
        assert(cable.requests[1].url!.query == "per_page=1")
        // An answer without GitHub's clock cannot place the attempt.
        let (dark, cord, gate, fourth) = setup()
        gate.lease?.clock = nil
        let lost = try propose(dark, fourth)
        cord.replies = [.fail(.timedOut)]
        await fourth.approve(lost, revision: fourth.proposal(lost)!.revision)
        cord.dated = false
        cord.replies = [.status(200, #"{"tasks":[]}"#), .status(200, list)]
        await fourth.reconcile(lost)
        assert(fourth.proposal(lost)!.phase == .unconfirmed && cord.requests.count == 2)

        // A task page for a different repository is not accepted as the answer.
        let (other, line, _, second) = setup()
        let next = try propose(other, second)
        line.replies = [.status(201, started(repo: "other/place"))]
        await second.approve(next, revision: second.proposal(next)!.revision)
        assert(second.proposal(next)!.phase == .unconfirmed && second.proposal(next)!.receipt == nil)
    }

    static func refused() async throws {
        for status in [401, 403, 404, 422, 429] {
            let (box, wire, _, desk) = setup()
            let id = try propose(box, desk)
            wire.replies = [.status(status, "{}")]
            await desk.approve(id, revision: desk.proposal(id)!.revision)
            let item = desk.proposal(id)!
            assert(item.phase == .notSent && item.receipt == nil && item.progress == nil, "\(status)")
            assert(item.note?.contains("Nothing was sent") == true && !desk.follows(item))
        }
    }

    static func foreground() async throws {
        let (box, wire, gate, desk) = setup()
        let working = try await sent(box, wire, desk)
        let finished = try await sent(box, wire, desk)
        wire.replies = [.status(200, task("failed"))]
        await desk.track(finished)
        let waiting = try propose(box, desk)
        let unsure = try propose(box, desk)
        wire.replies = [.fail(.timedOut)]
        await desk.approve(unsure, revision: desk.proposal(unsure)!.revision)
        assert(desk.proposal(unsure)!.phase == .unconfirmed)
        let before = wire.requests.count
        let asked = gate.asked

        // Coming forward looks once at the hand-off that can still change, and at nothing else.
        wire.replies = [.status(200, task("waiting_for_user"))]
        await desk.trackUnfinished()
        assert(wire.requests.count == before + 1 && wire.requests.last?.httpMethod == "GET")
        assert(gate.asked == asked + 1 && wire.posts.count == 3)
        assert(desk.proposal(working)!.progress?.status == .needsYou)
        assert(desk.proposal(finished)!.progress?.status == .stopped)
        assert(desk.proposal(waiting)!.phase == .pending && desk.proposal(unsure)!.phase == .unconfirmed)

        // Each return looks again while it is unfinished, and stops once it is settled.
        wire.replies = [.status(200, task("cancelled"))]
        await desk.trackUnfinished()
        await desk.trackUnfinished()
        assert(wire.requests.count == before + 2 && desk.proposal(working)!.progress?.status == .stopped)

        // Without access nothing is requested, and an archived channel is left alone.
        let (other, line, door, second) = setup()
        let id = try await sent(other, line, second)
        other.state.channels[0].archived = true
        await second.trackUnfinished()
        assert(line.requests.count == 1 && second.proposal(id)!.progress == nil)
        other.state.channels[0].archived = nil
        door.lease = nil
        await second.trackUnfinished()
        assert(line.requests.count == 1 && second.proposal(id)!.progress?.status == .paused)

        // No capability, no look.
        let off = WriteChecks.desk(other, line, nil)
        await off.trackUnfinished()
        assert(line.requests.count == 1)
    }

    static func gates() throws {
        // No connection, no entry point and no proposal.
        let (box, _, _, desk) = setup(granted: false)
        assert(desk.handoffAccount(for: box.state.channels[0]) == nil)
        assert((try? desk.handoff(from: box.state.channels[0], base: "main", task: prompt)) == nil)
        // The ordinary write capability does not include the hand-off.
        let plain = WriteChecks.desk(box, Wire(), WriteChecks.granted())
        assert(plain.handoffAccount(for: box.state.channels[0]) == nil)
        let off = WriteChecks.desk(box, Wire(), nil)
        assert(off.handoffAccount(for: box.state.channels[0]) == nil)
        #if DEBUG
            assert(WriteCapability.tour(false, arguments: ["--handoff-tour"]) == nil)
            assert(WriteCapability.tour(true, arguments: []) == nil)
            assert(WriteCapability.tour(true, arguments: ["--handoff-tour", "--write-off"]) == nil)
            assert(WriteCapability.tour(true, arguments: ["--handoff-tour"]) != nil)
        #endif

        // A channel with no repository, bad input and another destination are refused before review.
        let (bound, _, _, ready) = setup()
        var loose = bound.state.channels[0]
        loose.repo = nil
        assert(ready.handoffAccount(for: loose) == nil)
        let channel = bound.state.channels[0]
        assert((try? ready.handoff(from: channel, base: "main", task: "  ")) == nil)
        assert((try? ready.handoff(from: channel, base: "a b", task: prompt)) == nil)
        let long = String(repeating: "a", count: CodingHandoff.maxTask + 1)
        assert((try? ready.handoff(from: channel, base: "main", task: long)) == nil)
        let adapter = CodingHandoff.CopilotTask()
        assert(
            (try? adapter.validate(
                target: ["agent": "Other agent", "repo": repo, "base": "main"], content: ["prompt": prompt]))
                == nil)
        for bad in [
            "http://github.com/example-studio/checkout/copilot/tasks/a",
            "https://github.com/example-studio/checkout/copilot/tasks/a?x=1",
            "https://github.com/example-studio/checkout/copilot/tasks/a/b",
            "https://github.com.evil.example/example-studio/checkout/copilot/tasks/a",
            "https://github.com/example-studio/other/copilot/tasks/a",
        ] {
            assert(CodingHandoff.task(URL(string: bad)!, in: repo) == nil, bad)
        }
    }
}
