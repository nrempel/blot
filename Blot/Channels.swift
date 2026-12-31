import SwiftUI

struct Channels: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var name = ""
    @State private var creating = false
    @State private var needs = false
    @State private var showArchive = false
    private func needsAttention(_ channel: Channel) -> Bool {
        channel.blocked != nil || channel.attention(at: .now) != nil
    }
    private var normal: [Channel] { visible.filter { $0.archived != true } }

    private var visible: [Channel] {
        store.state.channels.filter {
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
                && (!needs || needsAttention($0))
        }.sorted { left, right in
            if (left.blocked == nil) != (right.blocked == nil) { return left.blocked != nil }
            if needsAttention(left) != needsAttention(right) { return needsAttention(left) }
            if left.unread != right.unread { return left.unread }
            return left.visited > right.visited
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if store.tour {
                    Text("FICTIONAL TOUR").font(.caption2.bold()).tracking(1.6).foregroundStyle(.secondary)
                }
                if store.state.channels.contains(where: needsAttention) {
                    Toggle("Needs you", isOn: $needs)
                }
                group("", visible.filter { $0.id == store.state.channels.first?.id })
                group("Pinned", normal.filter { $0.pinned && $0.id != store.state.channels.first?.id })
                group("Recent", normal.filter { !$0.pinned && $0.id != store.state.channels.first?.id })
                if visible.contains(where: { $0.archived == true }) {
                    if needs || !query.isEmpty || showArchive {
                        group("Archived", visible.filter { $0.archived == true })
                    } else {
                        Button("Show archive", systemImage: "archivebox") { showArchive = true }
                    }
                }
            }
            .navigationTitle("Channels").searchable(text: $query, prompt: "Find a channel")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("New channel", systemImage: "square.and.pencil") { creating = true }
                }
            }
            .alert("New channel", isPresented: $creating) {
                TextField("Name", text: $name)
                Button("Create") {
                    let channel = Channel(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                    store.state.channels.append(channel)
                    store.open(channel.id)
                    dismiss()
                }.disabled(!store.state.availableName(name))
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private func group(_ title: String, _ channels: [Channel]) -> some View {
        if !channels.isEmpty {
            Section(title) {
                ForEach(channels) { channel in
                    Button {
                        store.open(channel.id)
                        if let attention = channel.firstAttention { store.channel.anchor = attention }
                        dismiss()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: channel.pinned ? "pin" : "number").frame(width: 22)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(channel.name).font(.headline)
                                Text(channel.attention(at: .now)?.description ?? channel.preview).font(
                                    .subheadline
                                ).foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if needsAttention(channel) {
                                Image(systemName: "exclamationmark.circle.fill").accessibilityLabel(
                                    "Needs you")
                            } else if channel.unread {
                                Circle().frame(width: 9, height: 9).accessibilityLabel("Unread")
                            } else if channel.id == store.state.selected {
                                Image(systemName: "checkmark")
                            }
                        }.padding(.vertical, 6).multilineTextAlignment(.leading)
                    }.accessibilityIdentifier("channel-" + channel.name)
                }
            }
        }
    }
}

struct Details: View {
    @Binding var destination: UUID?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var source = false
    @State private var signOut = false
    @State private var erasureChannel: UUID?
    @State private var clear = false
    @State private var rename = false
    @State private var newName = ""
    @State private var archive = false
    @State private var remove = false
    private var home: Bool { store.channel.id == store.state.channels.first?.id }

