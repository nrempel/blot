import Foundation
import Security
import UserNotifications

/// The optional Agents API key. This device only, never synchronized, and
/// separate from the ChatGPT sign-in item.
struct ComputerKeychain: ComputerKeys {
    let slot: AccountSlot
    /// The Debug test server gets its own item, so a real key never reaches it.
    var testServer = false

    private var query: [String: Any] {
        var account = slot.key
        #if DEBUG
            if testServer, let id = ProcessInfo.processInfo.environment["BLOT_UI_TEST"].flatMap(UUID.init) {
                account += "." + id.uuidString
            }
        #endif
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.nrempel.blot.agents-api" + (testServer ? ".test-server" : ""),
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
    }

    func load() throws -> ComputerCredential? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw Problem("Unlock Keychain and try again.")
        }
        return try JSONDecoder().decode(ComputerCredential.self, from: data)
    }

    func save(_ credential: ComputerCredential) throws {
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(credential),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Couldn’t save the key to Keychain.") }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Problem("Couldn’t delete the key from Keychain.")
        }
    }
}

struct ComputerTransport: AgentsTransport {
    /// No cache, cookies or stored credentials. The key travels only in the
    /// request header and redirects are never followed.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: Redirects(), delegateQueue: nil)
    }()

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }

    func send(_ request: URLRequest) async throws -> AgentsResponse {
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var headers = [String: String]()
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name] = value }
        }
        return AgentsResponse(status: http.statusCode, headers: headers, body: data)
    }

    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, Error>)
    {
        let (bytes, response) = try await Self.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let stream = AsyncThrowingStream<String, Error> { continuation in
            let reader = Task {
                do {
                    for try await line in bytes.lines { continuation.yield(line) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in
                reader.cancel()
                bytes.task.cancel()
            }
        }
        return (http.statusCode, stream)
    }
}

/// Screenshots and downloads stay in Application Support with complete
/// file protection, excluded from device backups.
struct ComputerFolder: ComputerFiles {
    let root: URL

    func folder(_ task: UUID) -> URL { root.appending(path: task.uuidString, directoryHint: .isDirectory) }

    func url(_ name: String, task: UUID) -> URL? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        let file = folder(task).appending(path: name)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    func save(_ data: Data, named name: String, task: UUID) throws {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
            throw Problem("That file name can’t be saved.")
        }
        try FileManager.default.createDirectory(at: folder(task), withIntermediateDirectories: true)
        var parent = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? parent.setResourceValues(values)
        try data.write(to: folder(task).appending(path: name), options: [.atomic, .completeFileProtection])
    }

    func remove(task: UUID) { try? FileManager.default.removeItem(at: folder(task)) }
}

extension Store {
    var computerFolder: ComputerFolder {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ComputerFolder(root: account.slot.folder(in: root.appending(path: "Computer")))
    }

    /// Real services, or the labelled local test server when a Debug build
    /// is launched with `--computer-test-server <port>`.
    func prepareComputer(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard computerServices == nil, !tour else { return }
        var configuration = ComputerConfiguration()
        #if DEBUG
            if let flag = arguments.firstIndex(of: "--computer-test-server"), flag + 1 < arguments.count,
                let port = UInt16(arguments[flag + 1]),
                let local = URL(string: "http://127.0.0.1:" + String(port) + "/v1")
            {
                configuration.endpoint = local
                configuration.testServer = true
            }
        #endif
        computerServices = ComputerCenter.Services(
            keys: ComputerKeychain(slot: account.slot, testServer: configuration.testServer),
            transport: ComputerTransport(), files: computerFolder,
            configuration: configuration,
            // The Debug test server never sees a real sign-in.
            connections: configuration.testServer ? nil : .device,
            permit: {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
            },
            notify: { notice in
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                guard
                    settings.authorizationStatus == .authorized
                        || settings.authorizationStatus == .provisional
                else { return }
                let hours = await ReminderDelegate.quietHours
                guard let alert = notice.notification(quietHours: hours, at: .now) else {
                    // An earlier alert for this task no longer describes it. A job’s earlier alert
                    // is about an earlier run, which a quiet one doesn’t undo.
                    if notice.job == nil {
                        UNUserNotificationCenter.current().removeDeliveredNotifications(
                            withIdentifiers: [notice.identifier])
                    }
                    return
                }
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(
                        identifier: alert.identifier, content: ReminderDelegate.content(alert), trigger: nil))
            })
    }
}
