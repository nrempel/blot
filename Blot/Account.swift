import CryptoKit
import Foundation
import Security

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

struct Attempt {
    let registration: String?
    let host: String
    let state = UUID().uuidString
    let nonce = UUID().uuidString
    let verifier = UUID().uuidString + UUID().uuidString
    let redirect: String
    let askAgain: Bool
    let identityHint: String?

    func authorization() throws -> URL {
        var url = URLComponents(string: "https://auth.openai.com/api/accounts/authorize")!
        var fields = [
            "client_id": registration ?? "dynamic_agent_client", "ext_agent_host_id": host,
            "response_type": "code", "redirect_uri": redirect, "state": state, "nonce": nonce,
            "resource": "https://api.openai.com/v1", "code_challenge_method": "S256",
            "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).urlEncoded,
            "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
        ]
        if registration == nil { fields["agent_name_hint"] = "Blot" }
        if askAgain { fields["prompt"] = "consent" }
        if registration != nil, let identityHint { fields["id_token_hint"] = identityHint }
        url.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let result = url.url else { throw Problem.invalid }
        return result
    }
}

private struct Identity: Decodable {
    let iss: String
    let aud: String
    let exp: Double
    let iat: Double
    let nonce: String
    let sub: String
    let email: String?

    static func verify(_ jwt: String, client: String, nonce: String) async throws -> Identity {
        struct Header: Decodable { let kid, alg: String }
        struct Keys: Decodable {
            struct Key: Decodable {
                let kid, kty: String
                let n, e, alg, use: String?
            }
            let keys: [Key]
        }
        let parts = jwt.components(separatedBy: ".")
        guard parts.count == 3 else { throw Problem.invalid }
        let header = try JSONDecoder().decode(Header.self, from: Data(urlEncoded: parts[0]))
        guard header.alg == "RS256", !header.kid.isEmpty else { throw Problem.invalid }
        let (data, response) = try await NoRedirect.session.data(
            from:
                URL(string: "https://auth.openai.com/.well-known/jwks.json")!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.invalid }
        let keys = try JSONDecoder().decode(Keys.self, from: data).keys.filter { $0.kid == header.kid }
        guard keys.count == 1, let key = keys.first, key.kty == "RSA",
            key.alg == nil || key.alg == "RS256", key.use == nil || key.use == "sig",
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
        let attributes =
            [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
        let signature = try Data(urlEncoded: parts[2])
        let signed = Data(parts.prefix(2).joined(separator: ".").utf8)
        guard let publicKey = SecKeyCreateWithData(der as CFData, attributes, nil),
            SecKeyVerifySignature(
                publicKey, .rsaSignatureMessagePKCS1v15SHA256,
                signed as CFData, signature as CFData, nil)
        else { throw Problem.invalid }
        let identity = try JSONDecoder().decode(Self.self, from: Data(urlEncoded: parts[1]))
        let now = Date().timeIntervalSince1970
        guard identity.iss == "https://auth.openai.com", identity.aud == client,
            identity.exp > now, identity.iat <= now + 60, identity.nonce == nonce,
            !identity.sub.isEmpty
        else { throw Problem.invalid }
        return identity
    }
}

private struct Tokens: Codable {
    let access_token: String
    let refresh_token: String?
    let id_token: String?
    let expires_in: Double
    let token_type: String
    let scope: String?
    var saved: Date?

    enum CodingKeys: String, CodingKey {
        case access_token, refresh_token, id_token, expires_in, token_type, scope
        case saved
    }

    static func exchange(_ fields: [String: String]) async throws -> Tokens {
        let url = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
        let (data, response) = try await post(
            url, fields.merging(["resource": "https://api.openai.com/v1"]) { a, _ in a })
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let nested = fields?["error"] as? [String: Any]
            let code = fields?["error"] as? String ?? nested?["code"] as? String
            if let reason = AccessFailure.classify(
                code: code, status: (response as? HTTPURLResponse)?.statusCode)
            {
                throw reason
            }
            throw Problem("Couldn’t renew authorization. Try signing in again.")
        }
        var result = try JSONDecoder().decode(Self.self, from: data)
        result.saved = Date()
        guard result.token_type.lowercased() == "bearer", !result.access_token.isEmpty else {
            throw Problem.invalid
        }
        return result
    }

    static func post(_ url: URL, _ fields: [String: String]) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(
            fields.map { key, value in
                key + "=" + (value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            }.joined(separator: "&").utf8)
        return try await NoRedirect.session.data(for: request)
    }
}

private struct Registration: Codable {
    var host = "urn:uuid:" + UUID().uuidString.lowercased()
    var client: String?
    var subject: String?
    var label: String?
    var tokens: Tokens?
    var scope = ""
    var hint: String?
    var needsConsent: Bool?
    var partition: UUID?
    var owner: UUID?
    var number: Int?

    var slot: AccountSlot { AccountSlot(id: partition) }

    static func saved() throws -> [Registration] {
        var list = query(for: .primary)
        list.removeValue(forKey: kSecAttrAccount as String)
        list[kSecReturnAttributes as String] = true
        list[kSecMatchLimit as String] = kSecMatchLimitAll
        var value: CFTypeRef?
        let status = SecItemCopyMatching(list as CFDictionary, &value)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = value as? [[String: Any]] else {
            throw Problem("Unlock Keychain to view accounts.")
        }
        return try items.compactMap { attributes -> Registration? in
            guard let key = attributes[kSecAttrAccount as String] as? String else { return nil }
            if key == AccountSlot.primary.key { return try load(.primary) }
            guard let id = UUID(uuidString: key) else { return nil }
            return try load(AccountSlot(id: id))
        }
    }

