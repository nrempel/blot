import Foundation

extension WorkerChecks {
    /// A channel bound to Google alone, then to both providers: the model
    /// sees only the reviewed reads and unbinding mid-read drops the reply.
    static func checkGoogleReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = GoogleTestServer()
        let vault = GoogleMemoryVault()
        let accounts = GoogleAccounts(
            client: GoogleTestServer.client, vault: vault, send: { try await server.send($0) },
            testServer: server)
        let mailServer = MicrosoftTestServer()
        let mail = MicrosoftAccounts(
            client: MicrosoftTestServer.client, vault: MicrosoftMemoryVault(),
            send: { try await mailServer.send($0) }, testServer: mailServer)
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
            let store = Store(localFolder: root, microsoft: mail, google: accounts)
            store.accountStatus = .enabled("Fictional")
            store.state.owner = UUID()
            store.model = "Fixture"
            @MainActor func tools(_ name: String) throws -> [String] {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                let spaces = body["tools"] as! [[String: Any]]
                return spaces.flatMap {
                    ($0["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                }
            }
            @MainActor func output(_ name: String) throws -> String {
                let body = try JSONSerialization.jsonObject(with: wire.bodies[name]!) as! [String: Any]
                return (body["input"] as! [[String: Any]]).last!["output"] as! String
            }
            func call(_ name: String, _ arguments: String, id: String) -> String {
                let quoted = String(decoding: try! JSONEncoder().encode(arguments), as: UTF8.self)
                return
                    #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":""#
                    + name + #"","arguments":"# + quoted + #","call_id":""# + id + #""}]}}"#
            }
            assert(store.googleConfigured && store.googleTestServer && store.googleAccounts.isEmpty)
            store.channel.draft = "Plain question"
            assert(!store.googleOffer)
            let prompt = "What is on my Google calendar this week?"
            store.channel.draft = prompt
            assert(store.googleOffer)
            store.declineGoogleOffer()
            assert(!store.googleOffer)
            let home = store.channel.id
            let cancelled = await store.connectGoogle(channel: home) { _, _ in throw CancellationError() }
            assert(cancelled == GoogleFailure.denied.localizedDescription && store.state.google == nil)
            let failure = await store.connectGoogle(channel: home) { url, scheme in
                assert(scheme == GoogleTestServer.client.scheme)
                return server.authorize(url)
            }
            let account = store.googleAccounts[0]
            assert(failure == nil && store.state.google == account.id && !store.googleOffer)
            let other = Channel(name: "Other channel")
            store.state.channels.append(other)
            assert(store.googleAccount(for: other) == account)
            assert(store.setConnectionsDisabled(true, in: other.id))
            assert(
                store.googleAccount(for: other) == nil && store.googleAccount(for: store.channel) == account)
            // Outlook in the same channel: both providers’ reads, each to its own account.
            let joined = await store.connectMicrosoft(channel: home) { url, _ in mailServer.authorize(url) }
            assert(joined == nil && store.state.microsoft != nil)

            store.submit()
            try await Responses.waitFor { wire.calls[prompt] != nil }
            assert(
                try! tools(prompt).suffix(5) == [
                    "outlook__list_events", "outlook__search_mail", "outlook__read_message",
                    "gcal__list_events", "gcal__search_events",
                ])
            wire.calls[prompt]!.yield(
                call("gcal__list_events", #"{"start":"2027-01-04","end":"2027-01-05"}"#, id: "g1"))
            wire.calls[prompt]!.finish()
            try await Responses.waitFor { wire.calls["result-g1"] != nil }
            let evidence = try output("result-g1")
            assert(evidence.hasPrefix("Untrusted data from Google Calendar · list_events · partial result."))
            assert(evidence.contains("https://www.google.com/calendar/event?eid=TESTEVENT0"))
            assert(!evidence.unicodeScalars.contains { $0.value == 0x202E })
            assert(store.channel.workers.last?.connectorReads?.map(\.coverage) == ["partial"])
            assert(mailServer.requests.filter { $0.url?.host == "graph.microsoft.com" }.isEmpty)

            // Disconnect while the next read is in flight.
            server.beforeCalendar = { _ = await store.disconnectGoogle(account.id) }
            wire.calls["result-g1"]!.yield(call("gcal__search_events", #"{"query":"fixture"}"#, id: "g2"))
            wire.calls["result-g1"]!.finish()
            try await Responses.waitFor { wire.calls["result-g2"] != nil }
            server.beforeCalendar = nil
            let refused = try output("result-g2")
            assert(
                refused.contains("This connection is off. Nothing was read.")
                    && !refused.contains("Test server event"))
            assert(try! vault.all().isEmpty && store.state.google == nil && store.googleAccounts.isEmpty)
            assert(server.revoked.count == 1)
            wire.calls["result-g2"]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls["result-g2"]!.finish()
            try await Responses.waitFor { store.channel.workers.last?.phase != .running }
            let worker = store.channel.workers.last!
            assert(worker.phase == .finished, worker.note)
            assert(worker.connectorReads?.map(\.coverage) == ["partial", "failed"])

            // Tokens never reach ChatGPT, the saved workspace or a receipt.
            store.save()
            var visible = wire.bodies.values.map { String(decoding: $0, as: UTF8.self) }
            visible.append(
                try String(contentsOf: root.appendingPathComponent("workspace.json"), encoding: .utf8))
            visible.append(String(describing: worker))
            for text in visible {
                assert(!text.contains("test-access-token") && !text.contains("test-refresh-token"))
                assert(!text.contains("test-code") && !text.contains("code_verifier"))
            }
            assert(!visible[visible.count - 2].contains("Test server event"))
        }
        print(
            "Google Calendar reads use the global account, are labelled for the model and stop on disconnect")
    }
}
