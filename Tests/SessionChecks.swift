import Foundation

enum SessionChecks {
    static let scope = "resource.invoke chatgpt.tokens.use.direct"
    static func tokens(_ name: String, scope: String? = nil) -> Tokens {
        Tokens(
            accessToken: name, refreshToken: "rotate-" + name, idToken: nil,
            expiresIn: name == "old" ? 5 : 3600, tokenType: "bearer", scope: scope, saved: Date())
    }

    // Storage closures run synchronously on Sessions. Inspect only after tasks have joined.
    private final class Storage {
        var record = Registration(
            client: "issued", subject: "profile", label: "Example", tokens: tokens("old"), scope: scope,
            hint: "hint")
        var saves = 0
        func make(
            refresh: @escaping (String, String) async throws -> Tokens,
            revoke: @escaping (String, String) async throws -> Void = { _, _ in fatalError() },
            delay: @escaping (UInt64) async throws -> Void = { _ in fatalError() }
        ) -> Sessions {
            Sessions(
                load: { _ in self.record },
                save: {
                    self.record = $0
                    self.saves += 1
                },
                refresh: refresh, revoke: revoke, delay: delay)
        }
    }

    private actor Gate {
        var requests = 0
        var suspended: CheckedContinuation<Void, Never>?
        var attempts = [String]()
        var waits = [UInt64]()
        func refresh(_ client: String, _ secret: String) async -> Tokens {
            assert(client == "issued" && secret == "rotate-old")
            requests += 1
            await withCheckedContinuation { suspended = $0 }
            return tokens("new")
        }
        func wait() async {
            while suspended == nil { await Task.yield() }
        }
        func release() {
            suspended!.resume()
            suspended = nil
        }
        func revoke(_ client: String, _ secret: String) throws {
            assert(client == "issued")
            attempts.append(secret)
            if attempts.count == 1 { throw URLError(.networkConnectionLost) }
            try Sessions.checkStatus(attempts.count == 2 ? 503 : 200)
        }
        func pause(_ duration: UInt64) { waits.append(duration) }
        func verify() {
            assert(attempts == Array(repeating: "rotate-new", count: 3))
            assert(waits == [500_000_000, 1_500_000_000])
        }
    }

