import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum FakeResponsesChecks {
    @MainActor static func run() async throws {
        #if DEBUG
            func parse(_ url: String) -> FakeResponses? {
                FakeResponses(["Blot", "--fake-responses", url])
            }
            assert(FakeResponses(["Blot"]) == nil)
            assert(FakeResponses(["Blot", "--fake-responses"]) == nil)
            assert(
                FakeResponses([
                    "Blot", "--fake-responses", "http://127.0.0.1:9001",
                    "--fake-responses", "http://127.0.0.1:9002",
                ]) == nil)
            assert(parse("http://127.0.0.1:1")?.baseURL.absoluteString == "http://127.0.0.1:1")
            assert(
                parse("http://127.0.0.1:65535/s/clock-tool/")?.baseURL.absoluteString
                    == "http://127.0.0.1:65535/s/clock-tool")
            for url in [
                "", "http://127.0.0.1", "http://127.0.0.1:", "http://127.0.0.1:0", "http://127.0.0.1:65536",
                "http://127.0.0.1:+3000", "https://127.0.0.1:9001", "http://localhost:9001",
                "http://127.0.0.2:9001", "http://[::1]:9001", "http://127.1:9001", "http://203.0.113.1:9001",
                "http://user:password@127.0.0.1:9001", "http://@127.0.0.1:9001", "http://127.0.0.1:9001?",
                "http://127.0.0.1:9001#part", "http://127.0.0.1:9001/s/../clock-tool",
                "http://127.0.0.1:9001/s/..",
                "http://127.0.0.1:9001/s/%2e%2e", "http://127.0.0.1:9001/s/clock%2ftool",
                "http://127.0.0.1:9001//s/clock-tool", "http://127.0.0.1:9001 ",
            ] {
                assert(parse(url) == nil, url)
            }

            let token = try await FakeResponsesGrant().access()
            assert(token == "blot-test-server-token")
            var local = Inference(testServer: parse("http://127.0.0.1:9001/s/clock-tool")!)
            local.retryPolicy.sleep = { _ in try Task.checkCancellation() }
            func localRoute(_ request: URLRequest, _ name: String) {
                assert(request.url?.absoluteString == "http://127.0.0.1:9001/s/clock-tool/v1/" + name)
                assert(request.value(forHTTPHeaderField: "Authorization") == "Bearer blot-test-server-token")
            }
            let models = try await local.catalog { request in
                localRoute(request, "models")
                let body = Data(
                    #"{"models":[{"slug":"gpt-test","display_name":"Test Model","visibility":"list"}]}"#.utf8)
                return (body, InferenceChecks.response(request, 200))
            }
            assert(models.map(\.slug) == ["gpt-test"])
            var answer = ""
            var opens = 0
            try await local.stream(
                model: "gpt-test", input: [["role": "user", "content": "Hello"]], preference: "",
                open: { request in
                    localRoute(request, "responses")
                    assert(request.httpMethod == "POST")
                    opens += 1
                    if opens == 1 {
                        return InferenceChecks.feed(
                            request, [#"data: {"type":"response.output_text.delta","delta":"Local "}"#])
                    }
                    let payload = try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any]
                    let input = payload?["input"] as? [[String: String]]
                    assert(input?.suffix(2).first == ["role": "assistant", "content": "Local "])
                    assert(input?.last?["role"] == "developer")
                    return InferenceChecks.feed(
                        request,
                        [
                            #"data: {"type":"response.output_text.delta","delta":"continuation"}"#,
                            #"data: {"type":"response.completed","response":{"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"continuation"}]}]}}"#,
                        ])
                },
                deliver: { answer += $0 })
            assert(opens == 2 && answer == "Local continuation")

            do {
                _ = try await local.catalog { request in
                    localRoute(request, "models")
                    return (Data(), InferenceChecks.response(request, 401))
                }
                fatalError("A revoked test server catalog should fail.")
            } catch let problem as Problem {
                assert(problem.recovery == .login && problem.diagnostic?.status == 401)
            }

            let held = Inference(testServer: parse("http://127.0.0.1:9001")!, check: { throw Problem.limit })
            do {
                _ = try await held.catalog { _ in
                    fatalError("The grant check should prevent opening the URL.")
                }
                fatalError("A paused grant should fail.")
            } catch let problem as Problem {
                assert(problem.recovery == .pause(.limit))
            }
            print("Debug test endpoint validation, fixed bearer, stream resume and revoked access passed")
        #endif
    }
}
