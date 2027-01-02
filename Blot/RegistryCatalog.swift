import SwiftUI

@MainActor @Observable
final class RegistryBrowseState {
    private(set) var servers = [RegistryServer]()
    private(set) var checking = Set<String>()
    private(set) var loading = true
    private(set) var unavailable = false
    private var support = [URL: RegistryServer.OAuthSupport]()

    func status(_ server: RegistryServer) -> RegistryServer.OAuthSupport {
        if server.oauthSupport == .needsSetup { return .needsSetup }
        return support[server.endpoint] ?? server.oauthSupport
    }

    func load(refresh: Bool = false) async {
        loading = true
        defer { loading = false }
        if let cached = await MCPRegistry.device.cached() {
            servers = cached.servers
            unavailable = false
        }
        do {
            servers = try await MCPRegistry.device.load(refresh: refresh).servers
            if refresh { support.removeAll() }
            unavailable = false
        } catch { unavailable = servers.isEmpty }
    }

    func check(_ server: RegistryServer) async {
        guard checking.insert(server.id).inserted else { return }
        defer { checking.remove(server.id) }
        support[server.endpoint] = await MCPRegistry.device.availability(of: server)
    }
}
