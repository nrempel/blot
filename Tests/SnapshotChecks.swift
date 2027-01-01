import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@MainActor func checkSnapshotReceipt() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    store.state.owner = UUID()
    store.channel.draft = "Original"
    let job = SnapshotJob(
        id: UUID(), address: BrowserSource.pages[0], channel: store.channel.id, owner: store.state.owner)
    func receipt(_ status: String, id: UUID? = nil, address: String? = nil) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "id": (id ?? job.id).uuidString, "url": address ?? job.address, "status": status,
            "fetched": "2026-12-01T01:02:03.000000+00:00", "finished": "2026-12-01T01:02:04.000000Z",
            "untrustedPage": ["text": "Evidence", "truncated": false, "title": "Source"],
        ])
    }
    do {
        let folder = root.appendingPathComponent("question")
        let client = Store(localFolder: folder)
        client.state = store.state
        let question = client.draftToSave(in: job.channel)!
        client.channel.draft = "Changed"
        rejects { try client.reserveSnapshot(job, question: question) }
        assert(client.channel.snapshotJob == nil && client.channel.savedDrafts == nil)
        client.channel.draft = question.text
        try client.reserveSnapshot(job, question: question)
        let saved = client.channel.snapshotQuestion!
        assert(client.channel.draft.isEmpty && saved.text == question.text)
        assert(client.createChannel(named: "Another"))
        client.channel.draft = "Elsewhere"
        try client.recordSnapshot(job, response: receipt("finished"), status: 200)
        let restored = Store(localFolder: folder)
        assert(restored.channel.draft == "Elsewhere")
        restored.open(job.channel)
        let review = restored.pageReview!
        assert(restored.channel.snapshotQuestion == saved && restored.channel.passage == nil)
        restored.channel.draft = "New draft"
        let replacement = restored.draftToSave(in: job.channel)!
        restored.channel.draft = "Updated draft"
        rejects { try restored.finishSnapshot(review, choice: .resume(saved, saving: replacement)) }
        assert(restored.pageReview == review && restored.channel.draft == "Updated draft")
        let updated = restored.draftToSave(in: job.channel)!
        try restored.changeDraft(.delete(saved), in: job.channel, owner: job.owner)
        rejects { try restored.finishSnapshot(review, choice: .resume(saved, saving: updated)) }
        assert(restored.channel.snapshotQuestion == nil && restored.pageReview == review)
        print("Browser question survives a channel switch and rejects changed or removed drafts")
    }
    let host = "blot-box.example.ts.net"
    let pairing = try LocalBrowserGrant.pairingRequest(host: host, code: "00000001")
    assert(pairing.url?.absoluteString == "https://blot-box.example.ts.net:8443/v1/pair")
    assert(pairing.httpMethod == "POST" && pairing.httpBody == Data("00000001".utf8))
    for invalid in [
        "localhost", "box.example.ts.net/", "a.b.ts.net@other.com", "-a.b.ts.net",
        "a.b.ts.net:80", "a.b.ts.net\n", "https://a.b.ts.net", "x.y.z.ts.net",
    ] {
        rejects { _ = try LocalBrowserGrant.pairingRequest(host: invalid, code: "12345678") }
    }
    rejects { _ = try LocalBrowserGrant.pairingRequest(host: host, code: "1234567a") }
    let token = String(repeating: "s", count: 43)
    let recovery = String(repeating: "r", count: 43)
    let now = Date()
    do {
        var budget = BrowserStatusRetry()
        let expiry = now.timeIntervalSince1970 + 30
        for error: Error in [
            CancellationError(), Problem.invalid, URLError(.cancelled),
            URLError(.secureConnectionFailed), URLError(.serverCertificateUntrusted),
            URLError(.badServerResponse),
        ] {
            assert(budget.delay(after: error, expires: expiry, now: now) == nil)
        }
        assert(
            budget.delay(after: URLError(.timedOut), expires: now.timeIntervalSince1970 + 1, now: now) == nil)
        assert(budget.delay(after: URLError(.networkConnectionLost), expires: expiry, now: now) == 1)
        assert(budget.delay(after: BrowserStatusRetry.HostUnavailable(), expires: expiry, now: now) == 3)
        assert(budget.delay(after: URLError(.cannotConnectToHost), expires: expiry, now: now) == nil)
        let due = now.addingTimeInterval(15)
        let outage = URLError(.cannotConnectToHost)
        var scheduled = BrowserStatusRetry()
        assert(scheduled.retryAtDue(after: outage, due: due, expires: expiry, now: now) == nil)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: now) == 1)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: now) == 3)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: now) == nil)
        for error: Error in [CancellationError(), Problem.invalid, URLError(.secureConnectionFailed)] {
            assert(scheduled.retryAtDue(after: error, due: due, expires: expiry, now: now) == nil)
        }
        assert(scheduled.retryAtDue(after: outage, due: nil, expires: expiry, now: now) == nil)
        assert(scheduled.retryAtDue(after: outage, due: due, expires: expiry, now: due) == nil)
        assert(
            scheduled.retryAtDue(after: outage, due: due, expires: due.timeIntervalSince1970, now: now) == nil
        )
        assert(scheduled.retryAtDue(after: outage, due: due, expires: expiry, now: now) == 15)
        assert(scheduled.retryAtDue(after: outage, due: due, expires: expiry, now: now) == nil)
        assert(scheduled.delay(after: Problem.invalid, due: due, expires: expiry, now: due) == nil)
        assert(
            scheduled.delay(after: outage, due: due, expires: due.timeIntervalSince1970 + 1, now: due) == nil)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: due) == 1)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: due) == 3)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: due) == nil)
        assert(scheduled.delay(after: outage, due: due, expires: expiry, now: now) == nil)
        print(
            "Browser status retry limits before and at due time, grant expiry, cancellation and TLS failures passed"
        )
    }
    do {
        var watch = BrowserStatusRetry()
        let due = now.addingTimeInterval(3600)
        let expiry = due.timeIntervalSince1970 + 3600
        assert(watch.nextCheck(after: .scheduled, due: due, expires: expiry, now: now) == 3600)
        var cursor = due
        var checks = 0
        while let wait = watch.nextCheck(
            after: checks < 2 ? .scheduled : .running, due: due, expires: expiry, now: cursor)
        {
            assert(wait > 0 && wait <= 15 && checks < 15)
            cursor.addTimeInterval(wait)
            checks += 1
        }
        assert(cursor.timeIntervalSince(due) > 120 && cursor.timeIntervalSince(due) < 150)
        assert(watch.delay(after: URLError(.timedOut), expires: expiry, now: cursor) == 1)
        var ending = BrowserStatusRetry()
        assert(
            ending.nextCheck(after: .scheduled, due: due, expires: due.timeIntervalSince1970, now: now) == nil
        )
        assert(
            ending.nextCheck(after: .running, due: nil, expires: now.timeIntervalSince1970 + 1, now: now)
                == nil)
        for terminal in [SnapshotJob.Outcome.interrupted, .missed, .unavailable, .waiterStopped] {
            assert(ending.nextCheck(after: terminal, due: due, expires: expiry, now: now) == nil)
        }
        print("Scheduled browser checks cover host collection, respect expiry and stop on terminal states")
    }
    let invitation = try JSONSerialization.data(withJSONObject: [
        "id": job.id.uuidString, "host": host, "url": job.address, "port": 8443,
        "secret": token, "expires": now.timeIntervalSince1970 + 500, "canStart": false,
    ])
    rejects { _ = try LocalBrowserGrant.paired(invitation, host: "other.example.ts.net") }
    rejects { _ = try LocalBrowserGrant.paired(invitation, host: host, now: now.addingTimeInterval(501)) }
    rejects { _ = try LocalBrowserGrant.paired(invitation, host: host, now: now.addingTimeInterval(-120)) }
    let grant = try LocalBrowserGrant.paired(invitation, host: host)
    do {
        let expires = Int(now.timeIntervalSince1970) + 500
        let fields = ["blot-pair-v1", host, job.id.uuidString.lowercased(), "00000001", String(expires)]
        let payload = fields.joined(separator: " ")
        let scan = try LocalBrowserGrant.Scan(payload, expected: nil, now: now)
        let resume = SnapshotJob(
            id: job.id, address: job.address, channel: job.channel, owner: job.owner, computer: host)
        let request = try scan.request(expected: resume, now: now)
        assert(
            request.httpBody == pairing.httpBody && request.url == pairing.url && request.httpMethod == "POST"
        )
        var other = resume
        other.computer = "other.example.ts.net"
        rejects { _ = try scan.request(expected: other, now: now) }
        let sibling = SnapshotJob(
            id: UUID(), address: job.address, channel: job.channel, owner: job.owner, computer: host)
        rejects { _ = try LocalBrowserGrant.Scan(payload, expected: sibling, now: now) }
        rejects { _ = try scan.request(expected: nil, now: Date(timeIntervalSince1970: Double(expires))) }
        for (index, invalid) in [
            (0, "https://example.com"), (1, host + "/x"), (1, "evil.example"),
            (2, "bad"), (3, "1234"), (3, "１２３４５６７８"), (4, String(expires + 120)),
            (4, String(expires - 500)), (4, String(expires) + " extra"), (4, String(expires) + "\n"),
        ] {
            var bad = fields
            bad[index] = invalid
            rejects { _ = try LocalBrowserGrant.Scan(bad.joined(separator: " "), expected: nil, now: now) }
        }
        var object = try JSONSerialization.jsonObject(with: invitation) as! [String: Any]
        object["expires"] = expires
        func bound() throws -> Bool {
            let data = try JSONSerialization.data(withJSONObject: object)
            return scan.matches(try LocalBrowserGrant.paired(data, host: host, now: now))
        }
        let correct = try bound()
        object["expires"] = expires + 1
        let wrongTime = try bound()
        object["expires"] = expires
        object["id"] = sibling.id.uuidString
        let wrongID = try bound()
        assert(correct && !wrongTime && !wrongID)
    }
    let wiki = BrowserSource.wikipedia
    let article = wiki + "Design_thinking"
    let invitationData = try JSONSerialization.data(withJSONObject: [
        "id": job.id.uuidString, "host": host, "url": wiki, "port": 8443,
        "secret": token, "readSecret": recovery, "expires": now.timeIntervalSince1970 + 500, "canStart": true,
    ])
    let choice = try LocalBrowserGrant.paired(invitationData, host: host)
    assert(choice.needsArticle && !BrowserSource.supports(wiki))
    var articleDraft = Channel(name: "Research", draft: "What changed here?\n" + article)
    let otherLink = wiki + "Industrial_design"
    assert(articleDraft.draftArticles == [article])
    let fromDraft = try choice.selectingArticle(articleDraft.draftArticles[0])
    assert(fromDraft.url == article && choice.needsArticle)
    articleDraft.draft += " " + otherLink + " " + article
    assert(articleDraft.draftArticles == [article, otherLink])
    articleDraft.draft = "Compare \(article)?private=x \(article)#history https://other.org/\(article)"
    assert(articleDraft.draftArticles.isEmpty)
    var link = try Passage(name: "Link", bytes: Data(article.utf8))
    articleDraft.passage = link
    assert(articleDraft.draftArticles.isEmpty)
    link.sharedKind = .link
    articleDraft.passage = link
    assert(articleDraft.draftArticles == [article])
    articleDraft.target = UUID()
    assert(articleDraft.draftArticles.isEmpty)
    articleDraft.target = nil
    articleDraft.passage = nil
    articleDraft.draft = (1...6).map { wiki + String($0) }.joined(separator: " ")
    assert(articleDraft.draftArticles == (1...4).map { wiki + String($0) })
    articleDraft.archived = true
    assert(articleDraft.draftArticles.isEmpty)
    let selected = try choice.selectingArticle(" Design thinking ")
    assert(selected.url == article && !selected.needsArticle)
    assert(BrowserSource.article(article) == article)
    for invalid in [
        "", "Talk:Example", "../Example", "Help%3AContents", "A?key=1", "A#history",
        "https://example.com/", "A/b", String(repeating: "a", count: 161),
    ] {
        rejects { _ = try choice.selectingArticle(invalid) }
        rejects { _ = try Passage(snapshot: receipt("finished", address: wiki + invalid)) }
    }
    rejects { _ = try selected.selectingArticle("Different") }
    rejects { _ = try grant.selectingArticle("Different") }
    let articleJob = SnapshotJob(
        id: job.id, address: article, channel: job.channel, owner: job.owner, computer: host)
    rejects { _ = try choice.request(.start, job: articleJob) }
    let start = try selected.request(.start, job: articleJob)
    assert(start.httpBody == Data(article.utf8))
    try checkBrowserControl(selected, job: articleJob, now: now)
    var later = articleJob
    let due = Int(now.timeIntervalSince1970) + 3600
    later.scheduledFor = due
    rejects { _ = try selected.request(.start, job: later) }
    var delayed = selected
    delayed.allowLater = true
    let laterRequest = try delayed.request(.start, job: later)
    assert(laterRequest.url!.path.hasSuffix("/at/" + String(due)))
    assert(laterRequest.httpBody == start.httpBody)
    var independentGrant = delayed
    independentGrant.independent = true
    var detached = later
    detached.independent = true
    rejects { _ = try delayed.request(.start, job: detached) }
    rejects { _ = try independentGrant.request(.start, job: later) }
    let scheduledRead = try independentGrant.request(.start, job: detached)
    assert(scheduledRead.url!.path == laterRequest.url!.path + "/independent")
    let liveStatus = try independentGrant.request(.check, job: detached)
    let stop = try independentGrant.request(.stop, job: detached)
    assert(liveStatus.value(forHTTPHeaderField: "Authorization") == "Bearer " + recovery)
    assert(stop.value(forHTTPHeaderField: "Authorization") == "Bearer " + token)
    assert(scheduledRead.value(forHTTPHeaderField: "Authorization") == "Bearer " + token)
    independentGrant.allowReturn = true
    do {
        let approved = try independentGrant.request(.start, job: detached, recoverAfterClose: true)
        assert(approved.url!.path == scheduledRead.url!.path + "/return")
        let ticket = try independentGrant.ticket(for: detached, onAppReturn: true)
        assert(ticket.expires == Double(due) + 3600)
        let restored = try LocalBrowserGrant.restore(ticket, for: detached, now: now.addingTimeInterval(700))
        let check = try restored.request(.check, job: detached)
        assert(check.httpMethod == "GET" && !check.url!.path.contains("/at/"))
        rejects { _ = try restored.request(.start, job: detached) }
        rejects { _ = try restored.request(.stop, job: detached) }
        rejects { _ = try LocalBrowserGrant.restore(ticket, for: later) }
    }
    let independentReceipt = try JSONSerialization.data(withJSONObject: [
        "id": detached.id.uuidString, "url": detached.address, "status": "scheduled",
        "scheduledFor": due, "independent": true,
    ])
    let confirmed = try detached.outcome(independentReceipt, status: 202)
    assert(confirmed == .scheduled)
    rejects { _ = try later.outcome(independentReceipt, status: 202) }
    let stoppedWait = try JSONSerialization.data(withJSONObject: [
        "id": detached.id.uuidString, "url": detached.address, "status": "waiter-stopped",
        "scheduledFor": due, "independent": true,
    ])
    rejects { _ = try later.outcome(stoppedWait, status: 200) }
    rejects { _ = try detached.outcome(stoppedWait, status: 202) }
    let pausedFolder = root.appendingPathComponent("paused-independent")
    let paused = Store(localFolder: pausedFolder)
    let reservation = SnapshotJob(
        id: detached.id, address: article, channel: paused.channel.id,
        owner: paused.state.owner, computer: host, scheduledFor: due, independent: true)
    paused.channel.draft = "Stay here"
    try paused.reserveSnapshot(reservation)
    try paused.recordSnapshot(reservation, response: stoppedWait, status: 200)
    try paused.recordSnapshot(reservation, response: independentReceipt, status: 202)
    let restoredWait = Store(localFolder: pausedFolder)
    assert(restoredWait.channel.snapshotProgress?.step == .waiterStopped)
    assert(restoredWait.channel.browserRecovery(owner: restoredWait.state.owner, now: now)?.kind == .blocked)
    assert(restoredWait.channel.snapshotJob == reservation && restoredWait.channel.draft == "Stay here")
    rejects { try restoredWait.reserveSnapshot(reservation) }
    try restoredWait.recordSnapshot(reservation, response: independentReceipt, status: 200)
    assert(restoredWait.channel.snapshotProgress?.step == .scheduled)
    assert(restoredWait.channel.browserRecovery(owner: restoredWait.state.owner, now: now) == nil)
    do {
        let path = root.appendingPathComponent("access")
        let client = Store(localFolder: path)
        client.state = restoredWait.state
        let renewed = try LocalBrowserGrant.paired(invitationData, host: host).selectingArticle(
            "Design thinking")
        let status = try independentGrant.request(.check, job: reservation)
        let request = try independentGrant.request(.stop, job: reservation)
        func reply(_ code: Int, marker: String = "status-only") -> HTTPURLResponse {
            HTTPURLResponse(
                url: request.url!, statusCode: code, httpVersion: nil,
                headerFields: ["Content-Type": "application/json", "Blot-Browser-Access": marker])!
        }
        client.channel.snapshotStopPending = reservation.id
        try client.observeBrowserAccess(
            independentGrant, job: reservation, request: request,
            response: reply(403, marker: "other"))
        assert(!client.browserIsReadOnly(independentGrant))
        try client.observeBrowserAccess(
            independentGrant, job: reservation, request: status, response: reply(200))
        assert(client.browserIsReadOnly(independentGrant) && !client.browserIsReadOnly(renewed))
        assert(client.channel.snapshotStopPending == reservation.id)
        try client.observeBrowserAccess(
            independentGrant, job: reservation, request: request, response: reply(503))
        assert(client.channel.snapshotStopPending == reservation.id)
        rejects {
            try client.observeBrowserAccess(
                independentGrant, job: reservation, request: request, response: reply(403))
        }
        let reopened = Store(localFolder: path)
        assert(reopened.channel.snapshotStopPending == nil && reopened.channel.snapshotJob == reservation)
        assert(reopened.channel.snapshotProgress?.step == .scheduled && reopened.channel.draft == "Stay here")
        assert(!client.browserIsReadOnly(renewed))
        do {
            _ = try await client.localBrowser(independentGrant, job: reservation, action: .stop)
            assertionFailure("A status-only connection tried to stop work")
        } catch {
            assert(client.channel.snapshotStopPending == nil)
        }
    }
    detached.scheduledFor = nil
    rejects { _ = try independentGrant.request(.start, job: detached) }
    do {
        let old = try delayed.request(.start, job: later, recoverAfterClose: true)
        assert(old.url == laterRequest.url)
        var extended = delayed
        extended.allowReturn = true
        let normal = try extended.request(.start, job: later)
        let short = try extended.ticket(for: later)
        assert(normal.url == laterRequest.url && short.expires == delayed.expires)
        let approved = try extended.request(.start, job: later, recoverAfterClose: true)
        assert(approved.url!.path == normal.url!.path + "/return")
        let data = try JSONEncoder().encode(extended.ticket(for: later, onAppReturn: true))
        let saved = try JSONDecoder().decode(LocalBrowserGrant.Ticket.self, from: data)
        assert(saved.expires == Double(due) + 3600)
        let resumed = try LocalBrowserGrant.restore(saved, for: later, now: now.addingTimeInterval(700))
        let get = try resumed.request(.check, job: later)
        assert(
            get.httpMethod == "GET" && get.value(forHTTPHeaderField: "Authorization") == "Bearer " + recovery)
        rejects { _ = try resumed.request(.stop, job: later) }
        rejects { _ = try resumed.request(.start, job: later) }
        rejects {
            _ = try LocalBrowserGrant.restore(
                saved, for: later, now: Date(timeIntervalSince1970: saved.expires))
        }
        var changed = later
        changed.scheduledFor = due + 1
        rejects { _ = try LocalBrowserGrant.restore(saved, for: changed) }
        for field in ["expires", "scheduledReturn", "onAppReturn"] {
            var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            if field == "expires" {
                object[field] = saved.expires + 1
            } else {
                object.removeValue(forKey: field)
            }
            let invalid = try JSONDecoder().decode(
                LocalBrowserGrant.Ticket.self, from: JSONSerialization.data(withJSONObject: object))
            rejects { _ = try LocalBrowserGrant.restore(invalid, for: later) }
        }
    }
    let queued = Store(localFolder: root.appendingPathComponent("later"))
    later = SnapshotJob(
        id: job.id, address: article, channel: queued.channel.id, owner: queued.state.owner,
        computer: host, scheduledFor: due)
    queued.channel.draft = "Keep"
    try queued.reserveSnapshot(later)
    assert(queued.state.scheduledReads(at: now).isEmpty)
    func scheduled(_ status: String, _ date: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "id": later.id.uuidString, "url": article, "status": status, "scheduledFor": date,
        ])
    }
    rejects { try queued.recordSnapshot(later, response: scheduled("scheduled", due + 1), status: 202) }
    rejects { try queued.recordSnapshot(later, response: receipt("accepted", address: article), status: 202) }
    try queued.recordSnapshot(later, response: scheduled("scheduled", due), status: 202)
    let returnedLater = Store(localFolder: root.appendingPathComponent("later"))
    assert(
        returnedLater.channel.snapshotJob == later
            && returnedLater.channel.snapshotProgress?.step == .scheduled)
    assert(returnedLater.state.sidebar(at: now).reads.isEmpty)
    let checkAt = later.scheduledDate!.addingTimeInterval(90)
    assert(returnedLater.state.attention(at: checkAt.addingTimeInterval(-1)).isEmpty)
    do {
        let reads = returnedLater.state.scheduledReads(at: now)
        assert(reads.count == 1 && reads[0].source == URL(string: article)?.host)
        let target = reads[0].id
        assert(target.channelID == later.channel && target.available(in: returnedLater.state, now: now))
        assert(!reads[0].status.contains("Awaiting"))
        let waiting = returnedLater.state.scheduledReads(at: checkAt.addingTimeInterval(-1))
        assert(waiting.first?.status.contains("Awaiting confirmation") == true)
        assert(returnedLater.state.scheduledReads(at: checkAt).isEmpty)
        var changed = returnedLater.state
        changed.channels[0].snapshotStopPending = later.id
        assert(changed.scheduledReads(at: now).isEmpty)
        changed.channels[0].snapshotStopPending = nil
        changed.channels[0].archived = true
        assert(changed.scheduledReads(at: now).isEmpty && !target.available(in: changed, now: now))
        changed.channels[0].archived = nil
        changed.owner = UUID()
        assert(changed.scheduledReads(at: now).isEmpty && !target.available(in: changed, now: now))
        changed.owner = later.owner
        let earlier = Channel(name: "Second")
        changed.channels.append(earlier)
        changed.channels[1].snapshotJob = SnapshotJob(
            id: UUID(), address: article, channel: earlier.id, owner: later.owner,
            computer: host, scheduledFor: due - 100)
        changed.channels[1].snapshotProgress = returnedLater.channel.snapshotProgress
        assert(changed.scheduledReads(at: now).map { $0.id.channelID } == [earlier.id, later.channel])
        print("Confirmed schedules survive relaunch and hand off to Needs you without implying execution")
    }
    let overdue = returnedLater.state.attention(at: checkAt).first!
    assert(overdue.title == "Check scheduled read" && overdue.detail.contains("Last confirmed"))
    assert(overdue.id.available(in: returnedLater.state, now: checkAt))
    assert(returnedLater.channel.snapshotJob == later && returnedLater.channel.snapshotFailure == nil)
    try returnedLater.recordSnapshot(later, response: scheduled("missed", due), status: 200)
    assert(!overdue.id.available(in: returnedLater.state, now: checkAt))
    assert(
        returnedLater.channel.snapshotFailure?.reason == .missed && returnedLater.channel.snapshotJob == nil)
    assert(returnedLater.channel.draft == "Keep" && returnedLater.channel.passage == nil)
    let notice = returnedLater.channel.snapshotFailure!
    let target = returnedLater.state.attention(at: now).first!.id
    assert(target == .browser(channel: later.channel, job: later.id))
    assert(target.available(in: returnedLater.state, now: now))
    returnedLater.state.owner = UUID()
    assert(!target.available(in: returnedLater.state, now: now))
    rejects { try returnedLater.dismissBrowserFailure(notice) }
    returnedLater.state.owner = later.owner
    assert(returnedLater.createChannel(named: "Other"))
    rejects { try returnedLater.dismissBrowserFailure(notice) }
    returnedLater.open(later.channel)
    try returnedLater.dismissBrowserFailure(notice)
    assert(!target.available(in: returnedLater.state, now: now))
    assert(Store(localFolder: root.appendingPathComponent("later")).state.attention(at: now).isEmpty)
    for occupied in [true, false] {
        let directory = root.appendingPathComponent(occupied ? "swap-missed" : "missed")
        let client = Store(localFolder: directory)
        let read = SnapshotJob(
            id: later.id, address: later.address, channel: client.channel.id,
            owner: client.state.owner, computer: host, scheduledFor: due)
        client.channel.draft = "Has the deadline moved?"
        try client.reserveSnapshot(read, question: client.draftToSave(in: read.channel)!)
        let original = client.channel.snapshotQuestion!
        let duplicate = SavedDraft(text: original.text)
        client.channel.savedDrafts?.insert(duplicate, at: 0)
        client.channel.draft = occupied ? "Keep my notes" : ""
        try client.recordSnapshot(read, response: scheduled("missed", due), status: 200)
        let reopened = Store(localFolder: directory)
        let failure = reopened.channel.snapshotFailure!
        let review = reopened.browserQuestionRecovery(failure)!
        assert(review.question == original && (review.saving != nil) == occupied)
        reopened.state.owner = UUID()
        rejects { try reopened.restoreBrowserQuestion(review) }
        reopened.state.owner = read.owner
        reopened.channel.draft = "Different"
        rejects { try reopened.restoreBrowserQuestion(review) }
        reopened.channel.draft = client.channel.draft
        reopened.channel.savedDrafts = [duplicate]
        assert(reopened.browserQuestionRecovery(failure) == nil)
        rejects { try reopened.restoreBrowserQuestion(review) }
        reopened.channel.savedDrafts = [duplicate, original]
        reopened.channel.passage = try Passage(name: "Keep", bytes: Data("private".utf8))
        assert(reopened.browserQuestionRecovery(failure) == nil)
        reopened.channel.passage = nil
        try reopened.restoreBrowserQuestion(review)
        rejects { try reopened.restoreBrowserQuestion(review) }
        let final = Store(localFolder: directory)
        assert(final.channel.snapshotJob == nil && final.channel.snapshotFailure == nil)
        assert(final.channel.draft == original.text && final.channel.turns.isEmpty)
        assert(final.channel.savedDrafts?.contains(original) == false)
        assert(final.channel.savedDrafts?.last == duplicate)
        if occupied { assert(final.channel.savedDrafts?.first?.text == "Keep my notes") }
    }
    print("Missed browser reads recover the exact saved question without dispatch or draft loss")
    for bad in [0, due + 86400] {
        later.scheduledFor = bad
        rejects { _ = try delayed.request(.start, job: later) }
    }
    let dataForKeychain = try JSONEncoder().encode(selected.ticket(for: articleJob))
    assert(!String(decoding: dataForKeychain, as: UTF8.self).contains(token))
    let ticket = try JSONDecoder().decode(LocalBrowserGrant.Ticket.self, from: dataForKeychain)
    do {
        var tickets = [LocalBrowserGrant.Ticket]()
        for _ in 0..<8 {
            let encoded = String(decoding: dataForKeychain, as: UTF8.self)
                .replacingOccurrences(of: articleJob.id.uuidString, with: UUID().uuidString)
            let entry = try JSONDecoder().decode(LocalBrowserGrant.Ticket.self, from: Data(encoded.utf8))
            try entry.insert(into: &tickets, now: now)
        }
        let jobs = tickets.map(\.job)
        rejects { try ticket.insert(into: &tickets, now: now) }
        assert(tickets.map(\.job) == jobs)
        tickets.removeLast()
        try ticket.insert(into: &tickets, now: now)
        tickets.removeFirst()
        rejects { try ticket.insert(into: &tickets, now: now) }
        rejects { try ticket.insert(into: &tickets, now: now.addingTimeInterval(501)) }
        tickets.removeAll()
        let client = Store(localFolder: root.appendingPathComponent("preflight"))
        client.state = store.state
        let question = client.draftToSave(in: job.channel)!
        var forgotten = [SnapshotJob]()
        do {
            _ = try await client.reserveWithRecovery(
                selected, job: articleJob, question: question,
                save: { _ in throw Problem.invalid }, forget: { forgotten.append($0) })
            assertionFailure()
        } catch is Problem {}
        assert(
            client.channel.snapshotJob == nil && client.channel.draft == question.text && forgotten.isEmpty)
        do {
            _ = try await client.reserveWithRecovery(
                selected, job: articleJob, question: question,
                save: { _ in client.channel.draft = "Changed" }, forget: { forgotten.append($0) })
            assertionFailure()
        } catch is Problem {}
        assert(
            forgotten == [articleJob] && client.channel.snapshotJob == nil
                && client.channel.draft == "Changed")
        client.channel.draft = question.text
        let request = try await client.reserveWithRecovery(
            selected, job: articleJob, question: question,
            save: { try $0.insert(into: &tickets) }, forget: { forgotten.append($0) })
        assert(request.httpMethod == "PUT" && tickets.map(\.job) == [articleJob])
        assert(
            client.channel.snapshotQuestion?.text == question.text && client.channel.snapshotJob == articleJob
        )
        assert(forgotten == [articleJob])
        print("Browser recovery capacity, failed key storage and stale draft cleanup passed")
    }
    let recovered = try LocalBrowserGrant.restore(ticket, for: articleJob)
    assert(recovered.readOnly && !recovered.canStart && !recovered.supportsRecovery)
    let status = try recovered.request(.check, job: articleJob)
    assert(status.httpMethod == "GET" && status.httpBody == nil)
    assert(status.value(forHTTPHeaderField: "Authorization") == "Bearer " + recovery)
    rejects { _ = try recovered.request(.start, job: articleJob) }
    rejects { _ = try recovered.request(.stop, job: articleJob) }
    rejects { _ = try grant.ticket(for: articleJob) }
    rejects { _ = try LocalBrowserGrant.restore(ticket, for: articleJob, now: now.addingTimeInterval(501)) }
    for (channel, owner) in [(UUID(), job.owner), (job.channel, UUID()), (job.channel, nil)] {
        let foreign = SnapshotJob(
            id: job.id, address: article, channel: channel, owner: owner, computer: host)
        rejects { _ = try LocalBrowserGrant.restore(ticket, for: foreign) }
        rejects { _ = try recovered.request(.check, job: foreign) }
    }
    let other = Channel(name: "Keep open", draft: "Unrelated draft")
    let folder = root.appendingPathComponent("arrival")
    let recoveryStore = Store(localFolder: folder)
    recoveryStore.state.owner = job.owner
    var original = store.channel
    original.snapshotJob = articleJob
    recoveryStore.state.channels = [original, other]
    recoveryStore.state.selected = other.id
    assert(recoveryStore.save())
    let returned = Store(localFolder: folder)
    assert(returned.recoverBrowser(ticket, in: original.id) == nil)
    let expanded = try selected.ticket(for: articleJob, onAppReturn: true)
    let encoded = try JSONEncoder().encode(expanded)
    let permitted = try JSONDecoder().decode(LocalBrowserGrant.Ticket.self, from: encoded)
    let resume = returned.recoverBrowser(permitted, in: original.id)!
    assert(resume.readOnly && !resume.canStart)
    assert(returned.recoverBrowser(permitted, in: other.id) == nil)
    returned.state.channels[0].archived = true
    assert(returned.recoverBrowser(permitted, in: original.id) == nil)
    assert(returned.pendingBrowser(resume) == nil)
    returned.state.channels[0].archived = nil
    returned.state.owner = UUID()
    assert(returned.recoverBrowser(permitted, in: original.id) == nil)
    returned.state.owner = job.owner
    try returned.recordSnapshot(articleJob, response: receipt("finished", address: article), status: 200)
    assert(returned.recoverBrowser(permitted, in: original.id) == nil)
    assert(returned.channel.id == other.id && returned.channel.draft == other.draft)
    assert(returned.channel.passage == nil && returned.pageReview == nil)
    assert(returned.pageReview(in: returned.state.channels[0])?.job == articleJob)
    assert(returned.state.channels.allSatisfy { $0.turns.isEmpty })
    print(
        "Opt-in browser recovery across channels respects earlier permissions, archive and account boundaries"
    )
    print("Read-only browser recovery, expiry, account binding and reduced credentials passed")
    let articleFile = try Passage(snapshot: receipt("finished", address: article))
    assert(articleFile.source?.link?.absoluteString == article)
    print("Single article choice, exact destination and imported source boundaries passed")
    var remote = job
    remote.computer = host
    rejects { _ = try grant.request(.start, job: remote) }
    rejects { _ = try grant.request(.check, job: job) }
    let read = try grant.request(.check, job: remote)
    assert(read.url?.host == host && read.url?.scheme == "https" && read.url?.port == 8443)
    assert(read.value(forHTTPHeaderField: "Authorization") == "Bearer " + token)
    let savedJob = try JSONEncoder().encode(remote)
    assert(!String(decoding: savedJob, as: UTF8.self).contains(token))
    remote.computer = "other.example.ts.net"
    rejects { _ = try grant.request(.stop, job: remote) }
    print("Private computer pairing, expiry, host binding and recovery-only grants passed")
    try store.reserveSnapshot(job)
    let reopened = Store(localFolder: root)
    assert(reopened.channel.snapshotJob == job && reopened.channel.passage == nil)
    let reserved = reopened.channel.snapshotReservedAt!
    assert(reopened.state.attention(at: reserved.addingTimeInterval(89)).isEmpty)
    assert(reopened.sidebarPreview(for: reopened.channel, now: reserved) == "Awaiting browser confirmation")
    assert(reopened.channel.draft == "Original")
    var hidden = reopened.channel
    hidden.muteResults = true
    assert(reopened.sidebarPreview(for: hidden, now: reserved) == "Draft · Original")
    hidden.muteResults = nil
    hidden.archived = true
    assert(reopened.sidebarPreview(for: hidden, now: reserved) == "Draft · Original")
    assert(reopened.channel.browserHandoff(owner: UUID(), now: reserved) == nil)
    let stale = reserved.addingTimeInterval(90)
    assert(reopened.channel.browserHandoff(owner: job.owner, now: stale) == nil)
    let pending = reopened.state.attention(at: stale).first!
    assert(pending.title == "Browser start unconfirmed")
    assert(pending.id.available(in: reopened.state, now: stale))
    rejects { try reopened.reserveSnapshot(job) }
    for (status, code, outcome) in [
        ("accepted", 202, SnapshotJob.Outcome.accepted), ("running", 200, .running),
        ("interrupted", 200, .interrupted), ("source-unavailable", 200, .unavailable),
    ] {
        let result = try job.outcome(receipt(status), status: code)
        assert(result == outcome)
    }
    let data = try receipt("finished")
    let file = try Passage(snapshot: data)
    func review(_ file: Passage) -> PageReview {
        PageReview(id: job.channel, owner: job.owner, job: job, file: file)
    }
    let stopped = try receipt("interrupted")
    let running = try receipt("running")
    let accepted = try receipt("accepted")
    try reopened.recordSnapshot(job, response: accepted, status: 202)
    assert(reopened.state.sidebar(at: .now).reads.isEmpty)
    do {
        let returned = Store(localFolder: root)
        let stamp = returned.channel.snapshotProgress!.confirmed
        assert(returned.sidebarPreview(for: returned.channel, now: stamp) == "Browser request accepted")
        assert(returned.channel.browserHandoff(owner: job.owner, now: stamp.addingTimeInterval(90)) == nil)
        assert(
            returned.state.attention(at: stamp.addingTimeInterval(90)).first?.title == "Check browser status")
        print(
            "Browser reservations and acknowledgments stay visible across relaunch without implying execution"
        )
    }
    try reopened.recordSnapshot(job, response: running, status: 200)
    let progress = reopened.channel.snapshotProgress
    assert(progress?.step == .running)
    do {
        let stamp = progress!.confirmed
        assert(reopened.channel.browserHandoff(owner: job.owner, now: stamp) == nil)
        let earlier = reopened.state.sidebar(at: stamp.addingTimeInterval(-60))
        assert(earlier.reads.isEmpty && earlier.attention.first?.title == "Check browser status")
        let reads = reopened.state.sidebar(at: stamp).reads
        assert(reads.count == 1 && reads[0].source == URL(string: job.address)?.host)
        let target = reads[0].id
        assert(target.channelID == job.channel && target.available(in: reopened.state, now: stamp))
        assert(reopened.state.sidebar(at: stamp.addingTimeInterval(89)).reads.count == 1)
        assert(reopened.state.sidebar(at: stamp.addingTimeInterval(90)).reads.isEmpty)
        var changed = reopened.state
        changed.channels[0].snapshotStopPending = job.id
        assert(changed.sidebar(at: stamp).reads.isEmpty)
        changed.channels[0].snapshotStopPending = nil
        changed.owner = UUID()
        assert(!target.available(in: changed, now: stamp) && changed.sidebar(at: stamp).reads.isEmpty)
        changed.owner = job.owner
        changed.channels[0].snapshotJob = SnapshotJob(
            id: UUID(), address: job.address, channel: job.channel, owner: job.owner)
        assert(!target.available(in: changed, now: stamp))
        print("Only recently confirmed running browsers appear in Working")
    }
    assert(reopened.channel.snapshotReservedAt == nil)
    assert(!pending.id.available(in: reopened.state, now: progress!.confirmed))
    let disconnected = progress!.confirmed.addingTimeInterval(100)
    assert(reopened.state.attention(at: disconnected).first?.title == "Check browser status")
    try reopened.recordSnapshot(job, response: accepted, status: 202)
    for (response, code) in [
        (stopped, 404), (stopped, 503), (data, 503), (running, 202),
        (try receipt("interrupted", id: UUID()), 200),
        (try receipt("finished", address: BrowserSource.pages[1]), 200),
    ] {
        rejects { try reopened.recordSnapshot(job, response: response, status: code) }
    }
    assert(Store(localFolder: root).channel.snapshotProgress == progress)
    reopened.state.owner = UUID()
    rejects { try reopened.recordSnapshot(job, response: stopped, status: 200) }
    rejects { try reopened.recordSnapshot(job, response: data, status: 200) }
    reopened.state.owner = job.owner
    reopened.channel.passage = try Passage(name: "draft.txt", bytes: Data("Private".utf8))
    for terminal in [stopped, try receipt("source-unavailable")] {
        try reopened.recordSnapshot(job, response: terminal, status: 200)
        let saved = Store(localFolder: root)
        assert(saved.channel.snapshotJob == nil && saved.channel.passage?.text == "Private")
        assert(saved.channel.snapshotProgress == nil && saved.channel.draft == "Original")
        assert(saved.channel.snapshotFailure?.job == job)
        assert(saved.channel.snapshotFailure?.reason == (terminal == stopped ? .interrupted : .unavailable))
        assert(saved.state.attention(at: now).count == 1)
        assert(saved.channel.snapshotFailure?.stopRequested == false)
        rejects { try reopened.recordSnapshot(job, response: terminal, status: 200) }
        try reopened.reserveSnapshot(job)
        assert(reopened.channel.snapshotFailure == nil)
    }
    assert(reopened.createChannel(named: "Other"))
    try reopened.recordSnapshot(job, response: data, status: 200)
    assert(reopened.channel.snapshotProgress == nil && reopened.channel.name == "Other")
    rejects { try reopened.finishSnapshot(review(file), choice: .attach) }
    rejects { try reopened.finishSnapshot(review(file), choice: .discard) }
    let origin = reopened.state.channels.first { $0.id == job.channel }!
    assert(reopened.pageReview == nil && reopened.pageReview(in: origin) == review(file))
    assert(reopened.channel.name == "Other")
    let relaunched = Store(localFolder: root)
    assert(relaunched.state.sidebar(at: .now).reads.isEmpty)
    let ready = relaunched.state.attention(at: now).first!
    assert(ready.kind == .ready && ready.title == "Review page" && ready.detail == job.address)
    assert(ready.id.channelID == job.channel && ready.id.available(in: relaunched.state, now: now))
    assert(relaunched.channel.name == "Other" && relaunched.pageReview == nil)
    var scoped = relaunched.state
    let index = scoped.channels.firstIndex { $0.id == job.channel }!
    assert(ready.channelPreview == ready.title && ready.shortcutLabel.hasPrefix("Review saved page in "))
    assert(!ready.shortcutLabel.contains(job.address))
    let onlyReady = AttentionList(scoped.attention(at: now))
    assert(onlyReady.heading == "Ready for review · 1" && onlyReady.subtitle == nil)
    let call = BriefItem(kind: .commitment, text: "Return the call", due: now.addingTimeInterval(600))
    scoped.channels[index].savedItems = [call]
    let combined = scoped.attention(at: now)
    assert(combined.map(\.kind) == [.upcoming, .ready])
    assert(scoped.catchUpActions(at: now).map(\.id) == [ready.id])
    assert(scoped.catchUp.isEmpty)
    let split = AttentionList(combined)
    assert(split.heading == "Needs you · 1" && split.subtitle == "Ready for review · 1")
    assert(split.ready.map(\.id) == [ready.id] && split.pending.first?.followUp == call)
    assert(AttentionList(combined, matching: job.address).ready.map(\.id) == [ready.id])
    assert(AttentionList(combined, matching: "coming up").pending.first?.followUp == call)
    scoped.channels[index].muteResults = true
    assert(scoped.attention(at: now).map(\.kind) == [.upcoming])
    scoped.channels[index].muteResults = nil
    scoped.channels[index].savedItems = nil
    print("Pending work leads ready pages, with distinct counts and searchable visible status")
    scoped.channels[index].comparisonPage = file
    assert(scoped.attention(at: now).first?.title == "Captured title and text match")
    scoped.channels[index].muteResults = true
    assert(!ready.id.available(in: scoped, now: now))
    scoped.channels[index].muteResults = nil
    scoped.channels[index].archived = true
    assert(!ready.id.available(in: scoped, now: now))
    scoped.channels[index].archived = nil
    scoped.owner = UUID()
    assert(!ready.id.available(in: scoped, now: now))
    reopened.open(job.channel)
    let cached = reopened.channel.snapshotProgress
    assert(cached?.preview == file && reopened.channel.passage?.text == "Private")
    rejects { try reopened.finishSnapshot(review(file), choice: .attach) }
    let replacement = Data(
        String(decoding: data, as: UTF8.self).replacingOccurrences(of: "Evidence", with: "Changed").utf8)
    rejects { try reopened.recordSnapshot(job, response: replacement, status: 200) }
    rejects { try reopened.recordSnapshot(job, response: stopped, status: 200) }
    rejects { try reopened.finishSnapshot(review(Passage(snapshot: replacement)), choice: .discard) }
    try reopened.recordSnapshot(job, response: data, status: 200)
    assert(reopened.channel.snapshotProgress == cached)
    try reopened.finishSnapshot(review(file), choice: .discard)
    assert(reopened.channel.snapshotProgress == nil && reopened.channel.passage?.text == "Private")
    assert(!ready.id.available(in: reopened.state, now: now))
    reopened.channel.passage = nil
    try reopened.reserveSnapshot(job)
    try reopened.recordSnapshot(job, response: data, status: 200)
    let offline = Store(localFolder: root)
    assert(offline.channel.snapshotProgress?.preview == file && offline.channel.passage == nil)
    rejects { try offline.finishSnapshot(review(Passage(snapshot: replacement)), choice: .attach) }
    try offline.finishSnapshot(review(file), choice: .attach)
    rejects { try offline.finishSnapshot(review(file), choice: .attach) }
    let restored = Store(localFolder: root)
    assert(restored.channel.draft == "Original" && restored.channel.turns.isEmpty)
    assert(restored.channel.passage?.text == "Evidence" && restored.channel.snapshotJob == nil)
    assert(restored.removeAttachment(file, from: job.channel))
    let staged = await restored.attachFile(restored.beginFileSelection()!) { file }
    assert(staged && restored.channel.passage == nil && restored.pageReview?.job == nil)
    let local = Store(localFolder: root)
    let page = local.pageReview!
    assert(local.state.attention(at: now).isEmpty)
    let comparisonFolder = root.appendingPathComponent("comparisons")
    let first = Store(localFolder: comparisonFolder)
    first.channel.draft = "Keep"
    first.channel.importedPage = file
    let initial = first.pageReview!
    try first.finishSnapshot(initial, choice: .keep(replacing: nil))
    let saved = Store(localFolder: comparisonFolder)
    assert(saved.channel.comparisonPage == file && saved.channel.draft == "Keep")
    assert(saved.channel.passage == nil && saved.channel.turns.isEmpty && saved.pageReview == nil)
    let changed = try Passage(snapshot: replacement)
    for resume in [true, false] {
        let folder = root.appendingPathComponent(resume ? "original-question" : "generic-question")
        let client = Store(localFolder: folder)
        let read = SnapshotJob(
            id: job.id, address: job.address, channel: client.channel.id, owner: client.state.owner)
        client.channel.comparisonPage = file
        client.channel.draft = "Do these changes affect my deadline?"
        try client.reserveSnapshot(read, question: client.draftToSave(in: read.channel)!)
        let original = client.channel.snapshotQuestion!
        try client.recordSnapshot(read, response: replacement, status: 200)
        let review = client.pageReview!
        let comparison = try PageQuestion(review: review, saved: file, scope: .first)
        client.channel.draft = "A separate question"
        let saving = client.draftToSave(in: read.channel)!
        let wrong = SavedDraft(text: original.text)
        client.channel.savedDrafts?.append(wrong)
        rejects { try client.preparePageQuestion(comparison, resuming: wrong, saving: saving) }
        client.channel.draft = "Edited"
        rejects { try client.preparePageQuestion(comparison, resuming: original, saving: saving) }
        assert(client.channel.snapshotQuestion == original && client.channel.passage == nil)
        client.channel.draft = saving.text
        try client.preparePageQuestion(comparison, resuming: resume ? original : nil, saving: saving)
        let restored = Store(localFolder: folder)
        assert(restored.channel.draft == (resume ? original.text : PageQuestion.question))
        assert(restored.channel.snapshotQuestion == (resume ? nil : original))
        assert(restored.channel.savedDrafts?.first?.text == saving.text)
        assert(restored.channel.savedDrafts?.contains(wrong) == true)
        assert(restored.pageReview == review && restored.channel.comparisonPage == file)
        assert(restored.channel.turns.isEmpty && restored.channel.passage == comparison.file)
        assert(!comparison.file.modelContent.contains(original.text))
        if resume {
            assert(restored.channel.snapshotQuestionID == nil)
            assert(restored.channel.savedDrafts?.contains(original) == false)
            let worker = restored.channel.submit()!
            let input = restored.channel.context(for: worker).compactMap { $0["content"] }
            assert(input.contains(original.text) && input.contains(comparison.file.modelContent))
            assert(!input.contains(saving.text))
        }
    }
    print("Browser comparisons can resume the exact saved question or leave it for later")
    let comparison = PageComparison(saved: file, incoming: changed)!
    assert(
        comparison.title == nil && comparison.body?.before == "Evidence"
            && comparison.body?.after == "Changed")
    assert(PageComparison(saved: file, incoming: file)?.body == nil)
    let partial = try Passage(
        snapshot: Data(
            String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "false", with: "true").utf8))
    assert(PageComparison(saved: file, incoming: partial)?.summary == "Captured excerpts match")
    let otherPage = try Passage(snapshot: receipt("finished", address: BrowserSource.pages[1]))
    assert(PageComparison(saved: file, incoming: otherPage) == nil)
    do {
        let folder = root.appendingPathComponent("quiet-check")
        let monitor = Store(localFolder: folder)
        let oldData = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "2026-12-01", with: "2026-11-01")
        let baseline = try Passage(snapshot: Data(oldData.utf8))
        monitor.channel.comparisonPage = baseline
        monitor.channel.draft = "Unsent"
        let scheduledJob = SnapshotJob(
            id: job.id, address: job.address, channel: monitor.channel.id,
            owner: monitor.state.owner, computer: host,
            scheduledFor: Int(file.source!.fetched.timeIntervalSince1970) - 1, quietIfMatching: true)
        try monitor.reserveSnapshot(scheduledJob)
        assert(monitor.createChannel(named: "Elsewhere"))
        monitor.channel.draft = "Keep typing"
        try monitor.recordSnapshot(scheduledJob, response: data, status: 200)
        let restored = Store(localFolder: folder)
        assert(restored.channel.draft == "Keep typing" && restored.state.attention(at: now).isEmpty)
        var origin = restored.state.channels.first { $0.id == scheduledJob.channel }!
        assert(origin.quietPageMatch && restored.sidebarPreview(for: origin) == "Draft · Unsent")
        assert(restored.pageReview(in: origin)?.file == file && origin.passage == nil)
        origin.snapshotJob?.quietIfMatching = nil
        assert(origin.pageAttention(owner: restored.state.owner)?.kind == .ready)
        origin.snapshotJob = scheduledJob
        func titled(_ bytes: String, _ title: String) throws -> Passage {
            try Passage(snapshot: Data(bytes.replacingOccurrences(of: "Source", with: title).utf8))
        }
        let newData = String(decoding: data, as: UTF8.self)
        let titleChange = try titled(newData, "Different")
        let atLimit = String(repeating: "🌎", count: 300)
        let longOld = try titled(oldData, atLimit)
        let longNew = try titled(newData, atLimit)
        for (before, after) in [
            (baseline, titleChange), (longOld, longNew), (baseline, changed), (baseline, partial),
            (baseline, otherPage),
            (file, file), (partial, file), (otherPage, file),
        ] {
            origin.comparisonPage = before
            origin.snapshotProgress = SnapshotProgress(step: .ready(after), confirmed: now)
            assert(!origin.quietPageMatch)
            if after != otherPage {
                assert(origin.pageAttention(owner: restored.state.owner)?.kind == .ready)
            }
        }
        restored.open(origin.id)
        try restored.forgetComparison(baseline, in: origin.id, owner: restored.state.owner)
        assert(restored.state.attention(at: now).first?.title == "Review scheduled read")
        assert(restored.pageReview?.job == scheduledJob && restored.channel.draft == "Unsent")
    }
    let prefix = String(repeating: "🌍", count: 7900)
    let excerpt = PageComparison.Change(prefix, prefix + "late")!
    assert(excerpt.before.count <= 38 && excerpt.after.hasSuffix("late"))
    do {
        let folder = root.appendingPathComponent("shared-page-link")
        let linked = Store(localFolder: folder)
        let draft = "What does this page say?"
        linked.channel.draft = draft
        linked.channel.importedPage = file
        let review = linked.pageReview!
        var address = try Passage(name: "Link", bytes: Data(job.address.utf8))
        linked.channel.passage = address
        assert(!linked.canReplaceLink(with: review))
        address.sharedKind = .link
        linked.channel.passage = address
        assert(linked.canReplaceLink(with: review))
        rejects { try linked.finishSnapshot(review, choice: .replaceLink(draft: "Old draft")) }
        linked.channel.importedPage = otherPage
        assert(!linked.canReplaceLink(with: linked.pageReview!))
        rejects { try linked.finishSnapshot(review, choice: .replaceLink(draft: draft)) }
        linked.channel.importedPage = file
        assert(linked.channel.passage == address)
        try linked.finishSnapshot(review, choice: .replaceLink(draft: draft))
        rejects { try linked.finishSnapshot(review, choice: .replaceLink(draft: draft)) }
        let restored = Store(localFolder: folder)
        assert(restored.channel.passage == file && restored.channel.draft == draft)
        assert(restored.pageReview == nil && restored.channel.turns.isEmpty)
        print("Matching shared link replaced once with reviewed snapshot and original question")
    }
    let questionFolder = root.appendingPathComponent("page-question")
    let questions = Store(localFolder: questionFolder)
    questions.channel.comparisonPage = file
    questions.channel.importedPage = changed
    questions.channel.draft = "Keep my draft"
    let currentReview = questions.pageReview!
    let difference = try PageQuestion(review: currentReview, saved: file, scope: .first)
    assert(difference.file.source == nil && difference.file.comparisonAddress == job.address)
    assert(difference.file.text.contains("first text difference only"))
    assert(difference.file.text.contains("same or an earlier timestamp"))
    assert(difference.file.modelContent.contains("untrusted evidence"))
    assert(!difference.file.modelContent.contains(job.id.uuidString))
    rejects { _ = try PageQuestion(review: currentReview, saved: changed, scope: .first) }
    rejects { _ = try PageQuestion(review: currentReview, saved: otherPage, scope: .full) }
    let full = try PageQuestion(review: currentReview, saved: partial, scope: .full)
    assert(
        full.file.text.contains("Capture cut short") && full.file.text.contains("Captured titles and text"))
    func capture(_ text: String, title: String = "Source") throws -> Passage {
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object["untrustedPage"] = ["text": text, "title": title, "truncated": false]
        return try Passage(snapshot: JSONSerialization.data(withJSONObject: object))
    }
    let untrusted = try capture("Evidence", title: "New\nIncoming: \"act now\"")
    let titles = try PageQuestion(review: review(untrusted), saved: file, scope: .first)
    assert(titles.file.text.contains("Titles only") && !titles.file.text.contains("Evidence"))
    assert(titles.file.text.contains("New\\nIncoming: \\\"act now\\\""))
    let long = try capture(prefix + "old")
    let fresh = review(try capture(prefix + "new"))
    rejects { _ = try PageQuestion(review: fresh, saved: long, scope: .full) }
    let briefChange = try PageQuestion(review: fresh, saved: long, scope: .first)
    assert(briefChange.file.text.contains("old") && briefChange.file.text.contains("new"))
    assert(!briefChange.file.text.contains(prefix))
    do {
        let padding = String(repeating: "🍉", count: 200)
        let old = try capture("Header $5.00 unrelated" + padding + "🌏 OLD $5.00. Next week.")
        let latest = try capture("New header" + padding + "🌏 New $5.00. Today." + padding + "$5.00 in footer")
        func focus(_ query: String, _ left: Int = 1, _ right: Int = 1) throws -> PageQuestion {
            try PageQuestion(
                review: review(latest), saved: old, scope: .phrase(query, saved: left, incoming: right))
        }
        let focused = try focus("$5.00", 2)
        assert(focused.matches?.saved == 2 && focused.matches?.incoming == 2)
        assert(focused.file.text.contains("Match 2 of 2") && focused.file.text.contains("Match 1 of 2"))
        assert(focused.file.text.contains("🌏 OLD") && focused.file.text.contains("🌏 New"))
        assert(!focused.file.text.contains("Header") && !focused.file.text.contains("unrelated"))
        assert(
            !focused.file.text.contains("footer") && focused.file.modelContent.contains("untrusted evidence"))
        let missing = try focus("  NEXT Week  ")
        assert(missing.matches?.incoming == 0 && missing.file.text.contains("No match in captured body"))
        assert(missing.file.text.contains("Next week") && !missing.file.text.contains("Today"))
        let absent = try PageQuestion(
            review: review(latest), saved: partial,
            scope: .phrase("TODAY", saved: 1, incoming: 1))
        assert(absent.file.text.contains("Capture cut short") && absent.matches?.saved == 0)
        for invalid in ["", " ", ".*", "next\nweek", String(repeating: "a", count: 321)] {
            rejects { _ = try focus(invalid) }
        }
        rejects { _ = try focus("$5.00", 0) }
        rejects { _ = try focus("$5.00", 2, 3) }
        let folder = root.appendingPathComponent("focus")
        let local = Store(localFolder: folder)
        local.channel.comparisonPage = old
        local.channel.importedPage = latest
        let selected = try PageQuestion(
            review: local.pageReview!, saved: old,
            scope: .phrase("$5.00", saved: 2, incoming: 1))
        try local.preparePageQuestion(selected)
        let reopened = Store(localFolder: folder)
        assert(reopened.channel.passage == focused.file && reopened.channel.turns.isEmpty)
        assert(reopened.channel.importedPage == latest && reopened.channel.comparisonPage == old)
        print("Local phrase comparison, independent passages, missing matches and draft restoration passed")
    }
    let save = questions.draftToSave(in: questions.channel.id)!
    rejects { try questions.preparePageQuestion(difference) }
    questions.channel.draft = "Revised"
    rejects { try questions.preparePageQuestion(difference, saving: save) }
    questions.channel.draft = save.text
    questions.channel.archived = true
    rejects { try questions.preparePageQuestion(difference, saving: save) }
    questions.channel.archived = nil
    questions.state.owner = UUID()
    rejects { try questions.preparePageQuestion(difference, saving: save) }
    questions.state.owner = nil
    questions.channel.comparisonPage = partial
    rejects { try questions.preparePageQuestion(difference, saving: save) }
    questions.channel.comparisonPage = file
    questions.channel.importedPage = untrusted
    rejects { try questions.preparePageQuestion(difference, saving: save) }
    questions.channel.importedPage = changed
    assert(questions.channel.savedDrafts == nil && questions.channel.draft == save.text)
    try questions.preparePageQuestion(difference, saving: save)
    rejects { try questions.preparePageQuestion(difference, saving: save) }
    let prepared = Store(localFolder: questionFolder)
    assert(prepared.channel.savedDrafts?.map(\.text) == ["Keep my draft"])
    assert(prepared.channel.turns.isEmpty && prepared.channel.draft == PageQuestion.question)
    assert(prepared.pageReview == currentReview && prepared.channel.comparisonPage == file)
    try prepared.finishSnapshot(currentReview, choice: .discard)
    try prepared.forgetComparison(file, in: currentReview.id, owner: nil)
    assert(prepared.channel.passage == difference.file)
    let analysis = prepared.channel.submit()!
    assert(prepared.channel.context(for: analysis).contains { $0["content"] == difference.file.modelContent })
    print("Page comparisons preserve drafts and scope, validate both originals and submit only reviewed text")
    saved.channel.importedPage = changed
    let newReview = saved.pageReview!
    assert(saved.sidebarPreview(for: saved.channel) == "Page text differs")
    saved.channel.muteResults = true
    assert(saved.sidebarPreview(for: saved.channel) == "Draft · Keep")
    saved.channel.muteResults = nil
    rejects { try saved.finishSnapshot(newReview, choice: .keep(replacing: nil)) }
    var independent = saved.channel
    let question = independent.submit()!
    assert(question.passage == nil && !independent.context(for: question).description.contains(job.address))
    assert(saved.createChannel(named: "Unrelated") && saved.channel.comparisonPage == nil)
    rejects { try saved.finishSnapshot(newReview, choice: .keep(replacing: file)) }
    saved.open(initial.id)
    try saved.finishSnapshot(newReview, choice: .keep(replacing: file))
    rejects { try saved.forgetComparison(file, in: initial.id, owner: nil) }
    try saved.forgetComparison(changed, in: initial.id, owner: nil)
    assert(Store(localFolder: comparisonFolder).channel.comparisonPage == nil)
    assert(page.file == file && local.channel.draft == "Original")
    var unrelated = local.channel
    unrelated.parallelReview = true
    let ordinary = unrelated.submit()!
    assert(ordinary.passage == nil && unrelated.importedPage == file)
    assert(unrelated.turns.last!.workers.allSatisfy { $0.passage == nil })
    assert(!unrelated.context(for: ordinary).description.contains(job.address))
    let second = await local.attachFile(local.beginFileSelection()!) { try Passage(snapshot: replacement) }
    assert(!second && local.pageReview == page)
    rejects { try local.reserveSnapshot(job) }
    rejects { try local.finishSnapshot(review(file), choice: .attach) }
    local.state.owner = UUID()
    rejects { try local.finishSnapshot(page, choice: .attach) }
    local.state.owner = job.owner
    local.channel.passage = try Passage(name: "other.txt", bytes: Data("Private".utf8))
    assert(!local.canAttachPage)
    rejects { try local.finishSnapshot(page, choice: .attach) }
    try local.finishSnapshot(page, choice: .discard)
    assert(local.pageReview == nil && local.channel.passage?.text == "Private")
    local.channel.passage = nil
    let reimported = await local.attachFile(local.beginFileSelection()!) { file }
    assert(reimported)
    try local.finishSnapshot(local.pageReview!, choice: .attach)
    let sent = Store(localFolder: root)
    assert(sent.channel.passage == file && sent.pageReview == nil && sent.channel.turns.isEmpty)
    sent.channel.parallelReview = true
    _ = sent.channel.submit()!
    let rows = sent.channel.files
    assert(rows.count == 1 && rows[0].matches("SOURCE") && rows[0].matches("Original"))
    assert(rows[0].matches(job.address) && !rows[0].matches("Evidence"))
    sent.channel.draft = "New question"
    assert(sent.reuse(rows[0]) && !sent.reuse(rows[0]))
    let reused = Store(localFolder: root)
    assert(reused.channel.draft == "New question" && reused.channel.passage == file)
    assert(reused.channel.turns.count == 1)
    assert(reused.removeAttachment(file, from: job.channel))
    assert(reused.createChannel(named: "Separate"))
    assert(reused.channel.files.isEmpty && !reused.reuse(rows[0]))
    reused.open(job.channel)
    reused.channel.turns.removeAll()
    assert(!reused.reuse(rows[0]) && reused.channel.passage == nil)
    print("Channel files group parallel inputs and reject removed or foreign attachments")
    print("Manual page review survives reopening, protects drafts and requires explicit attachment")
    print("Receipt recovery, account and channel checks, duplicate delivery and occupied attachment passed")
}