    var body: some View {
        NavigationStack {
            Form {
                Section("Channel") {
                    if !home {
                        Button("Rename channel") {
                            newName = store.channel.name
                            rename = true
                        }
                        if store.channel.archived == true {
                            Button("Restore to recent") {
                                store.channel.archived = false
                                store.save()
                            }
                        } else {
                            Toggle("Pin channel", isOn: $store.channel.pinned)
                            Button("Archive channel") { archive = true }
                        }
                    }
                    TextField(
                        "Writing preference for this channel",
                        text: Binding(
                            get: { store.channel.preference }, set: { store.channel.setPreference($0) }),
                        axis: .vertical)
                    if let source = store.channel.preferenceSource {
                        Button("View original correction", systemImage: "arrow.turn.up.left") {
                            destination = source
                            dismiss()
                        }
                    }
                    if !store.channel.preference.isEmpty {
                        Button("Forget preference") {
                            store.channel.setPreference("")
                            store.save()
                        }
                    }
                }
                Section {
                    Toggle(
                        "Include recent messages",
                        isOn: Binding(
                            get: { store.channel.usesRecentMessages }, set: { store.setContext($0) }))
                    if store.channel.usesRecentMessages && !store.channel.turns.isEmpty {
                        NavigationLink("Review recent context") { ContextReview() }
                    }
                } footer: {
                    Text(
                        "Up to six earlier requests and their completed answers can go to OpenAI. Turning this off keeps your history on this iPhone. Direct replies still use their thread, and writing preferences, enabled brief entries and attachments still apply."
                    )
                }
                Section {
                    Toggle(
                        "Allow result selection",
                        isOn: Binding(
                            get: { store.channel.sharingGrant != nil }, set: store.setSharing))
                } footer: {
                    Text(
                        "When enabled, you can find finished answers here from another channel. Nothing is sent until you select an answer and send a message. Turning this off blocks old selections. Prior responses remain."
                    )
                }
                if !store.channel.turns.isEmpty {
                    Section("Work and results") {
                        ForEach(store.channel.turns.reversed()) { turn in
                            Button {
                                destination = turn.id
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(turn.prompt).lineLimit(2)
                                    Text(turn.workers.map { $0.phase.rawValue }.joined(separator: " · "))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }.multilineTextAlignment(.leading)
                            }
                        }
                    }
                }
                if !store.tour {
                    Section {
                        Button(
                            store.channel.repo ?? "Review public commits",
                            systemImage: "point.3.connected.trianglepath.dotted"
                        ) {
                            source = true
                        }.disabled(store.channel.target != nil || store.channel.parallelReview == true)
                        if store.channel.repo != nil {
                            Button("Disconnect GitHub", role: .destructive) { store.detachSource() }
                        }
                    } header: {
                        Text("Connections · Public GitHub")
                    } footer: {
                        Text(
                            "Choose public commits before sending. Disconnect removes the draft selection and stops active GitHub reviews. Existing evidence remains in history."
                        )
                    }
                    if let label = store.label {
                        Section("ChatGPT") {
                            Text(label)
                            Link("ChatGPT usage", destination: PlanPause.usage)
                            Button("Sign out", role: .destructive) { signOut = true }.disabled(store.loading)
                        }
                    }
                }
                Section("On this iPhone") {
                    if !store.channel.turns.isEmpty {
                        ShareLink(
                            "Share transcript",
                            item: store.channel.turns.map { turn in
                                turn.prompt + "\n" + turn.workers.map(\.answer).joined(separator: "\n")
                            }.joined(separator: "\n\n"))
                    }
                    Button("Clear channel", role: .destructive) {
                        erasureChannel = store.channel.id
                        clear = true
                    }
                    if !home {
                        Button("Delete channel", role: .destructive) {
                            erasureChannel = store.channel.id
                            remove = true
                        }
                    }
                }
            }
            .navigationTitle(store.channel.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $source) { SourceReview(channel: store.channel) }
            .alert("Rename channel", isPresented: $rename) {
                TextField("Name", text: $newName)
                Button("Save") {
                    store.channel.name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.save()
                }.disabled(!store.state.availableName(newName, excluding: store.channel.id))
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Archive this channel? Local work continues while Blot is open. Pending requests remain under Needs you.",
                isPresented: $archive, titleVisibility: .visible
            ) {
                Button("Archive") {
                    store.channel.archived = true
                    store.channel.pinned = false
                    store.open(store.state.channels[0].id)
                    dismiss()
                }
            }
            .confirmationDialog(
                "Delete " + store.channel.name + "? This stops " + String(store.channel.runningCount)
                    + " active tasks and erases all local history and drafts. Data already sent to other services remains.",
                isPresented: $remove, titleVisibility: .visible
            ) {
                Button("Delete channel", role: .destructive) {
                    if let erasureChannel, store.erase(.delete, in: erasureChannel) { dismiss() }
                }
            }
            .confirmationDialog(
                "Stop all local work and sign out? Local history remains.", isPresented: $signOut,
                titleVisibility: .visible
            ) {
                Button("Sign out", role: .destructive) {
                    store.disconnect()
                    dismiss()
                }
            }
            .confirmationDialog(
                "Stop local work and erase this channel’s messages, drafts, evidence, brief and preferences? This won’t remove data already sent to services.",
                isPresented: $clear, titleVisibility: .visible
            ) {
                Button("Clear channel", role: .destructive) {
                    if let erasureChannel, store.erase(.clear, in: erasureChannel) { dismiss() }
                }
            }
        }
    }
}

