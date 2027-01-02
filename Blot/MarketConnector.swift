import Foundation

struct MarketConnector: Identifiable {
    enum Kind {
        case device(DeviceDataKind)
        case google, gmail, microsoft, github
        case reviewed(ServerListing)
        case community(RegistryServer)
    }

    let id: String
    let name: String
    let summary: String
    let category: RegistryServer.Category
    let kind: Kind
    var connected = false
    var reconnect = false
    var account: String?
    var grants: [OAuthAccount] = []

    var community: RegistryServer? {
        if case .community(let server) = kind { return server }
        return nil
    }

    var isDevice: Bool {
        if case .device = kind { return true }
        return false
    }

    var isRemote: Bool { remoteEndpoint != nil }

    var remoteEndpoint: URL? {
        switch kind {
        case .reviewed(let listing): listing.endpoint
        case .community(let server): server.endpoint
        default: nil
        }
    }

    static func connectedServices(in items: [Self]) -> [Self] {
        var seen = Set<URL>()
        return items.filter { item in
            guard item.connected else { return false }
            guard let endpoint = item.remoteEndpoint else { return true }
            return seen.insert(endpoint).inserted
        }
    }

    var mark: String { community?.brand ?? id }

    var starter: [String] {
        switch kind {
        case .device(.calendar), .google:
            ["What’s on my calendar today?", "Find a free 30-minute slot tomorrow."]
        case .device(.reminders): ["What reminders are due this week?"]
        case .gmail: ["Which recent emails need my reply?"]
        case .microsoft: ["What’s on my Outlook calendar today?"]
        case .github, .reviewed, .community: []
        }
    }
}
