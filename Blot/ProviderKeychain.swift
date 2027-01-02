import Foundation
import Security

/// Single device-local Keychain store for every model provider and key kind.
/// - OpenAI reads and writes the existing Agents API key item (`com.nrempel.blot.agents-api`
///   with `.test-server` suffix) so existing users keep their saved key.
/// - Every other provider uses `com.nrempel.blot.<providerID>.<kind>` (with `.test-server` suffix).
/// - All items use `ThisDeviceOnly` and `kSecAttrSynchronizable = false`; keys are never synced,
///   logged, exported, or sent to a model.
struct KeychainProviderStorage: ProviderKeyStorage {
    let slot: AccountSlot
    let testServer: Bool

    init(slot: AccountSlot = .primary, testServer: Bool = false) {
        self.slot = slot
        self.testServer = testServer
    }

    private var openAIKeychain: ComputerKeychain {
        ComputerKeychain(slot: slot, testServer: testServer)
    }

    private func serviceName(for provider: ProviderID, kind: ProviderKeyKind) -> String {
        let base = "com.nrempel.blot.\(provider.rawValue).\(kind.rawValue)"
        return testServer ? base + ".test-server" : base
    }

    private func query(for provider: ProviderID, kind: ProviderKeyKind) -> [String: Any] {
        var account = slot.key
        #if DEBUG
            if testServer, let id = ProcessInfo.processInfo.environment["BLOT_UI_TEST"].flatMap(UUID.init) {
                account += "." + id.uuidString
            }
        #endif
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName(for: provider, kind: kind),
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
    }

    func load(_ provider: ProviderID, kind: ProviderKeyKind) throws -> ProviderCredentialRecord? {
        if provider == .openai {
            guard let credential = try openAIKeychain.load() else { return nil }
            let label =
                credential.identity.organization
                ?? credential.identity.project
                ?? (testServer ? "Test server · not OpenAI" : "Connected on this iPhone")
            return ProviderCredentialRecord(
                provider: .openai, kind: .api, key: credential.key,
                accountLabel: label, isFixture: testServer)
        }
        var lookup = query(for: provider, kind: kind)
        lookup[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw Problem("Unlock Keychain to check saved \(provider.displayName) keys.")
        }
        return try JSONDecoder().decode(ProviderCredentialRecord.self, from: data)
    }

    func save(_ record: ProviderCredentialRecord) throws {
        if record.provider == .openai {
            try openAIKeychain.save(
                ComputerCredential(
                    key: record.key,
                    identity: KeyIdentity(organization: record.accountLabel, project: nil)))
            return
        }
        let lookup = query(for: record.provider, kind: record.kind)
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(record),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(lookup as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(lookup.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw Problem("Couldn’t save the \(record.provider.displayName) key to Keychain.")
        }
    }

    func delete(_ provider: ProviderID, kind: ProviderKeyKind) throws {
        if provider == .openai {
            try openAIKeychain.delete()
            return
        }
        let status = SecItemDelete(query(for: provider, kind: kind) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Problem("Couldn’t remove the \(provider.displayName) key from Keychain.")
        }
    }
}

/// Manages per-provider API key state for Accounts, Add Key, and the Model Picker.
/// Delegates OpenAI validation to `ComputerCenter` when bound, while reading/writing the same
/// Keychain item (`com.nrempel.blot.agents-api`) so existing saved OpenAI keys always show connected.
@MainActor final class ProviderAccountCenter: ObservableObject {
    @Published private(set) var connected: [ProviderID: ProviderAccountSummary] = [:]
    private let storage: any ProviderKeyStorage
    private let validator: any ProviderKeyValidating
    private let fixtureMode: Bool
    private weak var boundComputers: ComputerCenter?

    static func app(arguments: [String] = ProcessInfo.processInfo.arguments) -> ProviderAccountCenter {
        #if DEBUG
            let uiTest = ProcessInfo.processInfo.environment["BLOT_UI_TEST"]
            let testServer = arguments.contains("--computer-test-server")
            let fixtureMode =
                testServer
                || arguments.contains("--multimodel-fixtures")
                || arguments.contains("--tour")
                || uiTest != nil
            if let uiTest {
                // Keep UI tests isolated in memory so keys never leak across simulator runs.
                let storage = MemoryProviderKeyStorage()
                let center = ProviderAccountCenter(
                    storage: storage,
                    validator: FixtureProviderKeyValidator(testServer: testServer),
                    fixtureMode: true)
                if arguments.contains("--multimodel-connected") {
                    try? storage.save(
                        ProviderCredentialRecord(
                            provider: .claude, kind: .api, key: "sk-ant-fixture-00000000",
                            accountLabel: "Fixture account · …0000", isFixture: true))
                    try? storage.save(
                        ProviderCredentialRecord(
                            provider: .grok, kind: .chat, key: "xai-fixture-00000000",
                            accountLabel: "Chat · Fixture account · …0000", isFixture: true))
                    center.reload(computers: nil)
                }
                _ = uiTest
                return center
            }
            return ProviderAccountCenter(
                storage: KeychainProviderStorage(testServer: testServer),
                validator: FixtureProviderKeyValidator(testServer: testServer),
                fixtureMode: fixtureMode)
        #else
            return ProviderAccountCenter(
                storage: KeychainProviderStorage(testServer: false),
                validator: FixtureProviderKeyValidator(testServer: false),
                fixtureMode: false)
        #endif
    }

