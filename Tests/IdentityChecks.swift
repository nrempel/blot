import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Test-only issuer. No private key, ID token or network request leaves the test.
private func openssl(_ arguments: [String], input: Data = Data()) throws -> Data {
    let process = Process()
    let stdin = Pipe()
    let stdout = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
    process.arguments = arguments
    process.standardInput = stdin
    process.standardOutput = stdout
    process.standardError = FileHandle.nullDevice
    try process.run()
    stdin.fileHandleForWriting.write(input)
    stdin.fileHandleForWriting.closeFile()
    let result = stdout.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Problem.invalid }
    return result
}

#if os(Linux)
    // macOS exercises the same Security.framework implementation as iPhone.
    extension Identity {
        static func verifySignature(der: Data, signed: Data, signature: Data) throws {
            let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(
                at: path, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: path) }
            let key = path.appendingPathComponent("public.pem")
            let proof = path.appendingPathComponent("signature")
            try openssl(["rsa", "-RSAPublicKey_in", "-inform", "DER", "-pubout"], input: der).write(to: key)
            try signature.write(to: proof)
            _ = try openssl(
                ["dgst", "-sha256", "-verify", key.path, "-signature", proof.path], input: signed)
        }
    }
#endif

struct TestIssuer {
    private let key: URL
    let keys: Data

    init(folder: URL) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        key = folder.appendingPathComponent("temporary.pem")
        _ = try openssl(["genrsa", "-out", key.path, "2048"])
        let output = try openssl(["rsa", "-in", key.path, "-modulus", "-noout"])
        let hex = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard hex.hasPrefix("Modulus="), hex.count == 520 else { throw Problem.invalid }
        var bytes = Data()
        var digits = hex.dropFirst(8)
        while !digits.isEmpty {
            guard let byte = UInt8(digits.prefix(2), radix: 16) else { throw Problem.invalid }
            bytes.append(byte)
            digits = digits.dropFirst(2)
        }
        let row = [
            "kid": "test-only", "kty": "RSA", "use": "sig", "alg": "RS256", "e": "AQAB",
            "n": bytes.urlEncoded,
        ]
        keys = try JSONSerialization.data(withJSONObject: ["keys": [row]])
    }

    func sign(_ nonce: String, replacing values: [String: Any] = [:]) throws -> String {
        let now = Int(Date().timeIntervalSince1970)
        let claims: [String: Any] = [
            "iss": "https://auth.openai.com", "aud": "issued", "sub": "subject",
            "email": "Example", "exp": now + 300, "iat": now, "nonce": nonce,
        ]
        let header = Data(#"{"kid":"test-only","alg":"RS256"}"#.utf8).urlEncoded
        let payload = try JSONSerialization.data(withJSONObject: claims.merging(values) { _, new in new })
        let message = header + "." + payload.urlEncoded
        let signature = try openssl(["dgst", "-sha256", "-sign", key.path], input: Data(message.utf8))
        return message + "." + signature.urlEncoded
    }

    func read(_ request: URLRequest) async throws -> (Data, URLResponse) {
        assert(request.url?.absoluteString == "https://auth.openai.com/.well-known/jwks.json")
        assert(request.httpMethod == "GET" && request.value(forHTTPHeaderField: "Authorization") == nil)
        return (keys, InferenceChecks.response(request, 200))
    }

    private func checkKeyRecovery() async throws {
        for (status, headers, seconds) in [
            (503, [:], 1), (502, ["Retry-After": "2"], 2), (429, ["Retry-After": "3"], 3),
            (429, [:], 0), (503, ["Retry-After": "4"], 0), (503, ["Retry-After": "bad"], 0),
            (500, ["x-should-retry": "false"], 0), (501, [:], 0), (401, [:], 0),
        ] {
            var reads = 0
            var waits = [Int]()
            do {
                let data = try await Identity.signingKeys(
                    read: { request in
                        reads += 1
                        if reads == 2 { return try await self.read(request) }
                        return (
                            Data(),
                            HTTPURLResponse(
                                url: request.url!, statusCode: status,
                                httpVersion: nil, headerFields: headers)!
                        )
                    }, wait: { waits.append($0) })
                assert(seconds > 0 && data == keys)
            } catch {
                assert(seconds == 0)
                if status == 401 {
                    assert(error is Problem)
                } else {
                    assert(error is AuthorizationUnavailable)
                }
            }
            assert(reads == (seconds > 0 ? 2 : 1) && waits == (seconds > 0 ? [seconds] : []))
        }
        for code in [
            URLError.Code.networkConnectionLost, .timedOut, .cancelled, .notConnectedToInternet,
            .serverCertificateUntrusted,
        ] {
            var reads = 0
            do {
                _ = try await Identity.signingKeys(
                    read: { _ in
                        reads += 1
                        throw URLError(code)
                    }, wait: { assert($0 == 1) })
                fatalError()
            } catch let error as URLError { assert(error.code == code) }
            assert(reads == ([.networkConnectionLost, .timedOut].contains(code) ? 2 : 1))
        }
        var reads = 0
        do {
            _ = try await Identity.signingKeys(
                read: { request in
                    reads += 1
                    return (Data(), InferenceChecks.response(request, 503))
                }, wait: { _ in throw CancellationError() })
            fatalError()
        } catch is CancellationError {}
        assert(reads == 1)
        print("Signing key transport respects retry bounds, cancellation, throttling and certificate errors")
    }

    func check() async throws {
        try await checkKeyRecovery()
        let valid = try sign("fresh", replacing: ["aud": ["issued"], "azp": "issued"])
        let identity = try await Identity.verify(valid, client: "issued", nonce: "fresh", read: read)
        assert(identity.sub == "subject" && identity.email == "Example")
        do {
            _ = try await Identity.verify(valid, client: "issued", nonce: "fresh") { request in
                (self.keys, InferenceChecks.response(request, 429))
            }
            fatalError("Accepted a throttled signing key response")
        } catch let failure as AuthorizationUnavailable { assert(failure.throttled) }
        let wrong: [[String: Any]] = [
            ["aud": "other"], ["aud": ["issued", "other"]], ["azp": "other"],
            ["iss": "https://example.org"], ["nonce": "old"], ["exp": 1], ["sub": ""],
        ]
        var invalid = try wrong.map { try sign("fresh", replacing: $0) }
        var parts = valid.components(separatedBy: ".")
        parts[1] = try sign("fresh", replacing: ["sub": "different"]).components(separatedBy: ".")[1]
        invalid.append(parts.joined(separator: "."))
        for token in invalid {
            do {
                _ = try await Identity.verify(token, client: "issued", nonce: "fresh", read: read)
                fatalError("Unexpected identity accepted")
            } catch is Problem {}
        }
        print("Disposable signed identity, issuer, audience, nonce, expiry and signature checks passed")
    }
}

