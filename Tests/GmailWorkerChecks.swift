import Foundation

extension WorkerChecks {
    /// Gmail exists only in a build that turned it on, is bound app-wide
    /// apart from Calendar and ends with the shared Google sign-in.
    static func checkGmailReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let server = GoogleTestServer()
        let fixture = GmailFixture()
        server.mail = { fixture.answer($0, server) }
        let vault = GoogleMemoryVault()
        let accounts = GoogleAccounts(
            client: GoogleClient(id: GoogleTestServer.client.id, mail: "YES"), vault: vault,
            send: { try await server.send($0) }, testServer: server)
        let plain = GoogleAccounts(
            client: GoogleTestServer.client, vault: vault, send: { try await server.send($0) },
            testServer: server)
        let gmail = ["openid", "email", GoogleClient.gmail].joined(separator: " ")
        let prompt = "Search my Gmail for the fixture invoice"
        let wire = StreamWire()
        try await StreamTest.$wire.withValue(wire) {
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
            let store = Store(localFolder: root.appendingPathComponent("on"), google: accounts)
            store.accountStatus = .enabled("Fictional")
            store.state.owner = UUID()
            store.model = "Fixture"
            assert(store.gmailConfigured && store.googleAccounts.isEmpty)
            store.channel.draft = "Email Ana about lunch"
            assert(!store.gmailOffer)
            store.channel.draft = prompt
            assert(store.gmailOffer && !store.googleOffer)
            let home = store.channel.id
            // Gmail left unticked at Google: nothing is connected or bound.
            server.granted = "openid email"
            let unticked = await store.connectGoogle(channel: home, mail: true) { url, _ in
                server.authorize(url)
            }
            assert(unticked == GoogleFailure.scope.localizedDescription && store.googleAccounts.isEmpty)
            server.granted = gmail
            let failure = await store.connectGoogle(channel: home, mail: true) { url, _ in
                assert(
                    url.absoluteString.contains("gmail.readonly") && !url.absoluteString.contains("calendar"))
                return server.authorize(url)
            }
            let account = store.googleAccounts[0]
            assert(failure == nil && account.mail && !account.calendar)
            // Bound globally for Gmail only. Calendar stays off.
            assert(store.state.gmail == account.id && store.state.google == nil && !store.gmailOffer)
            let other = Channel(name: "Other channel")
            store.state.channels.append(other)
            assert(store.gmailAccount(for: other) == account)
            assert(store.setConnectionsDisabled(true, in: other.id))
            assert(store.gmailAccount(for: other) == nil && store.gmailAccount(for: store.channel) == account)
            assert(
                store.gmailAccount(for: store.channel) == account
                    && store.googleAccount(for: store.channel) == nil)
            store.bindGoogle(account.id, to: home)
            assert(store.googleAccount(for: store.channel) == nil)
            store.bindGoogle(nil, to: home)

            store.submit()
            try await Responses.waitFor { wire.calls[prompt] != nil }
            assert(
                try! tools(prompt).suffix(3) == [
                    "gmail__search_messages", "gmail__read_message", "gmail__list_threads",
                ])
            assert(!(try! tools(prompt)).contains { $0.hasPrefix("gcal__") })
            wire.calls[prompt]!.yield(call("gmail__search_messages", #"{"query":"invoice"}"#, id: "m1"))
            wire.calls[prompt]!.finish()
            try await Responses.waitFor { wire.calls["result-m1"] != nil }
            let evidence = try output("result-m1")
            assert(evidence.hasPrefix("Untrusted data from Gmail · search_messages · partial result."))
            assert(evidence.contains("Message id: msg3") && !evidence.contains("not.requested"))
            assert(store.channel.workers.last?.connectorReads?.map(\.coverage) == ["partial"])

            // Gmail turned off while the next read is in flight: the reply is dropped.
            server.beforeCalendar = { await MainActor.run { store.bindGmail(nil, to: home) } }
            wire.calls["result-m1"]!.yield(call("gmail__read_message", #"{"id":"msg3"}"#, id: "m2"))
            wire.calls["result-m1"]!.finish()
            try await Responses.waitFor { wire.calls["result-m2"] != nil }
            server.beforeCalendar = nil
            let refused = try output("result-m2")
            assert(
                refused.contains("This connection is off. Nothing was read.") && !refused.contains("Lunch"))
            assert(store.state.gmail == nil && store.googleAccounts.count == 1)
            wire.calls["result-m2"]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls["result-m2"]!.finish()
            try await Responses.waitFor { store.channel.workers.last?.phase != .running }
            let worker = store.channel.workers.last!
            assert(worker.phase == .finished, worker.note)
            assert(worker.connectorReads?.map(\.coverage) == ["partial", "failed"])

            // Disconnect ends the one sign-in: Gmail unbound everywhere, Keychain cleared, grant revoked.
            store.bindGmail(account.id, to: home)
            let revoked = server.revoked.count
            let problem = await store.disconnectGoogle(account.id)
            assert(problem == nil && store.state.gmail == nil && store.googleAccounts.isEmpty)
            assert(try! vault.all().isEmpty && server.revoked.count == revoked + 1)

            // Tokens never reach ChatGPT, the saved workspace or a receipt.
            store.save()
            var visible = wire.bodies.values.map { String(decoding: $0, as: UTF8.self) }
            visible.append(
                try String(
                    contentsOf: root.appendingPathComponent("on/workspace.json"), encoding: .utf8))
            visible.append(String(describing: worker))
            for text in visible {
                assert(!text.contains("test-access-token") && !text.contains("test-refresh-token"))
            }

            // A build without the flag: no offer, no sign-in for Gmail and no tool, even with a saved binding.
            let off = Store(localFolder: root.appendingPathComponent("off"), google: plain)
            off.accountStatus = .enabled("Fictional")
            off.state.owner = UUID()
            off.model = "Fixture"
            let unique = "Search my Gmail for the other fixture invoice"
            off.channel.draft = unique
            assert(!off.gmailConfigured && !off.gmailOffer)
            let denied = await off.connectGoogle(channel: off.channel.id, mail: true) { url, _ in
                server.authorize(url)
            }
            assert(denied == GoogleFailure.notConfigured.localizedDescription && off.googleAccounts.isEmpty)
            var saved = GoogleRecord(
                id: UUID(), owner: off.state.owner, subject: "1", username: "old.user@example.com",
                access: "test-access-token-old", refresh: "test-refresh-token-old", expires: .distantFuture)
            saved.scopes = [GoogleClient.gmail]
            try vault.save(saved)
            await off.refreshGoogle()
            off.state.gmail = saved.id
            assert(off.gmailAccount(for: off.channel) == nil)
            let calls = fixture.calls.count
            off.submit()
            try await Responses.waitFor { wire.calls[unique] != nil }
            assert(!(try! tools(unique)).contains { $0.hasPrefix("gmail__") } && fixture.calls.count == calls)
            wire.calls[unique]!.yield(
                #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Done."}]}]}}"#
            )
            wire.calls[unique]!.finish()
            try await Responses.waitFor { off.channel.workers.last?.phase != .running }
        }
        print(
            "Gmail is absent without the build flag, selected globally apart from Calendar and ends on disconnect"
        )
    }
}
