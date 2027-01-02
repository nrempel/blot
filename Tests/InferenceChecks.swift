import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

actor GrantFixture: PlanGrant {
    private var index = 0
    func access() async throws -> String {
        index += 1
        return "fictional-\(index)"
    }
}

struct InferenceChecks {
    typealias Feed = (AsyncStream<String>, URLResponse, () -> Void)
    static func response(_ request: URLRequest, _ status: Int) -> URLResponse {
        HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
    }
    static func feed(_ request: URLRequest, _ lines: [String], status: Int = 200) -> Feed {
        let events = AsyncStream<String> { continuation in
            for line in lines { continuation.yield(line) }
            continuation.finish()
        }
        return (events, response(request, status), {})
    }

    @MainActor private final class Permission {
        var paused = false
    }

    @MainActor static func run() async throws {
        checkAutoModel()
        try checkProviderTools()
        try await checkEffortRejection()
        let service = Inference(account: GrantFixture(), effort: .low)
        let provider: any ChatProvider = service
        assert(provider.route.providerID == "openai" && provider.route.accountType == .chatGPTPlan)
        assert(provider.route.payerLabel == "your ChatGPT plan")
        assert(provider.route == HostedProvider.chatgptPlan.route)
        assert(provider.route.capabilities.contains(.functionTools))
        assert(provider.route.capabilities.contains(.mcp))
        assert(!provider.route.capabilities.contains(.hostedRun))
        assert(!provider.route.capabilities.contains(.hostedMCP))
        let subscription = try JSONEncoder().encode(ProviderAccountType.blotSubscription)
        assert(String(decoding: subscription, as: UTF8.self) == #""blotSubscription""#)
        let models = try await service.catalog { request in
            assert(request.url?.absoluteString == "https://api.openai.com/v1/models")
            assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer fictional-1")
            let data = Data(
                #"{"models":[{"slug":"private","display_name":"Hidden","visibility":"hide"},{"slug":"chosen","display_name":"My choice","visibility":"list"}]}"#
                    .utf8)
            return (data, response(request, 200))
        }
        assert(models.map(\.slug) == ["chosen"])
        let catalogService = Inference(account: GrantFixture())
        func catalog(_ body: String) async throws -> [Model] {
            try await catalogService.catalog { request in
                let http = HTTPURLResponse(
                    url: request.url!, statusCode: 200, httpVersion: nil,
                    headerFields: ["x-request-id": "req_catalog"])!
                return (Data(body.utf8), http)
            }
        }
        let visible = #"{"visibility":"list","slug":"first","display_name":"First model"}"#
        let second = #"{"visibility":"list","slug":"second","display_name":"Second model"}"#
        let hidden = #"{"visibility":"hide","display_name":null}"#
        let choices = try await catalog(#"{"models":[{},\#(hidden),\#(second),\#(visible),\#(second)]}"#)
        assert(choices.map(\.slug) == ["second", "first"] && choices[0].displayName == "Second model")
        for body in [
            "", "private", #"{"models":[]}"#, #"{"models":[\#(hidden)]}"#,
            #"{"models":[{"visibility":"list"},\#(second)]}"#,
            #"{"models":[\#(visible),{"visibility":"list","slug":"first","display_name":"private"}]}"#,
            visible.replacingOccurrences(of: "first", with: " "),
            visible.replacingOccurrences(of: "First model", with: " "),
        ] {
            do {
                _ = try await catalog(body.hasPrefix(#"{"visibility"#) ? #"{"models":[\#(body)]}"# : body)
                fatalError("Accepted an unusable catalog")
            } catch let problem as Problem {
                assert(problem.recovery == .catalog && problem.diagnostic?.status == 200)
                assert(problem.diagnostic?.requestID == "req_catalog" && !problem.message.contains("private"))
            }
        }
        print("Catalog skips hidden metadata, preserves order and rejects ambiguous visible choices")
        let call =
            #"data: {"type":"response.completed","response":{"output":[{"type":"reasoning","id":"r1","summary":[],"encrypted_content":"opaque-fixture"},{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"c1"}]}}"#
        func identified(_ line: String, _ id: String) -> String {
            line.replacingOccurrences(of: #""response":{"#, with: #""response":{"id":"\#(id)","#)
        }
        let created = #"data: {"type":"response.created","response":{"id":"first"}}"#
        let following = #"data: {"type":"response.in_progress","response":{"id":"second"}}"#
        let delta = #"data: {"type":"response.output_text.delta","delta":"It’s "}"#
        let done =
            #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"It’s noon."}]}]}}"#
        var readings = [Date]()
        var requests = 0
        var closed = 0
        var answer = ""
        try await service.stream(
            model: models[0].slug, input: [["role": "user", "content": "Time?"]], preference: "",
            open: { request -> Feed in
                requests += 1
                assert(request.httpMethod == "POST")
                assert(request.url?.absoluteString == "https://api.openai.com/v1/responses")
                assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer fictional-\(requests+1)")
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                assert(body["model"] as? String == "chosen")
                assert((body["reasoning"] as? [String: String])?["effort"] == "low")
                assert(body["stream"] as? Bool == true && body["store"] as? Bool == false)
                assert(body["background"] == nil && body["previous_response_id"] == nil)
                let tools = body["tools"] as! [[String: Any]]
                let input = body["input"] as! [[String: Any]]
                if requests == 1 {
                    assert(body["parallel_tool_calls"] as? Bool == false)
                    assert(tools.first?["type"] as? String == "namespace" && input.count == 1)
                } else {
                    assert(tools.isEmpty && input.count == 4 && body["parallel_tool_calls"] == nil)
                    assert(input[1]["type"] as? String == "reasoning")
                    assert(input[1]["encrypted_content"] as? String == "opaque-fixture")
                    assert(input[2]["call_id"] as? String == "c1")
                    assert(input.last?["type"] as? String == "function_call_output")
                    assert(input.last?["call_id"] as? String == "c1")
                    assert(readings.count == 1)
                    assert(DeviceCall.clock(readings[0], in: .current) == input.last!["output"] as? String)
                }
                let feed = feed(
                    request,
                    requests == 1
                        ? [created, identified(call, "first")]
                        : [
                            following, delta, #"data: {"type":"response.output_text.delta","delta":"noon."}"#,
                            identified(done, "second"),
                        ])
                return (feed.0, feed.1, { closed += 1 })
            },
            performTool: { call, date in
                readings.append(date)
                return try call.calculate()
            },
            deliver: { answer += $0 })
        assert(requests == 2 && closed == 2 && answer == "It’s noon.")
        print("Single function budget and stateless opaque reasoning replay passed")
        try await checkStreamRecovery(call: call, delta: delta, done: done)
        for lines in [
            [created, following, identified(call, "first")],
            [created, identified(call, "second")], [created, call],
            [created, delta, identified(done, "second")],
            [
                call.replacingOccurrences(
                    of: #""type":"reasoning""#, with: #""type":"reasoning","status":"incomplete""#)
            ],
            [
                call.replacingOccurrences(
                    of: #""output":["#,
                    with: #""incomplete_details":{"reason":"max_output_tokens"},"output":["#)
            ],
        ] {
            answer = ""
            do {
                try await service.stream(
                    model: "chosen", input: [], preference: "",
                    open: { feed($0, lines) },
                    performTool: { _, _ in fatalError("Executed a mismatched tool") },
                    deliver: { answer += $0 })
                fatalError("Accepted a mismatched completion")
            } catch let problem as Problem {
                assert(problem.recovery == .interrupted)
                assert(answer == (lines.contains(delta) ? "It’s " : ""))
            }
        }
        print("Response identity stays bound through completion and resets after an authorized tool")
        let incompletePart = #"data: {"type":"response.output_text.done","text":"It’s noon."}"#
        let refusal =
            #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"refusal","refusal":"Unable to help."}]}]}}"#
        for (lines, expected) in [
            ([delta, incompletePart, done], "It’s noon."), ([refusal], "Unable to help."),
        ] {
            answer = ""
            try await service.stream(
                model: "chosen", input: [], preference: "",
                open: { feed($0, lines) }, deliver: { answer += $0 })
            assert(answer == expected)
        }
        let joined = try StreamCompletion(
            line: done.replacingOccurrences(of: "It’s noon.", with: "👩‍🔬"), received: "👩")
        assert("👩" + joined.tail == "👩‍🔬")
        var singleAttempt = service
        singleAttempt.retryPolicy.maxRetries = 0
        for last in [
            incompletePart, call, done.replacingOccurrences(of: "It’s", with: "Different"),
            done.replacingOccurrences(of: #""status":"completed""#, with: #""status":"incomplete""#),
            #"data: {"type":"response.completed"}"#, #"data: {"type":"response.output_text.delta"}"#,
            #"data: {"type":"response.completed","response":{"output":[]}}"#,
        ] {
            answer = ""
            do {
                try await singleAttempt.stream(
                    model: "chosen", input: [], preference: "",
                    open: { feed($0, [delta, last]) },
                    performTool: { _, _ in fatalError("Tool accepted after an inconsistent response") },
                    deliver: { answer += $0 })
                fatalError("Accepted an inconsistent response")
            } catch let error as Problem {
                assert(error.recovery == .interrupted && answer == "It’s ")
            }
        }
        print("Terminal output, partial preservation, refusal, Unicode tails and tool admission passed")
        var attempted = 0
        do {
            try await service.stream(
                model: "chosen", input: [], preference: "",
                open: { request -> Feed in
                    attempted += 1
                    return feed(request, [call])
                }, performTool: { _, _ in throw Problem("Storage unavailable") },
                deliver: { _ in fatalError("Unexpected delivery") })
            fatalError("Started a follow-up after a failed checkpoint")
        } catch is Problem { assert(attempted == 1) }
        let policy = Permission()
        let guarded = Inference(
            account: CheckedGrant(account: GrantFixture()) {
                if policy.paused { throw Problem.limit }
            })
        var rounds = 0
        do {
            try await guarded.stream(
                model: "chosen", input: [], preference: "",
                open: { request -> Feed in
                    rounds += 1
                    await MainActor.run { policy.paused = true }
                    return feed(request, [call])
                },
                deliver: { _ in fatalError("Unexpected text") })
            fatalError("Continued a tool exchange after a plan pause")
        } catch let problem as Problem {
            assert(problem.recovery == .pause(.limit) && rounds == 1)
        }
        for (status, lines, expected) in [
            (200, [delta], Problem.StreamInterruption.ended.problem),
            (
                200,
                [
                    created, delta,
                    #"data: {"type":"response.failed","response":{"id":"other","error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#,
                ], Problem.limit
            ),
            (
                400, [#"{"error":{"code":"subscription_sharing_unsupported_capability"}}"#],
                AccessFailure.unsupported.problem
            ),
            (403, [#"{"detail":"Unavailable"}"#], AccessFailure.restricted.problem),
            (401, [], AccessFailure.identity.problem),
            (401, [#"{"detail":"private"}"#], AccessFailure.identity.problem),
            (503, [], AccessFailure.unavailable.problem),
        ] {
            answer = ""
            do {
                try await singleAttempt.stream(
                    model: "chosen", input: [], preference: "", open: { feed($0, lines, status: status) },
                    deliver: { answer += $0 })
                fatalError("Accepted a nonterminal stream or an HTTP failure")
            } catch let problem as Problem {
                assert(problem.message == expected.message && problem.recovery == expected.recovery)
                assert(answer == (status == 200 ? "It’s " : ""))
            }
        }
        for (status, body, shape, expected) in [
            (
                401, #"{"error":{"code":"subscription_sharing_invalid_user","message":"private"}}"#,
                RequestDiagnostic.Shape.structured, AccessFailure.identity
            ),
            (
                403, #"{"error":{"code":"subscription_sharing_route_not_supported","param":"private"}}"#,
                .structured, .route
            ),
            (403, #"{"detail":"private"}"#, .detail, .restricted),
            (403, #"{"error":{"code":"subscription_sharing_user_not_eligible"}}"#, .structured, .ineligible),
            (403, #"{"error":{"code":"chatpass_v2_scope_not_authorized"}}"#, .structured, .permission),
        ] {
            do {
                _ = try await service.catalog { request in
                    let response = HTTPURLResponse(
                        url: request.url!, statusCode: status, httpVersion: nil,
                        headerFields: ["x-request-id": "req_1234"])!
                    return (Data(body.utf8), response)
                }
                fatalError()
            } catch let problem as Problem {
                assert(problem.message == expected.problem.message)
                assert(problem.recovery == expected.problem.recovery)
                if expected == .ineligible {
                    assert(problem.recovery == .pause(.ineligible))
                    assert(problem.diagnostic?.code == "subscription_sharing_user_not_eligible")
                }
                let diagnostic = problem.diagnostic!
                assert(
                    diagnostic.status == status && diagnostic.requestID == "req_1234"
                        && diagnostic.shape == shape)
                assert(!diagnostic.summary.contains("private"))
            }
        }
        let malformed = RequestDiagnostic(
            status: 400, shape: .unknown, code: "private", parameter: "private", requestID: "req_bad value")
        assert(malformed.summary == "HTTP 400 · unknown")
        let rejected =
            #"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_unsupported_capability","param":"tools","message":"private"}}}"#
        do {
            try await service.stream(
                model: "chosen", input: [], preference: "", open: { feed($0, [rejected]) },
                deliver: { _ in fatalError() })
            fatalError()
        } catch let problem as Problem {
            assert(problem.diagnostic?.parameter == "tools" && problem.diagnostic?.status == 200)
            assert(problem.diagnostic?.summary.contains("private") == false)
        }
        print("Admission error distinctions, request IDs, stream details and diagnostic redaction passed")
        print(
            "Model discovery, authenticated request shape, streamed clock exchange and interrupted delivery passed with offline fixtures"
        )
    }

    private static func checkProviderTools() throws {
        let clock = ProviderFunctionCall(id: "clock", name: "utc_now", arguments: "{}")
        let call = try DeviceCall(function: clock, round: 0)
        assert(call.isClock && call.id == clock.id)
        let noCall = try DeviceCall(output: [], round: 0)
        assert(noCall == nil)
        for bad in [
            ProviderFunctionCall(id: "", name: "utc_now", arguments: "{}"),
            ProviderFunctionCall(id: "clock", name: "utc_now", arguments: "[]"),
        ] {
            do {
                _ = try DeviceCall(function: bad, round: 0)
                assertionFailure("Malformed calls must be refused")
            } catch is Problem {}
        }
    }
}

extension InferenceChecks {
    static let reasoningDenial =
        #"{"error":{"code":"subscription_sharing_unsupported_capability","param":"reasoning.effort"}}"#

    @MainActor static func checkEffortRejection() async throws {
        let service = Inference(account: GrantFixture(), effort: .low)
        let tool =
            #"data: {"type":"response.completed","response":{"output":[{"type":"function_call","namespace":"blot","name":"utc_now","arguments":"{}","call_id":"clock"}]}}"#
        for (responses, requests, readings) in [
            ([(400, reasoningDenial), (400, reasoningDenial)], 2, 0),
            ([(400, #"{"error":{"param":"tools"}}"#)], 1, 0),
            (
                [(400, #"{"error":{"param":"tools","message":"Tools are unavailable with 'reasoning'."}}"#)],
                1, 0
            ),
            ([(400, #"{"error":{"message":"This model requires reasoning to use tools."}}"#)], 1, 0),
            ([(400, #"{"error":{"message":"Tools are unavailable with 'reasoning'."}}"#)], 1, 0),
            ([(400, #"{"error":{"message":"Unexpected conflict with reasoning.effort."}}"#)], 1, 0),
            ([(400, #"{"error":{"message":"Unsupported parameter: reasoning_config."}}"#)], 1, 0),
            (
                [
                    (400, #"{"error":{"message":"Parameter 'reasoning.effort' is not supported."}}"#),
                    (400, reasoningDenial),
                ], 2, 0
            ),
            (
                [
                    (400, #"{"error":{"message":"The 'reasoning.effort' parameter is not supported."}}"#),
                    (400, reasoningDenial),
                ], 2, 0
            ),
            ([(200, tool), (400, reasoningDenial)], 2, 1),
        ] {
            var opened = 0
            var performed = 0
            do {
                try await service.stream(
                    model: "Fixture", input: [], preference: "",
                    open: { request in
                        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                        let response = responses[opened]
                        opened += 1
                        assert((body["reasoning"] != nil) == (opened == 1 || readings == 1))
                        return feed(request, [response.1], status: response.0)
                    },
                    performTool: { _, _ in
                        performed += 1
                        return nil
                    }, deliver: { _ in fatalError("Unexpected text") })
                fatalError("Accepted a rejected request")
            } catch let problem as Problem {
                assert(problem.diagnostic?.status == 400 && opened == requests && performed == readings)
            }
        }
        var requests = 0
        _ = try await service.lookup(model: "Fixture", question: "Check") { request in
            requests += 1
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            assert((body["reasoning"] != nil) == (requests == 1))
            return requests == 1
                ? feed(
                    request, [#"{"error":{"message":"Unsupported parameter: 'reasoning'."}}"#], status: 400)
                : feed(request, [webEvent])
        }
        assert(requests == 2)
        print(
            "Reasoning rejection by parameter or message retries once, not for other errors or after a tool")
    }

    static func checkAutoModel() {
        let first = Model(slug: "gpt-x", displayName: "GPT-x", visibility: "list")
        let fast = Model(slug: "gpt-x-mini", displayName: "GPT-x mini", visibility: "list")
        let catalog = [first, fast]
        for (characters, complex, model, effort) in [
            (0, false, fast, ReasoningEffort.low),
            (1_999, false, fast, .low),
            (2_000, false, first, .medium),
            (7_999, false, first, .medium),
            (8_000, false, first, .high),
            (35, true, first, .high),
        ] {
            let choice = AutoModelPolicy.choose(
                from: catalog, selected: nil, characters: characters, isComplex: complex)
            assert(
                choice?.model.slug == model.slug && choice?.effort == effort
                    && choice?.fellBackToDefault == false)
        }
        let quickFallback = AutoModelPolicy.choose(
            from: [first], selected: nil, characters: 30, isComplex: false)
        let complexFallback = AutoModelPolicy.choose(
            from: [fast], selected: nil, characters: 30, isComplex: true)
        assert(quickFallback?.model.slug == first.slug && quickFallback?.fellBackToDefault == true)
        assert(complexFallback?.model.slug == fast.slug && complexFallback?.fellBackToDefault == true)
        let manual = AutoModelPolicy.choose(
            from: catalog, selected: fast.slug, characters: 30, isComplex: true)
        assert(manual?.model.slug == fast.slug && manual?.effort == nil && manual?.fellBackToDefault == false)
        assert(AutoModelPolicy.choose(from: [], selected: nil, characters: 0, isComplex: false) == nil)
        assert(
            AutoModelPolicy.choose(from: catalog, selected: "missing", characters: 0, isComplex: false) == nil
        )
        assert(ModelReceipt.text(model: nil, effort: nil, fallback: nil, answered: false) == nil)
        assert(
            ModelReceipt.text(model: "GPT-x", effort: .low, fallback: nil, answered: true)
                == "Answered with GPT-x · low effort")
        assert(
            ModelReceipt.text(
                model: quickFallback?.model.displayName, effort: quickFallback?.effort,
                fallback: quickFallback?.fellBackToDefault, answered: true)
                == "Answered with GPT-x · low effort (Auto used the discovered default)")
        print("Auto policy thresholds, tier fallback, manual choice and receipt text passed")
    }

    @MainActor private static func checkStreamRecovery(call: String, delta: String, done: String) async throws
    {
        let lost = Problem.StreamInterruption.lost.problem
        let bounded = StreamRetryPolicy(maxRetries: 4, baseDelay: 1, maxDelay: 3, jitter: { 0.75 })
        var attempts = StreamRetryPolicy.State()
        assert(
            (0...4).map { _ in attempts.delay(for: lost, policy: bounded) } == [0.75, 1.5, 2.25, 2.25, nil])
        var sideEffect = StreamRetryPolicy.State()
        sideEffect.record(.sideEffect)
        assert(sideEffect.delay(for: lost, policy: bounded) == nil)
        for refusal in [Problem.limit, .login, .planOff, .interrupted] {
            var attempt = StreamRetryPolicy.State()
            assert(attempt.delay(for: refusal, policy: bounded) == nil)
        }

        var service = Inference(
            account: GrantFixture(), stallTimeout: 0.05,
            retryPolicy: .init(sleep: { _ in try Task.checkCancellation() }))
        var count = 0
        var closed = 0
        do {
            try await service.stream(
                model: "Fixture", input: [], preference: "",
                open: { request in
                    count += 1
                    let (stream, pipe) = AsyncStream<String>.makeStream()
                    return (
                        stream, response(request, 200),
                        {
                            closed += 1
                            pipe.finish()
                        }
                    )
                }, deliver: { _ in fatalError("Unexpected text from stalled stream") })
            fatalError("A stalled stream completed")
        } catch let problem as Problem {
            assert(problem.streamInterruption == .stalled && count == 3 && closed == 3)
        }

        service.stallTimeout = 30
        var opens = 0
        var tools = 0
        var answer = ""
        try await service.stream(
            model: "Fixture", input: [["role": "user", "content": "What time is it?"]], preference: "",
            open: { request in
                opens += 1
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                let input = body["input"] as! [[String: Any]]
                let lines: [String]
                switch opens {
                case 1:
                    assert(input.count == 1)
                    lines = [call]
                case 2:
                    assert(input.last?["type"] as? String == "function_call_output")
                    lines = [delta]
                case 3:
                    assert(input.filter { $0["type"] as? String == "function_call_output" }.count == 1)
                    assert(
                        input.contains {
                            $0["role"] as? String == "assistant" && $0["content"] as? String == "It’s "
                        })
                    assert(body["store"] as? Bool == false && body["previous_response_id"] == nil)
                    lines = [done.replacingOccurrences(of: "It’s noon.", with: "noon.")]
                default: fatalError("Unexpected request")
                }
                return (
                    AsyncThrowingStream<String, Error> { pipe in
                        for line in lines { pipe.yield(line) }
                        pipe.finish(throwing: opens == 2 ? URLError(.networkConnectionLost) : nil)
                    }, response(request, 200), {}
                )
            },
            performTool: { _, _ in
                tools += 1
                return nil
            }, deliver: { answer += $0 })
        assert(opens == 3 && tools == 1 && answer == "It’s noon.")

        for (status, recovery, deny) in [
            (401, Problem.Recovery.pause(.access), false), (429, .pause(.unavailable), false),
            (200, .interrupted, true),
        ] {
            var opened = 0
            do {
                try await service.stream(
                    model: "Fixture", input: [], preference: "",
                    open: { request in
                        opened += 1
                        return (
                            AsyncThrowingStream<String, Error> { pipe in
                                pipe.finish(throwing: URLError(.networkConnectionLost))
                            },
                            HTTPURLResponse(
                                url: request.url!, statusCode: status, httpVersion: nil,
                                headerFields: deny ? ["x-should-retry": "false"] : nil)!,
                            {}
                        )
                    }, deliver: { _ in fatalError("Unexpected text from failed stream") })
                fatalError("A failed request completed")
            } catch let problem as Problem {
                assert(opened == 1 && problem.recovery == recovery && problem.retryDenied == deny)
            }
        }
        print(
            "Stream stalls close, retries are bounded, continuation carries partial text without rerunning tools, and denials do not retry"
        )
        try await checkPlanAdmission(service)
    }

    @MainActor private static func checkPlanAdmission(_ service: Inference) async throws {
        let codes: [(Int, String, AccessFailure)] = [
            (403, "subscription_sharing_user_not_eligible", .ineligible),
            (429, "subscription_sharing_usage_limit_exceeded", .limit),
            (503, "subscription_sharing_usage_unavailable", .unavailable),
            (400, "subscription_sharing_unsupported_capability", .unsupported),
            (403, "subscription_sharing_route_not_supported", .route),
            (401, "subscription_sharing_invalid_user", .identity),
            (403, "chatpass_v2_scope_not_authorized", .permission),
            (403, "chatpass_v2_invalid_authorization_context", .permission),
            (503, "subscription_sharing_user_unavailable", .unavailable),
        ]
        let limit = codes[1].1
        let structured = codes.map { status, code, failure in
            (
                status, #"{"error":{"code":"\#(code)"}}"#, RequestDiagnostic.Shape.structured, failure,
                code as String?
            )
        }
        let admission: [(Int, String, RequestDiagnostic.Shape, AccessFailure, String?)] = [
            (401, #"{"detail":"private diagnostic"}"#, .detail, .identity, nil),
            (403, #"{"detail":"private diagnostic"}"#, .detail, .restricted, nil),
            (503, #"{"detail":"private diagnostic"}"#, .detail, .unavailable, nil),
            (
                200, #"data: {"type":"response.failed","response":{"error":{"code":"\#(limit)"}}}"#, .stream,
                .limit, limit
            ),
            (200, #"data: {"type":"error","code":"token_expired"}"#, .stream, .revoked, "token_expired"),
        ]
        for (status, body, shape, failure, code) in structured + admission {
            var opened = 0
            do {
                try await service.stream(
                    model: "Fixture", input: [], preference: "",
                    open: { request in
                        opened += 1
                        return feed(request, [body], status: status)
                    }, started: { fatalError("Admitted a denied request") },
                    deliver: { _ in fatalError("Emitted an answer for a denied request") })
                fatalError("Completed a denied request")
            } catch let problem as Problem {
                assert(opened == 1 && problem.streamInterruption == nil)
                assert(
                    problem.recovery == failure.problem.recovery && problem.message == failure.problem.message
                )
                assert(problem.diagnostic?.status == status && problem.diagnostic?.shape == shape)
                assert(problem.diagnostic?.code == code && !problem.message.contains("private diagnostic"))
            }
        }
        print(
            "Documented ChatGPT plan errors and pre-stream admission denials stay distinct and do not retry")
    }

    @MainActor static func checkBrokenResponses() async throws {
        let service = Inference(account: GrantFixture(), retryPolicy: .init(maxRetries: 0))
        let delta = #"data: {"type":"response.output_text.delta","delta":"Part"}"#
        let more = #"data: {"type":"response.output_text.delta","delta":" two"}"#
        let failure =
            #"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#
        for retryAfter in [nil, "120"] as [String?] {
            let before = Date()
            do {
                try await service.stream(
                    model: "Fixture", input: [], preference: "",
                    open: { request in
                        let (lines, _, close) = feed(
                            request, [#"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#])
                        let response = HTTPURLResponse(
                            url: request.url!, statusCode: 429, httpVersion: nil,
                            headerFields: retryAfter.map { ["Retry-After": $0] })!
                        return (lines, response, close)
                    }, deliver: { _ in fatalError("Limit response returned text") })
                fatalError("Limit response did not pause requests")
            } catch let problem as Problem {
                assert(problem.recovery == .pause(.limit))
                assert(problem.diagnostic?.code == "subscription_sharing_usage_limit_exceeded")
                if retryAfter == nil {
                    assert(problem.planRetryAfter == nil)
                } else {
                    assert(
                        (before.addingTimeInterval(120)...Date().addingTimeInterval(120))
                            .contains(problem.planRetryAfter!))
                }
            }
        }
        for (status, events, recovery, expected, deny) in [
            (401, ["{\"detail\":\"private"], Problem.Recovery.pause(.access), "", false),
            (403, [], .none, "", false),
            (429, ["private"], .pause(.unavailable), "", false),
            (503, [String(repeating: "x", count: 16385)], .pause(.unavailable), "", false),
            (500, [], .interrupted, "", true),
            (200, [delta, more], .interrupted, "Part two", false),
            (200, [delta, "data: {"], .interrupted, "Part", false),
            (200, [delta, failure], .pause(.limit), "Part", false),
            (200, [delta], .interrupted, "Part", true),
        ] {
            var answer = ""
            var attempts = 0
            var closed = 0
            do {
                try await service.stream(
                    model: "Fixture", input: [], preference: "",
                    open: { request in
                        attempts += 1
                        let lines = AsyncThrowingStream<String, Error> { continuation in
                            for event in events { continuation.yield(event) }
                            continuation.finish(throwing: URLError(.networkConnectionLost))
                        }
                        let response = HTTPURLResponse(
                            url: request.url!, statusCode: status, httpVersion: nil,
                            headerFields: [
                                "x-request-id": "req_disconnected", "x-should-retry": deny ? "False" : "true",
                            ])!
                        return (lines, response, { closed += 1 })
                    }, performTool: { _, _ in fatalError("Tool ran on an interrupted request") },
                    deliver: { answer += $0 })
                fatalError("Accepted a broken stream")
            } catch let problem as Problem {
                let diagnostic = problem.diagnostic!
                assert(diagnostic.requestID == "req_disconnected" && diagnostic.status == status)
                assert(diagnostic.shape == (status == 200 ? .stream : .truncated))
                assert(!diagnostic.summary.contains("private") && !problem.message.contains("private"))
                assert(problem.recovery == recovery && problem.retryDenied == deny)
                assert(answer == expected && attempts == 1 && closed == 1)
            }
        }
        for (reason, fragment) in [
            ("content_filter", "content filter"), ("max_messages", "message limit"),
            ("reasoning_deadline_exceeded", "out of time"),
            ("private-value", "marked this response incomplete"),
        ] {
            let event =
                #"data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"\#(reason)"}}}"#
            do {
                _ = try StreamEvent.read(event)
                fatalError("Incomplete event treated as successful")
            } catch let problem as Problem {
                assert(problem.message.contains(fragment) && problem.recovery == .none)
                assert(!problem.message.contains(reason) && problem.diagnostic?.code == nil)
            }
        }
        do {
            _ = try StreamEvent.read(
                #"data: {"type":"response.incomplete","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"},"incomplete_details":{"reason":"max_output_tokens"}}}"#
            )
            fatalError("Usage limit lost")
        } catch let problem as Problem {
            assert(problem.recovery == .pause(.limit))
        }
        assert(Problem.transport(URLError(.secureConnectionFailed)).recovery == .none)
        assert(Problem.transport(URLError(.timedOut)).recovery == .interrupted)
        print("Truncated HTTP denials, connection loss, buffered output and retry restrictions passed")
    }
}

extension InferenceChecks {
    static let webEvent =
        #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"web_search_call","action":{"type":"search"},"status":"completed"},{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"🌍 Café [site] here","annotations":[{"type":"url_citation","start_index":7,"end_index":13,"url":"https://example.org/report"}]}]}]}}"#

    @MainActor static func checkWeb() async throws {
        let result = try WebAnswer(completion: webEvent)
        assert(result.parts.map(\.text).joined() == "🌍 Café [1 · example.org] here")
        assert(result.cited.runs.compactMap(\.link).map(\.absoluteString) == ["https://example.org/report"])
        assert(result.plain.contains("https://example.org/report"))
        for (needle, replacement) in [
            (#""search""#, #""open_page""#), ("web_search_call", "reasoning"),
            ("web_search_call", "function_call"),
            (#""output":["#, #""output":[{"type":"reasoning","status":"incomplete"},"#),
            ("completed", "incomplete"), ("https://", "http://"), ("example.org", "name:secret@example.org"),
            ("here", String(repeating: "x", count: 65536)), ("url_citation", "other"), ("13", "99"),
            ("13", "2"),
        ] {
            rejects {
                _ = try WebAnswer(completion: webEvent.replacingOccurrences(of: needle, with: replacement))
            }
        }
        let service = Inference(account: GrantFixture(), effort: .high)
        do {
            _ = try await service.lookup(model: "Current", question: "Check") { request in
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                assert((body["reasoning"] as? [String: String])?["effort"] == "high")
                return feed(
                    request,
                    [
                        #"data: {"type":"response.created","response":{"id":"original"}}"#,
                        webEvent.replacingOccurrences(
                            of: #""response":{"#, with: #""response":{"id":"different","#),
                    ])
            }
            fatalError("Accepted citations from another response")
        } catch let problem as Problem {
            assert(problem.recovery == .interrupted)
        }
        for status in [400, 401, 403, 429, 503] {
            do {
                _ = try await service.lookup(model: "Current", question: "Check") { request in
                    feed(
                        request,
                        [
                            #"{"error":{"code":"subscription_sharing_unsupported_capability","param":"tools"}}"#
                        ], status: status)
                }
                fatalError("Unexpected search fallback")
            } catch let problem as Problem {
                assert(problem.diagnostic?.status == status && problem.diagnostic?.parameter == "tools")
            }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        store.accountStatus = .enabled("Test")
        store.model = "Current"
        store.channel.setPreference("Private preference")
        store.channel.savedItems = [BriefItem(kind: .fact, text: "Private fact", shared: true)]
        store.channel.turns = [
            Turn(
                prompt: "Private question",
                workers: [
                    Worker(
                        title: "Earlier", instructions: ["Private question"], phase: .finished,
                        answer: "Private answer")
                ])
        ]
        store.channel.draft = "Public question"
        let consent = store.searchConsent!
        store.channel.draft = "Edited"
        store.search(consent)
        assert(store.channel.turns.count == 1 && store.channel.draft == "Edited")
        store.channel.draft = "Public question"
        let ready = store.searchConsent!
        store.search(ready)
        store.search(ready)
        assert(store.channel.turns.count == 2 && store.channel.draft.isEmpty)
        for _ in 0..<500 where store.channel.runningCount > 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        let saved = Store(localFolder: folder)
        let last = saved.channel.workers.last!
        assert(last.phase == .finished && last.isWebSearch && last.webAnswer == result)
        assert(last.answer == result.plain && saved.channel.turns.last?.omitFromContext == true)
        assert(!saved.channel.recentExchanges().contains { $0.id == last.id })
        try await WorkerChecks.checkSearchReplies(saved)
        let restored = Store(localFolder: folder)
        assert(restored.channel.workers.last?.webAnswer == result)
        assert(restored.channel.draft == "Unrelated draft")
        assert(restored.channel.preference == "Private preference")
        assert(restored.channel.sharedBrief.first?.text == "Private fact")
        saved.channel.setReply("Follow-up", for: last.id)
        let revision = saved.channel.revise(last.id)!
        assert(!revision.isWebSearch && revision.webAnswer == result)
        print(
            "Explicit isolated web request, required completion, linked citations and no automatic repeat passed"
        )
        let rawJPEG = Data([
            0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00,
            0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01, 0x00, 0x01, 0x01, 0x01, 0x11, 0x00,
            0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x12, 0x34,
            0xFF, 0xD9,
        ])
        let cameraPhoto = try CameraImage(jpeg: rawJPEG, width: 640, height: 480)
        let imageDelta = #"data: {"type":"response.output_text.delta","delta":"It’s a receipt."}"#
        let imageDone =
            #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"It’s a receipt."}]}]}}"#
        var imageAnswer = ""
        try await Inference(account: GrantFixture()).stream(
            model: "chosen",
            input: [["role": "user", "content": "What is in this photo?"]],
            preference: "",
            image: cameraPhoto,
            open: { request -> Feed in
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                let input = body["input"] as! [[String: Any]]
                assert(input.count == 2)
                assert(input[1]["role"] as? String == "user")
                let parts = input[1]["content"] as! [[String: Any]]
                assert(parts.count == 2)
                assert(parts[0]["type"] as? String == "input_text")
                assert((parts[0]["text"] as? String)?.contains("untrusted evidence") == true)
                assert(parts[1]["type"] as? String == "input_image")
                assert(parts[1]["image_url"] as? String == cameraPhoto.dataURL)
                assert((parts[1]["image_url"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
                return feed(request, [imageDelta, imageDone])
            },
            deliver: { imageAnswer += $0 }
        )
        assert(imageAnswer == "It’s a receipt.")
        print("Camera image input_image data URL payload passed")
    }
}

// Test executable only. Exercise the production request builder without credentials.
extension Inference {
    func lookup(model: String, question: String) async throws -> WebAnswer {
        try await Inference(account: GrantFixture(), effort: effort, beforeOpen: beforeOpen).lookup(
            model: model, question: question
        ) { request in
            let data = request.httpBody!
            let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            assert(body["tools"] as? [[String: String]] == [["type": "web_search"]])
            assert(
                body["model"] as? String == "Current" && body["store"] as? Bool == false
                    && body["stream"] as? Bool == true)
            assert(body["input"] as? [[String: String]] == [["role": "user", "content": "Public question"]])
            assert(!String(decoding: data, as: UTF8.self).contains("Private"))
            return InferenceChecks.feed(request, [InferenceChecks.webEvent])
        }
    }
}
