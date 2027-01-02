import SwiftUI

struct MarketplaceDetail: View {
    let item: MarketConnector
    let support: RegistryServer.OAuthSupport?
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
                VStack(alignment: .leading, spacing: 8) {
                    ConnectorMark(id: item.id)
                    Text(verbatim: item.name).font(.title2.weight(.semibold))
                    MarketplaceBadge(title: item.community == nil ? "Featured" : "Community")
                    Text(item.connected ? "Connected" : item.reconnect ? "Sign in again" : "Not connected")
                        .foregroundStyle(ReviewDetailStyle())
                }
                .accessibilityElement(children: .combine)
            }
            Section("What it can read") {
                ForEach(reads, id: \.self) { Text(verbatim: $0) }
            }
            if !item.grants.isEmpty {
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
            } else if case .device(let kind) = item.kind, item.connected {
                Section(kind == .calendar ? "Chosen calendars" : "Chosen lists") {
                    if chosen.isEmpty, let count = item.account { Text(count) }
                    ForEach(chosen) { Text(verbatim: Untrusted.line($0.title)) }
                    Button {
                        choose(kind)
                    } label: {
                        Text("Change " + kind.name + " access").frame(minHeight: 44)
                    }
                }
            } else if let account = item.account {
                Section("Account") { Text(verbatim: account).privacySensitive() }
            }
            if item.connected, !item.starter.isEmpty {
                Section { MarketplaceTryIt(item: item, use: starter) }
            }
            if !item.connected, !item.reconnect {
                Section {
                    if needsChatGPT {
                        Text("Sign in with ChatGPT first")
                    } else if support == .needsSetup {
                        Text("Needs setup")
                    } else if let server = item.community, support != .oneTap {
                        Button("Check sign-in", action: check)
                        Text(verbatim: server.endpoint.host ?? "").font(.footnote)
                    } else {
                        Button("Connect", action: connect).frame(minHeight: 44)
                    }
                }
            }
            management
            if let problem { Section { Text(problem).foregroundStyle(ReviewDetailStyle()) } }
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
        case .google where item.connected || item.reconnect:
            Section {
                NavigationLink("Manage Google accounts") {
                    List { GoogleConnection() }.navigationTitle(item.name)
                }
            }
        case .gmail where item.connected || item.reconnect:
            Section {
                NavigationLink("Manage Gmail accounts") {
                    List {
                        GmailConnection()
                        GoogleConnection()
                    }.navigationTitle(item.name)
                }
            }
        case .microsoft where item.connected || item.reconnect:
            Section {
                NavigationLink("Manage Microsoft accounts") {
                    List { MicrosoftConnection() }.navigationTitle(item.name)
                }
            }
        case .github where item.connected || item.reconnect:
            Section { NavigationLink("Manage GitHub access") { GitHubPage() } }
        default: EmptyView()
        }
        if item.grants.isEmpty, item.connected || item.reconnect {
            Section {
                if confirming {
                    Button("Confirm disconnect", role: .destructive) { Task { await disconnect() } }
                    Button("Keep connected") { confirming = false }
                } else {
                    Button("Disconnect", role: .destructive) { confirming = true }
                        .accessibilityIdentifier("connector-disconnect-" + item.id)
                }
            } footer: {
                Text("Disconnecting stops new reads. Answers already in conversation history remain.")
                if sharedGoogle {
                    Text("This also disconnects the same Google account from Gmail and Calendar.")
                }
            }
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
