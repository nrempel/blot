import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Every error code in OpenAI's errors and recovery guide, checked against the
/// state Blot shows. https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery
enum RecoveryChecks {
    static let responses: [(code: String, status: Int, failure: AccessFailure, recovery: Problem.Recovery)] =
        [
            ("subscription_sharing_user_not_eligible", 403, .ineligible, .pause(.ineligible)),
            ("subscription_sharing_usage_limit_exceeded", 429, .limit, .pause(.limit)),
            ("subscription_sharing_usage_unavailable", 503, .unavailable, .pause(.unavailable)),
            ("subscription_sharing_unsupported_capability", 400, .unsupported, .none),
            ("subscription_sharing_route_not_supported", 403, .route, .none),
            ("subscription_sharing_invalid_user", 401, .identity, .pause(.access)),
            ("chatpass_v2_scope_not_authorized", 403, .permission, .none),
            ("chatpass_v2_invalid_authorization_context", 403, .permission, .none),
            ("subscription_sharing_user_unavailable", 503, .unavailable, .pause(.unavailable)),
        ]

    @MainActor static func run() async throws {
        let service = Inference(account: GrantFixture())
        let created = #"data: {"type":"response.created","response":{"id":"one"}}"#
        let delta = #"data: {"type":"response.output_text.delta","delta":"Partial"}"#
        for row in responses {
            // The code decides. A contradictory status never changes the state.
            for status in [nil, row.status, 200, 401, 403, 429, 500, 503] {
                assert(AccessFailure.classify(code: row.code, status: status) == row.failure)
            }
            assert(row.failure.problem.recovery == row.recovery)
            let body = #"{"error":{"code":""# + row.code + #"","message":"private","param":"tools"}}"#
            let failed =
                #"data: {"type":"response.failed","response":{"id":"one","error":{"code":""# + row.code
                + #"","message":"private"}}}"#
            let nested =
                #"data: {"type":"error","error":{"code":"\#(row.code)","message":"private","param":"tools"}}"#
            // A plan denial can arrive after acknowledgement but before any text.
            for (status, lines, expected) in [
                (row.status, [body], ""), (200, [created, nested], ""),
                (200, [created, delta, failed], "Partial"),
            ] {
                var answer = ""
                var opened = 0
                do {
                    try await service.stream(
                        model: "chosen", input: [], preference: "",
                        open: {
                            opened += 1
                            return InferenceChecks.feed($0, lines, status: status)
                        }, deliver: { answer += $0 })
                    fatalError("Completed an answer after " + row.code)
                } catch let problem as Problem {
                    assert(problem.recovery == row.recovery && problem.message == row.failure.problem.message)
                    assert(!problem.message.contains("private"))
                    assert(problem.diagnostic?.code == row.code)
                    assert(problem.diagnostic?.shape == (status == 200 ? .stream : .structured))
                    if lines.last == nested { assert(problem.diagnostic?.parameter == "tools") }
                }
                // One request. Nothing is resent, so no allowance is spent on a retry.
                assert(opened == 1 && answer == expected)
            }
            do {
                _ = try await service.catalog { request in
                    (Data(body.utf8), InferenceChecks.response(request, row.status))
                }
                fatalError("Listed models after " + row.code)
            } catch let problem as Problem {
                assert(problem.recovery == row.recovery)
            }
        }
        // The usage limit names no reset time and offers only the usage page.
        assert(Problem.limit.planRetryAfter == nil && Problem.limit.recovery == .pause(.limit))
        assert(PlanPause.usage.absoluteString == "https://chatgpt.com/settings/usage")
        assert(!Problem.limit.message.contains("hour") && !Problem.limit.message.contains("reset"))

        // Admission failures carry only diagnostic `detail` text. The status
        // selects the state and the text is never treated as a code or shown.
        let limitText = "subscription_sharing_usage_limit_exceeded"
        for (status, recovery) in [
            (401, Problem.Recovery.pause(.access)), (403, .none), (503, .pause(.unavailable)),
        ] {
            for detail in ["private", limitText, "invalid_grant"] {
                var answer = ""
                var opened = 0
                do {
                    try await service.stream(
                        model: "chosen", input: [], preference: "",
                        open: {
                            opened += 1
                            return InferenceChecks.feed(
                                $0, [#"{"detail":""# + detail + #""}"#], status: status)
                        }, deliver: { answer += $0 })
                    fatalError("Completed an answer after an admission error")
                } catch let problem as Problem {
                    assert(problem.recovery == recovery && !problem.message.contains(detail))
                    assert(problem.diagnostic?.shape == .detail && problem.diagnostic?.code == nil)
                    assert(problem.diagnostic?.status == status)
                }
                assert(opened == 1 && answer.isEmpty)
            }
        }
        // Only the documented code reports a usage limit. A bare 429 is a wait.
        assert(AccessFailure.classify(code: nil, status: 429) == .throttled)
        assert(AccessFailure.classify(code: "rate_limit_exceeded", status: 429) == .throttled)
        assert(AccessFailure.throttled.problem.recovery == .pause(.unavailable))
        assert(AccessFailure.classify(code: nil, status: 401) == .identity)
        assert(AccessFailure.classify(code: nil, status: 403) == .restricted)
        assert(AccessFailure.classify(code: nil, status: 503) == .unavailable)
        assert(AccessFailure.classify(code: nil, status: 400) == nil)
        assert(AccessFailure.classify(code: "unknown", status: 500) == nil)
        // Refresh codes are terminal wherever they appear. A rejected registration is not.
        for code in [
            "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
            "refresh_token_invalidated", "refresh_token_reused",
        ] {
            assert(AccessFailure.classify(code: code, status: 401) == .revoked)
            assert(AccessFailure.revoked.problem.recovery == .login)
        }
        assert(AccessFailure.classify(code: "invalid_client", status: 401) == .configuration)
        assert(AccessFailure.configuration.problem.recovery == .none)
        print("Every documented plan error maps to one honest state, stops the answer and sends once")
    }
}