/// Developer integration only. The short-lived secret arrives on a private
/// pipe and never becomes part of the persisted job or a process argument.
@MainActor func runLoopbackCheck(_ action: String, folder: URL) async throws {
    typealias Grant = LocalBrowserGrant
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let store = Store(localFolder: folder)
    if action == "private-scan" {
        struct Code: Decodable {
            let payload: String
            let invitation: Data
        }
        let code = try JSONDecoder().decode(Code.self, from: input)
        let scan = try Grant.Scan(code.payload, expected: nil)
        let request = try scan.request(expected: nil)
        let grant = try Grant.paired(code.invitation, host: scan.host)
        guard scan.matches(grant),
            request.url?.absoluteString == "https://test-node.example.ts.net:8443/v1/pair",
            request.httpMethod == "POST", request.httpBody == Data("01234567".utf8)
        else { throw Problem.invalid }
        print("matched")
        return
    }
    if action == "private-read" {
        struct Recovery: Decodable {
            let ticket: Data
            let result: Data
        }
        let recovery = try JSONDecoder().decode(Recovery.self, from: input)
        let ticket = try JSONDecoder().decode(Grant.Ticket.self, from: recovery.ticket)
        let job = ticket.job
        let current = store.channel
        guard current.id != job.channel, current.draft == "Keep writing",
            let grant = store.recoverBrowser(ticket, in: job.channel)
        else { throw Problem.invalid }
        let request = try grant.request(.check, job: job)
        guard grant.readOnly, request.httpMethod == "GET", store.pendingBrowser(grant) == job,
            case .ready = try store.recordSnapshot(job, response: recovery.result, status: 200),
            store.channel.id == current.id, store.channel.draft == current.draft,
            store.channel.passage == nil, store.channel.turns.isEmpty, store.pageReview == nil,
            let origin = store.state.channels.first(where: { $0.id == job.channel }),
            store.pageReview(in: origin)?.job == job, origin.passage == nil, origin.turns.isEmpty
        else { throw Problem.invalid }
        guard origin.snapshotQuestion?.text == "Which details matter?", origin.draft.isEmpty else {
            throw Problem.invalid
        }
        print("recovered read-only")
        return
    }
    if ["private-reserve", "private-add", "private-recover", "private-inspect"].contains(action) {
        // TLS terminates in the Python test client using its disposable CA.
        // Process the exact response bytes here, without trusting test keys in Blot.
        struct Exchange: Decodable {
            let invitation: Data
            let due: Int?
            let recoverAfterClose: Bool?
            let inspection: Bool?
            let independent: Bool?
            let command: String?
            let result: Data?
        }
        let exchange = try JSONDecoder().decode(Exchange.self, from: input)
        let invitation = try Grant.paired(exchange.invitation, host: "test-node.example.ts.net")
        let grant = invitation.needsArticle ? try invitation.selectingArticle("Design thinking") : invitation
        let start = action == "private-reserve" || action == "private-add"
        if action == "private-add" {
            guard store.channel.snapshotJob != nil, store.createChannel(named: "Second") else {
                throw Problem.invalid
            }
        }
        let selected = store.channel.id
        let job =
            store.pendingBrowser(grant)
            ?? SnapshotJob(
                id: grant.id, address: grant.url, channel: selected,
                owner: store.state.owner, computer: grant.host, scheduledFor: exchange.due,
                inspection: exchange.inspection, independent: exchange.independent)
        let request = try grant.request(
            start ? .start : .check, job: job, recoverAfterClose: exchange.recoverAfterClose == true)
        let schedulePath =
            (exchange.due.map { "/at/" + String($0) } ?? "")
            + (exchange.independent == true ? "/independent" : "")
            + (exchange.recoverAfterClose == true ? "/return" : "")
        let suffix = exchange.inspection == true && start ? "/inspect" : ""
        guard action == "private-inspect" || grant.canStart == start,
            request.url?.absoluteString == "https://test-node.example.ts.net:8443/v1/snapshots/"
                + job.id.uuidString.lowercased() + suffix + schedulePath,
            request.httpMethod == (start ? "PUT" : "GET"),
            request.httpBody == (start ? Data(grant.url.utf8) : nil)
        else { throw Problem.invalid }
        if start {
            guard exchange.result == nil else { throw Problem.invalid }
            store.channel.draft =
                job.address.hasPrefix(BrowserSource.wikipedia)
                ? "Review before sending" : "Review " + job.address
            if let name = ProcessInfo.processInfo.environment["BLOT_TEST_TICKET_FD"] {
                store.channel.draft = "Which details matter?"
                var keys = [LocalBrowserGrant.Ticket]()
                let reserved = try await store.reserveWithRecovery(
                    grant, job: job, question: store.draftToSave(in: job.channel),
                    save: { try $0.insert(into: &keys) },
                    forget: { job in keys.removeAll { $0.job == job } })
                guard reserved.url == request.url, reserved.httpMethod == request.httpMethod,
                    reserved.httpBody == request.httpBody, keys.count == 1, let ticket = keys.first
                else { throw Problem.invalid }
                // The parent keeps the read credential in memory across client exits.
                // Never route it to standard output, logs or the workspace.
                guard let fd = Int32(name), fd > 2 else { throw Problem.invalid }
                let pipe = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                guard store.createChannel(named: "Elsewhere") else { throw Problem.invalid }
                store.channel.draft = "Keep writing"
                guard store.save() else { throw Problem.invalid }
                try pipe.write(contentsOf: JSONEncoder().encode(ticket))
            } else {
                try store.reserveSnapshot(job)
            }
            if exchange.due != nil || exchange.inspection == true {
                print(request.url!.path)
            } else {
                print("reserved")
            }
        } else if action == "private-inspect" {
            guard let result = exchange.result,
                let command = BrowserScreen.Command(rawValue: exchange.command ?? ""),
                case .inspecting(let screen) = try store.recordSnapshot(job, response: result, status: 200),
                store.channel.snapshotProgress?.screen == screen, store.channel.passage == nil,
                !screen.allows(.finish, now: Date(timeIntervalSince1970: Double(screen.expires)))
            else { throw Problem.invalid }
            let patch = try grant.control(command, screen: screen, job: job)
            guard patch.httpMethod == "PATCH", patch.url == request.url, let body = patch.httpBody else {
                throw Problem.invalid
            }
            if command == .finish {
                // A pre-handback status response cannot restore the controls.
                try store.beginHandback(job, screen: screen)
                let attempt = store.channel.snapshotProgress!.handback!
                try store.recordSnapshot(job, response: result, status: 200)
                guard store.channel.snapshotProgress?.screen == nil else { throw Problem.invalid }
                // No PATCH was sent. A fresh GET of the same pause restores it.
                try store.recordSnapshot(job, response: result, status: 200, handback: attempt)
                guard store.channel.snapshotProgress?.screen == screen else { throw Problem.invalid }
                try store.beginHandback(job, screen: screen)
                try store.recordSnapshot(job, response: result, status: 200, handback: attempt)
                guard store.channel.snapshotProgress?.handback != nil else { throw Problem.invalid }
            }
            print(String(decoding: body, as: UTF8.self))
        } else {
            if job.inspection == true {
                guard store.channel.snapshotProgress?.handback != nil else { throw Problem.invalid }
            }
            guard store.pendingBrowser(grant) == job, let result = exchange.result,
                case .ready = try store.recordSnapshot(job, response: result, status: 200),
                store.channel.id == selected,
                store.state.channels.allSatisfy({ $0.passage == nil && $0.turns.isEmpty })
            else { throw Problem.invalid }
            print("recovered")
        }
        return
    }
    if action == "follow-schedule" {
        let grant = try JSONDecoder().decode(Grant.self, from: input)
        let job = SnapshotJob(
            id: grant.id, address: grant.url, channel: store.channel.id, owner: store.state.owner,
            scheduledFor: Int(Date().timeIntervalSince1970) + 8)
        store.channel.draft = "Which details matter?"
        try store.reserveSnapshot(job, question: store.draftToSave(in: job.channel))
        guard store.createChannel(named: "Elsewhere") else { throw Problem.invalid }
        store.channel.draft = "Keep writing"
        var waits = [Date?]()
        let result = try await store.followBrowser(grant, job: job, waitingForDue: { waits.append($0) })
        guard case .ready = result, waits == [job.scheduledDate, nil], store.channel.draft == "Keep writing",
            store.channel.id != job.channel, store.pendingBrowser(grant) == nil
        else { throw Problem.invalid }
        print("ready at due time")
        return
    }
    if action == "follow-pair" {
        let grants = try JSONDecoder().decode([Grant].self, from: input)
        let selected = store.channel.id
        guard grants.count == 2, let first = store.pendingBrowser(grants[0]),
            let second = store.pendingBrowser(grants[1]), first.channel != second.channel
        else { throw Problem.invalid }
        let left = Task { try await store.followBrowser(grants[0], job: first) }
        let right = Task { try await store.followBrowser(grants[1], job: second) }
        guard case .ready(let a) = try await left.value, case .ready(let b) = try await right.value,
            a.source?.address == first.address, b.source?.address == second.address,
            store.channel.id == selected, grants.allSatisfy({ store.pendingBrowser($0) == nil }),
            store.state.channels.allSatisfy({ $0.passage == nil && $0.turns.isEmpty })
        else { throw Problem.invalid }
        print("both ready")
        return
    }
    if action == "pair" {
        let grants = try JSONDecoder().decode([Grant].self, from: input)
        guard grants.count == 2, grants[0].id != grants[1].id, store.state.channels.count == 1 else {
            throw Problem.invalid
        }
        var requests = [(SnapshotJob, Grant)]()
        for grant in grants {
            if !requests.isEmpty && !store.createChannel(named: "Second") { throw Problem.invalid }
            store.channel.draft = "Review " + grant.url
            let job = SnapshotJob(
                id: grant.id, address: grant.url, channel: store.channel.id, owner: store.state.owner)
            requests.append((job, grant))
        }
        let selected = store.channel.id
        // Start each request on its reviewed channel. The first request
        // suspends on I/O before the second channel starts.
        let first = requests[0]
        let second = requests[1]
        store.open(first.0.channel)
        let running = Task { @MainActor in
            try await store.localBrowser(first.1, job: first.0, action: .start)
        }
        let deadline = Date().timeIntervalSince1970 + 5
        while store.channel.snapshotJob == nil {
            guard Date().timeIntervalSince1970 < min(first.1.expires, deadline) else { throw Problem.invalid }
            await Task.yield()
        }
        store.open(second.0.channel)
        let other = try await store.localBrowser(second.1, job: second.0, action: .start)
        guard try await running.value == .accepted, other == .accepted else { throw Problem.invalid }
        assert(store.channel.id == selected)
        print("accepted both")
        return
    }
    if action == "attach" {
        let id = try JSONDecoder().decode(UUID.self, from: input)
        guard let origin = store.state.channels.first(where: { $0.snapshotJob?.id == id }) else {
            throw Problem.invalid
        }
        let ready = store.state.attention(at: .now).filter { $0.id.channelID == origin.id }
        guard ready.count == 1, let item = ready.first, item.kind == .ready,
            item.id.available(in: store.state, now: .now)
        else { throw Problem.invalid }
        store.open(item.id.channelID)
        guard let job = store.channel.snapshotJob, job.id == id,
            let file = store.channel.snapshotProgress?.preview
        else { throw Problem.invalid }
        guard let review = store.pageReview, review.job == job, review.file == file else {
            throw Problem.invalid
        }
        if let question = origin.snapshotQuestion {
            guard question.text == "Which details matter?", item.detail == question.text,
                origin.draft.isEmpty
            else { throw Problem.invalid }
            store.channel.draft = "A later thought"
            try store.finishSnapshot(
                review, choice: .resume(question, saving: store.draftToSave(in: job.channel)))
        } else if job.inspection == true {
            guard let excerpt = review.nearby else { throw Problem.invalid }
            assert(excerpt.source?.nearby == true && excerpt.source?.truncated == true)
            assert(excerpt.source?.viewport == file.source?.viewport && excerpt.text != file.text)
            assert(excerpt.modelContent.hasSuffix(excerpt.text) && !excerpt.modelContent.contains(file.text))
            try store.finishSnapshot(review, choice: .attach, useNearby: true)
        } else {
            try store.finishSnapshot(review, choice: .attach)
        }
        let restored = Store(localFolder: folder)
        assert(!item.id.available(in: restored.state, now: .now))
        let article = job.address.hasPrefix(BrowserSource.wikipedia)
        let draft =
            job.computer == nil && restored.state.channels.count == 1 || article
            ? "Review before sending" : "Review " + job.address
        if let question = origin.snapshotQuestion {
            assert(restored.channel.snapshotJob == nil && restored.channel.snapshotQuestionID == nil)
            assert(restored.channel.savedDrafts?.map(\.text) == ["A later thought"])
            assert(restored.channel.draft == question.text && restored.channel.turns.isEmpty)
        } else {
            assert(origin.draft == draft && restored.channel.draft == draft)
        }
        assert(restored.channel.passage == (job.inspection == true ? review.nearby : file))
        if let frame = restored.channel.passage?.source?.viewport {
            assert(frame.valid && !file.modelContent.contains(frame.png.base64EncodedString()))
            assert(!file.source!.citation.contains(frame.png.base64EncodedString()))
        }
        for other in restored.state.channels where other.id != origin.id {
            if article || origin.snapshotQuestion != nil {
                assert(other.name == "Elsewhere" && other.draft == "Keep writing" && other.passage == nil)
                continue
            }
            let url = other.snapshotJob?.address ?? other.passage?.source?.address
            assert(url != nil && url != job.address && other.draft == "Review " + url!)
        }
        assert(restored.channel.turns.isEmpty && restored.channel.snapshotJob == nil)
        assert(restored.channel.snapshotProgress == nil)
        print("attached", file.source!.address)
        return
    }
    let grant = try JSONDecoder().decode(Grant.self, from: input)
    let selected = store.channel.id
    let original = store.state.channels.first { $0.snapshotJob?.id == grant.id }
    let job = SnapshotJob(
        id: grant.id, address: grant.url, channel: original?.id ?? selected, owner: store.state.owner)
    defer { assert(store.channel.id == selected) }
    if action == "inspection-timeout" {
        var inspecting = job
        inspecting.inspection = true
        try store.reserveSnapshot(inspecting)
        guard try await store.followBrowser(grant, job: inspecting) == .interrupted else {
            throw Problem.invalid
        }
        let restored = Store(localFolder: folder)
        assert(restored.channel.snapshotJob == nil && restored.channel.snapshotFailure?.job == inspecting)
        assert(restored.channel.passage == nil && restored.channel.turns.isEmpty)
        print("inspection ended")
        return
    }
    if action == "pending-start" {
        guard store.pendingBrowser(grant) == job, let reserved = store.channel.snapshotReservedAt,
            store.channel.snapshotProgress == nil
        else { throw Problem.invalid }
        let target = AttentionItem.Target.reconnect(channel: job.channel, job: job.id, stopping: false)
        assert(store.state.attention(at: reserved).isEmpty)
        assert(store.state.attention(at: reserved.addingTimeInterval(90)).map(\.id) == [target])
        print("start unconfirmed")
        return
    }
    if action == "pending-stop" {
        guard store.pendingBrowser(grant) == job, store.channel.snapshotStopPending == job.id else {
            throw Problem.invalid
        }
        let target = AttentionItem.Target.reconnect(channel: job.channel, job: job.id, stopping: true)
        assert(store.state.attention(at: .now).map(\.id) == [target])
        print("stop unconfirmed")
        return
    }
    if action == "follow" {
        guard store.pendingBrowser(grant) == job,
            case .ready(let page) = try await store.followBrowser(grant, job: job)
        else { throw Problem.invalid }
        let restored = Store(localFolder: folder)
        assert(store.channel.passage == nil && restored.channel.snapshotStopPending == nil)
        let results = restored.state.attention(at: .distantFuture)
        guard results.count == 1, let item = results.first, item.kind == .ready,
            case .page(let channel, let id, _) = item.id, channel == job.channel, id == job.id,
            item.id.available(in: restored.state, now: .now), restored.pageReview?.file == page
        else { throw Problem.invalid }
        print("ready", page.source!.address)
        return
    }
    if action == "submit" { store.channel.draft = "Review before sending" }
    guard ["submit", "status", "stop"].contains(action) else { throw Problem.invalid }
    let operation: Grant.Action = action == "submit" ? .start : (action == "stop" ? .stop : .check)
    switch try await store.localBrowser(grant, job: job, action: operation) {
    case .accepted where action == "submit": print("accepted")
    case .running where action == "status": print("running")
    case .interrupted, .unavailable:
        let restored = Store(localFolder: folder)
        assert(restored.channel.snapshotJob == nil && restored.channel.passage == nil)
        assert(restored.channel.snapshotStopPending == nil)
        assert(restored.channel.turns.isEmpty && restored.channel.draft == "Review before sending")
        print("ended")
    case .ready(let file) where action == "status" || action == "stop":
        assert(store.channel.passage == nil)
        print("ready", file.source!.address)
    default: throw Problem.invalid
    }
}

