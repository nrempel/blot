import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Security)
    import Security
#endif

extension Data {
    var urlEncoded: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init(urlEncoded value: String) throws {
        let padded =
            value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            + String(repeating: "=", count: (4 - value.count % 4) % 4)
        guard let data = Data(base64Encoded: padded) else { throw Problem.invalid }
        self = data
    }
}

/// Identity claims become available to the session only after verification.
struct Identity {
    private struct Claims: Decodable {
        let iss: String
        let aud: Audience
        let azp: String?
        let exp: Double
        let iat: Double
        let nonce: String
        let sub: String
        let email: String?
    }

    // OIDC permits a single audience to be encoded as a JSON array. Blot
    // trusts only its own registered client, never an additional audience.
    private struct Audience: Decodable {
        let client: String
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let single = try? value.decode(String.self) {
                client = single
            } else {
                let array = try value.decode([String].self)
                guard array.count == 1 else { throw Problem.invalid }
                client = array[0]
            }
        }
    }

    let sub: String
    let email: String?

    struct Keys: Decodable {
        struct Key: Decodable {
            let kid, kty: String
            let n, e, alg, use: String?
            var supportsVerification: Bool {
                !kid.isEmpty && kty == "RSA" && (alg == nil || alg == "RS256")
                    && (use == nil || use == "sig") && n?.isEmpty == false && e?.isEmpty == false
            }
        }
        let keys: [Key]
    }

    /// Only the public GET may repeat after the one-use code has been exchanged.
    /// Keep parsing and signature validation outside the transport retry.
    static func signingKeys(
        read: (URLRequest) async throws -> (Data, URLResponse),
        wait: (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) async throws -> Data {
        let request = URLRequest(url: ChatGPTIdentity.keys, timeoutInterval: 12)
        for attempt in 0...1 {
            try Task.checkCancellation()
            let result: (Data, URLResponse)
            do {
                result = try await read(request)
            } catch let error as URLError
                where attempt == 0
                && [.timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed].contains(
                    error.code)
            {
                try Task.checkCancellation()
                try await wait(1)
                continue
            }
            try Task.checkCancellation()
            guard let http = result.1 as? HTTPURLResponse, http.url == request.url else {
                throw Problem.invalid
            }
            if http.statusCode == 200 { return result.0 }
            do {
                try AuthorizationUnavailable.check(http)
                throw Problem.invalid
            } catch let failure as AuthorizationUnavailable {
                guard attempt == 0, [429, 500, 502, 503, 504].contains(http.statusCode),
                    http.value(forHTTPHeaderField: "x-should-retry")?.lowercased() != "false"
                else { throw failure }
                if http.value(forHTTPHeaderField: "Retry-After") != nil || failure.throttled {
                    guard let seconds = failure.retryAfter, seconds <= 3 else { throw failure }
                    try await wait(seconds)
                } else {
                    try await wait(1)
                }
            }
        }
        throw Problem.invalid
    }

    static func verify(
        _ jwt: String, client: String, nonce: String,
        read: (URLRequest) async throws -> (Data, URLResponse) = {
            try await NoRedirect.session.data(for: $0)
        }
    ) async throws -> Identity {
        struct Header: Decodable { let kid, alg: String }
        let parts = jwt.components(separatedBy: ".")
        guard parts.count == 3, !client.isEmpty, !nonce.isEmpty else { throw Problem.invalid }
        let header = try JSONDecoder().decode(Header.self, from: Data(urlEncoded: parts[0]))
        guard header.alg == "RS256", !header.kid.isEmpty else { throw Problem.invalid }
        let data = try await signingKeys(read: read)
        let keys = try JSONDecoder().decode(Keys.self, from: data).keys.filter { $0.kid == header.kid }
        guard keys.count == 1, let key = keys.first, key.supportsVerification,
            let modulus = key.n, let exponent = key.e
        else { throw Problem.invalid }

        // SecKey imports RSA public keys as a PKCS#1 DER sequence of two positive integers.
        func field(_ tag: UInt8, _ bytes: Data) -> Data {
            let count = bytes.count
            let length: [UInt8] =
                count < 128
                ? [UInt8(count)]
                : count < 256 ? [129, UInt8(count)] : [130, UInt8(count >> 8), UInt8(count & 255)]
            return Data([tag] + length) + bytes
        }
        func integer(_ encoded: String) throws -> Data {
            var bytes = try Data(urlEncoded: encoded)
            guard let first = bytes.first, bytes.count <= 1024 else { throw Problem.invalid }
            if first >= 128 { bytes.insert(0, at: 0) }
            return field(2, bytes)
        }
        let der = try field(48, integer(modulus) + integer(exponent))
        let signature = try Data(urlEncoded: parts[2])
        let signed = Data(parts.prefix(2).joined(separator: ".").utf8)
        try verifySignature(der: der, signed: signed, signature: signature)
        let identity = try JSONDecoder().decode(Claims.self, from: Data(urlEncoded: parts[1]))
        let now = Date().timeIntervalSince1970
        guard identity.iss == ChatGPTIdentity.issuer, identity.aud.client == client,
            identity.azp == nil || identity.azp == client, identity.iat < identity.exp,
            identity.exp > now, identity.iat <= now + 60, identity.nonce == nonce,
            !identity.sub.isEmpty
        else { throw Problem.invalid }
        return Identity(sub: identity.sub, email: identity.email)
    }

    #if canImport(Security)
        private static func verifySignature(der: Data, signed: Data, signature: Data) throws {
            let attributes =
                [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
                as CFDictionary
            guard let publicKey = SecKeyCreateWithData(der as CFData, attributes, nil),
                SecKeyVerifySignature(
                    publicKey, .rsaSignatureMessagePKCS1v15SHA256,
                    signed as CFData, signature as CFData, nil)
            else { throw Problem.invalid }
        }
    #endif
}
