import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

struct RegistryServer: Codable, Equatable, Identifiable, Sendable {
    enum Category: String, Codable, CaseIterable, Sendable {
        case yourDay, email, files, work, home, money, developer, other

        var title: String {
            switch self {
            case .yourDay: "Your day"
            case .email: "Email"
            case .files: "Files"
            case .work: "Work"
            case .home: "Home"
            case .money: "Money"
            case .developer: "Developer"
            case .other: "Other"
            }
        }

        static func classify(_ name: String, _ summary: String) -> Self {
            let words: (String) -> Set<String> = {
                Set($0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
            }
            let groups: [(Self, Set<String>)] = [
                (.email, ["email", "mail", "gmail", "inbox"]),
                (.yourDay, ["calendar", "calendars", "reminders", "travel", "flights", "scheduling"]),
                (.files, ["files", "filesystem", "drive", "dropbox", "document", "documents", "notes"]),
                (.money, ["money", "finance", "banking", "stocks", "budget", "accounting", "payments"]),
                (.home, ["home", "smartthings", "hue", "weather"]),
                (
                    .developer,
                    ["developer", "github", "gitlab", "git", "code", "kubernetes", "debugging", "api"]
                ),
                (
                    .work,
                    ["work", "slack", "jira", "notion", "projects", "project", "task", "tasks", "asana"]
                ),
            ]
            for text in [name, summary] {
                let tokens = words(text)
                if let match = groups.first(where: { !$0.1.isDisjoint(with: tokens) }) { return match.0 }
            }
            return .other
        }
    }

    enum OAuthSupport: String, Codable, Sendable { case unknown, oneTap, needsSetup }

    var id: String { name }
    let name: String
    let displayName: String
    let summary: String
    let endpoint: URL
    let websiteURL: URL?
    let repositoryURL: URL?
    let category: Category
    var isCommunity: Bool { true }
    var oauthSupport: OAuthSupport
    var iconSource: String?

    var brand: String {
        switch name {
        case "com.notion/mcp" where endpoint.host == "mcp.notion.com": "notion"
        case "net.todoist/mcp" where endpoint.host == "ai.todoist.net": "todoist"
        case "com.atlassian/atlassian-mcp-server" where endpoint.host == "mcp.atlassian.com": "atlassian"
        case "com.figma.mcp/mcp" where endpoint.host == "mcp.figma.com": "figma"
        default: name
        }
    }

    static func acceptedIcon(_ source: String?) -> String? {
        guard let source, source.utf8.count <= 48_000 else { return nil }
        if source.hasPrefix("data:image/png;base64,") || source.hasPrefix("data:image/jpeg;base64,") {
            return source
        }
        guard let url = URL(string: source), ConnectorEntry.safe(url),
            url.host == MCPRegistry.origin.host || source == MCPRegistry.todoistIcon
        else { return nil }
        return source
    }

    fileprivate static func text(_ string: String, limit: Int) -> String {
        let filtered = String(
            string.unicodeScalars.filter {
                !$0.properties.isDefaultIgnorableCodePoint && !$0.properties.isBidiControl
                    && (!CharacterSet.controlCharacters.contains($0)
                        || CharacterSet.whitespacesAndNewlines.contains($0))
            })
        return String(filtered.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit))
    }

    func matches(_ query: String, category chosen: Category?) -> Bool {
        guard chosen == nil || chosen == category else { return false }
        let fields = [name, displayName, summary, endpoint.host ?? ""]
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            fields.contains { $0.localizedStandardContains(word) }
        }
    }
}

