import Foundation
import Security

struct GrokKeychain: GrokKeyStorage {
    let slot: AccountSlot

    private func query(_ kind: GrokKeyKind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.nrempel.blot." + kind.route.providerID + "." + kind.rawValue,
            kSecAttrAccount as String: slot.key,
            kSecAttrSynchronizable as String: false,
        ]
    }

    func load(_ kind: GrokKeyKind) throws -> String? {
        var lookup = query(kind)
        lookup[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data,
            let key = String(data: data, encoding: .utf8)
        else { throw Problem("Unlock Keychain and try again.") }
        return key
    }

    func save(_ key: String, as kind: GrokKeyKind) throws {
        let lookup = query(kind)
        let values: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(lookup as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(lookup.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Couldn’t save the Grok key to Keychain.") }
    }

    func delete(_ kind: GrokKeyKind) throws {
        let status = SecItemDelete(query(kind) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Problem("Couldn’t delete the Grok key from Keychain.")
        }
    }
}