struct AccountPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var hub: WorkspaceHub
    @Environment(\.dismiss) private var dismiss
    @StateObject private var login = Login()
    @State private var saved = [SavedAccount]()
    @State private var loading = true
    @State private var pending: AccountSlot?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List {
                if loading || login.busy { ProgressView("Checking accounts…") }
                if let problem { Text(problem).foregroundStyle(.secondary) }
                if !saved.isEmpty {
                    Section("On this iPhone") {
                        ForEach(saved) { profile in
                            Button {
                                pending = profile.id
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(profile.label).font(.headline)
                                        Text(
                                            "Account \(profile.number) · "
                                                + (profile.signedIn ? "Saved" : "Signed out")
                                        )
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if profile.id == store.account.slot {
                                        Image(systemName: "checkmark").accessibilityLabel("Current account")
                                    }
                                }
                            }.disabled(profile.id == store.account.slot || login.busy)
                        }
                    }
                    Section {
                        Button("Add ChatGPT account", systemImage: "person.badge.plus") {
                            pending = AccountSlot(id: UUID())
                        }.disabled(login.busy)
                    } footer: {
                        Text(
                            "Each registration has its own channels, drafts and ChatGPT plan. To use a saved workspace, select it above. Switching interrupts local work."
                        )
                    }
                } else if !loading && problem == nil {
                    Text(
                        "Continue with ChatGPT in your conversation first. You can then add another account here."
                    )
                }
            }
            .navigationTitle("ChatGPT accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.disabled(login.busy) }
            .interactiveDismissDisabled(login.busy)
            .task {
                do { saved = try await store.account.profiles() } catch {
                    problem = "Couldn’t read saved accounts. Unlock this iPhone and try again."
                }
                loading = false
            }
            .sheet(item: $login.browser, onDismiss: login.dismissed) { $0.ignoresSafeArea() }
            .alert(
                "Switch after sign-in?",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                presenting: pending
            ) { slot in
                Button("Continue with ChatGPT") { start(slot) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(
                    "After authorization, this iPhone will pause current tasks and open a separate workspace. New requests use the selected ChatGPT plan. Nothing in this workspace will be sent to that account."
                )
            }
        }
    }

    private func start(_ slot: AccountSlot) {
        problem = nil
        let candidate = Account(slot: slot)
        login.start(candidate) { result in
            switch result {
            case .success:
                Task {
                    do {
                        try await hub.activate(candidate)
                        hub.current.issue =
                            "You’re using the selected ChatGPT plan. Manage usage in ChatGPT settings."
                    } catch {
                        problem = (error as? Problem)?.message ?? "Couldn’t open that workspace."
                    }
                }
            case .failure(let error):
                if !(error is CancellationError) {
                    problem = (error as? Problem)?.message ?? "Sign-in failed. Your workspace is unchanged."
                    Task { saved = (try? await store.account.profiles()) ?? saved }
                }
            }
        }
    }
}

struct ReturnSummary: View {
    let changes: [ChannelChange]
    let open: (WorkerRoute) -> Void
    let dismiss: () -> Void

    var body: some View {
        if let first = changes.first {
            HStack(spacing: 8) {
                if changes.count == 1 {
                    Button {
                        open(first.route)
                    } label: {
                        headline(first)
                    }
                } else {
                    Menu {
                        ForEach(changes) { change in
                            Button {
                                open(change.route)
                            } label: {
                                Label(
                                    change.label,
                                    systemImage: change.needsAttention
                                        ? "exclamationmark.circle" : "text.bubble")
                                Text(change.summary)
                            }
                        }
                    } label: {
                        headline(first)
                    }
                }
                Button(action: dismiss) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Dismiss summary").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).padding(.leading, 20).padding(.trailing, 8).padding(.vertical, 6)
            .background(.regularMaterial)
        }
    }

    private func headline(_ first: ChannelChange) -> some View {
        HStack(spacing: 10) {
            Image(systemName: first.needsAttention ? "exclamationmark.circle" : "text.bubble")
            VStack(alignment: .leading, spacing: 2) {
                Text(changes.count == 1 ? "Since you left" : "Since you left · " + String(changes.count))
                    .font(.subheadline.weight(.semibold))
                Text(first.summary.isEmpty ? first.label : first.summary)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: changes.count > 1 ? "chevron.down" : "chevron.right")
                .font(.caption.bold()).foregroundStyle(.secondary)
        }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }
}

private struct ContextReview: View {
    @EnvironmentObject private var store: Store
    private var window: [Turn] {
        store.channel.contextWindow().filter { $0.workers.contains(where: \.isConversationContext) }
    }

    var body: some View {
        List {
            Section {
                Text(
                    "For a new question now, Blot can include the exchanges selected below. This list changes as tasks finish. Replies use the window before their original request."
                )
                Text(
                    "Excluding an exchange keeps its transcript and explicit sharing options. Later answers may quote it."
                )
            }.font(.subheadline).foregroundStyle(.secondary)
            if window.isEmpty {
                Text("No finished answers in the last six requests.").foregroundStyle(.secondary)
            }
            ForEach(window.reversed()) { turn in
                Section {
                    Toggle(
                        isOn: Binding(
                            get: { turn.omitFromContext != true },
                            set: { store.setContext($0, for: turn.id) })
                    ) {
                        Text(turn.prompt).lineLimit(3)
                    }
                    ForEach(turn.workers.filter(\.isConversationContext)) { worker in
                        DisclosureGroup(turn.workers.count == 1 ? "Review exchange" : worker.title) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(worker.contextRequest).textSelection(.enabled)
                                Divider()
                                Text(worker.contextAnswer).textSelection(.enabled)
                                if worker.answer != worker.contextAnswer {
                                    Text("Only the first 6,000 characters are included.").font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 8)
                        }
                    }
                } header: {
                    Text(turn.date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }.navigationTitle("Recent context").navigationBarTitleDisplayMode(.inline)
    }
}