actor MCPRegistry {
    struct Catalog: Codable, Sendable {
        let servers: [RegistryServer]
        let refreshed: Date
    }

    enum Failure: Error { case unavailable, invalid }

    static let origin = URL(string: "https://registry.modelcontextprotocol.io/v0.1/servers")!
    static let terms = URL(string: "https://modelcontextprotocol.io/registry/terms-of-service")!
    static let refreshInterval: TimeInterval = 24 * 60 * 60
    private static let maximumPages = 250
    private static let maximumCache = 24 * 1024 * 1024
    fileprivate static let todoistIcon = "https://app.todoist.com/apple-touch-icon.png"

    static let preview: [RegistryServer] = [
        ("com.notion/mcp", "Notion", "Pages and notes", "https://mcp.notion.com/mcp", nil),
        ("net.todoist/mcp", "Todoist", "Tasks and projects", "https://ai.todoist.net/mcp", todoistIcon),
        ("com.figma.mcp/mcp", "Figma", "Design files", "https://mcp.figma.com/mcp", nil),
        (
            "com.atlassian/atlassian-mcp-server", "Atlassian", "Issues and docs",
            "https://mcp.atlassian.com/v2/mcp", nil
        ),
    ].map { name, title, summary, endpoint, icon in
        RegistryServer(
            name: name, displayName: title, summary: summary, endpoint: URL(string: endpoint)!,
            websiteURL: nil, repositoryURL: nil, category: name == "com.figma.mcp/mcp" ? .files : .work,
            oauthSupport: .unknown, iconSource: icon)
    }

    static func presentation(_ servers: [RegistryServer]) -> [RegistryServer] {
        let seeds = preview.compactMap { sample -> RegistryServer? in
            guard let live = servers.first(where: { $0.id == sample.id }) else { return nil }
            return RegistryServer(
                name: live.name, displayName: sample.displayName, summary: sample.summary,
                endpoint: live.endpoint,
                websiteURL: live.websiteURL, repositoryURL: live.repositoryURL, category: sample.category,
                oauthSupport: live.oauthSupport, iconSource: live.iconSource ?? sample.iconSource)
        }
        let seededIDs = Set(seeds.map(\.id))
        return seeds + servers.filter { !seededIDs.contains($0.id) }
    }

    private let file: URL?
    private let send: MCPServer.Send
    private let oauth: OAuthConnections
    private var catalog: Catalog?
    private var probes = [URL: (RegistryServer.OAuthSupport, Date)]()
    private var active = [URL: Task<RegistryServer.OAuthSupport, Never>]()
    private var fetching: Task<Catalog, Error>?

    init(file: URL?, oauth: OAuthConnections, send: @escaping MCPServer.Send = MCPServer.bounded) {
        self.file = file
        self.oauth = oauth
        self.send = send
    }

    func cached() -> Catalog? {
        if let catalog { return catalog }
        guard let file, let data = try? Data(contentsOf: file, options: .mappedIfSafe),
            data.count <= Self.maximumCache, let saved = try? JSONDecoder().decode(Catalog.self, from: data),
            saved.servers.allSatisfy({ ConnectorEntry.safe($0.endpoint) })
        else { return nil }
        catalog = saved
        return saved
    }

    func load(now: Date = .now, refresh: Bool = false) async throws -> Catalog {
        let previous = cached()
        if let previous, !refresh, now.timeIntervalSince(previous.refreshed) < Self.refreshInterval {
            return previous
        }
        if let fetching { return try await fetching.value }
        let transport = send
        let task = Task {
            do { return try await Self.fetch(using: transport, now: now) } catch {
                if let previous { return previous }
                throw error
            }
        }
        fetching = task
        defer { fetching = nil }
        let next = try await task.value
        catalog = next
        if next.refreshed == now, let file {
            do {
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(next)
                if data.count <= Self.maximumCache { try data.write(to: file, options: .atomic) }
            } catch {
                // A purged or unavailable cache does not prevent browsing.
            }
        }
        return next
    }

    func availability(of server: RegistryServer, now: Date = .now) async -> RegistryServer.OAuthSupport {
        guard server.oauthSupport != .needsSetup, ConnectorEntry.safe(server.endpoint) else {
            return .needsSetup
        }
        let endpoint = server.endpoint
        if let (result, checked) = probes[endpoint], now.timeIntervalSince(checked) < Self.refreshInterval {
            return result
        }
        if let existing = active[endpoint] { return await existing.value }
        guard active.count < 3 else { return .unknown }
        let oauth = oauth
        let task = Task<RegistryServer.OAuthSupport, Never> {
            do {
                _ = try await oauth.plan(for: endpoint)
                return .oneTap
            } catch OAuthFailure.unavailable {
                return .unknown
            } catch is CancellationError {
                return .unknown
            } catch OAuthFailure.notProtected, OAuthFailure.needsRegistration, OAuthFailure.unsupported,
                OAuthFailure.invalid
            {
                return .needsSetup
            } catch {
                return .unknown
            }
        }
        active[endpoint] = task
        defer { active[endpoint] = nil }
        let result = await task.value
        if result != .unknown { probes[endpoint] = (result, now) }
        return result
    }

    private static func fetch(using send: MCPServer.Send, now: Date) async throws -> Catalog {
        var cursor: String?
        var seen = Set<String>()
        var records = [String: Record]()
        for _ in 0..<maximumPages {
            var url = URLComponents(url: origin, resolvingAgainstBaseURL: false)!
            url.queryItems = [.init(name: "limit", value: "100"), .init(name: "version", value: "latest")]
            if let cursor { url.queryItems?.append(.init(name: "cursor", value: cursor)) }
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            let target = url.url!
            var request = URLRequest(url: target, timeoutInterval: 15)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await send(request)
            guard let response = response as? HTTPURLResponse, response.url == target,
                response.statusCode == 200
            else { throw Failure.unavailable }
            guard data.count <= MCPServer.maximum, Untrusted.withinDepth(data) else { throw Failure.invalid }
            let page = try JSONDecoder().decode(Page.self, from: data)
            guard page.servers.count <= 100 else { throw Failure.invalid }
            for item in page.servers.compactMap(\.record) {
                let name = item.server.name
                guard item.active, records[name].map({ item.newer(than: $0) }) ?? true else { continue }
                records[name] = item
            }
            cursor = page.metadata.nextCursor
            guard let cursor else {
                return Catalog(
                    servers: records.values.compactMap(\.entry).sorted { $0.id < $1.id }, refreshed: now)
            }
            guard !cursor.isEmpty, cursor.utf8.count <= 2048, seen.insert(cursor).inserted else {
                throw Failure.invalid
            }
        }
        throw Failure.invalid
    }

    private struct Page: Decodable {
        struct Metadata: Decodable { let nextCursor: String? }
        struct Item: Decodable {
            let record: Record?
            init(from decoder: Decoder) throws { record = try? Record(from: decoder) }
        }

        let servers: [Item]
        let metadata: Metadata
    }

    private struct Record: Decodable {
        struct Server: Decodable {
            struct Remote: Decodable {
                struct Header: Decodable { let isRequired: Bool? }
                let type: String
                let url: String
                let headers: [Header]?
            }
            struct Repository: Decodable { let url: String? }
            struct Icon: Decodable { let src: String? }
            let name: String
            let title: String?
            let description: String
            let version: String
            let remotes: [Remote]?
            let websiteUrl: String?
            let repository: Repository?
            let icons: [Icon]?
        }

        struct Official: Decodable {
            let isLatest: Bool?
            let status: String?
        }
        struct Metadata: Decodable {
            let official: Official?

            enum CodingKeys: String, CodingKey {
                case official = "io.modelcontextprotocol.registry/official"
            }
        }
        let server: Server
        let _meta: Metadata?
        var official: Official? { _meta?.official }
        var active: Bool { official?.status.map { $0 == "active" } ?? true }

        func newer(than old: Record) -> Bool {
            if (official?.isLatest == true) != (old.official?.isLatest == true) {
                return official?.isLatest == true
            }
            return server.version.compare(old.server.version, options: [.numeric, .literal])
                == .orderedDescending
        }

        var entry: RegistryServer? {
            let name = server.name
            guard name.utf8.count <= 253, name.contains("/"),
                name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-_/".contains($0)) })
            else { return nil }
            let remotes = (server.remotes ?? []).compactMap { remote -> (URL, Int)? in
                guard ["streamable-http", "sse"].contains(remote.type),
                    let endpoint = Self.safeURL(remote.url),
                    !endpoint.path.contains("{"), !endpoint.path.contains("}")
                else { return nil }
                let ready =
                    remote.type == "streamable-http"
                    && remote.headers?.contains { $0.isRequired == true } != true
                return (endpoint, ready ? 0 : remote.type == "streamable-http" ? 1 : 2)
            }
            guard let (endpoint, priority) = remotes.min(by: { $0.1 < $1.1 }) else { return nil }
            let title = RegistryServer.text(server.title ?? "", limit: 100)
            let summary = RegistryServer.text(server.description, limit: 240)
            return RegistryServer(
                name: name, displayName: title.isEmpty ? name : title, summary: summary, endpoint: endpoint,
                websiteURL: Self.safeURL(server.websiteUrl),
                repositoryURL: Self.safeURL(server.repository?.url),
                category: .classify(name + " " + title, summary),
                oauthSupport: priority == 0 ? .unknown : .needsSetup,
                iconSource: server.icons?.lazy.compactMap { RegistryServer.acceptedIcon($0.src) }.first)
        }

        private static func safeURL(_ value: String?) -> URL? {
            guard let value, let url = URL(string: value), url.absoluteString == value,
                ConnectorEntry.safe(url)
            else { return nil }
            return url
        }
    }
}
