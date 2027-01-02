import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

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
        var failWrite: Int?
        func make(
            refresh: @escaping (String, String) async throws -> Tokens,
            revoke: @escaping (String, String) async throws -> Void = { _, _ in fatalError() },
            delay: @escaping (UInt64) async throws -> Void = { _ in fatalError() }
        ) -> Sessions {
            Sessions(
                load: { _ in self.record },
                save: {
                    if self.failWrite == self.saves + 1 { throw CocoaError(.fileWriteUnknown) }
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
        func pause() async {
            await withCheckedContinuation { suspended = $0 }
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
        func recordRevocation(_ secret: String) { attempts.append(secret) }
        func verify() {
            assert(attempts == Array(repeating: "rotate-new", count: 3))
            assert(waits == [500_000_000, 1_500_000_000])
        }
    }

    private static func checkOAuthRequests() async throws {
        let host = Registration().host
        func attempt(_ redirect: String, returning: Bool = false) -> Attempt {
            let client = returning ? "issued" : nil
            return Attempt(
                generation: nil, registration: client, savedClient: client, host: host,
                redirect: redirect, askAgain: returning, identityHint: "saved.hint")
        }
        let first = attempt("http://127.0.0.1:1455/auth/callback")
        let next = attempt("http://127.0.0.1:54321/auth/callback", returning: true)
        assert(first.state != next.state && first.nonce != next.nonce && first.verifier != next.verifier)
        func fields(_ parts: URLComponents) -> [String: String] {
            Dictionary(uniqueKeysWithValues: parts.queryItems!.map { ($0.name, $0.value!) })
        }
        for flow in [first, next] {
            let url = try flow.authorization(challenge: "fixture")
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            let values = fields(parts)
            parts.query = nil
            assert(parts.string == "https://auth.openai.com/api/accounts/authorize")
            var expected = [
                "client_id": flow.registration ?? "dynamic_agent_client",
                "ext_agent_host_id": host, "response_type": "code",
                "redirect_uri": flow.redirect, "state": flow.state, "nonce": flow.nonce,
                "resource": "https://api.openai.com/v1", "code_challenge_method": "S256",
                "code_challenge": "fixture",
                "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
            ]
            if flow.registration == nil {
                expected["agent_name_hint"] = "Blot"
            } else {
                expected["id_token_hint"] = "saved.hint"
                expected["prompt"] = "consent"
            }
            assert(values == expected)
        }
        for uri in [
            "http://localhost:1455/auth/callback", "http://127.0.0.1:0/auth/callback",
            first.redirect + "?extra=1", "http://127.0.0.1:1455/callback",
        ] {
            do {
                _ = try attempt(uri).authorization(challenge: "fixture")
                fatalError()
            } catch is Problem {}
        }
        let callback = try Callback(
            "/auth/callback?state=\(first.state)&code=A%2BB%26key%3D%25&client_id=issued",
            state: first.state, registered: nil)
        do {
            _ = try await TokenExchange.authorization(next, callback).perform { _ in fatalError() }
            fatalError()
        } catch is Problem {}
        func response(_ request: URLRequest, _ status: Int, _ body: String) -> (Data, URLResponse) {
            (
                Data(body.utf8),
                HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            )
        }
        let endpoint = "https://auth.openai.com/oauth/revoke"
        for address in [
            endpoint, "https://auth.openai.com@example.com/revoke",
            "https://auth.openai.com:443/revoke", "http://auth.openai.com/revoke",
            "https://example.com/revoke",
        ] {
            var calls = 0
            do {
                try await Tokens.revoke(client: "issued", refresh: "x+y&z=") { request in
                    calls += 1
                    assert(request.timeoutInterval == 8)
                    if calls == 1 {
                        assert(
                            request.url?.absoluteString
                                == "https://auth.openai.com/.well-known/openid-configuration")
                        assert(request.httpMethod == "GET" && request.httpBody == nil)
                        return response(request, 200, #"{"revocation_endpoint":"\#(address)"}"#)
                    }
                    assert(address == endpoint && request.url?.absoluteString == endpoint)
                    assert(request.httpMethod == "POST")
                    var parts = URLComponents()
                    parts.percentEncodedQuery = String(decoding: request.httpBody!, as: UTF8.self)
                    assert(
                        fields(parts) == [
                            "client_id": "issued", "token": "x+y&z=", "token_type_hint": "refresh_token",
                        ])
                    return response(request, 200, "")
                }
                assert(address == endpoint && calls == 2)
            } catch is Problem {
                assert(address != endpoint && calls == 1)
            }
        }
        for scenario in ["nonempty", "redirect", "discovery", "success"] {
            let storage = Storage()
            var calls = 0
            let sessions = storage.make(
                refresh: { _, _ in fatalError() },
                revoke: { client, token in
                    try await Tokens.revoke(client: client, refresh: token) { request in
                        calls += 1
                        let wrong = URLRequest(url: URL(string: "https://example.org/unexpected")!)
                        if request.httpMethod == "GET" {
                            return response(
                                scenario == "discovery" ? wrong : request, 200,
                                #"{"revocation_endpoint":"https://auth.openai.com/oauth/revoke"}"#)
                        }
                        assert(request.httpMethod == "POST" && request.url?.absoluteString == endpoint)
                        return response(
                            scenario == "redirect" ? wrong : request, 200,
                            scenario == "nonempty" ? "private response" : "")
                    }
                })
            do {
                try await sessions.disconnect(.primary)
                assert(scenario == "success")
            } catch let problem as Problem {
                assert(scenario != "success" && problem.message == Problem.unconfirmedSignOut.message)
            }
            assert(calls == (scenario == "discovery" ? 1 : 2))
            assert(storage.record.tokens == nil && storage.record.pendingRevocation == nil)
            assert(storage.record.hint == nil && storage.record.client == "issued")
        }
        print("Only the empty revocation response confirms sign-out. Ambiguous replies clear local access")
        let initial = TokenExchange.authorization(first, callback)
        let renewal = TokenExchange.refresh(client: "issued", secret: "x+y&z=")
        for exchange in [initial, renewal] {
            for status in [500, 502, 503, 504] {
                do {
                    _ = try await exchange.perform { response($0, status, #"{"detail":"temporary"}"#) }
                    fatalError("Accepted an unavailable authorization service")
                } catch is AuthorizationUnavailable {}
            }
            for value in ["61", "1", "3601", "-2", "+1", "private"] {
                do {
                    _ = try await exchange.perform { request in
                        let http = HTTPURLResponse(
                            url: request.url!, statusCode: 429, httpVersion: nil,
                            headerFields: ["Retry-After": value])!
                        return (Data(#"{"error":"rate_limited","message":"private"}"#.utf8), http)
                    }
                    fatalError("Accepted throttled authorization")
                } catch let failure as AuthorizationUnavailable {
                    assert(failure.throttled && !failure.retryMessage.contains("private"))
                    assert(failure.retryAfter == (value == "61" ? 61 : value == "1" ? 1 : nil))
                    if value == "61" { assert(failure.retryMessage == "Try again in 2 minutes.") }
                }
            }
            do {
                _ = try await exchange.perform {
                    response($0, 429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#)
                }
                fatalError("Missed explicit plan limit")
            } catch AccessFailure.limit {}
            let tokens = try await exchange.perform { request in
                assert(request.url?.absoluteString == "https://auth.openai.com/api/accounts/oauth/token")
                assert(request.httpMethod == "POST")
                assert(
                    request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
                var parts = URLComponents()
                parts.percentEncodedQuery = String(decoding: request.httpBody!, as: UTF8.self)
                var expected = ["client_id": "issued", "resource": "https://api.openai.com/v1"]
                switch exchange {
                case .authorization:
                    expected["grant_type"] = "authorization_code"
                    expected["redirect_uri"] = first.redirect
                    expected["code_verifier"] = first.verifier
                    expected["code"] = "A+B&key=%"
                case .refresh:
                    expected["grant_type"] = "refresh_token"
                    expected["refresh_token"] = "x+y&z="
                }
                assert(fields(parts) == expected)
                return response(
                    request, 200, #"{"access_token":"fixture","token_type":"Bearer","expires_in":3600}"#)
            }
            assert(tokens.saved != nil && tokens.accessToken == "fixture")
            do {
                _ = try await exchange.perform { response($0, 400, #"{"error":"invalid_grant"}"#) }
                fatalError()
            } catch is ExpiredCode {
                guard case .authorization = exchange else { fatalError() }
            } catch AccessFailure.revoked {
                guard case .refresh = exchange else { fatalError() }
            }
        }
        do {
            _ = try await renewal.perform {
                response($0, 401, #"{"error":{"code":"invalid_refresh_token"}}"#)
            }
            fatalError()
        } catch AccessFailure.revoked {}
        do {
            _ = try await renewal.perform {
                response($0, 200, #"{"access_token":"fixture","token_type":"Bearer","expires_in":0}"#)
            }
            fatalError()
        } catch is Problem {}
    }

    private static func checkAuthorizationLifetime() async throws {
        let redirect = "http://127.0.0.1:5467/auth/callback"
        let storage = Storage()
        storage.record = Registration()
        let sessions = storage.make(refresh: { _, _ in fatalError() }, revoke: { _, _ in })
        func callback(_ attempt: Attempt) throws -> Callback {
            try Callback(
                "/auth/callback?state=\(attempt.state)&code=fixture&client_id=issued",
                state: attempt.state, registered: attempt.registration)
        }
        let grant = Tokens(
            accessToken: "fixture", refreshToken: "rotate", idToken: "identity",
            expiresIn: 3600, tokenType: "Bearer", scope: scope, saved: Date())
        func finish(
            _ attempt: Attempt, pausing gate: Gate? = nil, subject: String = "original",
            saved: [Registration] = []
        ) async throws -> String {
            try await sessions.finish(
                .primary, attempt, callback(attempt),
                exchange: { _ in grant },
                verify: { jwt, client, nonce in
                    assert(jwt == "identity" && client == "issued" && nonce == attempt.nonce)
                    if let gate { await gate.pause() }
                    return (subject, "same@example.org")
                }, saved: { saved })
        }
        func rejectBeforeExchange(_ attempt: Attempt, slot: AccountSlot = .primary) async throws {
            do {
                _ = try await sessions.finish(
                    slot, attempt, callback(attempt),
                    exchange: { _ in fatalError() }, verify: { _, _, _ in fatalError() },
                    saved: { fatalError() })
                fatalError()
            } catch is Problem {}
        }
        let cancelled = try await sessions.begin(.primary, redirect: redirect)
        let retired = await sessions.abandonAuthorization(.primary, state: cancelled.state)
        let repeated = await sessions.abandonAuthorization(.primary, state: cancelled.state)
        assert(retired && !repeated && storage.saves == 0)
        try await rejectBeforeExchange(cancelled)
        let first = try await sessions.begin(.primary, redirect: redirect)
        let wrongAccount = await sessions.abandonAuthorization(AccountSlot(id: UUID()), state: first.state)
        let lateDismissal = await sessions.abandonAuthorization(.primary, state: cancelled.state)
        assert(!wrongAccount && !lateDismissal)
        try await rejectBeforeExchange(first, slot: AccountSlot(id: UUID()))
        let gate = Gate()
        let earlier = Task { try await finish(first, pausing: gate) }
        await gate.wait()
        let exchanging = await sessions.abandonAuthorization(.primary, state: first.state)
        assert(!exchanging)
        try await rejectBeforeExchange(first)
        let second = try await sessions.begin(.primary, redirect: redirect)
        await gate.release()
        do {
            _ = try await earlier.value
            fatalError()
        } catch is Problem {}
        assert(storage.saves == 0)
        let name = try await finish(second)
        assert(name == "same@example.org" && storage.record.status == .enabled(name))
        try await rejectBeforeExchange(second)
        let owner = storage.record.owner
        assert(owner != nil && storage.record.number == 1)
        let switched = try await sessions.begin(.primary, redirect: redirect)
        assert(switched.registration == "issued" && switched.identityHint == "identity")
        do {
            _ = try await finish(switched, subject: "another")
            fatalError()
        } catch is Problem {}
        let duplicate = try await sessions.begin(.primary, redirect: redirect)
        do {
            _ = try await finish(duplicate, saved: [Registration(client: "issued", partition: UUID())])
            fatalError()
        } catch is Problem {}
        assert(storage.saves == 1 && storage.record.subject == "original" && storage.record.owner == owner)
        let pending = try await sessions.begin(.primary, redirect: redirect)
        let late = Task { try await finish(pending, pausing: gate) }
        await gate.wait()
        try await sessions.disconnect(.primary)
        await gate.release()
        do {
            _ = try await late.value
            fatalError()
        } catch is Problem {}
        assert(storage.record.status == .signedOut && storage.record.hint == nil)
        let fresh = try await sessions.begin(.primary, redirect: redirect)
        assert(fresh.registration == "issued" && fresh.identityHint == nil)
        _ = try await finish(fresh)
        assert(storage.record.owner == owner && storage.record.status == .enabled(name))
        print("Sign-in rejects duplicate, superseded, cross-account and post-sign-out results")
    }

    private static func checkInterruptedConsent() async throws {
        enum Failure: CaseIterable {
            case exchange, verification, exchangeOutage, keyOutage, throttle, cancelled, invalidIdentity,
                superseded
        }
        for failure in Failure.allCases {
            let storage = Storage()
            storage.record = Registration()
            let sessions = storage.make(refresh: { _, _ in fatalError() })
            let redirect = "http://127.0.0.1:54321/auth/callback"
            let first = try await sessions.begin(.primary, redirect: redirect)
            let callback = try Callback(
                "/auth/callback?state=\(first.state)&code=once&client_id=issued",
                state: first.state, registered: nil)
            do {
                _ = try await sessions.finish(
                    .primary, first, callback,
                    exchange: { _ in
                        switch failure {
                        case .exchange: throw URLError(.networkConnectionLost)
                        case .exchangeOutage: throw AuthorizationUnavailable()
                        case .throttle: throw AuthorizationUnavailable(throttled: true, retryAfter: 61)
                        case .cancelled: throw URLError(.cancelled)
                        case .superseded:
                            _ = try await sessions.begin(.primary, redirect: redirect)
                            throw URLError(.timedOut)
                        default:
                            return Tokens(
                                accessToken: "unused", refreshToken: "unused", idToken: "unverified",
                                expiresIn: 3600, tokenType: "Bearer", scope: scope)
                        }
                    },
                    verify: { _, _, _ in
                        if failure == .verification { throw URLError(.timedOut) }
                        if failure == .keyOutage { throw AuthorizationUnavailable() }
                        throw Problem.invalid
                    }, saved: { fatalError() })
                fatalError()
            } catch let problem as Problem {
                assert(
                    problem.message.contains("in 2 minutes") == (failure == .throttle))
                assert(problem.recovery == .none)
                assert(
                    problem.message.contains("temporarily unavailable")
                        == (failure == .exchangeOutage || failure == .keyOutage))
                assert(
                    problem.message.contains("connection")
                        == (failure == .exchange || failure == .verification))
            } catch let error as URLError {
                assert(failure == .cancelled && error.code == .cancelled)
            }
            assert(storage.saves == 0 && storage.record.status == .signedOut)
            do {
                _ = try await sessions.finish(
                    .primary, first, callback,
                    exchange: { _ in fatalError("Replayed code") }, verify: { _, _, _ in fatalError() },
                    saved: { fatalError() })
                fatalError()
            } catch is Problem {}
            let retry = try await sessions.begin(.primary, redirect: redirect)
            let recoverable = [.exchange, .verification, .keyOutage, .exchangeOutage, .throttle].contains(
                failure)
            assert(retry.registration == (recoverable ? "issued" : nil))
            assert(
                retry.state != first.state && retry.nonce != first.nonce && retry.verifier != first.verifier)
            assert(retry.identityHint == nil && retry.savedClient == nil)
            let later = try await sessions.begin(.primary, redirect: redirect)
            assert(later.registration == nil && storage.saves == 0)
        }
        print(
            "Interrupted sign-in keeps only the public registration for one fresh attempt and never replays a code"
        )
    }

    private static func checkPlanWelcome() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = PlanWelcome(slot: .primary)
        let other = PlanWelcome(slot: AccountSlot(id: UUID()))
        let plan = AccountStatus.enabled("Fictional")
        assert(!first.needed(for: .signedOut, defaults: defaults))
        assert(!first.needed(for: .planOff("Fictional"), defaults: defaults))
        assert(first.needed(for: plan, defaults: defaults))
        defaults.set(true, forKey: "planAcknowledged")
        assert(!first.needed(for: plan, defaults: defaults))
        assert(other.needed(for: plan, defaults: defaults))
        other.acknowledge(defaults: defaults)
        assert(!PlanWelcome(slot: other.slot).needed(for: plan, defaults: defaults))
        assert(!defaults.dictionaryRepresentation().keys.contains { $0.contains("Fictional") })
        print("First plan welcome, identity-only access and account switching passed")
    }

    private static func checkInterruptedRotation() async throws {
        let storage = Storage()
        storage.record.owner = UUID()
        let original = storage.record
        storage.failWrite = 1
        let blocked = storage.make(refresh: { _, _ in fatalError("Refresh without a checkpoint") })
        do {
            _ = try await blocked.access(.primary)
            fatalError()
        } catch is CocoaError {}
        assert(storage.record.rotation == nil && storage.record.tokens == original.tokens)
        storage.failWrite = 2
        let rotating = storage.make(refresh: { _, _ in tokens("replacement") })
        do {
            _ = try await rotating.access(.primary)
            fatalError("Returned an unsaved token")
        } catch let problem as Problem { assert(problem.recovery == .login) }
        assert(storage.record.rotation != nil && storage.record.tokens == original.tokens)
        let lost = try JSONEncoder().encode(storage.record)
        storage.record = try JSONDecoder().decode(Registration.self, from: lost)
        storage.failWrite = nil
        let reopened = storage.make(refresh: { _, _ in fatalError("Replayed a rotating credential") })
        let status = try await reopened.status(.primary)
        assert(status == .signedOut && SavedAccount(storage.record)?.requiresSignIn == true)
        do {
            _ = try await reopened.access(.primary)
            fatalError()
        } catch let problem as Problem { assert(problem.recovery == .login) }
        let attempt = try await reopened.begin(.primary, redirect: "http://127.0.0.1:1455/auth/callback")
        assert(attempt.registration == original.client && attempt.host == original.host)
        let callback = try Callback(
            "/auth/callback?state=\(attempt.state)&code=fixture",
            state: attempt.state, registered: attempt.registration)
        _ = try await reopened.finish(
            .primary, attempt, callback,
            exchange: { _ in
                Tokens(
                    accessToken: "fresh", refreshToken: "rotate-fresh", idToken: "identity",
                    expiresIn: 3600, tokenType: "Bearer", scope: scope, saved: Date())
            },
            verify: { _, _, _ in ("profile", "Example") }, saved: { [storage.record] })
        do {
            try await reopened.disconnectInterrupted(
                SavedAccount(try JSONDecoder().decode(Registration.self, from: lost))!)
            fatalError("A stale confirmation signed out a renewed account")
        } catch is Problem {}
        let access = try await reopened.access(.primary)
        assert(access == "fresh" && storage.record.rotation == nil && storage.record.owner == original.owner)

        let signOut = Storage()
        signOut.record = try JSONDecoder().decode(Registration.self, from: lost)
        let revoking = signOut.make(
            refresh: { _, _ in fatalError() },
            revoke: { client, secret in
                assert(client == "issued" && secret == "rotate-old")
            })
        let stale = SavedAccount(signOut.record)!
        signOut.record.rotation = UUID()
        do {
            try await revoking.disconnectInterrupted(stale)
            fatalError("A stale sign-out cannot clear a later rotation")
        } catch is Problem {}
        assert(signOut.saves == 0)
        let reviewed = SavedAccount(signOut.record)!
        do {
            try await revoking.disconnectInterrupted(reviewed)
            fatalError("Revoking an old token cannot confirm the lost replacement was revoked")
        } catch let error as Problem { assert(error.message == Problem.unconfirmedSignOut.message) }
        assert(signOut.record.rotation == nil && signOut.record.tokens == nil && signOut.record.hint == nil)

        let offline = Storage()
        let disconnected = offline.make(refresh: { _, _ in throw URLError(.notConnectedToInternet) })
        do {
            _ = try await disconnected.access(.primary)
            fatalError()
        } catch let error as URLError { assert(error.code == .notConnectedToInternet) }
        assert(offline.record.rotation == nil && offline.record.status == .enabled("Example"))
        let uncertain = offline.make(refresh: { _, _ in throw URLError(.networkConnectionLost) })
        do {
            _ = try await uncertain.access(.primary)
            fatalError()
        } catch let error as Problem { assert(error.recovery == .login) }
        assert(offline.record.rotation != nil && offline.record.status == .signedOut)
        print(
            "Renewal checkpoints block stale replay after lost responses and failed writes, preserving the registration"
        )
    }

    /// Every refresh rule in OpenAI's token reference and recovery guide.
    private static func checkRefreshRules() async throws {
        func http(_ request: URLRequest, _ status: Int, _ body: String) -> (Data, URLResponse) {
            (
                Data(body.utf8),
                HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            )
        }
        let terminal = [
            "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
            "refresh_token_invalidated", "refresh_token_reused",
        ]
        for code in terminal {
            for body in [#"{"error":"\#(code)"}"#, #"{"error":{"code":"\#(code)","message":"private"}}"#] {
                let storage = Storage()
                var calls = 0
                let session = storage.make(refresh: { client, secret in
                    calls += 1
                    return try await TokenExchange.refresh(client: client, secret: secret).perform {
                        http($0, code == "invalid_grant" ? 400 : 401, body)
                    }
                })
                for _ in 0..<2 {
                    do {
                        _ = try await session.access(.primary)
                        fatalError("Renewed after " + code)
                    } catch let problem as Problem {
                        assert(problem.recovery == .login && problem.message == Problem.login.message)
                    }
                }
                // One request reaches OpenAI. The rejected secret is never sent again.
                assert(calls == 1)
                let record = storage.record
                assert(record.tokens == nil && record.rotation == nil && record.status == .signedOut)
                // Registration, host and account hint return the person to the same account.
                assert(record.client == "issued" && record.subject == "profile" && record.hint == "hint")
                let again = try await session.begin(
                    .primary, redirect: "http://127.0.0.1:49152/auth/callback")
                let query = try URLComponents(
                    url: again.authorization(challenge: "challenge"), resolvingAgainstBaseURL: false)!
                    .queryItems!
                func field(_ name: String) -> String? { query.first { $0.name == name }?.value }
                assert(field("client_id") == "issued" && field("id_token_hint") == "hint")
                assert(field("ext_agent_host_id") == record.host && field("agent_name_hint") == nil)
                assert(field("prompt") == nil)
            }
        }
        // A rejected registration is not a revoked grant. Keep the credentials.
        for status in [400, 401] {
            let storage = Storage()
            let before = storage.record
            let session = storage.make(refresh: { client, secret in
                try await TokenExchange.refresh(client: client, secret: secret).perform {
                    http($0, status, #"{"error":"invalid_client"}"#)
                }
            })
            do {
                _ = try await session.access(.primary)
                fatalError()
            } catch let problem as Problem {
                assert(
                    problem.recovery == .none
                        && problem.message == AccessFailure.configuration.problem.message)
            }
            assert(storage.record.tokens == before.tokens && storage.record.status == .enabled("Example"))
        }
        // A failure without a documented code never clears saved credentials.
        for (status, body) in [
            (400, #"{"error":"unknown_failure"}"#), (401, #"{"detail":"private"}"#), (500, ""),
        ] {
            let storage = Storage()
            let before = storage.record
            let session = storage.make(refresh: { client, secret in
                try await TokenExchange.refresh(client: client, secret: secret).perform {
                    http($0, status, body)
                }
            })
            do {
                _ = try await session.access(.primary)
                fatalError()
            } catch let problem as Problem {
                // An unexplained rejection stays uncertain. Only a documented
                // code or a temporary failure is classified.
                assert((problem.recovery == .login) == (status == 400))
            }
            assert(storage.record.tokens == before.tokens && storage.record.client == "issued")
            assert(storage.record.hint == "hint")
        }

        // `earliest_refresh_at` is read as Unix seconds, milliseconds or ISO 8601.
        let issued = Date(timeIntervalSince1970: 1_800_000_000)
        for (value, expected) in [
            ("1800003000", 1_800_003_000.0), ("1800003000.5", 1_800_003_000.5),
            ("1800003000000", 1_800_003_000), (#""1800003000""#, 1_800_003_000),
            (#""2027-01-15T08:50:00Z""#, 1_800_003_000), (#""2027-01-15T08:50:00.000Z""#, 1_800_003_000),
        ] {
            let body =
                #"{"access_token":"a","refresh_token":"r","token_type":"Bearer","expires_in":3600,"earliest_refresh_at":"#
                + value + "}"
            var tokens = try JSONDecoder().decode(Tokens.self, from: Data(body.utf8))
            tokens.saved = issued
            assert(tokens.earliestRefresh?.date == Date(timeIntervalSince1970: expected))
            assert(tokens.refreshFloor == Date(timeIntervalSince1970: expected))
            let saved = try JSONDecoder().decode(Tokens.self, from: JSONEncoder().encode(tokens))
            assert(saved == tokens)
        }
        // An unreadable or implausible value is ignored. It never blocks renewal.
        for value in [
            "null", "true", #""soon""#, "{}", "-5", "0", "1799999999", "1800000000",
            String(1_800_000_000 + 31 * 86400),
        ] {
            let body =
                #"{"access_token":"a","refresh_token":"r","token_type":"Bearer","expires_in":3600,"earliest_refresh_at":"#
                + value + "}"
            var tokens = try JSONDecoder().decode(Tokens.self, from: Data(body.utf8))
            tokens.saved = issued
            assert(tokens.refreshFloor == nil)
        }
        let exchanged = try await TokenExchange.refresh(client: "issued", secret: "secret").perform {
            http(
                $0, 200,
                #"{"access_token":"a","refresh_token":"r","token_type":"Bearer","expires_in":3600,"earliest_refresh_at":\#(Int(Date().timeIntervalSince1970) + 3000)}"#
            )
        }
        assert(exchanged.refreshFloor != nil && exchanged.refreshFloor! > Date().addingTimeInterval(2990))

        func record(expiresIn: Double, age: Double, floor: Double?) -> Storage {
            let storage = Storage()
            storage.record.tokens = Tokens(
                accessToken: "current", refreshToken: "rotate-old", idToken: nil, expiresIn: expiresIn,
                tokenType: "bearer", scope: nil, saved: Date().addingTimeInterval(-age),
                earliestRefresh: floor.map { EarliestRefresh(Date().addingTimeInterval($0)) })
            return storage
        }
        // Inside the last thirty seconds and before the floor: use the valid token, send nothing.
        var storage = record(expiresIn: 3600, age: 3590, floor: 60)
        var session = storage.make(refresh: { _, _ in fatalError("Refreshed before earliest_refresh_at") })
        var access = try await session.access(.primary)
        assert(access == "current" && storage.saves == 0)
        // Expired before the floor: wait honestly. Nothing is sent and nothing is cleared.
        storage = record(expiresIn: 3600, age: 3700, floor: 60)
        let kept = storage.record.tokens
        session = storage.make(refresh: { _, _ in fatalError("Refreshed before earliest_refresh_at") })
        for _ in 0..<2 {
            do {
                _ = try await session.access(.primary)
                fatalError()
            } catch let problem as Problem {
                assert(problem.renewalDeadline == kept?.refreshFloor)
            }
        }
        assert(
            storage.record.tokens == kept && storage.saves == 0
                && storage.record.status == .enabled("Example"))
        // The same rule holds after a relaunch restores the saved record.
        storage.record = try JSONDecoder().decode(
            Registration.self, from: JSONEncoder().encode(storage.record))
        assert(storage.record.tokens?.refreshFloor != nil)
        session = storage.make(refresh: { _, _ in
            fatalError("Refreshed before earliest_refresh_at after relaunch")
        })
        do {
            _ = try await session.access(.primary)
            fatalError()
        } catch let problem as Problem {
            assert(problem.renewalDeadline != nil)
        }
        // Once the floor has passed, or when none was returned, renewal proceeds.
        for floor in [-1.0, nil] {
            storage = record(expiresIn: 3600, age: 3590, floor: floor)
            session = storage.make(refresh: { _, _ in tokens("after-floor") })
            access = try await session.access(.primary)
            assert(access == "after-floor" && storage.record.tokens?.refreshToken == "rotate-after-floor")
        }
        // Well before expiry no request is made, with or without a floor.
        storage = record(expiresIn: 3600, age: 10, floor: nil)
        session = storage.make(refresh: { _, _ in fatalError("Refreshed a fresh token") })
        access = try await session.access(.primary)
        assert(access == "current")
        print(
            "Refresh honors earliest_refresh_at, and every terminal code asks for sign-in with the account kept"
        )
    }

    static func run() async throws {
        try await checkRefreshRules()
        try await checkInterruptedRotation()
        checkPlanWelcome()
        try await checkInterruptedConsent()
        try await checkAuthorizationLifetime()
        try await checkOAuthRequests()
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
        try await trial.retainRegistrationForRetry(
            slot: .primary, host: host, client: "issued", generation: nil)
        let retry = try await trial.beginRegistration(pendingClient.record)
        let after = try await trial.beginRegistration(pendingClient.record)
        assert(retry == "issued" && after == nil && pendingClient.saves == 0)
        try await trial.retainRegistrationForRetry(
            slot: .primary, host: host, client: "issued", generation: nil)
        let other = try await trial.beginRegistration(Registration(host: host, partition: UUID()))
        assert(other == nil)
        try await trial.disconnect(.primary)
        do {
            try await trial.retainRegistrationForRetry(
                slot: .primary, host: host, client: "old", generation: nil)
            fatalError()
        } catch is Problem {}
        print("Rejected code retains the issued client once in memory for the same registration only")
        let storage = Storage()
        let gate = Gate()
        let sessions = storage.make(refresh: gate.refresh)
        let workers = (0..<20).map { _ in Task { try await sessions.access(.primary) } }
        await gate.wait()
        let during = try await sessions.status(.primary)
        assert(during == .enabled("Example"))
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
        assert(count == 1 && storage.saves == 2 && storage.record.scope == scope)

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

        let limited = Storage()
        let originalTokens = limited.record.tokens
        let throttled = limited.make(refresh: { client, secret in
            try await TokenExchange.refresh(client: client, secret: secret).perform { request in
                (Data(), InferenceChecks.response(request, 429))
            }
        })
        do {
            _ = try await throttled.access(.primary)
            fatalError("Unexpected renewal")
        } catch let problem as Problem {
            assert(problem.recovery == .interrupted && problem.message.contains("session renewals"))
            assert(problem.renewalFailed)
        }
        assert(
            limited.record.rotation == nil && limited.record.tokens == originalTokens && limited.saves == 2)
        print("OAuth throttling preserves the session without reporting a ChatGPT plan limit")
        try await checkRenewalDelay()
        let outage = Storage()
        let before = outage.record.tokens
        let waiting = outage.make(refresh: { _, _ in throw AuthorizationUnavailable() })
        do {
            _ = try await waiting.access(.primary)
            fatalError("Unexpected session renewal")
        } catch let problem as Problem {
            assert(problem.recovery == .interrupted && problem.message.contains("later"))
            assert(problem.renewalFailed)
        }
        assert(
            outage.saves == 2 && outage.record.tokens == before && outage.record.status == .enabled("Example")
        )
        let recovered = outage.make(refresh: { _, _ in tokens("renewed") })
        let resumedToken = try await recovered.access(.primary)
        assert(resumedToken == "renewed" && outage.saves == 4)
        print("Authorization outage preserves the registered session until successful renewal")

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

extension SessionChecks {
    @MainActor static func checkLocalAccountRestore() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = Storage()
        let owner = UUID()
        storage.record.owner = owner
        let revocations = Gate()
        let sessions = storage.make(
            refresh: { _, _ in fatalError("Local restore renewed a token") },
            revoke: { _, secret in await revocations.recordRevocation(secret) })
        func store(_ directory: String) -> Store {
            Store(localFolder: folder.appendingPathComponent(directory), account: Account(sessions: sessions))
        }
        let enabled = store("enabled")
        await enabled.restoreLocalAccount()
        assert(enabled.accountStatus == .enabled("Example") && enabled.state.owner == owner)
        assert(!enabled.loading && enabled.models.isEmpty && storage.saves == 0)
        var catalogs = 0
        await enabled.loadAccount { _ in
            catalogs += 1
            return [Model(slug: "example", displayName: "Example", visibility: "list")]
        }
        try await Responses.waitFor { !enabled.loading && !enabled.models.isEmpty }
        assert(catalogs == 1)

        let wrongOwner = store("mismatched")
        let unexpected = UUID()
        wrongOwner.state.owner = unexpected
        await wrongOwner.restoreLocalAccount()
        assert(wrongOwner.accountStatus == .signedOut && wrongOwner.identityMismatch)
        assert(wrongOwner.state.owner == unexpected)

        let damaged = folder.appendingPathComponent("damaged")
        try FileManager.default.createDirectory(at: damaged, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: damaged.appendingPathComponent("workspace.json"))
        let locked = store("damaged")
        await locked.restoreLocalAccount()
        assert(!locked.historyAvailable && locked.accountStatus == .signedOut && locked.state.owner == nil)

        storage.record.needsConsent = true
        let planOff = store("plan-off")
        await planOff.restoreLocalAccount()
        assert(planOff.accountStatus == .planOff("Example") && !planOff.canRequest)
        storage.record.needsConsent = nil
        storage.record.rotation = UUID()
        let interrupted = store("interrupted")
        await interrupted.restoreLocalAccount()
        assert(interrupted.accountStatus == .signedOut)
        storage.record.rotation = nil
        storage.record.pendingRevocation = "fictional-revoke"
        let pending = store("pending")
        await pending.restoreLocalAccount()
        assert(pending.accountStatus == .signedOut && storage.record.pendingRevocation != nil)
        let before = await revocations.attempts
        assert(before.isEmpty && storage.saves == 0)
        await pending.loadAccount { _ in fatalError("Catalog started for pending revocation") }
        let after = await revocations.attempts
        assert(after == ["fictional-revoke"] && storage.record.pendingRevocation == nil)
        assert(pending.accountStatus == .signedOut)

        storage.record = Registration()
        let signedOut = store("signed-out")
        await signedOut.restoreLocalAccount()
        assert(signedOut.accountStatus == .signedOut && signedOut.state.owner == nil)
        print(
            "Local account restore honors workspace ownership and leaves catalog and revocation to foreground"
        )
    }

    private struct SessionGrant: PlanGrant {
        let sessions: Sessions
        func access() async throws -> String { try await sessions.access(.primary) }
    }

    // Join the real callback, token decoder, session coordinator and inference
    // client at their network boundaries. No browser or real credentials.
    @MainActor static func checkPlanJourney() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let issuer = try TestIssuer(folder: folder)
        try await issuer.check()
        let storage = Storage()
        storage.record = Registration()
        CallbackListener.checkFraming()
        let sessions = storage.make(refresh: { _, _ in fatalError("Unexpected renewal") })
        let service = Inference(account: SessionGrant(sessions: sessions))

        let refusal = try CallbackListener()
        let denied = try await sessions.begin(.primary, redirect: refusal.redirect)
        guard case .failure(let problem) = try await refusal.receive(denied, query: "error=access_denied"),
            problem.recovery == .declined, storage.saves == 0
        else { throw Problem.invalid }

        let clearedDenial = await sessions.abandonAuthorization(.primary, state: denied.state)
        assert(clearedDenial)
        var exchanges = 0
        var keyReads = 0
        func authorize(plan: Bool) async throws {
            let listener = try CallbackListener()
            let flow = try await sessions.begin(.primary, redirect: listener.redirect)
            let url = try flow.authorization(challenge: "fixture")
            let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            func field(_ name: String) -> String? { fields.first { $0.name == name }?.value }
            assert(field("client_id") == (plan ? "issued" : "dynamic_agent_client"))
            assert(field("prompt") == (plan ? "consent" : nil))
            assert(field("id_token_hint") == (plan ? storage.record.hint : nil))
            let signed = try issuer.sign(flow.nonce)
            let query = "code=fixture" + (plan ? "" : "&client_id=issued")
            let callback = try await listener.receive(flow, query: query).get()
            _ = try await sessions.finish(
                .primary, flow, callback,
                exchange: { exchange in
                    try await exchange.perform { request in
                        exchanges += 1
                        assert(request.url?.host == "auth.openai.com")
                        let payload = try JSONSerialization.data(withJSONObject: [
                            "scope": plan ? scope : "openid profile", "expires_in": 3600,
                            "token_type": "Bearer", "id_token": signed,
                            "access_token": plan ? "plan" : "profile",
                            "refresh_token": plan ? "renew" : "profile-only",
                        ])
                        return (payload, InferenceChecks.response(request, 200))
                    }
                },
                verify: { token, client, nonce in
                    assert(token == signed && nonce == flow.nonce && client == "issued")
                    let identity = try await Identity.verify(
                        token, client: client, nonce: nonce,
                        read: { request in
                            keyReads += 1
                            if plan && keyReads == 2 { throw URLError(.networkConnectionLost) }
                            return try await issuer.read(request)
                        })
                    return (identity.sub, identity.email)
                }, saved: { [] })
        }

        do {
            try await authorize(plan: false)
            fatalError("Identity granted plan access")
        } catch let problem as Problem { assert(problem.recovery == .consent) }
        assert(storage.record.status == .planOff("Example") && storage.record.tokens == nil)
        let owner = storage.record.owner
        do {
            _ = try await service.catalog { _ in fatalError("Sent an identity token") }
            fatalError()
        } catch let problem as Problem { assert(problem.recovery == .login) }
        try await authorize(plan: true)
        assert(exchanges == 2 && keyReads == 3)
        assert(owner != nil && storage.record.owner == owner && storage.record.revocationOnly == nil)
        storage.record = try JSONDecoder().decode(
            Registration.self, from: JSONEncoder().encode(storage.record))
        let reopened = storage.make(
            refresh: { _, _ in fatalError() },
            revoke: { client, token in
                assert(client == "issued" && token == "renew")
            })
        let restored = Inference(account: SessionGrant(sessions: reopened))
        let models = try await restored.catalog { request in
            assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer plan")
            let data = Data(
                #"{"models":[{"slug":"fixture","display_name":"Test","visibility":"list"}]}"#.utf8)
            return (data, InferenceChecks.response(request, 200))
        }
        var channel = Channel(name: "Draft", draft: "What time is it?")
        let worker = channel.submit()!
        let input = channel.context(for: worker)
        var rounds = 0
        var answer = ""
        var reads = 0
        try await restored.stream(
            model: models[0].slug, input: input, preference: "",
            open: { request in
                assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer plan")
                let body = String(decoding: request.httpBody!, as: UTF8.self)
                assert(body.contains("What time is it?") && !body.contains("profile-only"))
                rounds += 1
                if rounds == 1 {
                    return InferenceChecks.feed(
                        request,
                        [
                            #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"clock"}]}}"#
                        ])
                }
                assert(body.contains("function_call_output") && reads == 1)
                return InferenceChecks.feed(
                    request,
                    [
                        #"data: {"type":"response.output_text.delta","delta":"It is "}"#,
                        #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"It is noon."}]}]}}"#,
                    ])
            },
            performTool: { call, _ in
                reads += 1
                return try call.calculate()
            }, deliver: { answer += $0 })
        assert(rounds == 2 && reads == 1 && answer == "It is noon.")
        try await reopened.disconnect(.primary)
        assert(storage.record.status == .signedOut && storage.record.owner == owner)
        do {
            _ = try await restored.catalog { _ in fatalError("Used a signed-out session") }
            fatalError()
        } catch let problem as Problem { assert(problem.recovery == .login) }
        print("Offline identity, consent, restored plan, catalog, tool stream and sign-out journey passed")
    }
}

extension SessionChecks {
    @MainActor static func verifyObservation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let run = UUID()
        let folder = root.appendingPathComponent("blot-check-" + run.uuidString)
        let arguments = ["Blot", "--verify-session", run.uuidString]
        SessionMilestone.callback.record(arguments: arguments, root: root)
        assert(!FileManager.default.fileExists(atPath: folder.path))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for invalid in [
            ["Blot"], ["--verify-session"], ["--verify-session", "../secret"],
            ["--verify-session", UUID().uuidString],
        ] {
            SessionMilestone.callback.record(arguments: invalid, root: root)
        }
        let empty = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        assert(empty.isEmpty)
        let archive = Archive(file: root.appendingPathComponent("workspace.json"))
        var worker = Worker(
            title: "Private", instructions: ["Question", "Correction"],
            repo: "example/project", responseStarted: Date(), phase: .finished, answer: "Private answer")
        worker.evidence = [
            Evidence(id: "private", title: "Confidential", url: URL(string: "https://example.org")!)
        ]
        var state = Workspace()
        state.channels[0].turns = [Turn(prompt: "Private", workers: [worker])]
        var steering: SteeringCheck?
        func verify(_ attempt: Worker) {
            SessionMilestone.verifyAnswer(
                started: attempt, in: state.selected, state: state, archive: archive, steering: steering,
                arguments: arguments, root: root)
        }
        verify(worker)
        try archive.save(state)
        var old = worker
        old.generation = UUID()
        verify(old)
        state.channels[0].turns[0].workers[0].answer = "Changed"
        verify(worker)
        state.channels[0].turns[0].workers[0] = worker
        state.owner = UUID()
        verify(worker)
        state.owner = nil
        let missing = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        assert(missing.isEmpty)
        verify(worker)
        let verified = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        assert(Set(verified) == ["answer-restored", "revision-restored", "evidence-restored"])
        let overlap = folder.appendingPathComponent("pair-responding")
        let pair = folder.appendingPathComponent("pair-restored")
        func observe(_ attempt: Worker) {
            SessionMilestone.verifyOverlap(
                started: attempt, in: state.selected, state: state, arguments: arguments, root: root)
        }
        var second = Worker(title: "Independent", instructions: ["Compare"], phase: .running)
        state.channels[0].turns[0].workers[0].phase = .running
        state.channels[0].turns[0].workers.append(second)
        observe(worker)
        assert(!FileManager.default.fileExists(atPath: overlap.path))
        second.responseStarted = Date()
        state.channels[0].turns[0].workers[1] = second
        observe(old)
        assert(!FileManager.default.fileExists(atPath: overlap.path))
        observe(worker)
        assert(FileManager.default.fileExists(atPath: overlap.path))
        state.channels[0].turns[0].workers[0] = worker
        try archive.save(state)
        verify(worker)
        assert(!FileManager.default.fileExists(atPath: pair.path))
        second.phase = .finished
        second.answer = "Independent answer"
        state.channels[0].turns[0].workers[1] = second
        verify(worker)
        assert(!FileManager.default.fileExists(atPath: pair.path))
        try archive.save(state)
        verify(second)
        assert(FileManager.default.fileExists(atPath: pair.path))
        let markerURL = folder.appendingPathComponent("steering-restored")
        var active = state.channels[0]
        active.turns[0].workers[0].phase = .running
        active.turns[0].workers[1].phase = .running
        active.draft = "Private channel draft"
        active.setReply("Just the second period", for: worker.id)
        var revised = active
        let change = revised.revise(worker.id)!
        assert(SteeringCheck(before: state.channels[0], after: revised, changed: change, owner: nil) == nil)
        var swapped = revised
        swapped.turns[0].workers[1].generation = UUID()
        assert(SteeringCheck(before: active, after: swapped, changed: change, owner: nil) == nil)
        steering = SteeringCheck(before: active, after: revised, changed: change, owner: nil)
        assert(steering != nil)
        verify(second)
        assert(!FileManager.default.fileExists(atPath: markerURL.path))
        revised.turns[0].workers[0].recordResponseStart(Date())
        revised.turns[0].workers[0].answer = "Revised"
        revised.turns[0].workers[0].phase = .finished
        state.channels[0] = revised
        try archive.save(state)
        verify(change)
        assert(!FileManager.default.fileExists(atPath: markerURL.path))
        revised.turns[0].workers[1] = second
        let completed = revised.turns[0]
        assert(steering?.matches(completed, in: state.selected, owner: UUID()) == false)
        assert(steering?.matches(completed, in: UUID(), owner: nil) == false)
        for index in 0...1 {
            state.channels[0] = revised
            state.channels[0].turns[0].workers[index].generation = UUID()
            try archive.save(state)
            verify(state.channels[0].turns[0].workers[index])
            assert(!FileManager.default.fileExists(atPath: markerURL.path))
        }
        state.channels[0] = revised
        verify(second)
        assert(!FileManager.default.fileExists(atPath: markerURL.path))
        try archive.save(state)
        verify(second)
        assert(FileManager.default.fileExists(atPath: markerURL.path))
        let restored = try archive.load(allowNew: false)
        assert(restored.channels[0].draft == active.draft)
        assert(
            restored.channels[0].turns[0].workers[0].revisions?.last?.responseStarted
                == worker.responseStarted)
        let investigation = folder.appendingPathComponent("investigation-restored")
        let source = state.selected
        let other = Channel(name: "Other", draft: "Unsent")
        state.channels.append(other)
        let draft = other.draftToSave(owner: state.owner)!
        let id = String(repeating: "d", count: 40)
        worker.coverage = "Today"
        worker.evidence = [
            Evidence(
                id: id, title: "Selected",
                url: URL(string: "https://github.com/example/project/commit/" + id)!)
        ]
        state.channels[0].turns = [Turn(prompt: "Investigate", workers: [worker])]
        func finish(_ text: String, started: Worker) throws -> Bool {
            state.channels[0].turns[0].workers[0].answer = text
            try archive.save(state)
            SessionMilestone.verifyAnswer(
                started: started, in: source, state: state, archive: archive,
                otherDrafts: [draft], arguments: arguments, root: root)
            return FileManager.default.fileExists(atPath: investigation.path)
        }
        let answer = "See commit dddddddd"
        var observed = try finish(answer, started: worker)
        assert(!observed)
        state.selected = other.id
        for text in ["No references", "PR #7", answer + " and PR #8"] {
            observed = try finish(text, started: worker)
            assert(!observed)
        }
        var changed = worker
        changed.evidence[0].title = "Not selected"
        observed = try finish(answer, started: changed)
        assert(!observed)
        state.channels[1].draft = "Different"
        observed = try finish(answer, started: worker)
        assert(!observed)
        state.channels[1] = other
        observed = try finish(answer, started: worker)
        assert(observed)
        let store = Store(localFolder: root.appendingPathComponent("drafts"))
        let marker = folder.appendingPathComponent("cancelled-draft")
        let emptyCheck = store.cancellationCheck(arguments: arguments, root: root)
        store.channel.draft = "Private draft"
        let check = store.cancellationCheck(arguments: arguments, root: root)
        check()
        assert(!FileManager.default.fileExists(atPath: marker.path))
        assert(store.save())
        emptyCheck()
        store.channel.draft = "Changed draft"
        check()
        assert(store.save())
        store.channel.draft = "Private draft"
        check()
        assert(store.save())
        store.state.owner = UUID()
        check()
        assert(!FileManager.default.fileExists(atPath: marker.path))
        store.state.owner = nil
        check()
        let flag = try Data(contentsOf: marker)
        assert(flag.isEmpty)
        for event in SessionMilestone.allCases {
            event.record(arguments: arguments, root: root)
            event.record(arguments: arguments, root: root)
            let data = try Data(contentsOf: folder.appendingPathComponent(event.rawValue))
            assert(data.isEmpty)
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        assert(Set(names) == Set(SessionMilestone.allCases.map(\.rawValue)))
        print("Private simulator observation uses empty, launch-specific markers only")
    }
}

extension SessionChecks {
    private static func checkRenewalDelay() async throws {
        let now = Date(timeIntervalSince1970: 0)
        assert(AuthorizationUnavailable.retryDelay("Thu, 01 Jan 1970 00:01:01 GMT", now: now) == 61)
        for invalid in [
            "Fri, 01 Jan 1970 00:01:01 GMT", "Thu, 01 Jan 1970 01:00:01 GMT",
            "Wed, 31 Dec 1969 23:59:59 GMT", "Thu, 01 Jan 1970 00:00:00 GMT",
        ] {
            assert(AuthorizationUnavailable.retryDelay(invalid, now: now) == nil)
        }
        for status in [429, 503] {
            let storage = Storage()
            let before = storage.record
            let coordinator = storage.make(refresh: { client, token in
                try await TokenExchange.refresh(client: client, secret: token).perform { request in
                    (
                        Data(),
                        HTTPURLResponse(
                            url: request.url!, statusCode: status, httpVersion: nil,
                            headerFields: ["Retry-After": "61"])!
                    )
                }
            })
            func held(_ session: Sessions) async throws {
                do {
                    _ = try await session.access(.primary)
                    fatalError("Renewed during a requested delay")
                } catch let problem as Problem {
                    assert(
                        problem.renewalDeadline != nil && problem.renewalDeadline == storage.record.renewAfter
                            && problem.message.contains("Try again after"))
                }
            }
            try await held(coordinator)
            try await held(coordinator)
            assert(storage.record.renewAfter! > Date() && storage.record.rotation == nil)
            assert(storage.record.tokens == before.tokens && storage.record.status == .enabled("Example"))
            storage.record = try JSONDecoder().decode(
                Registration.self, from: JSONEncoder().encode(storage.record))
            let restored = storage.make(
                refresh: { _, _ in fatalError("Early request after relaunch") },
                revoke: { client, secret in assert(client == "issued" && secret == "rotate-old") })
            try await held(restored)
            assert(storage.saves == 2)
            if status == 429 {
                try await restored.disconnect(.primary)
                assert(storage.record.renewAfter == nil && storage.record.status == .signedOut)
            } else {
                storage.record.renewAfter = Date().addingTimeInterval(-1)
                let resumed = storage.make(refresh: { _, _ in tokens("after-wait") })
                let result = try await resumed.access(.primary)
                assert(result == "after-wait" && storage.record.renewAfter == nil && storage.saves == 4)
            }
        }
        print("Renewal delays survive relaunch, suppress duplicate reads and allow sign-out or later renewal")
    }
}