    static func run() async throws {
        let encoded = Data(
            #"{"access_token":"old","refresh_token":"rotate-old","id_token":"sample","expires_in":5,"token_type":"bearer","scope":"openid","saved":0}"#
                .utf8)
        let legacy = try JSONDecoder().decode(Tokens.self, from: encoded)
        assert(legacy.idToken == "sample" && legacy.refreshToken == "rotate-old")
        let serialized = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! NSDictionary
        let original = try JSONSerialization.jsonObject(with: encoded) as! NSDictionary
        assert(serialized == original)
        let pendingClient = Storage()
        pendingClient.record = Registration()
        let trial = pendingClient.make(refresh: { _, _ in fatalError() })
        let host = pendingClient.record.host
        try await trial.codeRejected(slot: .primary, host: host, client: "issued", generation: nil)
        let retry = try await trial.beginRegistration(pendingClient.record)
        let after = try await trial.beginRegistration(pendingClient.record)
        assert(retry == "issued" && after == nil && pendingClient.saves == 0)
        try await trial.codeRejected(slot: .primary, host: host, client: "issued", generation: nil)
        let other = try await trial.beginRegistration(Registration(host: host, partition: UUID()))
        assert(other == nil)
        try await trial.disconnect(.primary)
        do {
            try await trial.codeRejected(slot: .primary, host: host, client: "old", generation: nil)
            fatalError()
        } catch is Problem {}
        print("Rejected code retains the issued client once in memory for the same registration only")
        let storage = Storage()
        let gate = Gate()
        let sessions = storage.make(refresh: gate.refresh)
        let workers = (0..<20).map { _ in Task { try await sessions.access(.primary) } }
        await gate.wait()
        workers[0].cancel()
        await gate.release()
        do {
            _ = try await workers[0].value
            fatalError()
        } catch is CancellationError {}
        for worker in workers.dropFirst() {
            let result = try await worker.value
            assert(result == "new")
        }
        let count = await gate.requests
        assert(count == 1 && storage.saves == 1 && storage.record.scope == scope)

        let race = Storage()
        let second = Gate()
        let active = race.make(
            refresh: second.refresh, revoke: { try await second.revoke($0, $1) },
            delay: { await second.pause($0) })
        let pending = Task { try await active.access(.primary) }
        await second.wait()
        let disconnect = Task { try await active.disconnect(.primary) }
        while await active.generations[.primary] == nil { await Task.yield() }
        do {
            _ = try await active.access(.primary)
            fatalError()
        } catch is Problem {}
        assert(race.record.status == .signedOut && race.record.pendingRevocation == "rotate-old")
        assert(race.record.tokens == nil && race.record.hint == nil)
        await second.release()
        do {
            _ = try await pending.value
            fatalError()
        } catch is Problem {}
        try await disconnect.value
        await second.verify()
        assert(race.record.pendingRevocation == nil)
        assert(race.record.client == "issued" && race.record.tokens == nil && race.record.hint == nil)
        do {
            _ = try await active.access(.primary)
            fatalError()
        } catch is Problem {}

        for failure in [AccessFailure.revoked, .unavailable, .limit] {
            let test = Storage()
            let coordinator = test.make(refresh: { _, _ in throw failure })
            do {
                _ = try await coordinator.access(.primary)
                fatalError()
            } catch let error as Problem { assert(error.message == failure.problem.message) }
            assert((test.record.tokens == nil) == (failure == .revoked))
            assert(test.record.client == "issued")
        }

        let identityOnly = Storage()
        identityOnly.record.tokens = nil
        identityOnly.record.scope = ""
        let signIn = identityOnly.make(refresh: { _, _ in fatalError() })
        let response = Tokens(
            accessToken: "identity-only", refreshToken: nil, idToken: "hint",
            expiresIn: 300, tokenType: "bearer", scope: "openid", saved: Date())
        do {
            try await signIn.install(response, into: identityOnly.record)
            fatalError("Identity alone unlocked plan usage")
        } catch let error as Problem { assert(error.recovery == .consent) }
        assert(identityOnly.record.status == .planOff("Example") && identityOnly.record.tokens == nil)
        assert(Problem.denied.recovery == .declined)
        try await signIn.disconnect(.primary)
        assert(identityOnly.record.status == .signedOut)

        let restricted = Storage()
        let denied = restricted.make(
            refresh: { _, _ in tokens("new", scope: "openid") },
            revoke: { client, secret in
                assert(client == "issued" && secret == "rotate-new")
            })
        do {
            _ = try await denied.access(.primary)
            fatalError()
        } catch let error as Problem { assert(error.message == Problem.planOff.message) }
        assert(restricted.record.needsConsent == true && restricted.record.tokens == nil)

        let stored = try JSONDecoder().decode(
            Registration.self, from: JSONEncoder().encode(restricted.record))
        assert(stored.status == .planOff("Example") && stored.hint == "hint")
        assert(stored.status.planLabel == nil && stored.revocationOnly == "rotate-new")
        do {
            _ = try await denied.access(.primary)
            fatalError("Identity-only grant used for inference")
        } catch is Problem {}
        try await denied.disconnect(.primary)
        assert(restricted.record.status == .signedOut && restricted.record.revocationOnly == nil)
        assert(restricted.record.hint == nil && restricted.record.client == "issued")
        let upgrade = Storage()
        upgrade.record = stored
        let reauthorized = upgrade.make(refresh: { _, _ in fatalError() })
        try await reauthorized.install(tokens("approved", scope: scope), into: stored)
        assert(upgrade.record.status == .enabled("Example") && upgrade.record.revocationOnly == nil)
        let approved = try await reauthorized.access(.primary)
        assert(approved == "approved")
        print("Identity-only sign-in, denied access, protected revocation and explicit plan grant passed")

        let offline = Storage()
        let unconfirmed = offline.make(
            refresh: { _, _ in fatalError() }, revoke: { _, _ in try Sessions.checkStatus(400) })
        do {
            try await unconfirmed.disconnect(.primary)
            fatalError()
        } catch is Problem {}
        assert(
            offline.record.tokens == nil && offline.record.hint == nil
                && offline.record.pendingRevocation == nil)
        let saved = Storage()
        saved.record.partition = UUID()
        saved.record.owner = UUID()
        saved.record.number = 2
        let profile = SavedAccount(saved.record)!
        let otherAccount = saved.make(
            refresh: { _, _ in fatalError() },
            revoke: { client, secret in assert(client == "issued" && secret == "rotate-old") })
        do {
            try await otherAccount.disconnectSaved(profile, excluding: profile.id)
            fatalError("Inactive account flow touched current account")
        } catch is Problem {}
        saved.record.owner = UUID()
        do {
            try await otherAccount.disconnectSaved(profile, excluding: .primary)
            fatalError("Stale account with same email and number signed out")
        } catch is Problem {}
        assert(saved.saves == 0)
        let reviewed = SavedAccount(saved.record)!
        try await otherAccount.disconnectSaved(reviewed, excluding: .primary)
        assert(
            saved.record.status == .signedOut && saved.record.number == 2 && saved.record.client == "issued")
        do {
            try await otherAccount.disconnectSaved(reviewed, excluding: .primary)
            fatalError("Reused account confirmation")
        } catch is Problem {}
        print("Saved-account sign-out rejects the active slot, replaced profile and duplicate confirmation")

        let interrupted = Storage()
        interrupted.record.clearSession()
        interrupted.record.pendingRevocation = "pending"
        let bytes = try JSONEncoder().encode(interrupted.record)
        interrupted.record = try JSONDecoder().decode(Registration.self, from: bytes)
        let resumed = interrupted.make(
            refresh: { _, _ in fatalError("pending refresh used") },
            revoke: { client, secret in
                assert(secret == "pending" && client == "issued")
                assert(
                    interrupted.record.pendingRevocation == secret && interrupted.record.status == .signedOut)
            })
        do {
            _ = try await resumed.access(.primary)
            fatalError("Recovered a pending session as active")
        } catch is Problem {}
        do {
            _ = try await resumed.beginRegistration(interrupted.record)
            fatalError("Began sign-in over pending revocation")
        } catch is Problem {}
        let status = try await resumed.status(.primary)
        assert(status == .signedOut && interrupted.record.pendingRevocation == nil && interrupted.saves == 1)
        let again = try await resumed.status(.primary)
        assert(again == .signedOut && interrupted.saves == 1)
        print("Interrupted sign-out resumes revocation once without restoring access")
        print("Concurrent credential rotation, cancellation, scope loss, retry and sign-out race passed")
    }
}
