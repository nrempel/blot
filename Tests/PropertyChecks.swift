import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Deterministic property and fuzz-style checks for untrusted input parsers.
enum PropertyChecks {
    private struct SeededRNG {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func int(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound) + 1
            return range.lowerBound + Int(next() % span)
        }

        mutating func bool() -> Bool {
            (next() & 1) == 1
        }

        mutating func pick<T>(_ values: [T]) -> T {
            values[Int(next() % UInt64(values.count))]
        }

        mutating func bytes(maxLength: Int) -> Data {
            let count = int(in: 0...maxLength)
            var out = Data()
            out.reserveCapacity(count)
            for _ in 0..<count {
                if int(in: 0...5) == 0 {
                    // Bias toward invalid UTF-8 lead/continuation/overlong/NUL/JSON punctuation bytes.
                    let interesting: [UInt8] = [
                        0x00, 0x0A, 0x0D, 0x20, 0x22, 0x5B, 0x5C, 0x5D, 0x7B, 0x7D,
                        0x80, 0xBF, 0xC0, 0xC1, 0xE0, 0xED, 0xF0, 0xF5, 0xFE, 0xFF,
                    ]
                    out.append(pick(interesting))
                } else {
                    out.append(UInt8(truncatingIfNeeded: next()))
                }
            }
            return out
        }

        mutating func hostileString(maxScalars: Int) -> String {
            let count = int(in: 0...maxScalars)
            var scalars = String.UnicodeScalarView()
            let pool: [Unicode.Scalar] = [
                "a", "Z", "0", " ", "\t", "\n", "\r", "\0", "\"", "\\", "/", ":", "?", "#", "@", "%",
                "\u{0007}", "\u{001B}", "\u{007F}", "\u{00E9}", "\u{0301}", "\u{0627}", "\u{200B}",
                "\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}", "\u{2028}", "\u{2029}", "\u{202A}",
                "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2060}", "\u{2066}", "\u{2067}",
                "\u{2068}", "\u{2069}", "\u{FEFF}", "\u{1F3F4}", "\u{1F469}", "\u{1F52C}", "\u{1F315}",
                "\u{E0001}", "\u{E0020}", "\u{E0061}", "\u{E0062}", "\u{E0065}", "\u{E0067}",
                "\u{E006E}", "\u{E0073}", "\u{E0074}", "\u{E0077}", "\u{E007F}",
            ]
            for _ in 0..<count {
                scalars.append(pick(pool))
            }
            return String(scalars)
        }