    static func query(for slot: AccountSlot) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.nrempel.blot.chatgpt",
            kSecAttrAccount as String: slot.key,
        ]
    }

    static func load(_ slot: AccountSlot) throws -> Registration {
        var query = Self.query(for: slot)
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound {
            if slot == .primary {
                let fresh = Registration()
                try fresh.save()
                return fresh
            }
            // Pending registrations stay in memory until identity validation.
            let host = try load(.primary).host
            return Registration(host: host, partition: slot.id)
        }
        guard status == errSecSuccess, let data = value as? Data else {
            throw Problem("Unlock Keychain and try again.")
        }
        let registration = try JSONDecoder().decode(Self.self, from: data)
        guard registration.slot == slot else { throw Problem.invalid }
        return registration
    }

    func save() throws {
        let query = Self.query(for: slot)
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(self),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, b in b } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Couldn’t save credentials to Keychain.") }
    }

    mutating func install(_ next: Tokens) throws {
        scope = next.scope ?? scope
        guard Grant.permitsInference(scope) else {
            needsConsent = true
            hint = nil
            tokens = nil
            try save()
            throw Problem.denied
        }
        guard next.refresh_token?.isEmpty == false else { throw Problem.login }
        needsConsent = false
        tokens = next
        try save()
    }
}

struct SavedAccount: Identifiable {
    let id: AccountSlot
    let label: String
    let number: Int
    let signedIn: Bool
}

actor Account {
    nonisolated let slot: AccountSlot

    init(slot: AccountSlot = .primary) { self.slot = slot }

    func profiles() throws -> [SavedAccount] {
        try Registration.saved().compactMap { registration -> SavedAccount? in
            guard registration.client != nil, let label = registration.label else { return nil }
            return SavedAccount(
                id: registration.slot, label: label, number: registration.number ?? 1,
                signedIn: registration.tokens != nil)
        }.sorted { $0.number < $1.number }
    }

    /// Match Keychain and history with a local random identifier, never email or OAuth data.
    func owner() throws -> UUID? {
        var record = try Registration.load(slot)
        guard record.subject != nil else { return nil }
        if record.owner == nil {
            record.owner = UUID()
            try record.save()
        }
        return record.owner
    }

    private var renewal: Task<String, Error>?
    private var epoch = UUID()

    func label() throws -> String? {
        let record = try Registration.load(slot)
        return record.tokens == nil ? nil : record.label
    }

    func begin(redirect: String) throws -> Attempt {
        let record = try Registration.load(slot)
        return Attempt(
            registration: record.client, host: record.host, redirect: redirect,
            askAgain: record.needsConsent == true, identityHint: record.hint)
    }

    func finish(_ attempt: Attempt, _ callback: Callback) async throws -> String {
        let generation = epoch
        let result = try await Tokens.exchange([
            "grant_type": "authorization_code", "client_id": callback.client,
            "code": callback.code, "code_verifier": attempt.verifier, "redirect_uri": attempt.redirect,
        ])
        guard let jwt = result.id_token else { throw Problem.invalid }
        let user = try await Identity.verify(jwt, client: callback.client, nonce: attempt.nonce)
        try Task.checkCancellation()
        var record = try Registration.load(slot)
        guard generation == epoch, record.client == attempt.registration, record.host == attempt.host,
            record.subject == nil || record.subject == user.sub
        else { throw Problem.invalid }
        let registrations = try Registration.saved()
        guard !registrations.contains(where: { $0.client == callback.client && $0.slot != slot }) else {
            throw Problem("This workspace is already saved. Choose its existing account.")
        }
        if record.number == nil {
            record.number = slot == .primary ? 1 : 1 + (registrations.compactMap(\.number).max() ?? 1)
        }
        if record.owner == nil { record.owner = UUID() }
        record.client = callback.client
        record.subject = user.sub
        record.label = user.email ?? "ChatGPT"
        record.hint = jwt
        record.scope = ""
        try record.install(result)
        return record.label ?? "ChatGPT"
    }

    func access() async throws -> String {
        if let renewal { return try await renewal.value }
        let record = try Registration.load(slot)
        guard Grant.permitsInference(record.scope), let tokens = record.tokens, let client = record.client,
            let refresh = tokens.refresh_token
        else { throw Problem.login }
        if let saved = tokens.saved,
            saved.addingTimeInterval(tokens.expires_in) > Date().addingTimeInterval(30)
        {
            return tokens.access_token
        }
        let generation = epoch
        let task = Task<String, Error> {
            var updated = record
            let next: Tokens
            do {
                next = try await Tokens.exchange([
                    "grant_type": "refresh_token", "refresh_token": refresh,
                    "client_id": client,
                ])
            } catch let failure as AccessFailure {
                if failure == .revoked && generation == epoch {
                    updated.tokens = nil
                    updated.hint = nil
                    try updated.save()
                }
                throw failure.problem
            }
            guard generation == epoch else { throw Problem.login }
            try updated.install(next)
            return next.access_token
        }
        renewal = task
        defer { renewal = nil }
        return try await task.value
    }

    func disconnect() async throws {
        if let renewal { _ = await renewal.result }
        epoch = UUID()
        var record = try Registration.load(slot)
        let refresh = record.tokens?.refresh_token
        record.tokens = nil
        record.hint = nil
        record.scope = ""
        try record.save()
        guard let refresh, let client = record.client else { return }
        let (data, _) = try await NoRedirect.session.data(
            from:
                URL(string: "https://auth.openai.com/.well-known/openid-configuration")!)
        let config = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let address = config?["revocation_endpoint"] as? String, let url = URL(string: address),
            url.scheme == "https", url.host == "auth.openai.com"
        else { throw Problem.invalid }
        let (_, response) = try await Tokens.post(
            url,
            [
                "client_id": client, "token": refresh,
                "token_type_hint": "refresh_token",
            ])
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.invalid }
    }
}
