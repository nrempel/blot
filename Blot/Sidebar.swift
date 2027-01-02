import SwiftUI

struct Channels: View {
    enum Destination: Hashable { case settings, connections, savedWorkers, newChannel }

    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var showArchive = false
    @State private var searching = false
    @State private var hasServer = false
    @FocusState private var searchFocused: Bool
    @Binding var path: [Destination]

    let attention: Attention
    let now: Date
    let openChannel: (UUID) -> Void
    let openAttention: (AttentionItem.Target) -> Void
    let channelCreated: (UUID) -> Void

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = attention.matching(term)
        let visible = store.state.channels.filter {
            term.isEmpty || $0.name.localizedCaseInsensitiveContains(term)
        }.sorted { $0.visited > $1.visited }
        let home = store.state.channels.first?.id
        let active = visible.filter { $0.archived != true }
        let pinned = active.filter(\.pinned)
        let general = active.filter { $0.id == home && !$0.pinned }
        let recent = active.filter { $0.id != home && !$0.pinned }
        let archived = visible.filter { $0.archived == true && $0.id != home }
        List {
            if store.tour {
                Text("FICTIONAL TOUR").font(.inkMeta).tracking(1.6).foregroundStyle(.secondary)
            }
            if !matches.needsYou.isEmpty {
                Section("Needs you") {
                    attentionRows(matches.needsYou)
                }
            }
            if !matches.sinceYouLeft.isEmpty {
                Section("Since you left") {
                    attentionRows(matches.sinceYouLeft)
                    Button("Mark all seen") { store.markAllSeen(matches, at: now) }
                }
            }
            if !pinned.isEmpty { Section("Pinned") { channelRows(pinned) } }
            if !general.isEmpty || !recent.isEmpty {
                Section("Channels") { channelRows(general + recent) }
            }
            if !archived.isEmpty {
                if !term.isEmpty || showArchive {
                    Section("Archived") { channelRows(archived) }
                } else {
                    Button("Show archive", systemImage: "archivebox") { showArchive = true }
                }
            }
            if term.isEmpty, !store.identityMismatch,
                store.state.channels.contains(where: {
                    $0.archived != true && $0.specialists?.isEmpty == false
                })
            {
                NavigationLink(value: Destination.savedWorkers) {
                    Label("Saved workers", systemImage: "person.2")
                }.accessibilityIdentifier("saved-workers")
            }
            if !term.isEmpty, !store.identityMismatch {
                SidebarAnswers(
                    search: SidebarSearch(store.state, query: term),
                    hasChannelMatch: !visible.isEmpty || !matches.isEmpty,
                    open: openAttention)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Channels")
        .navigationBarTitleDisplayMode(searching ? .inline : .automatic)
        .safeAreaInset(edge: .top, spacing: 0) {
            if searching {
                TextField("Find in Blot", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { searchFocused = false }
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(InkColor.surface, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 20).padding(.vertical, 6)
                    .background(InkColor.paper)
                    .accessibilityIdentifier("sidebar-search-field")
                    .onAppear { searchFocused = true }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !searchFocused { footer }
        }
        .task(id: path.isEmpty) {
            guard path.isEmpty, !store.tour, !store.sourceTour, !store.usesFictionalIntentWorkspace else {
                return
            }
            await store.refreshGoogle()
            await store.refreshMicrosoft()
            let accounts = try? await OAuthConnections.device.accounts()
            guard !Task.isCancelled else { return }
            hasServer = accounts?.contains(where: \.connected) == true
        }
        .onChange(of: query) { _, value in
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                store.ensureChannelsLoaded(where: \.allowsSidebarSearch)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    searching.toggle()
                    if !searching { query = "" }
                } label: {
                    glassCircle(searching ? "xmark" : "magnifyingglass")
                }
                .accessibilityLabel(searching ? "Close search" : "Search")
                .accessibilityIdentifier("sidebar-search")
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    path.append(.newChannel)
                } label: {
                    glassCircle("square.and.pencil")
                }
                .accessibilityLabel("New channel")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .navigationDestination(for: Destination.self) { destination in
            switch destination {
            case .settings: SettingsView()
            case .connections: ConnectionDirectory()
            case .savedWorkers: SavedWorkers(open: openAttention)
            case .newChannel:
                NewChannel {
                    path.removeAll()
                    channelCreated(store.channel.id)
                }
            }
        }
    }

    private func glassCircle(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .medium))
            .frame(width: 44, height: 44)
            .inkGlass(in: Circle())
            .contentShape(Circle())
    }