        mutating func truncated(_ data: Data) -> Data {
            guard !data.isEmpty else { return data }
            return Data(data.prefix(int(in: 0...(data.count - 1))))
        }
    }

    private static let invalidUTF8Samples: [Data] = [
        Data([0x80]),
        Data([0xFF, 0xFE]),
        Data([0xC0, 0xAF]),
        Data([0xE0, 0x80, 0xAF]),
        Data([0xED, 0xA0, 0x80]),
        Data([0xF0, 0x9F, 0x98]),
        Data("{\"a\":\"".utf8) + Data([0xF0, 0x9F]) + Data("\"}".utf8),
        Data([0x00, 0x80, 0xFF, 0xED, 0xBF, 0xBF]),
    ]

    private static let hugeNumberPayloads: [Data] = [
        Data(#"{"n":1e309,"m":-1e309}"#.utf8),
        Data(#"{"n":1e99999999,"m":9999999999999999999999999999999999999999}"#.utf8),
        Data(#"{"n":9223372036854775808,"m":-9223372036854775809}"#.utf8),
        Data(#"{"n":18446744073709551616,"m":-0.0000000000000000000000000001}"#.utf8),
        Data(#"[1e309,-1e309,999999999999999999999999999]"#.utf8),
    ]

    private static func deepNestedArray(depth: Int) -> Data {
        Data((String(repeating: "[", count: depth) + "0" + String(repeating: "]", count: depth)).utf8)
    }

    private static func deepNestedObject(depth: Int) -> Data {
        Data((String(repeating: #"{"a":"#, count: depth) + "1" + String(repeating: "}", count: depth)).utf8)
    }

    private static func gbFlag(_ code: String) -> String {
        "\u{1F3F4}"
            + String(
                String.UnicodeScalarView(
                    code.unicodeScalars.map { Unicode.Scalar(0xE0000 + $0.value)! }
                )
            )
            + "\u{E007F}"
    }

    private static func hasDisallowedHiddenScalar(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let value = scalars[i].value
            if (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value) {
                return true
            }
            if value == 0x1F3F4, i + 6 < scalars.count, scalars[i + 6].value == 0xE007F {
                let tagSlice = scalars[(i + 1)...(i + 5)]
                if tagSlice.allSatisfy({ (0xE0061...0xE007A).contains($0.value) }) {
                    let letters = String(
                        String.UnicodeScalarView(
                            tagSlice.compactMap { Unicode.Scalar($0.value - 0xE0000) }
                        )
                    )
                    if ["gbeng", "gbsct", "gbwls"].contains(letters) {
                        i += 7
                        continue
                    }
                }
            }
            if (0xE0000...0xE007F).contains(value) {
                return true
            }
            i += 1
        }
        return false
    }

    private static func feedLines(_ request: URLRequest, _ lines: [String], status: Int = 200) -> (
        AsyncThrowingStream<String, Error>, URLResponse, () -> Void
    ) {
        let stream = AsyncThrowingStream<String, Error> { continuation in
            for line in lines { continuation.yield(line) }
            continuation.finish()
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (stream, response, {})
    }

    private actor FixedGrant: PlanGrant {
        func access() async throws -> String { "test-grant-token" }
    }

    @MainActor static func run() async throws {
        var rng = SeededRNG(seed: 0x5EED_B107_2027_0101)
        try checkUntrusted(&rng)
        try await checkStreamingAndInference(&rng)
        try checkProtocolDecoding(&rng)
        try await checkGitHubDecoding(&rng)
        try checkDocumentImport(&rng)
        try await checkConnectorDecoding(&rng)
        try checkWorkspaceAndArchive(&rng)
        print("Deterministic property and fuzz checks for untrusted input parsers passed")
    }

    // MARK: - 1. Untrusted.visible / line / publicHost

    private static func checkUntrusted(_ rng: inout SeededRNG) throws {
        let flags = [gbFlag("gbeng"), gbFlag("gbsct"), gbFlag("gbwls")]
        for _ in 0..<400 {
            var sample = rng.hostileString(maxScalars: 80)
            if rng.bool() {
                sample = rng.pick(flags) + sample + rng.pick(flags)
            }
            let cleaned = Untrusted.visible(sample)
            assert(!hasDisallowedHiddenScalar(cleaned), "Hidden Unicode survived Untrusted.visible")
            assert(Untrusted.visible(cleaned) == cleaned, "Untrusted.visible must be idempotent")

            let line = Untrusted.line(sample)
            assert(!line.contains(where: \.isNewline), "Newline survived Untrusted.line")
            assert(
                !line.unicodeScalars.contains { scalar in
                    let v = scalar.value
                    return (0xE0000...0xE007F).contains(v) || (0x202A...0x202E).contains(v)
                        || (0x2066...0x2069).contains(v) || scalar.properties.generalCategory == .control
                        || v == 0x200B || v == 0x200E || v == 0x200F || v == 0x2060 || v == 0xFEFF
                },
                "Control or hidden scalar survived Untrusted.line"
            )
            assert(Untrusted.line(line) == line, "Untrusted.line must be idempotent")
        }

        // Plain visible text without hidden scalars must round-trip identically.
        let visiblePool = [
            "Hello world", "👩‍🔬 مرحبا\u{200F} نیم\u{200C}فاصله\nline 2",
            "cafe\u{0301} 🌕 日本語", gbFlag("gbeng") + " " + gbFlag("gbsct") + " " + gbFlag("gbwls"),
        ]
        for text in visiblePool {
            assert(Untrusted.visible(text) == text)
        }

        // Fuzz Untrusted.publicHost with random and adversarial URLs.
        let schemes = ["https", "http", "HTTPS", "javascript", "file", "blot", "data", "ftp"]
        let hosts = [
            "example.org", "sub.example.org", "Example.ORG", "127.0.0.1", "[::1]", "localhost",
            "example.org.", "-bad.example.org", "bad-.example.org", "a..b.org", "ex%61mple.org",
            "example.org%2F@evil.org", "user:pass@example.org", "example.123", "3232235777",
            String(repeating: "a", count: 64) + ".org",
            String(repeating: "a.", count: 130) + "org",
            "xn--bcher-kva.example",
        ]
        let suffixes = ["", "/", "/path?a=1#b", ":8443/x", "?q=1", "#frag", "@evil.com/x"]
        for _ in 0..<250 {
            let raw =
                rng.bool()
                ? "\(rng.pick(schemes))://\(rng.pick(hosts))\(rng.pick(suffixes))"
                : rng.hostileString(maxScalars: 64)
            guard let url = URL(string: raw), let host = Untrusted.publicHost(url) else { continue }
            assert(url.scheme == "https")
            assert(host == host.lowercased())
            assert(host.utf8.count <= 253 && host.contains("."))
            assert(
                host.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-" || $0 == ".") })
            let rest = url.absoluteString.lowercased().dropFirst("https://".count)
            assert(rest.hasPrefix(host))
        }
    }

    // MARK: - 2. Streaming SSE / Event Parser & Inference

    @MainActor private static func checkStreamingAndInference(_ rng: inout SeededRNG) async throws {
        // 2a. StreamEvent.Reader on arbitrary lines, truncated JSON, huge numbers, deep nesting.
        let validCompletion = Data(
            #"{"type":"response.completed","response":{"id":"resp_1","status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"Hello"}]}]}}"#
                .utf8)
        var reader = StreamEvent.Reader()
        for _ in 0..<150 {
            let line =
                rng.bool()
                ? "data: " + rng.hostileString(maxScalars: 120) : rng.hostileString(maxScalars: 80)
            if !line.hasPrefix("data:") {
                assert((try? reader.read(line)) == .ignore)
            } else {
                _ = try? reader.read(line)
            }
            let truncated = "data: " + String(decoding: rng.truncated(validCompletion), as: UTF8.self)
            _ = try? StreamEvent.read(truncated)
            _ = try? StreamCompletion(line: truncated, received: "")
        }
        for payload in hugeNumberPayloads + invalidUTF8Samples + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600),
        ] {
            let line = "data: " + String(decoding: payload, as: UTF8.self)
            _ = try? StreamEvent.read(line)
            _ = try? StreamCompletion(line: line, received: "")
            _ = try? WebAnswer(completion: line)
        }

        // 2b. StreamCompletion must reject lines without "data:" prefix or wrong event type.
        do {
            _ = try StreamCompletion(
                line: "xxxxx" + String(decoding: validCompletion, as: UTF8.self), received: "")
            fatalError("StreamCompletion accepted non-data line")
        } catch {}

        // 2c. Multi-byte UTF-8 and composed graphemes split across SSE delta chunk boundaries.
        let unicodeSamples = [
            "Hello café\u{0301} 👩‍🔬 👨‍👩‍👧‍👦 🌕 日本語 مرحبا",
            "e\u{0301}a\u{0308}o\u{0302} " + gbFlag("gbeng") + " 🇯🇵 1️⃣",
            "Line1\nLine2\t🌕✨🚀",
        ]
        for full in unicodeSamples {
            let scalars = Array(full.unicodeScalars)
            for _ in 0..<25 {
                var reader = StreamEvent.Reader()
                var received = ""
                var idx = 0
                let startLine = #"data: {"type":"response.created","response":{"id":"resp_split"}}"#
                let startAction = try reader.read(startLine)
                assert(startAction == .started)
                while idx < scalars.count {
                    let step = min(scalars.count - idx, rng.int(in: 1...3))
                    let chunk = String(String.UnicodeScalarView(scalars[idx..<(idx + step)]))
                    idx += step
                    let deltaObj: [String: Any] = ["type": "response.output_text.delta", "delta": chunk]
                    let deltaBytes = try JSONSerialization.data(withJSONObject: deltaObj)
                    let deltaLine = "data: " + String(decoding: deltaBytes, as: UTF8.self)
                    let action = try reader.read(deltaLine)
                    if case .append(let text) = action {
                        received += text
                    }
                    // Stop early on half the runs to verify tail completion across scalar boundaries.
                    if idx < scalars.count && rng.int(in: 0...4) == 0 { break }
                }
                let doneObj: [String: Any] = [
                    "type": "response.completed",
                    "response": [
                        "id": "resp_split", "status": "completed",
                        "output": [
                            [
                                "type": "message", "role": "assistant", "status": "completed",
                                "content": [["type": "output_text", "text": full]],
                            ]
                        ],
                    ],
                ]
                let doneLine =
                    "data: "
                    + String(decoding: try JSONSerialization.data(withJSONObject: doneObj), as: UTF8.self)
                let doneAction = try reader.read(doneLine)
                assert(doneAction == .complete)
                let completion = try StreamCompletion(line: doneLine, received: received)
                assert(received + completion.tail == full)
            }
        }

        // 2d. Split multi-byte UTF-8 bytes across raw chunk boundaries before decoding lines.
        for full in unicodeSamples {
            let rawBytes = Array(full.utf8)
            var reassembled = Data()
            var pos = 0
            while pos < rawBytes.count {
                let n = min(rawBytes.count - pos, rng.int(in: 1...3))
                reassembled.append(contentsOf: rawBytes[pos..<(pos + n)])
                pos += n
            }
            assert(String(data: reassembled, encoding: .utf8) == full)
        }

        // 2e. WebAnswer citation index bounds, huge numbers, and invalid URLs.
        let hostileCitations: [[String: Any]] = [
            ["type": "url_citation", "start_index": -1, "end_index": 2, "url": "https://example.org/a"],
            ["type": "url_citation", "start_index": 5, "end_index": 3, "url": "https://example.org/a"],
            ["type": "url_citation", "start_index": 0, "end_index": 99999, "url": "https://example.org/a"],
            ["type": "url_citation", "start_index": 0, "end_index": 0, "url": "https://example.org/a"],
            ["type": "url_citation", "start_index": 0, "end_index": 2, "url": "https://127.0.0.1/a"],
        ]
        for citation in hostileCitations {
            let event: [String: Any] = [
                "type": "response.completed",
                "response": [
                    "status": "completed",
                    "output": [
                        ["type": "web_search_call", "status": "completed", "action": ["type": "search"]],
                        [
                            "type": "message", "role": "assistant", "status": "completed",
                            "content": [
                                ["type": "output_text", "text": "Hello world", "annotations": [citation]]
                            ],
                        ],
                    ],
                ],
            ]
            let line =
                "data: " + String(decoding: try JSONSerialization.data(withJSONObject: event), as: UTF8.self)
            rejects { _ = try WebAnswer(completion: line) }
        }

        // 2f. Inference.catalog, Inference.stream, Inference.lookup on hostile payloads.
        let inference = Inference(account: FixedGrant())
        for payload in invalidUTF8Samples + hugeNumberPayloads + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600), Data(),
        ] {
            do {
                _ = try await inference.catalog { req in
                    (
                        payload,
                        HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    )
                }
            } catch {}
            let lines = String(decoding: payload, as: UTF8.self).components(separatedBy: "\n")
            do {
                try await inference.stream(
                    model: "m", input: [], preference: "",
                    open: { req in feedLines(req, lines) }, deliver: { _ in })
            } catch {}
            do {
                _ = try await inference.lookup(
                    model: "m", question: "q", open: { req in feedLines(req, lines) })
            } catch {}
        }

        // 2g. LocalBrowserGrant.paired and Scan on arbitrary/truncated/deep/huge inputs.
        for _ in 0..<80 {
            _ = try? LocalBrowserGrant.paired(rng.bytes(maxLength: 512), host: "box.tail.ts.net")
            _ = try? LocalBrowserGrant.Scan(rng.hostileString(maxScalars: 100), expected: nil)
        }
        for payload in invalidUTF8Samples + hugeNumberPayloads + [deepNestedObject(depth: 600)] {
            _ = try? LocalBrowserGrant.paired(payload, host: "box.tail.ts.net")
        }

        // 2h. DeviceCall & Calculation on hostile arguments and boundary decimals.
        for _ in 0..<80 {
            let args = rng.hostileString(maxScalars: 100)
            let item: [String: Any] = [
                "type": "function_call", "namespace": "blot",
                "name": rng.pick(["utc_now", "calculate", "calculate_steps"]),
                "arguments": args, "call_id": "id1",
            ]
            if let call = try? DeviceCall(output: [item], round: 0) {
                _ = try? call.calculate()
            }
        }
        for op in Calculation.Operation.allCases {
            for pair in [
                ["999999999999.999999", "999999999999.999999"],
                ["-999999999999.999999", "0.000001"],
                ["0", "0"],
                ["1", "0"],
                ["-5", "10"],
            ] {
                _ = try? Calculation(arguments: ["operation": op.rawValue, "values": pair])
            }
        }
    }

    // MARK: - 3. Protocol Decoding (BrowserRequest, Callback, Retry-After, Discovery)

    private static func checkProtocolDecoding(_ rng: inout SeededRNG) throws {
        let redirect = "http://127.0.0.1:43210/auth/callback"
        for _ in 0..<150 {
            _ = BrowserRequest.read(rng.bytes(maxLength: 512), redirect: redirect)
        }
        for sample in invalidUTF8Samples {
            assert(BrowserRequest.read(sample + Data("\r\n\r\n".utf8), redirect: redirect) == .reject)
        }
        // Valid BrowserRequest round-trip.
        let validReq = Data(
            "GET /auth/callback?state=s&code=c HTTP/1.1\r\nHost: 127.0.0.1:43210\r\n\r\n".utf8)
        assert(BrowserRequest.read(validReq, redirect: redirect) == .get("/auth/callback?state=s&code=c"))
        assert(BrowserRequest.read(Data(repeating: 0x41, count: 16_385), redirect: redirect) == .reject)

        for _ in 0..<150 {
            let path =
                rng.bool()
                ? "/auth/callback?" + rng.hostileString(maxScalars: 80)
                : rng.hostileString(maxScalars: 60)
            _ = Callback.receive(path, state: "expected-state", registered: rng.bool() ? "client_1" : nil)
            _ = AuthorizationUnavailable.retryDelay(rng.hostileString(maxScalars: 40))
        }
        // Valid Retry-After delta-seconds round-trip.
        for seconds in [1, 60, 3600] {
            assert(AuthorizationUnavailable.retryDelay(String(seconds)) == seconds)
        }
        assert(AuthorizationUnavailable.retryDelay("0") == nil)
        assert(AuthorizationUnavailable.retryDelay("3601") == nil)
        assert(AuthorizationUnavailable.retryDelay("999999999999999999999") == nil)

        // ChatGPTIdentity.revocation on arbitrary/truncated/deep/huge JSON.
        for _ in 0..<60 {
            _ = try? ChatGPTIdentity.revocation(in: rng.bytes(maxLength: 256))
        }
        for payload in invalidUTF8Samples + hugeNumberPayloads + [deepNestedObject(depth: 600)] {
            _ = try? ChatGPTIdentity.revocation(in: payload)
        }
    }

    // MARK: - 4. GitHub Response Decoding

    private static func checkGitHubDecoding(_ rng: inout SeededRNG) async throws {
        let history = try PublicHistory("example/project")
        let validSha = String(repeating: "a", count: 40)
        let validCommitJSON = try JSONSerialization.data(withJSONObject: [
            [
                "sha": validSha,
                "commit": ["message": "Fix bug\nbody", "committer": ["date": "2026-06-01T12:00:00Z"]],
            ]
        ])
        for _ in 0..<100 {
            _ = try? history.decode(rng.bytes(maxLength: 400))
            _ = try? history.decode(rng.truncated(validCommitJSON))
        }
        for payload in invalidUTF8Samples + hugeNumberPayloads + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600),
        ] {
            _ = try? history.decode(payload)
        }

        // Valid commit decoding strips hidden Unicode and newlines from titles.
        for _ in 0..<50 {
            let msg = rng.hostileString(maxScalars: 120)
            let body = try JSONSerialization.data(withJSONObject: [
                ["sha": validSha, "commit": ["message": msg]]
            ])
            let rows = try history.decode(body)
            assert(rows.count == 1)
            assert(!rows[0].title.contains(where: \.isNewline))
            assert(!hasDisallowedHiddenScalar(rows[0].title))
            assert(rows[0].url.absoluteString == "https://github.com/example/project/commit/\(validSha)")
        }

        // Pull request decoding on arbitrary, truncated, huge-number, and deeply nested payloads.
        let commit = try history.decode(validCommitJSON)[0]
        let validPullJSON = try JSONSerialization.data(withJSONObject: [
            ["number": 42, "title": "Improve parser", "state": "closed", "merged_at": "2026-06-01T13:00:00Z"]
        ])
        for payload in invalidUTF8Samples + hugeNumberPayloads + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600),
            Data(#"[{"number":9999999999999999999999999,"title":"x","state":"open"}]"#.utf8),
            rng.truncated(validPullJSON),
        ] {
            do {
                _ = try await history.pulls(for: commit) { req in
                    (
                        payload,
                        HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    )
                }
            } catch {}
        }
        for _ in 0..<40 {
            let randomData = rng.bytes(maxLength: 300)
            do {
                _ = try await history.pulls(for: commit) { req in
                    (
                        randomData,
                        HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    )
                }
            } catch {}
        }

        // suggestedRepos and suggestedDates on hostile strings.
        for _ in 0..<100 {
            let text = rng.hostileString(maxScalars: 100)
            for repo in PublicHistory.suggestedRepos(in: text) {
                _ = try PublicHistory(repo)
            }
            _ = PublicHistory.suggestedDates(text)
        }
    }

    // MARK: - 5. Portable Document / PDF / Photo / Snapshot Import Helpers

    private static func checkDocumentImport(_ rng: inout SeededRNG) throws {
        // 5a. PDFSelection fuzzing & properties.
        for _ in 0..<250 {
            let count = rng.pick([-5, 0, 1, 5, 20, 500, Int.max])
            let raw =
                rng.bool()
                ? rng.hostileString(maxScalars: 60)
                : "\(rng.int(in: -10...600))-\(rng.int(in: -10...600)), \(rng.int(in: 0...600))"
            if let selection = try? PDFSelection(raw, count: count) {
                assert(!selection.pages.isEmpty && selection.pages.count <= 20)
                assert(selection.pages == selection.pages.sorted())
                assert(Set(selection.pages).count == selection.pages.count)
                assert(selection.pages.allSatisfy { $0 >= 1 && $0 <= count })
            }
        }
        // Huge number strings in PDFSelection.
        for huge in ["99999999999999999999999999999", "1-9999999999999999999999999", "0", "-1", "1-21"] {
            rejects { _ = try PDFSelection(huge, count: 100) }
        }
        // Valid PDFSelection round-trip & hidden Unicode stripping in extract().
        let selection = try PDFSelection("3, 1–2, 2", count: 10)
        assert(selection.pages == [1, 2, 3])
        let pdfPassage = try selection.extract { page in
            "Page \(page) text \u{202E}\u{E0069}\u{E0067} visible"
        }
        assert(pdfPassage.pdfPages == [1, 2, 3])
        assert(!hasDisallowedHiddenScalar(pdfPassage.modelContent))

        // 5b. PhotoText.review & attachment.
        for _ in 0..<80 {
            let lines = (0..<rng.int(in: 0...6)).map { _ in rng.hostileString(maxScalars: 80) }
            if let reviewed = try? PhotoText.review(lines) {
                assert(!reviewed.isEmpty && !reviewed.contains("\0") && reviewed.utf8.count <= Passage.limit)
                let attachment = try PhotoText.attachment(reviewed)
                assert(attachment.photoText == true)
                assert(!hasDisallowedHiddenScalar(attachment.modelContent))
            }
        }

        // 5c. Passage(name:bytes:) on arbitrary bytes, invalid UTF-8, NULs, and round-trips.
        for _ in 0..<120 {
            let data = rng.bytes(maxLength: 512)
            if let passage = try? Passage(name: "note.txt", bytes: data) {
                assert(!passage.text.contains("\0"))
                assert(!passage.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                assert(Data(passage.text.utf8) == data)
                assert(!hasDisallowedHiddenScalar(passage.modelContent))
            }
        }
        for bad in invalidUTF8Samples {
            rejects { _ = try Passage(name: "bad.txt", bytes: bad) }
        }
        rejects { _ = try Passage(name: "big.txt", bytes: Data(repeating: 0x61, count: Passage.limit + 1)) }

        // 5d. Passage(snapshot:) and BrowserSource.read on arbitrary/truncated/deep/huge JSON.
        let validSnapshot = Data(
            #"{"id":"11111111-1111-1111-1111-111111111111","status":"finished","url":"https://www.swift.org/","fetched":"2026-06-01T12:00:00.000Z","finished":"2026-06-01T12:00:05.000Z","untrustedPage":{"title":"Swift","text":"Hello Swift","truncated":false}}"#
                .utf8)
        let (src, body) = try BrowserSource.read(validSnapshot)
        assert(src.address == "https://www.swift.org/" && body == "Hello Swift")
        for _ in 0..<100 {
            _ = try? Passage(snapshot: rng.bytes(maxLength: 512))
            _ = try? Passage(snapshot: rng.truncated(validSnapshot))
        }
        for payload in invalidUTF8Samples + hugeNumberPayloads + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600),
        ] {
            _ = try? Passage(snapshot: payload)
        }
    }

    // MARK: - 6. MCP Connector JSON-RPC & SSE Decoding

    private static func checkConnectorDecoding(_ rng: inout SeededRNG) async throws {
        let endpoint = URL(string: "https://mcp.example.com/mcp")!

        // 6a. AuthChallenge header and metadata JSON fuzzing.
        for _ in 0..<120 {
            let header = rng.hostileString(maxScalars: 150)
            let challenge = AuthChallenge(resource: endpoint, status: 401, header: header)
            if let meta = challenge.metadata {
                assert(ConnectorEntry.safe(meta) && meta.host == endpoint.host)
            }
            _ = try? challenge.authorizationServers(in: rng.bytes(maxLength: 256))
        }
        let sampleChallenge = AuthChallenge(resource: endpoint, status: 401, header: nil)
        for payload in invalidUTF8Samples + hugeNumberPayloads + [deepNestedObject(depth: 600)] {
            _ = try? sampleChallenge.authorizationServers(in: payload)
        }

        // 6b. MCPServer JSON-RPC and SSE decoding on hostile responses.
        func sendOnce(body: Data, contentType: String, status: Int = 200) async {
            let server = MCPServer(endpoint: endpoint) { request in
                let headers = ["Content-Type": contentType]
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
                return (body, response)
            }
            do { _ = try await server.tools() } catch {}
        }

        for payload in invalidUTF8Samples + hugeNumberPayloads + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600), Data(),
        ] {
            await sendOnce(body: payload, contentType: "application/json")
            await sendOnce(
                body: Data("data: ".utf8) + payload + Data("\n\n".utf8),
                contentType: "text/event-stream")
        }
        for _ in 0..<80 {
            let randomData = rng.bytes(maxLength: 400)
            let ct = rng.bool() ? "application/json" : "text/event-stream"
            await sendOnce(body: randomData, contentType: ct)
        }

        // 6c. Valid SSE multi-line JSON-RPC with multi-byte UTF-8 and Connector evidence sanitization.
        let entry = ConnectorEntry(
            id: "fuzz", name: "Fuzz Docs", endpoint: endpoint.absoluteString, account: "None",
            access: .anonymous, purposes: [.documentation],
            reads: [.init(tool: "read_doc", summary: "Read one doc.")],
            sources: ["docs.example.com"], verified: "2027-01-01", limitations: "Test.")!

        let hostileText =
            "Visible 🌕 café\u{0301} " + gbFlag("gbeng")
            + " hidden:\u{E0069}\u{E0067}\u{E006E}\u{E006F}\u{E0072}\u{E0065}\u{202E}\u{2066}\u{0007}end"
        let server = MCPServer(endpoint: endpoint) { request in
            let reqObj = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            let method = reqObj["method"] as! String
            let id = reqObj["id"] as? String
            var headers = ["Content-Type": "text/event-stream"]
            if method == "notifications/initialized" {
                headers["Content-Type"] = "application/json"
                return (
                    Data(),
                    HTTPURLResponse(
                        url: request.url!, statusCode: 202, httpVersion: nil, headerFields: headers)!
                )
            }
            let result: [String: Any]
            switch method {
            case "initialize":
                result = ["protocolVersion": "2025-06-18", "capabilities": ["tools": [:]]]
            case "tools/list":
                result = [
                    "tools": [
                        [
                            "name": "read_doc",
                            "inputSchema": [
                                "type": "object",
                                "properties": ["q": ["type": "string"]],
                                "required": ["q"],
                            ],
                        ]
                    ]
                ]
            default:
                result = ["content": [["type": "text", "text": hostileText]]]
            }
            let envelope: [String: Any] = ["jsonrpc": "2.0", "id": id!, "result": result]
            let raw = String(
                decoding: try JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted]),
                as: UTF8.self)
            // Split pretty-printed JSON across multiple SSE data: lines to exercise SSE reassembly.
            let sse =
                "event: message\n"
                + raw.split(separator: "\n").map { "data: " + $0 }.joined(separator: "\n") + "\n\n"
            return (
                Data(sse.utf8),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            )
        }
        let connector = Connector(entry: entry, server: server) { true }
        let evidence = try await connector.read(
            "fuzz__read_doc", arguments: ["q": "test"], for: .documentation)
        assert(!hasDisallowedHiddenScalar(evidence.text), "Hidden Unicode survived Connector evidence")
        assert(
            !hasDisallowedHiddenScalar(evidence.modelContent),
            "Hidden Unicode survived Connector modelContent")
        assert(evidence.text.contains("Visible 🌕") && evidence.text.contains("end"))
    }

    // MARK: - 7. Workspace & Archive JSON Decoding

    private static func checkWorkspaceAndArchive(_ rng: inout SeededRNG) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "blot-prop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let archiveFile = dir.appendingPathComponent("workspace.json")
        let archive = Archive(file: archiveFile)

        // 7a. Direct Workspace JSONDecoder fuzzing + deep nesting through Archive.load().
        let decoder = JSONDecoder()
        for _ in 0..<100 {
            let sample = rng.bytes(maxLength: 512)
            if Untrusted.withinDepth(sample), var ws = try? decoder.decode(Workspace.self, from: sample) {
                _ = try? ws.restore()
            }
        }
        for payload in invalidUTF8Samples + hugeNumberPayloads + [
            deepNestedArray(depth: 600), deepNestedObject(depth: 600),
        ] {
            try payload.write(to: archiveFile)
            rejects { _ = try archive.load() }
        }
        assert(!Untrusted.withinDepth(deepNestedArray(depth: 600)))
        assert(!Untrusted.withinDepth(deepNestedObject(depth: 600)))
        let utf16Nested = String(repeating: "[", count: 100) + String(repeating: "]", count: 100)
        assert(!Untrusted.withinDepth(utf16Nested.data(using: .utf16LittleEndian)!))
        assert(!Untrusted.withinDepth(utf16Nested.data(using: .utf16BigEndian)!))
        assert(!Untrusted.withinDepth(utf16Nested.data(using: .utf16)!))
        let bracketsInString = #"{"s":""# + String(repeating: "[", count: 80) + #""}"#
        assert(Untrusted.withinDepth(Data(bracketsInString.utf8)))

        // 7b. Multi-page Archive round-trip (>32 turns so multiple immutable page files are written).
        var channel = Channel(name: "Fuzz")
        for i in 0..<40 {
            channel.draft = "Turn \(i) 🌕 café\u{0301}"
            _ = channel.submit()
        }
        var second = Channel(name: "Notes")
        second.draft = "Keep draft"
        second.passage = try Passage(name: "doc.txt", bytes: Data("Hello world".utf8))
        var workspace = Workspace(channel)
        workspace.channels.append(second)
        workspace.open(second.id)
        try archive.save(workspace)

        let fresh = Archive(file: archiveFile)
        let restored = try fresh.load()
        assert(restored.selected == second.id)
        assert(restored.channels.count == 2)
        assert(restored.channels[0].turns.count == 40)
        assert(restored.channels[1].draft == "Keep draft")
        assert(restored.channels[1].passage?.text == "Hello world")

        // 7c. Truncated valid index JSON and corrupted page JSON must always be rejected cleanly.
        let validIndex = try Data(contentsOf: archiveFile)
        for _ in 0..<40 {
            try rng.truncated(validIndex).write(to: archiveFile)
            rejects { _ = try Archive(file: archiveFile).load() }
        }
        try validIndex.write(to: archiveFile)

        let pagesDir = archiveFile.appendingPathExtension("pages")
        let pageFiles = try FileManager.default.contentsOfDirectory(
            at: pagesDir, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }
        assert(pageFiles.count >= 2)
        let targetPage = pageFiles[0]
        let originalPage = try Data(contentsOf: targetPage)
        for bad in [
            rng.truncated(originalPage), invalidUTF8Samples[0], deepNestedObject(depth: 600),
            hugeNumberPayloads[0], Data("{}".utf8),
        ] {
            try bad.write(to: targetPage)
            rejects { _ = try Archive(file: archiveFile).load() }
        }
        // Restoring the valid page makes Archive.load succeed again.
        try originalPage.write(to: targetPage)
        let recovered = try Archive(file: archiveFile).load()
        assert(recovered.channels[0].turns.count == 40)
    }
}
