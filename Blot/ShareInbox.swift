import Foundation

struct SharedItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case text, link }
    let id: UUID
    let workspace: UUID
    let created: Date
    let kind: Kind
    let text: String

    var title: String { kind == .link ? "Shared link" : "Shared text" }
    var valid: Bool {
        guard text.utf8.count <= 32768, !text.contains("\0"),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }
        if kind == .text { return true }
        guard let url = URLComponents(string: text, encodingInvalidCharacters: false),
            url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
            url.user == nil, url.password == nil
        else { return false }
        return true
    }
}

/// The extension sees only an opaque destination and the item awaiting review.
/// One slot per workspace. Publishing a complete file must never replace another share.
struct ShareInbox {
    let directory: URL
    enum Failure: Error { case unavailable, invalid, occupied }
    private var route: URL { directory.appendingPathComponent("active") }
    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".share") }
    private var options: Data.WritingOptions {
        #if os(iOS)
            [.atomic, .completeFileProtection]
        #else
            [.atomic]
        #endif
    }
    #if os(iOS)
        static var shared: ShareInbox? {
            guard var id = Bundle.main.bundleIdentifier else { return nil }
            if Bundle.main.bundleURL.pathExtension == "appex" { id = String(id.dropLast(".share".count)) }
            guard
                let root = FileManager.default.containerURL(
                    forSecurityApplicationGroupIdentifier: "group." + id)
            else { return nil }
            return ShareInbox(directory: root.appendingPathComponent("Inbox", isDirectory: true))
        }
    #else
        static var shared: ShareInbox? { nil }
    #endif
    var active: UUID? {
        guard let data = try? Data(contentsOf: route) else { return nil }
        return UUID(uuidString: String(decoding: data, as: UTF8.self))
    }
    func select(_ workspace: UUID) throws {
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        #endif
        if active != workspace { try Data(workspace.uuidString.utf8).write(to: route, options: options) }
    }
    func pending(_ workspace: UUID, now: Date = .now) throws -> SharedItem? {
        let path = file(workspace)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        let item = try JSONDecoder().decode(SharedItem.self, from: Data(contentsOf: path))
        guard item.workspace == workspace, item.valid else { throw Failure.invalid }
        if now.timeIntervalSince(item.created) >= 7 * 86400 {
            try FileManager.default.removeItem(at: path)
            return nil
        }
        return item
    }
    func save(_ item: SharedItem) throws {
        guard item.valid else { throw Failure.invalid }
        guard active == item.workspace else { throw Failure.unavailable }
        guard !FileManager.default.fileExists(atPath: file(item.workspace).path) else {
            throw Failure.occupied
        }
        let staging = directory.appendingPathComponent(item.id.uuidString)
        try JSONEncoder().encode(item).write(to: staging, options: options)
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.linkItem(at: staging, to: file(item.workspace))
    }
    func remove(_ item: SharedItem) throws {
        guard try pending(item.workspace) == item else { throw Failure.unavailable }
        try FileManager.default.removeItem(at: file(item.workspace))
    }
}
