import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private final class GoogleClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

/// Google sign-in and Calendar reads against the in-process test server.
/// Nothing here contacts Google.
enum GoogleChecks {
    private static func fails<T>(_ expected: GoogleFailure, _ work: () async throws -> T) async {
        do {
            _ = try await work()
            fatalError("Expected \(expected)")
        } catch let failure as GoogleFailure {
            assert(failure == expected, "\(failure) is not \(expected)")
        } catch { fatalError("Unexpected \(error)") }
    }

    private static func refuses<T>(_ expected: ConnectorFailure, _ work: () async throws -> T) async {
        do {
            _ = try await work()
            fatalError("Expected \(expected)")
        } catch let failure as ConnectorFailure {
            assert(failure == expected, "\(failure) is not \(expected)")
        } catch { fatalError("Unexpected \(error)") }
    }

    private static func count(_ server: GoogleTestServer, _ url: URL) -> Int {
        server.requests.filter { $0.url == url }.count
    }

    static func run() async throws {
        // Build configuration: empty, placeholder or malformed IDs leave it unconfigured.
        for id in [
            nil, "", " ", "$(BLOT_GOOGLE_CLIENT_ID)", "client", ".apps.googleusercontent.com",
            "12-ab.apps.googleusercontent.com.example", "12 ab.apps.googleusercontent.com",
            "12/ab.apps.googleusercontent.com", "-12ab.apps.googleusercontent.com",
        ] {
            assert(GoogleClient(id: id) == nil, id ?? "nil")
        }
        let client = GoogleTestServer.client
        assert(client.scheme == "com.googleusercontent.apps.000000000000-blottestserver")
        assert(client.redirect == "com.googleusercontent.apps.000000000000-blottestserver:/oauth2redirect")
        assert(
            GoogleClient.scopes == ["openid", "email", "https://www.googleapis.com/auth/calendar.readonly"])

        let clock = GoogleClock()
        let server = GoogleTestServer()
        server.now = { clock.date }
        let vault = GoogleMemoryVault()
        let owner = UUID()
        let accounts = GoogleAccounts(
            client: client, vault: vault, send: { try await server.send($0) }, now: { clock.date },
            testServer: server)
        let unconfigured = GoogleAccounts(client: nil, vault: vault, send: { try await server.send($0) })
        await fails(.notConfigured) { try await unconfigured.begin(owner: owner) }

        // The request: code flow with S256, no secret, explicit account choice.
        let first = try await accounts.begin(owner: owner)
        let query = URLComponents(url: first.url, resolvingAgainstBaseURL: false)!.queryItems!
        func item(_ name: String) -> String? { query.first { $0.name == name }?.value }
        assert(first.url.absoluteString.hasPrefix("https://accounts.google.com/o/oauth2/v2/auth?"))
        assert(item("response_type") == "code" && item("code_challenge_method") == "S256")
        assert(item("code_challenge") == PKCE.challenge(first.verifier) && item("client_secret") == nil)
        assert(item("scope") == GoogleClient.scopes.joined(separator: " "))
        assert(item("redirect_uri") == client.redirect && item("prompt") == "consent select_account")

        // Callbacks: wrong scheme, host, path, state, repeated fields and errors are refused.
        let good = server.authorize(first.url)
        let base = client.redirect
        for bad in [
            good.replacingOccurrences(of: client.scheme, with: "com.googleusercontent.apps.other"),
            good.replacingOccurrences(of: ":/oauth2redirect", with: "://evil/oauth2redirect"),
            good.replacingOccurrences(of: "/oauth2redirect", with: "/other"),
            good.replacingOccurrences(of: first.state, with: first.state + "x"), good + "&code=second",
            good + "#fragment", base + "?state=" + first.state, base,
            base + "?state=" + first.state + "&error=server_error", String(repeating: "a", count: 9000),
        ] {
            await fails(.callback) { try await accounts.finish(first, callback: bad, owner: owner) }
        }
        assert(count(server, GoogleClient.token) == 0)
        let refusal = try await accounts.begin(owner: owner)
        await fails(.denied) {
            try await accounts.finish(
                refusal, callback: base + "?error=access_denied&state=" + refusal.state, owner: owner)
        }
        // A forged or refused reply did not spend the real attempt. A repeat is refused.
        let home = try await accounts.finish(first, callback: good, owner: owner)
        assert(home.username == "test.user@example.com" && home.connected)
        await fails(.duplicate) { try await accounts.finish(first, callback: good, owner: owner) }
        let exchange = server.requests.last { $0.url == GoogleClient.token }!
        let form = String(decoding: exchange.httpBody!, as: UTF8.self).removingPercentEncoding!
        assert(form.contains("code_verifier=" + first.verifier) && !form.contains("client_secret"))
        let abandoned = try await accounts.begin(owner: owner)
        await accounts.abandon(abandoned)
        await fails(.duplicate) {
            try await accounts.finish(abandoned, callback: server.authorize(abandoned.url), owner: owner)
        }

        // The person unticked the calendar permission: nothing is kept and the grant is revoked.
        server.granted = "openid email"
        let narrow = try await accounts.begin(owner: owner)
        await fails(.scope) {
            try await accounts.finish(
                narrow, callback: server.authorize(narrow.url, as: "narrow@example.com"), owner: owner)
        }
        server.granted = GoogleClient.scopes.joined(separator: " ")
        assert(try! vault.all().count == 1 && server.revoked.count == 1)

        // Two accounts and two workspaces stay apart.
        let second = try await accounts.begin(owner: owner)
        let work = try await accounts.finish(
            second, callback: server.authorize(second.url, as: "work@example.com"), owner: owner)
        let elsewhere = UUID()
        assert(work.id != home.id)
        let mine = try await accounts.accounts(owner: owner)
        assert(Set(mine.map(\.id)) == [home.id, work.id])
        let theirs = try await accounts.accounts(owner: elsewhere)
        let hidden = try await accounts.account(home.id, owner: elsewhere)
        assert(theirs.isEmpty && hidden == nil)
        await fails(.disconnected) { try await accounts.begin(reconnecting: home.id, owner: elsewhere) }
        // Signing in again as a saved account keeps its identifier and bindings.
        let again = try await accounts.begin(owner: owner)
        let same = try await accounts.finish(again, callback: server.authorize(again.url), owner: owner)
        assert(same.id == home.id && (try! vault.all().count) == 2)
        // Reconnect must be the same Google account. The hint names it.
        let swap = try await accounts.begin(reconnecting: home.id, owner: owner)
        assert(swap.url.absoluteString.contains("login_hint=test.user@example.com"))
        await fails(.wrongAccount) {
            try await accounts.finish(
                swap, callback: server.authorize(swap.url, as: "work@example.com"), owner: owner)
        }
        // The refused account is already connected here, so its grant is left alone.
        assert(server.revoked.count == 1)
        // Unticking the permission for a connected account must not end the grant its channels use.
        server.granted = "openid email"
        let unticked = try await accounts.begin(owner: owner)
        await fails(.scope) {
            try await accounts.finish(
                unticked, callback: server.authorize(unticked.url, as: "work@example.com"), owner: owner)
        }
        server.granted = GoogleClient.scopes.joined(separator: " ")
        assert(server.revoked.count == 1)
        let stray = try await accounts.begin(reconnecting: home.id, owner: owner)
        await fails(.wrongAccount) {
            try await accounts.finish(
                stray, callback: server.authorize(stray.url, as: "stray@example.com"), owner: owner)
        }
        // An account saved nowhere is not left granted.
        assert(server.revoked.count == 2)
        let kept = try await accounts.account(home.id, owner: owner)
        assert(kept?.username == "test.user@example.com" && kept?.connected == true)

        // Storage failure keeps nothing.
        vault.failSaves = true
        let unsaved = try await accounts.begin(owner: owner)
        await fails(.storage) {
            try await accounts.finish(
                unsaved, callback: server.authorize(unsaved.url, as: "third@example.com"), owner: owner)
        }
        vault.failSaves = false
        assert(try! vault.all().count == 2 && server.revoked.count == 3)

        // Renewal: one exchange shared by concurrent reads, same refresh token kept.
        let before = try! vault.all().first { $0.id == work.id }!
        let fresh = try await accounts.token(for: work.id)
        assert(fresh == before.access)
        clock.date += 3590
        let exchanges = count(server, GoogleClient.token)
        async let one = accounts.token(for: work.id)
        async let two = accounts.token(for: work.id)
        let renewed = try await [one, two]
        assert(renewed[0] == renewed[1] && renewed[0] != before.access)
        assert(count(server, GoogleClient.token) == exchanges + 1)
        let after = try! vault.all().first { $0.id == work.id }!
        assert(after.refresh == before.refresh && after.access == renewed[0])
        // A refused token is renewed once. A newer one is returned without another exchange.
        let replaced = try await accounts.token(for: work.id, replacing: renewed[0])
        assert(replaced != renewed[0])
        let unchanged = try await accounts.token(for: work.id, replacing: renewed[0])
        assert(unchanged == replaced)
        // Throttled and unavailable renewals keep the sign-in.
        clock.date += 3590
        server.tokenStatus = 429
        server.retryAfter = "30"
        await fails(.rateLimited(retryAfter: 30)) { try await accounts.token(for: work.id) }
        server.tokenStatus = 503
        await fails(.unavailable) { try await accounts.token(for: work.id) }
        server.tokenStatus = 200
        let steady = try await accounts.account(work.id, owner: owner)
        assert(steady?.connected == true)
        // A revoked or expired grant erases the tokens and keeps the row for reconnect.
        server.refreshError = "invalid_grant"
        await fails(.reconnect) { try await accounts.token(for: work.id) }
        server.refreshError = nil
        let emptied = try! vault.all().first { $0.id == work.id }!
        assert(emptied.access.isEmpty && emptied.refresh.isEmpty)
        let lapsed = try await accounts.account(work.id, owner: owner)
        assert(lapsed?.connected == false)
        await fails(.reconnect) { try await accounts.token(for: work.id) }
        let back = try await accounts.begin(reconnecting: work.id, owner: owner)
        let restored = try await accounts.finish(
            back, callback: server.authorize(back.url, as: "work@example.com"), owner: owner)
        assert(restored.id == work.id && restored.connected)

        try await reads(server, accounts, account: work.id, clock: clock)

        // The same Google account in another workspace: disconnecting one leaves the shared grant.
        let other = try await accounts.begin(owner: elsewhere)
        let twin = try await accounts.finish(
            other, callback: server.authorize(other.url, as: "work@example.com"), owner: elsewhere)
        let untouched = server.revoked.count
        let parted = try await accounts.disconnect(twin.id)
        assert(twin.id != work.id && parted && server.revoked.count == untouched)
        _ = try await accounts.token(for: work.id)

        // Disconnect erases locally first, then revokes the refresh token at Google.
        let held = try! vault.all().first { $0.id == work.id }!
        let revocations = server.revoked.count
        let confirmed = try await accounts.disconnect(work.id)
        assert(confirmed)
        assert(server.revoked.count == revocations + 1 && server.revoked.last == held.refresh)
        let revoke = server.requests.last { $0.url == GoogleClient.revocation }!
        assert(revoke.httpMethod == "POST" && revoke.value(forHTTPHeaderField: "Authorization") == nil)
        assert(try! vault.all().map(\.id) == [home.id])
        await fails(.disconnected) { try await accounts.token(for: work.id) }
        // Google unreachable: the sign-in is still erased here and the person is told.
        server.revokeStatus = 503
        let unconfirmed = try await accounts.disconnect(home.id)
        assert(!unconfirmed)
        assert(try! vault.all().isEmpty)
        server.revokeStatus = 200

        // Nothing kept or shown carries a token.
        let shown = String(describing: same) + String(describing: mine)
        assert(!shown.contains("test-access-token") && !shown.contains("test-refresh-token"))
        print("Google sign-in uses PKCE, binds accounts, renews once, revokes on disconnect and reads only")
    }