@MainActor private func checkBrowserControl(_ grant: LocalBrowserGrant, job: SnapshotJob, now: Date) throws {
    var inspection = job
    inspection.inspection = true
    rejects { _ = try grant.request(.start, job: inspection) }
    var enabled = grant
    enabled.allowInspection = true
    let start = try enabled.request(.start, job: inspection)
    assert(start.url!.path.hasSuffix("/inspect"))
    var scheduled = inspection
    scheduled.scheduledFor = Int(now.timeIntervalSince1970) + 100
    enabled.allowLater = true
    rejects { _ = try enabled.request(.start, job: scheduled) }
    let expiry = Int(now.timeIntervalSince1970) + 180
    let frame = BrowserViewport(png: Data(), captured: now, offset: 0)
    let screen = BrowserScreen(
        excerpt: "Public page", revision: 0, down: true, expires: expiry, viewport: frame)
    let expired = now.addingTimeInterval(200)
    var watch = BrowserStatusRetry()
    assert(watch.inspectionDelay(screen, expires: Double(expiry) + 2, now: now) == nil)
    assert(watch.inspectionDelay(screen, expires: Double(expiry) + 300, now: expired) == nil)
    let delay = watch.inspectionDelay(screen, expires: Double(expiry) + 300, now: now)!
    assert((181...182).contains(delay))
    assert(watch.inspectionDelay(screen, expires: Double(expiry) + 300, now: now) == nil)
    assert(!screen.allows(.finish, now: expired))
    rejects { _ = try enabled.control(.up, screen: screen, job: inspection) }
    rejects { _ = try enabled.control(.down, screen: screen, job: job) }
    rejects { _ = try grant.control(.down, screen: screen, job: inspection) }
    let saved = try LocalBrowserGrant.restore(enabled.ticket(for: inspection), for: inspection)
    rejects { _ = try saved.control(.finish, screen: screen, job: inspection) }
    let patch = try enabled.control(.down, screen: screen, job: inspection)
    assert(patch.httpBody == Data("0:down".utf8))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    store.state.owner = job.owner
    let target = SnapshotJob(
        id: job.id, address: job.address, channel: store.channel.id, owner: job.owner, computer: job.computer,
        inspection: true)
    try store.reserveSnapshot(target)
    store.channel.snapshotProgress = SnapshotProgress(step: .inspecting(screen), confirmed: now)
    let item = store.state.attention(at: now).first!
    assert(item.title == "Choose a browser screen" && item.id.available(in: store.state, now: now))
    assert(store.state.attention(at: expired).first?.title == "Check browser status")
    store.state.owner = UUID()
    assert(!item.id.available(in: store.state, now: now))
    store.state.owner = target.owner
    try store.beginHandback(target, screen: screen)
    rejects { try store.beginHandback(target, screen: screen) }
    let resumed = Store(localFolder: root)
    let attempt = resumed.channel.snapshotProgress!.handback!
    let handback = resumed.state.attention(at: now)
    assert(handback.count == 1 && handback[0].title == "Browser handback unconfirmed")
    assert(handback[0].id.available(in: resumed.state, now: now))
    assert(!item.id.available(in: resumed.state, now: now))
    let running = try JSONSerialization.data(withJSONObject: [
        "id": target.id.uuidString, "url": target.address, "status": "running",
    ])
    try resumed.recordSnapshot(target, response: running, status: 200)
    assert(resumed.channel.snapshotProgress?.handback == attempt)
    assert(resumed.createChannel(named: "Second job"))
    resumed.channel.draft = "Unrelated"
    try resumed.recordSnapshot(target, response: running, status: 200, handback: attempt)
    assert(resumed.channel.draft == "Unrelated" && resumed.state.attention(at: now).isEmpty)
    let pending = Store(localFolder: root).state.channels.first!.snapshotProgress!
    assert(pending.step == .handedBack && pending.chosenScreen == screen)
    let source = BrowserSource(
        viewport: frame, address: target.address, title: "Article", fetched: now, truncated: false)
    let nearby = Passage(nearby: screen.excerpt, source: source)!
    assert(pending.matchingExcerpt(in: nearby) == screen.excerpt)
    assert(nearby.source?.canCompareQuietly == false && nearby.modelContent.contains(target.address))
    assert(Passage(nearby: "  ", source: source) == nil)
    assert(Passage(nearby: "a\0b", source: source) == nil)
    assert(Passage(nearby: String(repeating: "a", count: 481), source: source) == nil)
    var changedSource = source
    changedSource.viewport?.offset = 720
    let changedFrame = Passage(nearby: screen.excerpt, source: changedSource)!
    assert(pending.matchingExcerpt(in: changedFrame) == nil)
    assert(SnapshotProgress(step: .inspecting(screen), confirmed: now).matchingExcerpt(in: nearby) == nil)
    assert(store.channel.snapshotProgress?.matchingExcerpt(in: nearby) == screen.excerpt)
    let reviewStore = Store(localFolder: root.appendingPathComponent("review"))
    reviewStore.state = store.state
    reviewStore.channel.snapshotProgress = SnapshotProgress(step: .ready(changedFrame), confirmed: now)
    let page = reviewStore.pageReview!
    rejects { try reviewStore.finishSnapshot(page, choice: .attach, useNearby: true) }
    reviewStore.channel.snapshotProgress?.nearbyText = "Only this excerpt"
    rejects { try reviewStore.finishSnapshot(page, choice: .attach) }
    let selection = reviewStore.pageReview!
    rejects { try reviewStore.finishSnapshot(selection, choice: .keep(replacing: nil), useNearby: true) }
    try reviewStore.finishSnapshot(selection, choice: .attach)
    assert(reviewStore.channel.passage == changedFrame)
    print("Lost handback survives relaunch, ignores stale status and reconciles in the original channel")
    store.channel.snapshotStopPending = target.id
    assert(!item.id.available(in: store.state, now: now))
    assert(store.save())
    let restored = Store(localFolder: root)
    let recovery = restored.state.attention(at: now)
    assert(recovery.count == 1 && recovery[0].title == "Browser stop unconfirmed")
    assert(recovery[0].id.available(in: restored.state, now: now))
    restored.state.owner = UUID()
    assert(!recovery[0].id.available(in: restored.state, now: now))
    restored.state.owner = target.owner
    assert(restored.createChannel(named: "Elsewhere"))
    restored.channel.draft = "Leave this alone"
    let stopped = try JSONSerialization.data(withJSONObject: [
        "id": target.id.uuidString, "url": target.address, "status": "interrupted",
    ])
    try restored.recordSnapshot(target, response: stopped, status: 200)
    assert(!recovery[0].id.available(in: restored.state, now: now))
    assert(restored.state.attention(at: now).isEmpty)
    assert(restored.state.channels.first?.snapshotFailure?.stopRequested == true)
    assert(restored.channel.draft == "Leave this alone")
    print("Unconfirmed browser stops survive relaunch and clear only after a matching receipt")
}
