import SwiftUI
import UIKit

private enum MarketFilter: String, CaseIterable {
    case all = "All"
    case connected = "Connected"
    case yourDay = "Your day"
    case email = "Email"
    case files = "Files"
    case
        work = "Work"
    case home = "Home"
    case money = "Money"
    case developer = "Developer"
}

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

    var starter: [String] {
        switch kind {
        case .device(.calendar), .google:
            ["What’s on my calendar today?", "Find a free 30-minute slot tomorrow."]
        case .device(.reminders): ["What reminders are due this week?"]
        case .gmail: ["Which recent emails need my reply?"]
        case .microsoft: ["What’s on my Outlook calendar today?"]
        case .github: ["What changed in my repo this week?"]
        case .reviewed(let listing) where listing.id == "linear":
            ["In a computer task, summarize my open Linear issues."]
        case .reviewed(let listing) where listing.id == "sentry":
            ["In a computer task, check for new Sentry errors today."]
        case .reviewed, .community: []
        }
    }
}

struct ConnectionDirectory: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @Environment(\.marketplaceStarter) private var starter
    @Environment(\.inkReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @FocusState private var searching: Bool
    @State private var query = ""
    @State private var filter = MarketFilter.all
    @State private var grants = [OAuthAccount]()
    @State private var registry = RegistryBrowseState()
    @State private var page: Page?
    @State private var setup: Setup?
    @State private var problem: String?
    @State private var fresh: MarketConnector?
    @State private var burst = 0.0
    @State private var celebrating = false
    @State private var celebration = UUID()
    @State private var connecting: String?
    @State private var catalogLimit = 10

    private enum Page: Hashable {
        case detail(String)
        case authorize(String)
        case account(UUID)
    }

    private enum Setup: Identifiable {
        case device(DeviceDataKind, UUID?)
        case reviewed(ServerListing)
        case community(RegistryServer)

        var id: String {
            switch self {
            case .device(let kind, _): kind.rawValue
            case .reviewed(let listing): listing.id
            case .community(let server): server.id
            }
        }
    }

    private var fictional: Bool { store.tour || store.sourceTour }
    private var hasPublishing: Bool { GitHubWriteAccess.device != nil && !store.tour }

    private var featured: [MarketConnector] {
        var items = [MarketConnector]()
        if !fictional || store.deviceTour {
            items += DeviceDataKind.allCases.map { kind in
                let count = store.state.deviceData?.allowed(kind)?.count ?? 0
                return MarketConnector(
                    id: kind.rawValue, name: kind.name, summary: kind.fields, category: .yourDay,
                    kind: .device(kind), connected: count > 0,
                    account: count == 0
                        ? nil
                        : "\(count) "
                            + (count == 1 ? (kind == .calendar ? "calendar" : "list") : kind.containers))
            }
        }
        if !fictional {
            if store.googleConfigured {
                let account = store.googleAccounts.first { $0.id == store.state.google && $0.calendar }
                items.append(
                    .init(
                        id: "google", name: "Google Calendar", summary: "Events and availability",
                        category: .yourDay,
                        kind: .google, connected: account?.connected == true,
                        reconnect: account?.connected == false,
                        account: account?.username))
            }
            if store.gmailConfigured {
                let account = store.googleAccounts.first { $0.id == store.state.gmail && $0.mail }
                items.append(
                    .init(
                        id: "gmail", name: "Gmail", summary: "Find and read messages", category: .email,
                        kind: .gmail, connected: account?.connected == true,
                        reconnect: account?.connected == false,
                        account: account?.username))
            }
            if store.microsoftConfigured {
                let account = store.microsoftAccounts.first { $0.id == store.state.microsoft }
                items.append(
                    .init(
                        id: "microsoft", name: "Microsoft 365", summary: "Outlook calendar and mail",
                        category: .work,
                        kind: .microsoft, connected: account?.connected == true,
                        reconnect: account?.connected == false,
                        account: account?.username))
            }
        }
        if github.configured {
            let account = github.accounts.first { $0.id == github.selectedAccount }
            items.append(
                .init(
                    id: "github", name: "GitHub", summary: "Commits and pull requests", category: .developer,
                    kind: .github, connected: account?.needsReconnect == false,
                    reconnect: account?.needsReconnect == true,
                    account: account.map { "@" + $0.login }))
        }
        if !fictional {
            items += ServerDirectory.bundled.listings.map { listing in
                remote(
                    id: listing.id, name: listing.name, summary: listing.reads.first ?? "",
                    category: listing.id == "sentry" ? .developer : .work, kind: .reviewed(listing),
                    endpoint: listing.endpoint)
            }
        }
        return items
    }

    private var community: [MarketConnector] {
        let excluded = Set(ServerDirectory.bundled.listings.map(\.endpoint))
        return registry.servers.lazy.filter { !excluded.contains($0.endpoint) }.map {
            remote(
                id: $0.id, name: $0.displayName, summary: $0.summary, category: $0.category,
                kind: .community($0), endpoint: $0.endpoint)
        }
    }

    private func remote(
        id: String, name: String, summary: String, category: RegistryServer.Category,
        kind: MarketConnector.Kind,
        endpoint: URL
    ) -> MarketConnector {
        let accounts = grants.filter { $0.endpoint == endpoint }
        return .init(
            id: id, name: name, summary: summary, category: category, kind: kind,
            connected: accounts.contains(where: \.connected),
            reconnect: !accounts.isEmpty && !accounts.contains(where: \.connected),
            account: accounts.count == 1 ? accounts.first?.label : nil, grants: accounts)
    }

    private func visible(_ item: MarketConnector) -> Bool {
        if filter == .connected, !item.connected { return false }
        if filter != .all, filter != .connected, filter.rawValue != item.category.title { return false }
        if let server = item.community { return server.matches(query, category: nil) }
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            item.name.localizedStandardContains($0) || item.summary.localizedStandardContains($0)
        }
    }

    var body: some View {
        let peers = featured
        let catalog = fictional ? [] : community
        let all = peers + catalog
        let connected = all.filter(\.connected)
        let visiblePeers = peers.filter(visible)
        let visibleCatalog = catalog.filter(visible)
        ScrollViewReader { proxy in
            List {
                hero(connected)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .id("marketplace-hero")
                if store.deviceTour {
                    Text("Fictional example · no device data is read")
                        .font(.footnote).foregroundStyle(ReviewDetailStyle())
                }
                if let fresh, connected.contains(where: { $0.id == fresh.id }) {
                    Section {
                        Label("\(fresh.name) connected", systemImage: "checkmark.circle.fill").font(.headline)
                        if !fresh.starter.isEmpty { MarketplaceTryIt(item: fresh, use: starter) }
                    }
                }
                chips.listRowBackground(Color.clear).listRowSeparator(.hidden)
                if !visiblePeers.isEmpty {
                    Section("Featured") { ForEach(visiblePeers, content: row) }
                }
                if !fictional {
                    Section {
                        if registry.loading && registry.servers.isEmpty {
                            ProgressView("Loading catalog…")
                        } else if registry.unavailable {
                            Button("Catalog unavailable · Try again") {
                                Task { await registry.load(refresh: true) }
                            }
                        } else if visibleCatalog.isEmpty, visiblePeers.isEmpty {
                            Text("No matching connections.").foregroundStyle(.secondary)
                        }
                        ForEach(visibleCatalog.prefix(catalogLimit), content: row)
                        if visibleCatalog.count > catalogLimit {
                            Button("Show more servers") { catalogLimit += 25 }
                                .frame(minHeight: 44)
                        }
                    } header: {
                        Text("Full catalog")
                    } footer: {
                        Link("Catalog data and terms · MCP Registry", destination: MCPRegistry.terms)
                    }
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                Section {
                    if !github.configured,
                        hasPublishing || github.unreadable || !github.accounts.isEmpty
                            || store.channel.repo != nil
                    {
                        NavigationLink("Manage saved GitHub access") { GitHubPage() }
                    }
                    NavigationLink("Advanced") { AdvancedConnections() }
                        .accessibilityIdentifier("connections-advanced")
                }
            }
            .onChange(of: filter) { catalogLimit = 10 }
            .onChange(of: query) {
                catalogLimit = 10
                proxy.scrollTo("marketplace-hero", anchor: .top)
            }
            .onChange(of: celebration) {
                if reduceMotion {
                    proxy.scrollTo("marketplace-hero", anchor: .top)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo("marketplace-hero", anchor: .top)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { search }
        .navigationDestination(item: $page) { destination($0) }
        .deferReminderNavigation(while: page != nil || setup != nil || searching)
        .sheet(item: $setup, onDismiss: { Task { await reload() } }, content: setupView)
        .task(id: store.state.owner) {
            fresh = nil
            guard !fictional else { return }
            await reload()
            await store.refreshGoogle()
            await store.refreshMicrosoft()
        }
        .task { if !fictional { await registry.load() } }
        .refreshable { if !fictional { await registry.load(refresh: true) } }
        .onChange(of: connected.map(\.id)) { old, new in
            guard let id = connecting, new.contains(id), !old.contains(id),
                let item = connected.first(where: { $0.id == id })
            else { return }
            connecting = nil
            celebrate(item)
        }
    }

    private func row(_ item: MarketConnector) -> some View {
        let state = item.community.map { registry.status($0) }
        return MarketplaceRow(
            item: item, status: state,
            checking: item.community.map { registry.checking.contains($0.id) } ?? false,
            open: {
                searching = false
                page = .detail(item.id)
            },
            action: { act(item) })
    }

    private func act(_ item: MarketConnector) {
        searching = false
        if item.connected || item.reconnect {
            page = .detail(item.id)
            return
        }
        if let server = item.community, registry.status(server) != .oneTap {
            Task { await registry.check(server) }
            return
        }
        connecting = item.id
        switch item.kind {
        case .device(let kind): setup = .device(kind, store.state.owner)
        case .reviewed(let listing): setup = .reviewed(listing)
        case .community(let server): setup = .community(server)
        default:
            page = store.state.owner == nil && item.id != "github" ? .detail(item.id) : .authorize(item.id)
        }
    }

    @ViewBuilder private func destination(_ target: Page) -> some View {
        switch target {
        case .detail(let id):
            if let item = (featured + community).first(where: { $0.id == id }) {
                MarketplaceDetail(
                    item: item, support: item.community.map { registry.status($0) },
                    check: { if let server = item.community { Task { await registry.check(server) } } },
                    connect: { act(item) }, choose: { setup = .device($0, store.state.owner) },
                    account: { page = .account($0) }, starter: starter)
            }
        case .authorize(let id):
            switch id {
            case "google": GoogleConsent(channel: store.channel.id, pushed: true)
            case "gmail": GmailConsent(channel: store.channel.id, pushed: true)
            case "microsoft": MicrosoftConsent(channel: store.channel.id, pushed: true)
            case "github":
                GitHubConnect(
                    channel: (store.channel.id, store.channel.name), reconnecting: nil, embedded: true,
                    marketplace: true)
            default: EmptyView()
            }
        case .account(let id): ConnectionDetail(id: id, changed: reload)
        }
    }

    @ViewBuilder private func setupView(_ target: Setup) -> some View {
        switch target {
        case .device(let kind, let owner):
            DeviceDataChooser(kind: kind, action: "Save", marketplace: true) { chosen in
                if !store.setDeviceData(kind, containers: chosen, owner: owner) {
                    problem = "Couldn’t save this access. Try again after the current reply or review."
                } else if connecting == kind.rawValue,
                    let item = featured.first(where: { $0.id == kind.rawValue })
                {
                    connecting = nil
                    celebrate(item)
                }
            }
        case .reviewed(let listing): ConnectionSetup(reconnecting: nil, listing: listing)
        case .community(let server): ConnectionSetup(reconnecting: nil, community: server)
        }
    }

    private func reload() async {
        do {
            grants = try await store.serverAccounts()
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func celebrate(_ item: MarketConnector) {
        fresh = item
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let token = UUID()
        celebration = token
        if case .detail = page { page = nil }
        guard !reduceMotion else { return }
        burst = 0
        celebrating = true
        Task { @MainActor in
            await Task.yield()
            guard celebration == token else { return }
            withAnimation(.spring(duration: 0.35, bounce: 0.28)) { burst = 1 }
            try? await Task.sleep(for: .milliseconds(360))
            if celebration == token { celebrating = false }
        }
    }

    private func hero(_ connected: [MarketConnector]) -> some View {
        Button {
            searching = false
            filter = filter == .connected ? .all : .connected
        } label: {
            let layout =
                size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                HStack(spacing: -8) {
                    if connected.isEmpty { Image(systemName: "link").frame(width: 32, height: 32) }
                    let icons = Array(
                        connected.sorted { ($0.id == fresh?.id ? 0 : 1) < ($1.id == fresh?.id ? 0 : 1) }
                            .prefix(4))
                    ForEach(icons) { item in
                        ConnectorMark(id: item.id, size: 32)
                            .scaleEffect(celebrating && item.id == fresh?.id ? 0.6 + 0.4 * burst : 1)
                            .offset(y: celebrating && item.id == fresh?.id ? 25 * (1 - burst) : 0)
                    }
                }.accessibilityHidden(true)
                Text("\(connected.count) connected").font(.headline)
                Image(systemName: "chevron.right").font(.footnote).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(minHeight: 52)
            .inkGlass(in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("connections-hero")
        .accessibilityHint("Filters to connected services")
        .accessibilityAddTraits(filter == .connected ? .isSelected : [])
        .overlay {
            if celebrating && !reduceMotion {
                MarketplaceBurst(progress: burst).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(MarketFilter.allCases, id: \.self) { tab in
                    Button {
                        filter = tab
                    } label: {
                        Text(tab.rawValue).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(filter == tab ? Color(uiColor: .systemBackground) : .primary)
                            .background(
                                filter == tab ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == tab ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField("Search connections", text: $query)
                .focused($searching)
                .submitLabel(.search)
                .onSubmit { searching = false }
                .accessibilityIdentifier("connections-search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .padding(.vertical, 4).frame(minHeight: 50)
        .background {
            Color.clear.inkGlass(in: Capsule()).allowsHitTesting(false)
        }
        .padding(.horizontal, 16).padding(.bottom, 5)
    }
}
