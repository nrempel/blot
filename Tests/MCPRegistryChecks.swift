import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum MCPRegistryChecks {
    private static func reply(_ json: String, at url: URL) -> (Data, URLResponse) {
        (Data(json.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    static func run() async throws {
        try checkChatStarters()
        checkConnectedServices()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("catalog.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let auth = OAuthConnections(vault: MemoryVault())
        let cursor = "com.example/mail:2.0.0+release"
        let pageOne = """
            {"servers":[
              {"server":{"name":"com.example/mail","title":"Old Mail","description":"Inbox",
                         "version":"2.0.0","remotes":[{"type":"sse","url":"https://old.example.com/sse"}]}},
              {"server":{"name":"com.example/local","description":"Files","version":"1.0.0",
                         "packages":[{"transport":{"type":"stdio"}}]}},
              {"server":{"name":"com.example/unsafe","description":"Home","version":"1.0.0","remotes":[
                {"type":"streamable-http","url":"http://ordinary.example.com/mcp"},
                {"type":"streamable-http","url":"https://127.0.0.1/mcp"},
                {"type":"streamable-http","url":"https://thing.local/mcp"},
                {"type":"streamable-http","url":"https://ordinary.example.com/mcp?key=sample"},
                {"type":"streamable-http","url":"https://{region}.example.com/mcp"}]}},
              {"server":{"name":"com.example/calendar","description":"Plan your day","version":"1.0.0","remotes":[
                {"type":"streamable-http","url":"https://events.example.com/mcp","headers":[{"isRequired":true}]}]}}
            ],"metadata":{"count":4,"nextCursor":"\(cursor)"}}
            """
        let pageTwo = """
            {"servers":[
              {"_meta":{"unrelated/publisher":["ignored"],"io.modelcontextprotocol.registry/official":{"status":"active","isLatest":true}},
               "server":{"name":"com.example/mail","title":"New Mail","description":"Search the inbox.",
                         "version":"10.0.0","websiteUrl":"https://mail.example.com","repository":{"url":"https://code.example.com/mail"},
                         "icons":[{"src":"https://tracker.example.com/icon.png"},
                                  {"src":"data:image/png;base64,c2FtcGxl"}],
                         "remotes":[{"type":"sse","url":"https://old.example.com/sse"},
                                    {"type":"streamable-http","url":"https://mcp.example.com/mcp"}]}},
              {"server":{"name":"com.example/unknown","description":"A legacy transport","version":"1.0.0","remotes":[
                {"type":"sse","url":"https://legacy.example.com/sse"}]}}
            ],"metadata":{"count":2}}
            """
        let registry = MCPRegistry(file: file, oauth: auth) { request in
            let url = request.url!
            let parameters = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            assert(url.host == "registry.modelcontextprotocol.io" && url.path == "/v0.1/servers")
            assert(parameters.contains(.init(name: "version", value: "latest")))
            assert(request.value(forHTTPHeaderField: "Authorization") == nil)
            if parameters.contains(.init(name: "cursor", value: cursor)) {
                assert(url.absoluteString.contains("%2B"))
                return reply(pageTwo, at: url)
            }
            assert(parameters.count == 2)
            return reply(pageOne, at: url)
        }
        let now = Date(timeIntervalSince1970: 300)
        let fetched = try await registry.load(now: now)
        assert(
            fetched.servers.map(\.id) == ["com.example/calendar", "com.example/mail", "com.example/unknown"])
        let mail = fetched.servers[1]
        assert(mail.displayName == "New Mail" && mail.endpoint == AuthWorld.endpoint && mail.isCommunity)
        assert(mail.websiteURL?.host == "mail.example.com" && mail.repositoryURL?.host == "code.example.com")
        assert(mail.oauthSupport == .unknown && mail.category == .email)
        assert(mail.iconSource == "data:image/png;base64,c2FtcGxl")
        assert(RegistryServer.acceptedIcon("https://127.0.0.1/icon.png") == nil)
        assert(RegistryServer.acceptedIcon("data:image/svg+xml;base64,c2FtcGxl") == nil)
        assert(RegistryServer.acceptedIcon(nil) == nil)
        let seeds = MCPRegistry.preview
        assert(seeds.count == 4 && seeds.allSatisfy { $0.isCommunity && $0.oauthSupport == .unknown })
        assert(MCPRegistry.presentation([]).isEmpty)
        let presented = MCPRegistry.presentation([mail, seeds[0]])
        assert(presented.map(\.id) == [seeds[0].id, mail.id])
        assert(fetched.servers[0].category == .yourDay && fetched.servers[0].oauthSupport == .needsSetup)
        assert(fetched.servers[2].oauthSupport == .needsSetup)
        assert(fetched.servers.filter { $0.matches(" NEW inbox ", category: .email) } == [mail])
        assert(fetched.servers.filter { $0.matches("inbox", category: .developer) }.isEmpty)
        assert(fetched.servers.filter { $0.matches("", category: .yourDay) }.count == 1)
        assert(FileManager.default.fileExists(atPath: file.path))

        let offline = MCPRegistry(file: file, oauth: auth) { _ in throw URLError(.notConnectedToInternet) }
        let copy = try await offline.load(now: now.addingTimeInterval(90_000))
        assert(copy.servers == fetched.servers && copy.refreshed == fetched.refreshed)
        let empty = MCPRegistry(file: nil, oauth: auth) { request in
            reply(#"{"servers":[],"metadata":{"count":0}}"#, at: request.url!)
        }
        let emptyCatalog = try await empty.load()
        assert(emptyCatalog.servers.isEmpty)
        let broken = MCPRegistry(file: nil, oauth: auth) { request in
            reply(#"{"servers":[],"metadata":{"nextCursor":"same"}}"#, at: request.url!)
        }
        do {
            _ = try await broken.load()
            fatalError("Accepted a repeated registry cursor")
        } catch MCPRegistry.Failure.invalid {}

        try await capability(mail)
        print("Registry pagination, remote safety, search, cache and OAuth capability passed")
    }

    private static func checkChatStarters() throws {
        func starter(_ kind: MarketConnector.Kind) -> [String] {
            MarketConnector(id: "", name: "", summary: "", category: .other, kind: kind).starter
        }
        let direct: [MarketConnector.Kind] = [
            .device(.calendar), .device(.reminders), .google, .gmail, .microsoft,
        ]
        assert(direct.allSatisfy { !starter($0).isEmpty })
        assert(starter(.github).isEmpty)
        let directory = try ServerDirectory(Data(contentsOf: URL(fileURLWithPath: "Blot/Directory.json")))
        for listing in directory.listings { assert(starter(.reviewed(listing)).isEmpty) }
        assert(starter(.community(MCPRegistry.preview[0])).isEmpty)
        print("Marketplace starters are restricted to direct chat connectors")
    }

    private static func checkConnectedServices() {
        func connector(_ id: String, _ kind: MarketConnector.Kind, connected: Bool = true) -> MarketConnector
        {
            .init(id: id, name: id, summary: "", category: .other, kind: kind, connected: connected)
        }
        let servers = MCPRegistry.preview
        let first = connector("first", .community(servers[0]))
        let alias = connector("alias", .community(servers[0]))
        let other = connector("other", .community(servers[1]))
        let disconnected = connector("off", .community(servers[0]), connected: false)
        let calendar = connector("calendar", .device(.calendar))
        let reminders = connector("reminders", .device(.reminders))
        let mixed = [disconnected, first, alias, other, calendar, reminders]
        assert(
            MarketConnector.connectedServices(in: mixed).map(\.id) == [
                "first", "other", "calendar", "reminders",
            ])
        assert(MarketConnector.connectedServices(in: [alias]).map(\.id) == ["alias"])
        assert(MarketConnector.connectedServices(in: [disconnected]).isEmpty)
        assert(MarketConnector.connectedServices(in: []).isEmpty)
        print("Marketplace connected services count shared Registry endpoints once")
    }

    private static func capability(_ server: RegistryServer) async throws {
        let world = AuthWorld()
        func registry(document: OAuthClient? = nil) -> MCPRegistry {
            let auth = OAuthConnections(vault: MemoryVault(), document: document) { request in
                assert(request.value(forHTTPHeaderField: "Authorization") == nil)
                assert(request.url?.path != "/tenant/register" && request.url?.path != "/tenant/token")
                return try await world.send(request)
            }
            return MCPRegistry(file: nil, oauth: auth)
        }
        let dcr = registry()
        let dynamic = await dcr.availability(of: server)
        assert(dynamic == .oneTap)
        let calls = world.fetched
        let cached = await dcr.availability(of: server)
        assert(cached == .oneTap && world.fetched == calls)
        world.metadata.removeValue(forKey: "registration_endpoint")
        world.metadata["client_id_metadata_document_supported"] = true
        let unavailableDocument = await registry().availability(of: server)
        assert(unavailableDocument == .needsSetup)
        let document = OAuthClient.document(configured: AuthWorld.document)
        assert(document != nil)
        let cimd = await registry(document: document).availability(of: server)
        assert(cimd == .oneTap)
        world.metadata.removeValue(forKey: "code_challenge_methods_supported")
        let noPKCE = await registry(document: document).availability(of: server)
        assert(noPKCE == .needsSetup)
        assert(world.registrations.isEmpty && world.bearers.isEmpty)
    }
}