    init(
        storage: any ProviderKeyStorage,
        validator: any ProviderKeyValidating,
        fixtureMode: Bool
    ) {
        self.storage = storage
        self.validator = validator
        self.fixtureMode = fixtureMode
        reload(computers: nil)
    }

    var isFixtureMode: Bool { fixtureMode }

    func bind(computers: ComputerCenter?) {
        boundComputers = computers
        reload(computers: computers)
    }

    func reload() {
        reload(computers: boundComputers)
    }

    func connect(_ provider: ProviderID, key: String) async -> ProviderKeyValidationState {
        await connect(key: key, provider: provider, computers: boundComputers)
    }

    func remove(_ provider: ProviderID, kind: ProviderKeyKind? = nil) async -> String? {
        await remove(provider: provider, kind: kind, computers: boundComputers)
    }

    func reload(computers: ComputerCenter?) {
        var next: [ProviderID: ProviderAccountSummary] = [:]
        if let computers {
            computers.load()
            if computers.connected {
                let label =
                    computers.identity?.organization
                    ?? computers.identity?.project
                    ?? (computers.testServer ? "Test server · not OpenAI" : "Connected on this iPhone")
                next[.openai] = ProviderAccountSummary(
                    provider: .openai, accountLabel: label,
                    isFixture: computers.testServer, connectedKinds: [.api])
            }
        }
        if next[.openai] == nil, let record = try? storage.load(.openai, kind: .api) {
            next[.openai] = ProviderAccountSummary(
                provider: .openai, accountLabel: record.accountLabel,
                isFixture: record.isFixture, connectedKinds: [.api])
        }
        for provider in [ProviderID.claude, ProviderID.grok] {
            let records = (try? storage.loadAll(provider)) ?? [:]
            guard !records.isEmpty else { continue }
            let kinds = Set(records.keys)
            let isFixture = records.values.contains(where: \.isFixture)
            let label: String
            if provider == .grok && kinds.count > 1 {
                label = "Chat · Cloud agent"
            } else if let record = records[.chat] ?? records[.cloudAgent] ?? records[.api] {
                label = record.accountLabel
            } else {
                label = "Connected on this iPhone"
            }
            next[provider] = ProviderAccountSummary(
                provider: provider, accountLabel: label,
                isFixture: isFixture, connectedKinds: kinds)
        }
        connected = next
    }

    func summary(for provider: ProviderID) -> ProviderAccountSummary? {
        connected[provider]
    }

    func isConnected(_ provider: ProviderID) -> Bool {
        connected[provider] != nil
    }

    /// Validates and saves a key for the given provider (detecting key kind from prefix).
    func connect(
        key: String,
        provider: ProviderID,
        computers: ComputerCenter?
    ) async -> ProviderKeyValidationState {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let spec = ProviderKeySpec.spec(for: provider) else {
            return .invalid("This account uses Sign in with ChatGPT.")
        }
        if let formatError = spec.formatError(for: trimmed) {
            return .invalid(formatError)
        }
        if provider == .openai, let computers {
            if let problem = await computers.connect(trimmed) {
                return .invalid(problem)
            }
            reload(computers: computers)
            let label = connected[.openai]?.accountLabel ?? "Connected on this iPhone"
            return .valid(accountLabel: label, isFixture: computers.testServer, kind: .api)
        }
        let result = await validator.validate(key: trimmed, provider: provider)
        guard case .valid(let accountLabel, let isFixture, let kind) = result else {
            return result
        }
        do {
            try storage.save(
                ProviderCredentialRecord(
                    provider: provider, kind: kind, key: trimmed,
                    accountLabel: accountLabel, isFixture: isFixture))
            reload(computers: computers)
            return .valid(accountLabel: accountLabel, isFixture: isFixture, kind: kind)
        } catch {
            return .invalid((error as? Problem)?.message ?? "Couldn’t save key to Keychain.")
        }
    }

    func remove(
        provider: ProviderID,
        kind: ProviderKeyKind? = nil,
        computers: ComputerCenter?
    ) async -> String? {
        if provider == .openai, let computers {
            let problem = await computers.disconnect(stopping: false)
            reload(computers: computers)
            return problem
        }
        do {
            if let kind {
                try storage.delete(provider, kind: kind)
            } else {
                try storage.delete(provider)
            }
            reload(computers: computers)
            return nil
        } catch {
            return (error as? Problem)?.message ?? "Couldn’t remove key from Keychain."
        }
    }
}