/// Opt-in interoperability check. Only public, fixed, credential-free GETs.
/// No account, browser, dynamic registration, token exchange or revocation.
enum PublicIdentityCheck {
    static func run() async throws {
        func get(_ url: URL) async throws -> Data {
            let (data, response) = try await NoRedirect.session.data(
                for: URLRequest(url: url, timeoutInterval: 15))
            guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw Problem("OpenAI public metadata was unavailable. No sign-in was attempted.")
            }
            return data
        }
        let metadata = try await get(ChatGPTIdentity.discovery)
        guard let document = try JSONSerialization.jsonObject(with: metadata) as? [String: Any],
            document["issuer"] as? String == ChatGPTIdentity.issuer,
            document["authorization_endpoint"] as? String == ChatGPTIdentity.authorization.absoluteString,
            document["token_endpoint"] as? String == ChatGPTIdentity.token.absoluteString,
            document["jwks_uri"] as? String == ChatGPTIdentity.keys.absoluteString,
            (document["code_challenge_methods_supported"] as? [String])?.contains("S256") == true,
            (document["id_token_signing_alg_values_supported"] as? [String])?.contains("RS256") == true,
            (try? ChatGPTIdentity.revocation(in: metadata)) != nil
        else { throw Problem("Check Blot’s configuration against OpenAI’s published sign-in metadata.") }
        let published = try await Identity.signingKeys { request in
            guard request.httpMethod == "GET", request.url == ChatGPTIdentity.keys,
                request.value(forHTTPHeaderField: "Authorization") == nil, request.httpBody == nil
            else { throw Problem.invalid }
            return try await NoRedirect.session.data(for: request)
        }
        let keys = try JSONDecoder().decode(Identity.Keys.self, from: published).keys
        guard Set(keys.map(\.kid)).count == keys.count, keys.contains(where: \.supportsVerification) else {
            throw Problem("No compatible, unambiguous OpenAI signing key was found.")
        }
        print(
            "Public OpenAI discovery, PKCE method, revocation destination and signing key metadata matched. No account access tested."
        )
    }
}
