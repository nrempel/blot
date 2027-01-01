import CryptoKit
import Foundation
import Security

extension Attempt {
    func authorization() throws -> URL {
        try authorization(challenge: Data(SHA256.hash(data: Data(verifier.utf8))).urlEncoded)
    }
}

extension Registration {
    fileprivate static func saved() throws -> [Registration] {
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

    fileprivate static func query(for slot: AccountSlot) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.nrempel.blot.chatgpt",
            kSecAttrAccount as String: slot.key,
        ]
    }

    fileprivate static func load(_ slot: AccountSlot) throws -> Registration {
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

    fileprivate func save() throws {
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

}

struct Account: Sendable {
    private static let sessions = Sessions(
        load: Registration.load, save: { try $0.save() },
        refresh: { client, refresh in
            try await TokenExchange.refresh(client: client, secret: refresh).perform()
        },
        revoke: { client, refresh in
            try await Tokens.revoke(client: client, refresh: refresh) {
                try await NoRedirect.session.data(for: $0)
            }
        })

    let slot: AccountSlot

    init(slot: AccountSlot = .primary) { self.slot = slot }

    func access() async throws -> String { try await Self.sessions.access(slot) }
    func disconnect() async throws { try await Self.sessions.disconnect(slot) }
    func disconnectSaved(_ profile: SavedAccount) async throws {
        if profile.requiresSignIn {
            try await Self.sessions.disconnectInterrupted(profile)
        } else {
            try await Self.sessions.disconnectSaved(profile, excluding: slot)
        }
    }
    func profiles() async throws -> [SavedAccount] { try await Self.sessions.profiles() }
    func owner() async throws -> UUID? { try await Self.sessions.owner(slot) }
    func status() async throws -> AccountStatus { try await Self.sessions.status(slot) }
    func begin(redirect: String) async throws -> Attempt {
        _ = try await Self.sessions.status(slot)
        return try await Self.sessions.begin(slot, redirect: redirect)
    }
    func abandonAuthorization(state: String) async {
        await Self.sessions.abandonAuthorization(slot, state: state)
    }
    func finish(_ attempt: Attempt, _ callback: Callback) async throws -> String {
        try await Self.sessions.finish(
            slot, attempt, callback,
            exchange: { try await $0.perform() },
            verify: { jwt, client, nonce in
                let identity = try await Identity.verify(jwt, client: client, nonce: nonce)
                return (identity.sub, identity.email)
            }, saved: Registration.saved)
    }
}

extension Sessions {
    fileprivate func profiles() throws -> [SavedAccount] {
        try Registration.saved().compactMap { SavedAccount(displayRecord($0)) }.sorted {
            $0.number < $1.number
        }
    }

    /// Match Keychain and history with a local random identifier, never email or OAuth data.
    fileprivate func owner(_ slot: AccountSlot) throws -> UUID? {
        var record = try Registration.load(slot)
        guard record.subject != nil else { return nil }
        if record.owner == nil {
            record.owner = UUID()
            try record.save()
        }
        return record.owner
    }
}
