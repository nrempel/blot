import Foundation
import Security

/// Device-local Keychain storage isolated per provider.
/// Keys are stored with `ThisDeviceOnly` and are never synced, logged, exported or sent to a model.
struct KeychainProviderStorage: ProviderKeyStorage {
    private let service: String

    init(service: String = "com.nrempel.blot.provider-keys") {
        self.service = service
    }

    private func query(for provider: ProviderID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
    }

    func load(_ provider: ProviderID) throws -> ProviderCredentialRecord? {
        var query = self.query(for: provider)
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw Problem("Unlock Keychain to check saved \(provider.displayName) keys.")
        }
        return try JSONDecoder().decode(ProviderCredentialRecord.self, from: data)
    }

    func save(_ record: ProviderCredentialRecord) throws {
        let query = self.query(for: record.provider)
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(record),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, b in b } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw Problem("Couldn’t save the \(record.provider.displayName) key to Keychain.")
        }
    }

    func delete(_ provider: ProviderID) throws {
        let status = SecItemDelete(query(for: provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Problem("Couldn’t remove the \(provider.displayName) key from Keychain.")
        }
    }
}

/// Manages per-provider API key state for the UI (Accounts screen, Add Key screen, Model Picker).
/// Delegates OpenAI key storage and validation to `ComputerCenter` when available so both stay in sync.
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
                // Keep UI tests isolated in memory so keys never leak across simulator test runs.
                let storage = MemoryProviderKeyStorage()
                let center = ProviderAccountCenter(
                    storage: storage,
                    validator: FixtureProviderKeyValidator(testServer: testServer),
                    fixtureMode: true)
                if arguments.contains("--multimodel-connected") {
                    try? storage.save(
                        ProviderCredentialRecord(
                            provider: .claude, key: "sk-ant-fixture-00000000",
                            accountLabel: "Fixture account · 0000", isFixture: true))
                    try? storage.save(
                        ProviderCredentialRecord(
                            provider: .grok, key: "xai-fixture-00000000",
                            accountLabel: "Fixture account · 0000", isFixture: true))
                    center.reload(computers: nil)
                }
                _ = uiTest
                return center
            }
            return ProviderAccountCenter(
                storage: KeychainProviderStorage(),
                validator: FixtureProviderKeyValidator(testServer: testServer),
                fixtureMode: fixtureMode)
        #else
            return ProviderAccountCenter(
                storage: KeychainProviderStorage(),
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

    func remove(_ provider: ProviderID) async -> String? {
        await remove(provider: provider, computers: boundComputers)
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
                    provider: .openai, accountLabel: label, isFixture: computers.testServer)
            }
        } else if let record = try? storage.load(.openai) {
            next[.openai] = ProviderAccountSummary(
                provider: .openai, accountLabel: record.accountLabel, isFixture: record.isFixture)
        }
        for provider in [ProviderID.claude, ProviderID.grok] {
            if let record = try? storage.load(provider) {
                next[provider] = ProviderAccountSummary(
                    provider: provider, accountLabel: record.accountLabel, isFixture: record.isFixture)
            }
        }
        connected = next
    }

    func summary(for provider: ProviderID) -> ProviderAccountSummary? {
        connected[provider]
    }

    func isConnected(_ provider: ProviderID) -> Bool {
        connected[provider] != nil
    }

    /// Validates and saves a key for the given provider.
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
            return .valid(accountLabel: label, isFixture: computers.testServer)
        }
        let result = await validator.validate(key: trimmed, provider: provider)
        guard case .valid(let accountLabel, let isFixture) = result else {
            return result
        }
        do {
            try storage.save(
                ProviderCredentialRecord(
                    provider: provider, key: trimmed,
                    accountLabel: accountLabel, isFixture: isFixture))
            reload(computers: computers)
            return .valid(accountLabel: accountLabel, isFixture: isFixture)
        } catch {
            return .invalid((error as? Problem)?.message ?? "Couldn’t save key to Keychain.")
        }
    }

    func remove(provider: ProviderID, computers: ComputerCenter?) async -> String? {
        if provider == .openai, let computers {
            let problem = await computers.disconnect(stopping: false)
            reload(computers: computers)
            return problem
        }
        do {
            try storage.delete(provider)
            reload(computers: computers)
            return nil
        } catch {
            return (error as? Problem)?.message ?? "Couldn’t remove key from Keychain."
        }
    }
}
