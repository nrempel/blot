import SwiftUI

struct MarketplaceDetail: View {
    let item: MarketConnector
    let support: RegistryServer.OAuthSupport?
    let storageUnavailable: Bool
    let retry: () -> Void
    let check: () -> Void
    let connect: () -> Void
    let choose: (DeviceDataKind) -> Void
    let account: (UUID) -> Void
    let starter: (String) -> Bool
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @State private var chosen = [DeviceContainer]()
    @State private var confirming = false
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        ConnectorMark(id: item.mark, size: 64, source: item.community?.iconSource)
                        Text(verbatim: item.name).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text(
                            item.connected ? "Connected" : item.reconnect ? "Sign in again" : "Not connected"
                        )
                        .foregroundStyle(ReviewDetailStyle())
                        MarketplaceBadge(title: item.community == nil ? "Featured" : "Community")
                    }
                    primaryAction
                }
                .padding(.vertical, 6)
            }
            if item.connected, !item.starter.isEmpty {
                Section { MarketplaceTryIt(item: item, use: starter) }
            }
            if let problem { Section { Text(problem).foregroundStyle(ReviewDetailStyle()) } }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    caption("What it can read")
                    ForEach(reads, id: \.self) { Text(verbatim: $0) }
                }
                if case .device(let kind) = item.kind, item.connected {
                    VStack(alignment: .leading, spacing: 4) {
                        caption(kind == .calendar ? "Chosen calendars" : "Chosen lists")
                        if chosen.isEmpty, let count = item.account { Text(count) }
                        ForEach(chosen) { Text(verbatim: Untrusted.line($0.title)) }
                    }
                    Button {
                        choose(kind)
                    } label: {
                        Text("Change " + kind.name + " access").frame(minHeight: 44)
                    }
                } else if let account = item.account {
                    VStack(alignment: .leading, spacing: 4) {
                        caption("Account")
                        Text(verbatim: account).privacySensitive()
                    }
                }
            }
            if item.grants.count > 1 {
                Section("Accounts") {
                    ForEach(item.grants) { grant in
                        Button {
                            account(grant.id)
                        } label: {
                            LabeledContent(
                                grant.label, value: grant.connected ? "Manage or disconnect" : "Sign in again"
                            )
                        }.frame(minHeight: 44)
                    }
                }
            }
            management
        }
        .navigationTitle(item.name).navigationBarTitleDisplayMode(.inline)
        .task(id: selectedContainers) {
            guard case .device(let kind) = item.kind, item.connected else {
                chosen = []
                return
            }
            let ids = Set(selectedContainers)
            chosen =
                (try? await store.deviceContainers(kind, asking: false))?.filter { ids.contains($0.id) } ?? []
        }
    }

    private func caption(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ReviewDetailStyle())
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var primaryAction: some View {
        if storageUnavailable {
            Text("Unlock Keychain to check saved access.").font(.footnote)
            Button("Try again", action: retry).buttonStyle(InkPrimaryButtonStyle())
        } else if item.grants.count == 1, let grant = item.grants.first {
            Button(grant.connected ? "Manage connected account" : "Sign in again") { account(grant.id) }
                .buttonStyle(InkPrimaryButtonStyle())
        } else if item.grants.isEmpty, item.connected || item.reconnect {
            if confirming {
                Text("Disconnecting stops new reads. Answers already in conversation history remain.")
                    .font(.footnote)
                if sharedGoogle {
                    Text("This also disconnects the same Google account from Gmail and Calendar.").font(
                        .footnote)
                }
                Button("Confirm disconnect", role: .destructive) { Task { await disconnect() } }
                    .buttonStyle(.bordered).frame(minHeight: 44)
                Button("Keep connected") { confirming = false }.buttonStyle(.plain).frame(minHeight: 44)
            } else {
                Button("Disconnect", role: .destructive) { confirming = true }
                    .buttonStyle(.bordered).frame(minHeight: 44)
                    .accessibilityIdentifier("connector-disconnect-" + item.id)
            }
        } else if item.grants.isEmpty {
            if needsChatGPT {
                Text("Sign in with ChatGPT first")
            } else if support == .needsSetup {
                Text("Needs setup")
            } else if let server = item.community, support != .oneTap {
                Button("Check sign-in", action: check).buttonStyle(InkPrimaryButtonStyle())
                Text(verbatim: server.endpoint.host ?? "").font(.footnote)
            } else {
                Button("Connect", action: connect).buttonStyle(InkPrimaryButtonStyle())
            }
        }
    }

    private var selectedContainers: [String] {
        if case .device(let kind) = item.kind { return store.state.deviceData?.allowed(kind) ?? [] }
        return []
    }

    private var needsChatGPT: Bool {
        guard store.state.owner == nil else { return false }
        switch item.kind {
        case .google, .gmail, .microsoft: return true
        default: return false
        }
    }

    private var reads: [String] {
        switch item.kind {
        case .device(let kind): [kind.fields]
        case .google: ["Event titles, times, locations, organizers and links."]
        case .gmail: ["Mail searches, recent threads and one message at a time. No attachments."]
        case .microsoft: ["Outlook calendar events and email messages."]
        case .github: ["Commits, pull requests and repository context you authorize."]
        case .reviewed(let listing): listing.reads
        case .community: ["Read-only tools the server offers. Blot hasn’t reviewed this server."]
        }
    }

    @ViewBuilder private var management: some View {
        switch item.kind {
        case .google where !store.googleAccounts.isEmpty:
            Section {
                NavigationLink("Manage Google accounts") {
                    List { GoogleConnection() }.navigationTitle(item.name)
                }
            }
        case .gmail where !store.googleAccounts.isEmpty:
            Section {
                NavigationLink("Manage Gmail accounts") {
                    List {
                        GmailConnection()
                        GoogleConnection()
                    }.navigationTitle(item.name)
                }
            }
        case .microsoft where !store.microsoftAccounts.isEmpty:
            Section {
                NavigationLink("Manage Microsoft accounts") {
                    List { MicrosoftConnection() }.navigationTitle(item.name)
                }
            }
        case .github
        where github.configured || !github.accounts.isEmpty || github.unreadable
            || (GitHubWriteAccess.device != nil && !store.tour):
            Section { NavigationLink("Manage GitHub access") { GitHubPage() } }
        default: EmptyView()
        }
    }

    private var sharedGoogle: Bool {
        store.state.google != nil && store.state.google == store.state.gmail
            && ["gmail", "google"].contains(item.id)
    }

    private func disconnect() async {
        confirming = false
        switch item.kind {
        case .device(let kind):
            if !store.setDeviceData(kind, containers: [], owner: store.state.owner) {
                problem = "Couldn’t disconnect. Finish the current reply or review and try again."
            }
        case .google:
            if let id = store.state.google { problem = await store.disconnectGoogle(id) }
        case .gmail:
            if let id = store.state.gmail { problem = await store.disconnectGoogle(id) }
        case .microsoft:
            if let id = store.state.microsoft { problem = await store.disconnectMicrosoft(id) }
        case .github:
            if let id = github.selectedAccount {
                do { try github.disconnect(id) } catch { problem = error.localizedDescription }
            }
        default: break
        }
    }
}