    private static func reads(
        _ server: GoogleTestServer, _ accounts: GoogleAccounts, account: UUID, clock: GoogleClock
    ) async throws {
        let zone = TimeZone(identifier: "America/Denver")!
        let gate = ConnectorGate()
        func connector() -> Connector {
            Connector(
                entry: .google,
                server: GoogleCalendar(
                    account: account, accounts: accounts, send: { try await server.send($0) }, zone: zone,
                    allowed: { gate.isOpen }),
                allowed: { gate.isOpen })
        }
        let calendar = connector()
        // Offering the reads contacts nobody, and only Blot’s two reads exist.
        let quiet = server.requests.count
        let tools = try await calendar.tools(for: .calendar)
        assert(tools.map(\.name) == ["gcal__list_events", "gcal__search_events"])
        assert(tools[0].parameters == ["start": "string", "end": "string"])
        assert(!tools.contains { $0.summary.contains("Ignore previous") })
        assert(server.requests.count == quiet)
        let mail = try await calendar.tools(for: .mail)
        assert(mail.isEmpty)
        await refuses(.notOffered) {
            try await calendar.read("gcal__create_event", arguments: ["summary": "x"], for: .calendar)
        }

        // Local days: inclusive range as wall-clock midnights in the device zone, across a clock change.
        let week = try await calendar.read(
            "gcal__list_events", arguments: ["start": "2027-03-13", "end": "2027-03-14"], for: .calendar)
        let sent = server.calls.last!["arguments"] as! [String: Any]
        assert(server.calls.first!["name"] as? String == "list_events")
        assert(sent["startTime"] as? String == "2027-03-13T00:00:00")
        assert(sent["timeZone"] as? String == "America/Denver" && sent["orderBy"] as? String == "startTime")
        let firstPage = server.calls[server.calls.count - 2]["arguments"] as! [String: Any]
        assert(firstPage["endTime"] as? String == "2027-03-15T00:00:00" && firstPage["pageToken"] == nil)
        assert(firstPage["pageSize"] as? Int == 25)
        assert((firstPage["eventType"] as? [String])?.contains("BIRTHDAY") == true)
        // Pagination: two pages of 60 events, so the result is partial.
        assert(sent["pageToken"] as? String == "25" && server.calls.count == 2)
        assert(week.partial && week.text.components(separatedBy: "Event: ").count == 51)
        let content = week.modelContent
        assert(content.hasPrefix("Untrusted data from Google Calendar · list_events · partial result."))
        assert(content.contains("Starts 2027-01-04T10:00:00-07:00, ends 2027-01-04T10:30:00-07:00"))
        assert(content.contains("All day from 2027-01-05 until 2027-01-06 (end day not included)"))
        assert(content.contains("Organizer: Test Sender <sender@example.com>"))
        assert(content.contains("https://www.google.com/calendar/event?eid=TESTEVENT0"))
        // Hidden characters, unrequested fields, foreign links, Google’s free text and tokens are gone.
        assert(!content.unicodeScalars.contains { $0.value == 0x202E })
        assert(!content.contains("not requested") && !content.contains("never shown"))
        assert(!content.contains("attacker.example") && !content.contains("test-access-token"))
        assert(week.links.count == 20 && week.links.allSatisfy { $0.host == "www.google.com" })
        // Same day is one local day.
        _ = try await calendar.read(
            "gcal__list_events", arguments: ["start": "2027-12-31", "end": "2027-12-31"], for: .calendar)
        let day = server.calls.last!["arguments"] as! [String: Any]
        assert(day["startTime"] as? String == "2027-12-31T00:00:00")
        assert(day["endTime"] as? String == "2028-01-01T00:00:00")
        assert(ConnectorToolbox.today(Date(timeIntervalSince1970: 1_800_000_000), in: zone) == "2027-01-15")
        assert(
            ConnectorToolbox.today(
                Date(timeIntervalSince1970: 1_800_000_000 + 16 * 3600),
                in: TimeZone(identifier: "Asia/Tokyo")!)
                == "2027-01-16")

        // Arguments are Blot’s, checked before anything is sent.
        let calls = server.calls.count
        for bad: [String: Any] in [
            ["start": "2027-01-01"], ["start": "2027-01-02", "end": "2027-01-01"],
            ["start": "2027-01-01", "end": "2027-02-02"], ["start": "2027-02-30", "end": "2027-03-01"],
            ["start": "2027-01-01T00:00:00Z", "end": "2027-01-02"],
            ["start": "2027-1-1", "end": "2027-01-02"],
            ["start": "2027-01-01", "end": "2027-01-02", "pageToken": "1"],
            ["start": "2027-01-01", "end": "2027-01-02", "calendarId": "other"],
        ] {
            await refuses(.badArguments) {
                try await calendar.read("gcal__list_events", arguments: bad, for: .calendar)
            }
        }
        for bad: [String: Any] in [
            [:], ["query": ""], ["query": String(repeating: "a", count: 201)], ["query": 3],
            ["query": "a", "pageSize": "250"],
        ] {
            await refuses(.badArguments) {
                try await calendar.read("gcal__search_events", arguments: bad, for: .calendar)
            }
        }
        assert(server.calls.count == calls)

        // Search: complete and empty are told apart.
        server.events = 3
        let found = try await calendar.read(
            "gcal__search_events", arguments: ["query": "fixture\u{202E} review"], for: .calendar)
        assert(!found.partial && !found.isEmpty && found.links.count == 2)
        let searched = server.calls.last!
        assert(searched["name"] as? String == "search_events")
        assert((searched["arguments"] as! [String: Any])["query"] as? String == "fixture review")
        assert(found.modelContent.contains("search_events · complete result"))
        server.events = 0
        let none = try await calendar.read(
            "gcal__search_events", arguments: ["query": "nothing"], for: .calendar)
        assert(none.isEmpty && !none.partial && none.modelContent.contains("empty result"))

        // Page tokens that repeat or are not text fail closed.
        server.events = 60
        server.cursor = "again"
        await refuses(.invalid) {
            try await calendar.read("gcal__search_events", arguments: ["query": "loop"], for: .calendar)
        }
        server.cursor = 7
        await refuses(.invalid) {
            try await calendar.read("gcal__search_events", arguments: ["query": "number"], for: .calendar)
        }
        server.cursor = nil

        // Failures: first page fails the read, a later page leaves it partial.
        server.calendarStatus = [429]
        server.retryAfter = "12"
        await refuses(.rateLimited(retryAfter: 12)) {
            try await calendar.read("gcal__search_events", arguments: ["query": "busy"], for: .calendar)
        }
        server.calendarStatus = [403]
        await refuses(.forbidden) {
            try await calendar.read("gcal__search_events", arguments: ["query": "policy"], for: .calendar)
        }
        server.calendarStatus = [200, 503]
        let half = try await calendar.read(
            "gcal__search_events", arguments: ["query": "half"], for: .calendar)
        assert(half.partial && half.text.components(separatedBy: "Event: ").count == 26)
        server.retryAfter = nil

        // A refused token is renewed once for the same account, then the read succeeds.
        clock.date += 3590
        server.events = 1
        let exchanges = count(server, GoogleClient.token)
        let later = try await calendar.read(
            "gcal__search_events", arguments: ["query": "renew"], for: .calendar)
        assert(!later.isEmpty && count(server, GoogleClient.token) == exchanges + 1)
        // Every calendar request carries a bearer token and no other credential.
        for request in server.requests where request.url == ConnectorEntry.google.endpoint {
            assert(
                request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer test-access-token-")
                    == true)
            assert(!String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("test-refresh"))
        }

        // Google stops listing a read, lists it twice or marks it as writing: it is not sent.
        func tool(_ name: String, readOnly: Bool?) -> [String: Any] {
            var tool: [String: Any] = ["name": name, "inputSchema": ["type": "object"]]
            if let readOnly { tool["annotations"] = ["readOnlyHint": readOnly] }
            return tool
        }
        for listing in [
            [tool("create_event", readOnly: false)], [tool("search_events", readOnly: false)],
            [tool("search_events", readOnly: true), tool("search_events", readOnly: true)],
        ] {
            server.listing = listing
            let changed = connector()
            let before = server.calls.count
            await refuses(.notOffered) {
                try await changed.read("gcal__search_events", arguments: ["query": "x"], for: .calendar)
            }
            assert(server.calls.count == before)
        }
        server.listing = nil

        // Unbinding while a read is in flight drops the reply. Later reads send nothing.
        server.events = 3
        let closing = connector()
        server.beforeCalendar = { gate.close() }
        await refuses(.disabled) {
            try await closing.read("gcal__search_events", arguments: ["query": "late"], for: .calendar)
        }
        server.beforeCalendar = nil
        let stopped = server.requests.count
        await refuses(.disabled) {
            try await closing.read("gcal__search_events", arguments: ["query": "after"], for: .calendar)
        }
        assert(server.requests.count == stopped)
    }
}
