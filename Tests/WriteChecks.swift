import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Stubbed HTTP only. No write-capable connection exists, so nothing here can reach GitHub.
@MainActor enum WriteChecks {
    final class Wire: WriteTransport, @unchecked Sendable {
        enum Reply {
            case status(Int, String)
            case fail(URLError.Code)
        }
        var requests = [URLRequest]()
        var replies = [Reply]()
        var before: (@MainActor () async -> Void)?
        /// GitHub's own clock, sent as the Date header. Follows the desk unless a check sets it apart.
        var clock: @MainActor () -> Date = { WriteChecks.start }
        var dated = true

        static func http(_ date: Date) -> String {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(identifier: "GMT")
            format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            return format.string(from: date)
        }

        var posts: [URLRequest] { requests.filter { $0.httpMethod == "POST" } }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            await MainActor.run { requests.append(request) }
            if let before { await before() }
            let reply = await MainActor.run {
                replies.isEmpty ? Reply.fail(.timedOut) : replies.removeFirst()
            }
            let date = await MainActor.run { dated ? Self.http(clock()) : nil }
            switch reply {
            case .fail(let code): throw URLError(code)
            case .status(let status, let body):
                return (
                    Data(body.utf8),
                    HTTPURLResponse(
                        url: request.url!, statusCode: status, httpVersion: nil,
                        headerFields: date.map { ["Date": $0] })!
                )
            }
        }
    }

    final class Gate: WriteAuthorizer {
        var lease: WriteLease?
        var asked = 0
        var onAsk: (@MainActor () -> Void)?
        func writeLease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease? {
            asked += 1
            onAsk?()
            await Task.yield()
            return lease
        }
    }

    final class Box {
        var state = Workspace(Channel(name: "Studio"))
        var saves = 0
        var failSave = false
        var archive: Archive?
    }

    static let secret = "synthetic-write-credential"
    static let me = WriteProposal.Identity(account: UUID(), provider: "GitHub", login: "finn-example")
    static let repo = "example-studio/checkout"
    static let created = "2030-01-01T00:00:00Z"
    static let start = ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z")!

    static func pull(in box: Box, origin: UUID? = nil) -> UUID {
        let item = WriteProposal(
            channel: box.state.channels[0].id, origin: origin, adapter: "github.pull-request", identity: me,
            target: ["repo": repo, "base": "main", "head": "fix/trial-label"],
            content: ["title": "Restore the trial label", "body": "One tap again."])
        box.state.channels[0].writes = (box.state.channels[0].writes ?? []) + [item]
        return item.id
    }

    static func comment(in box: Box) -> UUID {
        let item = WriteProposal(
            channel: box.state.channels[0].id, adapter: "github.issue-comment", identity: me,
            target: ["repo": repo, "number": "12"], content: ["body": "Confirmed on iOS.\nThanks."])
        box.state.channels[0].writes = (box.state.channels[0].writes ?? []) + [item]
        return item.id
    }

    static func desk(_ box: Box, _ wire: Wire, _ gate: Gate?) -> WriteDesk {
        let capability = gate.map { WriteCapability(authorizer: $0, transport: wire) }
        let desk = WriteDesk(
            capability: capability, read: { box.state }, change: { box.state.changeWrite($0, $1) },
            persist: {
                guard !box.failSave else { return false }
                box.saves += 1
                if let archive = box.archive { try! archive.save(box.state) }
                return true
            })
        desk.now = { start }
        wire.clock = { [weak desk] in desk?.now() ?? start }
        return desk
    }

    static func granted() -> Gate {
        let gate = Gate()
        // The authorizer saw GitHub's clock while checking access, just before sending.
        gate.lease = WriteLease(identity: me, destinations: [repo], secret: WriteSecret(secret), clock: start)
        return gate
    }

    static func json(_ request: URLRequest) -> [String: String] {
        (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: String]) ?? [:]
    }

    static let opened = #"{"html_url":"https://github.com/example-studio/checkout/pull/7"}"#

    static func run() async throws {
        try await approve()
        await reject()
        try await editThenApprove()
        await revoked()
        await timeout()
        #if DEBUG
            try await tourTimeout()
        #endif
        await fastClock()
        await duplicateTaps()
        try await relaunch()
        await refusals()
        await gateOff()
        staleAndDisconnect()
        validation()
        print("Write approval, recheck, reconciliation, duplicate tap and relaunch checks passed")
    }

    static func approve() async throws {
        let box = Box()
        let wire = Wire()
        let gate = granted()
        let desk = desk(box, wire, gate)
        let id = pull(in: box)
        wire.replies = [.status(201, opened)]
        let revision = desk.proposal(id)!.revision
        await desk.approve(id, revision: revision)
        let done = desk.proposal(id)!
        assert(done.phase == .completed && done.receipt?.url.absoluteString.hasSuffix("/pull/7") == true)
        assert(wire.requests.count == 1 && gate.asked == 1 && box.saves == 3)
        let sent = wire.requests[0]
        assert(sent.httpMethod == "POST")
        assert(sent.url?.absoluteString == "https://api.github.com/repos/example-studio/checkout/pulls")
        assert(sent.value(forHTTPHeaderField: "Authorization") == "Bearer " + secret)
        assert(
            json(sent) == [
                "title": "Restore the trial label", "body": "One tap again.", "head": "fix/trial-label",
                "base": "main",
            ])
        // A receipt is final. Nothing approves, edits or declines it.
        await desk.approve(id, revision: revision)
        await desk.approve(id, revision: done.revision)
        desk.decline(id)
        try desk.edit(id, content: ["title": "Other", "body": ""])
        assert(desk.proposal(id) == done && wire.requests.count == 1)
        // The credential never enters the workspace or a description.
        let saved = String(decoding: try JSONEncoder().encode(box.state), as: UTF8.self)
        assert(!saved.contains(secret) && !"\(gate.lease!)".contains(secret))

        let note = comment(in: box)
        wire.replies = [
            .status(
                201, #"{"html_url":"https://github.com/example-studio/checkout/issues/12#issuecomment-5"}"#)
        ]
        await desk.approve(note, revision: desk.proposal(note)!.revision)
        assert(desk.proposal(note)!.phase == .completed && wire.posts.count == 2)
        assert(wire.posts[1].url?.path == "/repos/example-studio/checkout/issues/12/comments")
        assert(json(wire.posts[1]) == ["body": "Confirmed on iOS.\nThanks."])
    }

    static func reject() async {
        let box = Box()
        let wire = Wire()
        let gate = granted()
        let desk = desk(box, wire, gate)
        let id = pull(in: box)
        let revision = desk.proposal(id)!.revision
        desk.decline(id)
        assert(desk.proposal(id)!.phase == .declined)
        await desk.approve(id, revision: revision)
        desk.reviewAgain(id)
        assert(desk.proposal(id)!.phase == .declined && wire.requests.isEmpty && gate.asked == 0)
    }

    static func editThenApprove() async throws {
        let box = Box()
        let wire = Wire()
        let desk = desk(box, wire, granted())
        let id = pull(in: box)
        let shown = desk.proposal(id)!.revision
        do {
            try desk.edit(id, content: ["title": "", "body": ""])
            fatalError("Expected rejection")
        } catch {}
        assert(desk.proposal(id)!.revision == shown)
        try desk.edit(id, content: ["title": "Trial label: one tap", "body": "Edited."])
        let edited = desk.proposal(id)!.revision
        assert(edited != shown)
        // An approval for the text shown before the edit does nothing.
        await desk.approve(id, revision: shown)
        assert(desk.proposal(id)!.phase == .pending && wire.requests.isEmpty)
        wire.replies = [.status(201, opened)]
        await desk.approve(id, revision: edited)
        assert(desk.proposal(id)!.phase == .completed && wire.posts.count == 1)
        assert(
            json(wire.posts[0])["title"] == "Trial label: one tap" && json(wire.posts[0])["body"] == "Edited."
        )
    }

    static func revoked() async {
        let box = Box()
        let wire = Wire()
        let gate = granted()
        let desk = desk(box, wire, gate)
        let id = pull(in: box)
        // Access is present when the card is shown and gone when the request would start.
        gate.onAsk = {
            assert(box.state.write(id)!.phase == .approved)
            gate.lease = nil
        }
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        var item = desk.proposal(id)!
        assert(item.phase == .notSent && item.sealed == nil && wire.requests.isEmpty)
        assert(item.note?.contains("Nothing was sent") == true)
        // Another account, another login or another repository is never a fallback.
        gate.onAsk = nil
        for lease in [
            WriteLease(
                identity: .init(account: UUID(), provider: "GitHub", login: me.login), destinations: [repo],
                secret: WriteSecret(secret)),
            WriteLease(
                identity: .init(account: me.account, provider: "GitHub", login: "someone-else"),
                destinations: [repo], secret: WriteSecret(secret)),
            WriteLease(identity: me, destinations: ["example-studio/other"], secret: WriteSecret(secret)),
        ] {
            gate.lease = lease
            desk.reviewAgain(id)
            await desk.approve(id, revision: desk.proposal(id)!.revision)
            item = desk.proposal(id)!
            assert(item.phase == .notSent && wire.requests.isEmpty)
        }
    }

    #if DEBUG
        static func tourTimeout() async throws {
            let box = Box()
            box.state = .writeExample
            let desk = WriteDesk(
                capability: .tour(true, arguments: ["--write-tour", "--write-timeout"]),
                read: { box.state }, change: { box.state.changeWrite($0, $1) }, persist: { true })
            let items = box.state.channels.flatMap { $0.writes ?? [] }
            assert(items.count == 2)
            for item in items {
                var content = item.content
                content[item.adapter == "github.pull-request" ? "title" : "body"] = "Edited \"trial\" text"
                try desk.edit(item.id, content: content)
                let revision = desk.proposal(item.id)!.revision
                await desk.approve(item.id, revision: revision)
                assert(desk.proposal(item.id)?.phase == .unconfirmed)
                await desk.reconcile(item.id)
                let checked = desk.proposal(item.id)!
                assert(checked.phase == .completed && checked.revision == revision)
                assert(checked.receipt != nil)
            }
        }
    #endif

    static func timeout() async {
        let box = Box()
        let wire = Wire()
        let gate = granted()
        let desk = desk(box, wire, gate)
        let id = pull(in: box)
        wire.replies = [.fail(.timedOut)]
        let revision = desk.proposal(id)!.revision
        await desk.approve(id, revision: revision)
        var item = desk.proposal(id)!
        assert(item.phase == .unconfirmed && item.dispatched == start && wire.posts.count == 1)
        // No path sends it again while the outcome is unknown.
        await desk.approve(id, revision: revision)
        await desk.approve(id, revision: item.revision)
        desk.reviewAgain(id)
        desk.decline(id)
        box.state.withdrawWrites(account: me.account)
        assert(desk.proposal(id)!.phase == .unconfirmed && wire.posts.count == 1)

        // A failed check changes nothing.
        wire.replies = [.status(502, "")]
        await desk.reconcile(id)
        assert(desk.proposal(id)!.phase == .unconfirmed)
        // Without access Blot cannot check and says so.
        let lease = gate.lease
        gate.lease = nil
        await desk.reconcile(id)
        assert(
            desk.proposal(id)!.phase == .unconfirmed && desk.proposal(id)!.note?.contains("Reconnect") == true
        )
        gate.lease = lease
        // “Not there” right after a timeout is not yet an answer.
        wire.replies = [.status(200, "[]")]
        await desk.reconcile(id)
        assert(desk.proposal(id)!.phase == .unconfirmed)
        // Only a pull request with the same branches and exact title, opened by the approving
        // account since the attempt began, is the result. No other row counts, however long ago.
        let row = {
            (login: String, date: String, head: String, base: String, title: String, number: Int) in
            #"{"html_url":"https://github.com/example-studio/checkout/pull/"# + String(number)
                + #"","created_at":""# + date + #"","title":""# + title + #"","user":{"login":""# + login
                + #""},"head":{"ref":""# + head + #""},"base":{"ref":""# + base + #""}}"#
        }
        let title = "Restore the trial label"
        let exact = row("Finn-Example", created, "fix/trial-label", "main", title, 9)
        desk.now = { start.addingTimeInterval(3600) }
        let misses = [
            "",
            row("someone-else", created, "fix/trial-label", "main", title, 9),
            row("finn-example", "2029-12-31T23:59:49Z", "fix/trial-label", "main", title, 9),
            row("finn-example", created, "other", "main", title, 9),
            row("finn-example", created, "fix/trial-label", "release", title, 9),
            row("finn-example", created, "fix/trial-label", "main", "Restore the trial label.", 9),
            row("finn-example", created, "fix/trial-label", "main", "restore the trial label", 9),
            // Two matches are as unclear as none.
            exact + "," + row("finn-example", created, "fix/trial-label", "main", title, 10),
        ]
        for body in misses {
            wire.replies = [.status(200, "[" + body + "]")]
            await desk.reconcile(id)
            item = desk.proposal(id)!
            assert(item.phase == .unconfirmed && item.receipt == nil)
            assert(item.note?.hasSuffix("Check GitHub before trying again.") == true)
            assert(item.lookup?.absoluteString == "https://github.com/example-studio/checkout/pulls")
            // Still nothing sends it again.
            await desk.approve(id, revision: item.revision)
            desk.reviewAgain(id)
            desk.decline(id)
            assert(desk.proposal(id)!.phase == .unconfirmed)
        }
        assert(desk.proposal(id)!.note?.contains("More than one") == true)
        assert(
            wire.posts.count == 1 && wire.requests.dropFirst().allSatisfy { $0.httpMethod ?? "GET" == "GET" })
        let query = wire.requests.last!.url!.query!
        assert(query.contains("head=example-studio:fix/trial-label") && query.contains("base=main"))
        // A few seconds of clock difference still counts, and one exact match is the receipt.
        wire.replies = [
            .status(
                200,
                "[" + row("finn-example", "2029-12-31T23:59:55Z", "fix/trial-label", "main", title, 9) + ","
                    + row("finn-example", "2029-12-01T00:00:00Z", "fix/trial-label", "main", title, 4) + "]")
        ]
        await desk.reconcile(id)
        item = desk.proposal(id)!
        assert(item.phase == .completed && item.receipt?.url.path.hasSuffix("/pull/9") == true)
        assert(item.lookup == nil && item.note == nil && wire.posts.count == 1)

        // The same timeout where the request did land: reconcile finds it and records a receipt.
        let landed = pull(in: box)
        wire.replies = [.fail(.networkConnectionLost)]
        desk.now = { start }
        await desk.approve(landed, revision: desk.proposal(landed)!.revision)
        assert(desk.proposal(landed)!.phase == .unconfirmed)
        wire.replies = [.status(200, "[" + exact + "]")]
        await desk.reconcile(landed)
        item = desk.proposal(landed)!
        assert(item.phase == .completed && item.receipt?.url.path.hasSuffix("/pull/9") == true)
        assert(wire.posts.count == 2)

        // Unclear answers are unknown, never success and never a reason to resend.
        for reply in [
            Wire.Reply.status(500, ""), .status(201, "not json"), .status(200, opened),
            .status(201, #"{"html_url":"https://github.com/example-studio/other/pull/7"}"#),
            .status(201, #"{"html_url":"https://example.org/example-studio/checkout/pull/7"}"#),
        ] {
            let next = pull(in: box)
            wire.replies = [reply]
            await desk.approve(next, revision: desk.proposal(next)!.revision)
            assert(desk.proposal(next)!.phase == .unconfirmed && desk.proposal(next)!.receipt == nil)
        }

        // A comment is matched by author, time and exact text across pages.
        let note = comment(in: box)
        wire.replies = [.fail(.timedOut)]
        await desk.approve(note, revision: desk.proposal(note)!.revision)
        let other =
            #"{"html_url":"https://github.com/example-studio/checkout/issues/12#issuecomment-1","created_at":""#
            + created + #"","user":{"login":"finn-example"},"body":"Different"}"#
        let mine =
            #"{"html_url":"https://github.com/example-studio/checkout/issues/12#issuecomment-8","created_at":""#
            + created + #"","user":{"login":"finn-example"},"body":"Confirmed on iOS.\r\nThanks.\n"}"#
        wire.replies = [
            .status(200, "[" + Array(repeating: other, count: 100).joined(separator: ",") + "]"),
            .status(200, "[" + mine + "]"),
        ]
        let before = wire.requests.count
        await desk.reconcile(note)
        assert(desk.proposal(note)!.phase == .completed && wire.requests.count == before + 2)
        assert(desk.proposal(note)!.receipt?.url.fragment == "issuecomment-8")
        assert(wire.requests.last!.url!.query!.contains("page=2"))
    }

    /// The phone's clock is never compared with GitHub's. Set fast, slow, or moved after sending,
    /// it neither hides a delivered comment nor turns an older one into the result.
    static func fastClock() async {
        let row = { (id: Int, date: String, body: String) in
            #"{"html_url":"https://github.com/example-studio/checkout/issues/12#issuecomment-"#
                + String(id) + #"","created_at":""# + date
                + #"","user":{"login":"finn-example"},"body":""# + body + #""}"#
        }
        let same = "Confirmed on iOS.\\nThanks."
        // An identical comment from eleven seconds before the attempt, and the one GitHub created.
        let older = row(3, "2029-12-31T23:59:49Z", same)
        let delivered = row(8, "2030-01-01T00:00:01Z", same)
        // (phone's error when sending, how far the phone's clock moves before the check)
        for (wrong, moved) in [
            (600.0, 3600.0), (-600.0, 3600.0), (86_400.0, 60.0), (0.0, 30 * 86_400.0), (0.0, -7200.0),
        ] {
            let box = Box()
            let wire = Wire()
            let desk = desk(box, wire, granted())
            desk.now = { start.addingTimeInterval(wrong) }
            wire.clock = { start }
            let id = comment(in: box)
            wire.replies = [.fail(.timedOut)]
            await desk.approve(id, revision: desk.proposal(id)!.revision)
            var item = desk.proposal(id)!
            // GitHub's time from the access check is kept with the attempt.
            assert(item.phase == .unconfirmed && item.placed == start && wire.posts.count == 1)
            desk.now = { start.addingTimeInterval(wrong + moved) }
            wire.clock = { start.addingTimeInterval(3600) }
            // Only the older look-alike exists: not the result, and never “not sent”.
            wire.replies = [.status(200, "[" + older + "]")]
            await desk.reconcile(id)
            item = desk.proposal(id)!
            assert(item.phase == .unconfirmed && item.receipt == nil)
            wire.replies = [.status(200, "[" + older + "," + delivered + "]")]
            await desk.reconcile(id)
            item = desk.proposal(id)!
            assert(item.phase == .completed && item.receipt?.url.fragment == "issuecomment-8")
            // The query's lower bound is GitHub's time of the attempt, not the phone's.
            assert(wire.requests.last!.url!.query!.contains("since=2029-12-31T23:59:50Z"))
            assert(wire.posts.count == 1)
        }

        // A lease without GitHub's time falls back to the phone as a stopwatch against GitHub's
        // clock at the check, and only for a short while and only forwards.
        for (waited, settles) in [(60.0, true), (3600.0, false), (-60.0, false)] {
            let box = Box()
            let wire = Wire()
            let gate = Gate()
            gate.lease = WriteLease(identity: me, destinations: [repo], secret: WriteSecret(secret))
            let desk = desk(box, wire, gate)
            desk.now = { start.addingTimeInterval(600) }
            let id = comment(in: box)
            wire.replies = [.fail(.timedOut)]
            await desk.approve(id, revision: desk.proposal(id)!.revision)
            assert(desk.proposal(id)!.placed == nil)
            desk.now = { start.addingTimeInterval(600 + waited) }
            wire.clock = { start.addingTimeInterval(waited) }
            // The first read only asks GitHub what time it is.
            wire.replies = [.status(200, "[]"), .status(200, "[" + older + "," + delivered + "]")]
            let before = wire.requests.count
            await desk.reconcile(id)
            let item = desk.proposal(id)!
            if settles {
                assert(item.phase == .completed && item.receipt?.url.fragment == "issuecomment-8")
                assert(wire.requests[before].url!.query == "per_page=1")
            } else {
                assert(item.phase == .unconfirmed && item.note?.contains("can’t tell when") == true)
            }
            assert(wire.posts.count == 1)
        }

        // No match is never “nothing was created”, however long ago: the card stays unconfirmed,
        // links the issue, and no path sends it again.
        let box = Box()
        let wire = Wire()
        let desk = desk(box, wire, granted())
        let id = comment(in: box)
        wire.replies = [.fail(.timedOut)]
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        desk.now = { start.addingTimeInterval(7 * 86_400) }
        for (body, words) in [
            ("", "no matching comment"),
            (older, "no matching comment"),
            (row(3, "2030-01-01T00:00:01Z", "Different"), "no matching comment"),
            (delivered + "," + row(9, "2030-01-01T00:00:02Z", same), "More than one"),
        ] {
            wire.replies = [.status(200, "[" + body + "]")]
            await desk.reconcile(id)
            let item = desk.proposal(id)!
            assert(item.phase == .unconfirmed && item.receipt == nil && item.note?.contains(words) == true)
            assert(item.note?.hasSuffix("Check GitHub before trying again.") == true)
            assert(item.lookup?.absoluteString == "https://github.com/example-studio/checkout/issues/12")
            await desk.approve(id, revision: item.revision)
            desk.reviewAgain(id)
            assert(desk.proposal(id)!.phase == .unconfirmed && wire.posts.count == 1)
        }
        // An answer without GitHub's clock cannot place the attempt. It settles nothing.
        wire.dated = false
        wire.replies = [.status(200, "[" + delivered + "]")]
        await desk.reconcile(id)
        assert(desk.proposal(id)!.phase == .unconfirmed && wire.posts.count == 1)
        // A generic adapter that reports nothing found is treated the same way.
        struct Blind: WriteAdapter {
            let inner = GitHubWrite.IssueComment()
            var id: String { inner.id }
            var title: String { inner.title }
            var action: String { inner.action }
            var done: String { inner.done }
            var targetFields: [WriteField] { inner.targetFields }
            var contentFields: [WriteField] { inner.contentFields }
            func validate(target: [String: String], content: [String: String]) throws {}
            func destination(_ target: [String: String]) -> String { inner.destination(target) }
            func effect(target: [String: String], identity: WriteProposal.Identity) -> String { "" }
            func request(_ sealed: WriteProposal.Sealed, lease: WriteLease) throws -> URLRequest {
                try inner.request(sealed, lease: lease)
            }
            func outcome(_ sealed: WriteProposal.Sealed, status: Int, body: Data) -> WriteOutcome {
                inner.outcome(sealed, status: status, body: body)
            }
            func find(
                _ sealed: WriteProposal.Sealed, attempt: WriteAttempt, lease: WriteLease,
                transport: WriteTransport
            ) async throws -> WriteSearch { .absent }
        }
        let blindBox = Box()
        let blindWire = Wire()
        let blind = WriteDesk(
            capability: WriteCapability(authorizer: granted(), transport: blindWire, adapters: [Blind()]),
            read: { blindBox.state }, change: { blindBox.state.changeWrite($0, $1) }, persist: { true })
        let lost = comment(in: blindBox)
        blindWire.replies = [.fail(.timedOut)]
        await blind.approve(lost, revision: blind.proposal(lost)!.revision)
        blind.now = { Date.distantFuture }
        await blind.reconcile(lost)
        blind.reviewAgain(lost)
        assert(blind.proposal(lost)!.phase == .unconfirmed && blindWire.posts.count == 1)
    }

    static func duplicateTaps() async {
        let box = Box()
        let wire = Wire()
        let gate = granted()
        let desk = desk(box, wire, gate)
        let id = pull(in: box)
        wire.replies = [.status(201, opened)]
        wire.before = {
            // A tap while the request is in flight.
            await desk.approve(id, revision: box.state.write(id)!.revision)
            for _ in 0..<5 { await Task.yield() }
        }
        let revision = desk.proposal(id)!.revision
        async let first: Void = desk.approve(id, revision: revision)
        async let second: Void = desk.approve(id, revision: revision)
        async let third: Void = desk.approve(id, revision: revision)
        _ = await (first, second, third)
        assert(desk.proposal(id)!.phase == .completed && wire.posts.count == 1 && gate.asked == 1)
    }

    static func relaunch() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: file.appendingPathExtension("pages"))
        }
        let box = Box()
        box.archive = Archive(file: file)
        let wire = Wire()
        let gate = granted()
        let desk = desk(box, wire, gate)
        let waiting = pull(in: box)
        let id = pull(in: box)
        try box.archive!.save(box.state)

        // Closed after approval, before the request: nothing was sent and the approval is void.
        var early: Workspace?
        var inFlight: Workspace?
        gate.onAsk = { early = try! Archive(file: file).load() }
        wire.replies = [.status(201, opened)]
        wire.before = {
            // Closed while the request is in flight: the saved state already says so.
            let saved = try! Archive(file: file).load()
            let item = saved.write(id)!
            assert(item.phase == .unconfirmed && item.sealed != nil && item.dispatched == start)
            assert(saved.write(waiting)!.phase == .pending)
            inFlight = saved
        }
        let revision = desk.proposal(id)!.revision
        await desk.approve(id, revision: revision)
        let stale = early!.write(id)!
        assert(stale.phase == .pending && stale.sealed == nil && stale.revision != revision)
        assert(stale.note?.contains("Nothing was sent") == true)

        // The old process never saw an answer. The relaunched app starts from what was saved
        // in flight and sends nothing.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.removeItem(at: copy.appendingPathExtension("pages"))
        }
        let reopened = Box()
        reopened.archive = Archive(file: copy)
        reopened.state = inFlight!
        try reopened.archive!.save(reopened.state)
        let relaunched = WriteChecks.desk(reopened, wire, gate)
        gate.onAsk = nil
        wire.before = nil
        var item = relaunched.proposal(id)!
        assert(item.phase == .unconfirmed && wire.posts.count == 1)
        await relaunched.approve(id, revision: item.revision)
        assert(wire.posts.count == 1)
        wire.replies = [
            .status(
                200,
                #"[{"html_url":"https://github.com/example-studio/checkout/pull/7","created_at":""# + created
                    + #"","title":"Restore the trial label","user":{"login":"finn-example"},"#
                    + #""head":{"ref":"fix/trial-label"},"base":{"ref":"main"}}]"#
            )
        ]
        await relaunched.reconcile(id)
        item = try Archive(file: copy).load().write(id)!
        assert(item.phase == .completed && item.receipt != nil && wire.posts.count == 1)

        // A save that fails before sending keeps the request on the phone.
        let unsaved = Box()
        let quiet = Wire()
        let local = WriteChecks.desk(unsaved, quiet, gate)
        let blocked = pull(in: unsaved)
        unsaved.failSave = true
        let asked = gate.asked
        await local.approve(blocked, revision: local.proposal(blocked)!.revision)
        assert(local.proposal(blocked)!.phase == .pending && quiet.requests.isEmpty && gate.asked == asked)
    }

    static func refusals() async {
        for status in [400, 401, 403, 404, 410, 422, 429, 302] {
            let box = Box()
            let wire = Wire()
            let desk = desk(box, wire, granted())
            let id = pull(in: box)
            wire.replies = [.status(status, #"{"message":"synthetic"}"#)]
            await desk.approve(id, revision: desk.proposal(id)!.revision)
            let item = desk.proposal(id)!
            assert(item.phase == .notSent && item.note?.contains("Nothing was sent") == true)
            // A new attempt is a new decision with its own single request.
            await desk.approve(id, revision: item.revision)
            assert(wire.posts.count == 1)
            desk.reviewAgain(id)
            let again = desk.proposal(id)!
            assert(again.phase == .pending && again.revision != item.revision)
            wire.replies = [.status(201, opened)]
            await desk.approve(id, revision: again.revision)
            assert(desk.proposal(id)!.phase == .completed && wire.posts.count == 2)
        }
    }

    static func gateOff() async {
        let box = Box()
        let wire = Wire()
        let desk = desk(box, wire, nil)
        let id = pull(in: box)
        assert(!desk.available)
        await desk.approve(id, revision: desk.proposal(id)!.revision)
        assert(desk.proposal(id)!.phase == .pending && wire.requests.isEmpty && box.saves == 0)
        // An investigation only adds a turn. It has no way to create a decision.
        var channel = Channel(name: "Studio")
        channel.draft = "Why are fewer people starting trials? Just investigate."
        _ = channel.submit()
        assert(channel.writes == nil)
    }

    static func staleAndDisconnect() {
        let box = Box()
        box.state.channels[0].draft = "Open a pull request for the trial label"
        let worker = box.state.channels[0].submit()!
        let turn = box.state.channels[0].turns[0].id
        let id = pull(in: box, origin: turn)
        let other = pull(in: box)
        let revision = box.state.write(id)!.revision
        box.state.channels[0].address(worker.id)
        box.state.channels[0].draft = "Actually target the release branch"
        _ = box.state.channels[0].submit()
        var item = box.state.write(id)!
        assert(
            item.phase == .withdrawn && item.approve(revision) == nil && item.approve(item.revision) == nil)
        assert(box.state.write(other)!.phase == .pending)
        box.state.withdrawWrites(account: UUID())
        assert(box.state.write(other)!.phase == .pending)
        box.state.withdrawWrites(account: me.account)
        assert(box.state.write(other)!.phase == .withdrawn)
    }

    static func validation() {
        let pull = GitHubWrite.PullRequest()
        let note = GitHubWrite.IssueComment()
        let content = ["title": "Title", "body": ""]
        for target in [
            ["repo": "checkout", "base": "main", "head": "fix"],
            ["repo": "a/b/c", "base": "main", "head": "fix"],
            ["repo": "a/../b", "base": "main", "head": "fix"],
            ["repo": "a/b?x=1", "base": "main", "head": "fix"],
            ["repo": "a/b", "base": "main", "head": "main"],
            ["repo": "a/b", "base": "main", "head": "fix me"],
            ["repo": "a/b", "base": "main", "head": "other:fix"],
            ["repo": "a/b", "base": "", "head": "fix"],
        ] {
            do {
                try pull.validate(target: target, content: content)
                fatalError("Expected rejection")
            } catch {}
        }
        for target in [
            ["repo": "a/b", "number": "0"], ["repo": "a/b", "number": "1/../2"], ["repo": "a/b"],
        ] {
            do {
                try note.validate(target: target, content: ["body": "Text"])
                fatalError("Expected rejection")
            } catch {}
        }
        do {
            try note.validate(target: ["repo": "a/b", "number": "3"], content: ["body": " \n"])
            fatalError("Expected rejection")
        } catch {}
        try! pull.validate(target: ["repo": "a/b", "base": "main", "head": "fix/label"], content: content)

        // Text that would be sent but not shown is refused: bidirectional overrides, zero-width
        // and tag characters, stray controls. Emoji keep their joiners and selectors.
        let branches = ["repo": "a/b", "base": "main", "head": "fix/label"]
        let place = ["repo": "a/b", "number": "3"]
        for text in [
            "safe\u{202E}txt.exe", "zero\u{200B}width", "tag\u{E0041}", "bell\u{7}", "mark\u{200F}",
            "isolate\u{2066}x\u{2069}", "\u{FEFF}start", "join\u{200D}er", "soft\u{AD}hyphen",
        ] {
            for attempt in [
                { try note.validate(target: place, content: ["body": text]) },
                { try pull.validate(target: branches, content: ["title": text, "body": "Fine"]) },
                { try pull.validate(target: branches, content: ["title": "Fine", "body": text]) },
            ] {
                do {
                    try attempt()
                    fatalError("Expected rejection of hidden characters")
                } catch let problem as WriteProblem {
                    assert(problem.message.contains("hidden characters"))
                } catch { fatalError() }
            }
        }
        do {
            try note.validate(target: place, content: ["body": "1\u{FE0F}x"])
            fatalError("Expected rejection")
        } catch {}
        for text in ["Thanks 👩‍💻 ❤️ 🇨🇦", "Step 1️⃣ then #️⃣ and *️⃣", "Línea\n\tcódigo — “ok”", "日本語のコメント"] {
            try! note.validate(target: place, content: ["body": text])
            try! pull.validate(target: branches, content: ["title": "Fine", "body": text])
        }
        // A look-alike letter from another alphabet is refused in a branch name.
        for head in ["ma\u{456}n", "fix/\u{430}bc", "fix\u{200B}/label"] {
            do {
                try pull.validate(target: ["repo": "a/b", "base": "main", "head": head], content: content)
                fatalError("Expected rejection")
            } catch {}
        }
        try! pull.validate(target: ["repo": "a/b", "base": "main", "head": "ветка/один"], content: content)
    }
}