    private var footer: some View {
        let name = store.accountStatus.identity
        let connectors = connectorSymbols
        return HStack(spacing: 12) {
            Button {
                path.append(.settings)
            } label: {
                HStack(spacing: 8) {
                    AccountInitials(name: name)
                    Text(name ?? "Settings").fontWeight(.medium).lineLimit(1)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .privacySensitive()
            .accessibilityLabel("Settings")
            .accessibilityValue(name ?? "")
            .accessibilityIdentifier("settings")
            Spacer(minLength: 0)
            Button {
                path.append(.connections)
            } label: {
                HStack(spacing: 6) {
                    HStack(spacing: -5) {
                        ForEach(connectors.prefix(3), id: \.self) { symbol in
                            Image(systemName: symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background(InkColor.surface, in: Circle())
                        }
                    }
                    Image(systemName: "plus").font(.system(size: 14, weight: .medium))
                }
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .inkGlass(in: Capsule())
                .contentShape(Capsule())
            }
            .accessibilityLabel("Connections")
            .accessibilityIdentifier("sidebar-connections")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(InkColor.paper)
    }

    private var connectorSymbols: [String] {
        guard !store.identityMismatch else { return [] }
        var symbols = [String]()
        if github.accounts.contains(where: { $0.needsReconnect != true && $0.removing != true }) {
            symbols.append("chevron.left.forwardslash.chevron.right")
        }
        if store.googleAccounts.contains(where: { $0.connected && $0.mail }) {
            symbols.append("envelope")
        }
        if store.googleAccounts.contains(where: { $0.connected && $0.calendar }) {
            symbols.append("calendar")
        }
        if store.microsoftAccounts.contains(where: \.connected) { symbols.append("square.grid.2x2") }
        if hasServer { symbols.append("point.3.connected.trianglepath.dotted") }
        return symbols
    }

    private func attentionRows(_ items: [AttentionItem]) -> some View {
        ForEach(items) { item in
            Button {
                openAttention(item.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayText.primary).font(.inkBody)
                    Text(item.channel).font(.inkMeta).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("attention-item")
        }
    }

    private func channelRows(_ channels: [Channel]) -> some View {
        ForEach(channels) { channel in
            let items = attention.inChannel(channel.id)
            let lead = items.needsYou.first ?? items.sinceYouLeft.first
            Button {
                openChannel(channel.id)
            } label: {
                HStack(spacing: 14) {
                    if channel.id == store.state.channels.first?.id {
                        Ink().scaleEffect(1.45).frame(width: 36, height: 36)
                    } else {
                        ChannelSeal(id: channel.id, name: channel.name, icon: channel.icon)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(channel.name).font(.headline)
                        Text(verbatim: lead?.channelPreview ?? store.sidebarPreview(for: channel, now: now))
                            .font(.inkMeta).foregroundStyle(.secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
                        if let confirmation = lastConfirmation(in: channel) {
                            InkWorkingIndicator(lastConfirmed: confirmation)
                        }
                    }
                    Spacer()
                    if channel.unread {
                        Circle().frame(width: 8, height: 8).accessibilityLabel("Unread")
                    } else if channel.id == store.state.selected {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 5)
                .frame(minHeight: 44)
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("channel-" + channel.name)
            .accessibilityAddTraits(channel.id == store.state.selected ? .isSelected : [])
        }
    }

    private func lastConfirmation(in channel: Channel) -> Date? {
        let local = channel.liveTurns.lazy.flatMap(\.workers)
            .filter { $0.phase == .running }
            .compactMap(\.responseStarted).max()
        let remote: Date? =
            if let job = channel.snapshotJob, job.owner == store.state.owner, job.channel == channel.id,
                channel.snapshotStopPending == nil, let progress = channel.snapshotProgress,
                progress.step == .running || progress.step == .handedBack, progress.confirmed <= now
            {
                progress.confirmed
            } else {
                nil
            }
        return [local, remote].compactMap { $0 }.max()
    }
}

private struct SidebarAnswers: View {
    let search: SidebarSearch
    let hasChannelMatch: Bool
    let open: (AttentionItem.Target) -> Void

    @State private var completed: SidebarSearch?
    @State private var rows: [SidebarSearch.Match] = []
    private let limit = 30

    var body: some View {
        Section {
            if completed != search {
                ProgressView("Finding answers…")
            } else if rows.isEmpty && !hasChannelMatch {
                ContentUnavailableView.search(text: search.query)
            } else {
                ForEach(rows.prefix(limit)) { row in
                    Button {
                        open(row.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    source(row)
                                }.fixedSize(horizontal: true, vertical: false)
                                VStack(alignment: .leading, spacing: 2) {
                                    source(row)
                                }
                            }
                            Text(highlighted(row.title, matching: search.query))
                                .font(.body.weight(.medium)).lineLimit(2)
                            Text(highlighted(row.snippet, matching: search.query))
                                .foregroundStyle(.secondary).lineLimit(3)
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Open the original thread")
                    .accessibilityIdentifier("sidebar-answer")
                }
            }
        } header: {
            if completed == search && !rows.isEmpty { Text("Answers") }
        } footer: {
            if completed == search {
                if rows.count > limit { Text("Showing the latest 30 matches. Try a longer phrase.") }
                if !rows.isEmpty || !hasChannelMatch {
                    Text(
                        "Only channels with Allow result selection appear here. Muted and archived channels stay out."
                    )
                }
            }
        }
        .task(id: search) {
            let request = search
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            let count = limit + 1
            let task = Task.detached(priority: .userInitiated) { request.matches(limit: count) }
            let found = await withTaskCancellationHandler(
                operation: { await task.value }, onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            rows = found
            completed = request
        }
    }

    @ViewBuilder private func source(_ row: SidebarSearch.Match) -> some View {
        Text(verbatim: row.channel).font(.subheadline.weight(.semibold))
        Text(row.date, format: .relative(presentation: .named))
            .font(.caption).foregroundStyle(.secondary)
    }
}

struct HomeReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let request: HomeRequest
    let skip: () -> Void
    let open: (AttentionItem.Target) -> Void

    @State private var newFollowUp: BriefItem?

    private func empty(_ title: String, detail: String, canAdd: Bool = false) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                InkCompanion(writing: false, upcoming: canAdd)
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(detail).foregroundStyle(.secondary)
                if canAdd {
                    Button("Add follow-up", systemImage: "plus") {
                        newFollowUp = BriefItem(
                            kind: .commitment, text: "", due: Date.now.addingTimeInterval(3600))
                    }.buttonStyle(.glass).controlSize(.large)
                }
            }
            .multilineTextAlignment(.center).frame(maxWidth: 360).padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private var planning: some View {
        let count = DayPlan.available(in: store.state, at: .now, only: request.channelOnly ? request.id : nil)
            .count
        if count == 0 {
            empty(
                "No follow-ups due",
                detail: request.channelOnly
                    ? (store.channel.muteResults == true
                        ? "Updates are muted in this channel."
                        : "Nothing is overdue or due in the next 24 hours in " + store.channel.name + ".")
                    : "Blot checks overdue items and the next 24 hours in active, unmuted channels.",
                canAdd: store.channel.muteResults != true)
        } else {
            PlanDay(
                request: request,
                addFollowUp: {
                    newFollowUp = BriefItem(
                        kind: .commitment, text: "", due: Date.now.addingTimeInterval(3600))
                },
                finish: { dismiss() }
            )
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.homeRequest != request {
                    ContentUnavailableView(
                        "Message changed", systemImage: "pencil",
                        description: Text("Return to the conversation to review your draft."))
                } else if request.kind == .catchUp {
                    TimelineView(.everyMinute) { clock in
                        let local =
                            request.channelOnly
                            ? ReturnReview(channel: store.channel, owner: store.state.owner, now: clock.date)
                            : nil
                        let actions = store.state.catchUpActions(at: max(clock.date, Date.now)).filter {
                            !request.channelOnly || $0.id.channelID == request.id
                        }
                        let count =
                            local.map { store.state.localCatchUp($0).count } ?? store.state.catchUpCount
                        if count == 0 && actions.isEmpty {
                            empty(
                                "Nothing waiting for review",
                                detail: request.channelOnly
                                    ? (store.channel.muteResults == true
                                        ? "Updates are muted in this channel."
                                        : "You’re caught up in " + store.channel.name
                                            + ". Earlier answers are in Work and results.")
                                    : "No shared answers are waiting. To include a channel, tap its title and turn on Allow result selection. Muted and archived channels stay out."
                            )
                        } else {
                            CatchUpReview(request: request, local: local, actions: actions) { target in
                                if let target { open(target) }
                                dismiss()
                            }
                        }
                    }
                } else {
                    planning
                }
            }
            .sheet(item: $newFollowUp) { item in
                BriefEditor(channelID: request.id, item: item)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Use chat") {
                        skip()
                        dismiss()
                    }
                    .disabled(store.homeRequest != request)
                    .accessibilityHint(
                        "Return to your original message without selecting anything or sending.")
                }
            }
        }
    }
}

private struct CatchUpReview: View {
    var request: HomeRequest? = nil
    var local: ReturnReview? = nil
    @EnvironmentObject private var store: Store
    @State private var chosen: [ResultSummary] = []
    @State private var problem: String?
    @State private var expanded = false
    let actions: [AttentionItem]
    let finish: (AttentionItem.Target?) -> Void

    private func shortcut(_ item: AttentionItem) -> some View {
        Button {
            finish(item.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.channel + " · " + item.kind.label)
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: item.displayText.primary).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Open in the original channel")
    }

    var body: some View {
        let results = local.map { store.state.localCatchUp($0) } ?? store.state.catchUp
        let home = local == nil ? store.state.channels[0] : store.channel
        let stale = !chosen.allSatisfy(results.contains)
        List {
            if !actions.isEmpty {
                Section {
                    ForEach(actions.prefix(expanded ? actions.count : 3)) { item in
                        shortcut(item)
                    }
                    if actions.count > 3 {
                        Button(expanded ? "Show fewer" : "Show all " + String(actions.count)) {
                            expanded.toggle()
                        }
                    }
                } header: {
                    Text("Waiting for you")
                } footer: {
                    Text("Open an item in its channel. These items stay out of the summary.")
                }
            }
            if !results.isEmpty || stale {
                Section {
                    ForEach(results) { result in
                        row(result)
                    }
                } header: {
                    Text("Finished while you were away")
                } footer: {
                    Text(
                        local == nil
                            ? "From channels with result selection enabled. Muted and archived channels stay out."
                            : "Only answers from this channel. Preparing a draft keeps your updates unread.")
                }
                if stale {
                    Button("Remove unavailable selections") { chosen.removeAll { !results.contains($0) } }
                }
            }
        }
        .navigationTitle(local?.name ?? "Catch Up")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !results.isEmpty {
                VStack(spacing: 10) {
                    let saving = request == nil ? store.draftToSave(in: home.id) : nil
                    if request == nil && !home.emptyComposer && saving == nil {
                        Text(
                            "There’s already a draft in " + home.name
                                + ". Finish it first to prepare a summary."
                        )
                        .font(.subheadline)
                    } else {
                        Text("Pick up to four answers. Review the draft before sending to OpenAI.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button {
                            do {
                                try store.prepareCatchUp(
                                    chosen, in: home.id, saving: saving, replacing: request, from: local)
                                finish(nil)
                            } catch { problem = error.localizedDescription }
                        } label: {
                            Text((saving == nil ? "Draft in " : "Save draft and prepare in ") + home.name)
                                .font(
                                    .headline
                                )
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.glassProminent)
                            .disabled(chosen.isEmpty || stale)
                    }
                }.padding().background(.bar)
            }
        }
        .alert(
            "Draft unchanged",
            isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func row(_ result: ResultSummary) -> some View {
        let number = chosen.firstIndex(of: result).map { $0 + 1 }
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if chosen.contains(result) {
                    chosen.removeAll { $0 == result }
                } else if chosen.count < ResultLink.limit {
                    chosen.append(result)
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: number.map { String($0) + ".circle.fill" } ?? "circle")
                        .font(.title2).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        if local == nil {
                            Text(result.channelName).font(.subheadline.weight(.semibold))
                        }
                        Text(result.date, format: .relative(presentation: .named)).font(.caption)
                            .foregroundStyle(.secondary)
                        Text(verbatim: result.title).lineLimit(2).foregroundStyle(.secondary)
                        Text(verbatim: result.excerpt).lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(number == nil && chosen.count >= ResultLink.limit)
            .accessibilityValue(number.map { "Answer " + String($0) } ?? "Not selected")
            .accessibilityAddTraits(number == nil ? [] : .isSelected)
            DisclosureGroup(result.truncated ? "Review excerpt" : "Review answer") {
                Text(verbatim: result.excerpt).textSelection(.enabled).padding(.vertical, 6)
            }
            Button("Open thread", systemImage: "arrow.up.right") { finish(.catchUp(result.link)) }
                .buttonStyle(.borderless).frame(minHeight: 44)
        }.multilineTextAlignment(.leading).padding(.top, 6)
    }
}
