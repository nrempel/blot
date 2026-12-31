import SwiftUI

struct Channels: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var name = ""
    @State private var creating = false
    @State private var needs = false
    @State private var showArchive = false
    private var normal: [Channel] { visible.filter { $0.archived != true } }

    private var visible: [Channel] {
        store.state.channels.filter {
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
                && (!needs || $0.blocked != nil)
        }.sorted { $0.visited > $1.visited }
    }

    var body: some View {
        NavigationStack {
            List {
                if store.tour {
                    Text("FICTIONAL TOUR").font(.caption2.bold()).tracking(1.6).foregroundStyle(.secondary)
                }
                if store.state.channels.contains(where: { $0.blocked != nil }) {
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
                                Text(channel.preview).font(.subheadline).foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if channel.blocked != nil {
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
    @State private var repo = ""
    @State private var invalid = false
    @State private var signOut = false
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
                        "Writing preference for this channel", text: $store.channel.preference,
                        axis: .vertical)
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
                        TextField("owner/project", text: $repo).textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if invalid { Text("Enter owner/project.").foregroundStyle(.red) }
                        Button("Include public commits once") {
                            guard let source = try? PublicHistory(repo) else {
                                invalid = true
                                return
                            }
                            if source.repo != store.channel.repo { store.detachSource() }
                            store.channel.repo = source.repo
                            store.channel.includeSource = true
                            store.save()
                            dismiss()
                        }.disabled(store.channel.target != nil || store.channel.parallelReview == true)
                        if store.channel.repo != nil {
                            Button("Disconnect GitHub", role: .destructive) {
                                store.detachSource()
                                repo = ""
                            }
                        }
                    } header: {
                        Text("Connections · Public GitHub")
                    } footer: {
                        Text(
                            "Read the last 7 days on the default branch anonymously. On send, GitHub receives the repository name and dates. OpenAI receives up to 40 commit titles and IDs for review. Disconnect stops active reads. Existing evidence stays in history."
                        )
                    }
                    if let label = store.label {
                        Section("ChatGPT") {
                            Text(label)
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
                    Button("Clear channel", role: .destructive) { clear = true }
                    if !home { Button("Delete channel", role: .destructive) { remove = true } }
                }
            }
            .navigationTitle(store.channel.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { repo = store.channel.repo ?? "" }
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
                    if !store.tour { ReminderDelegate.clear(store.channel.turns.map(\.id)) }
                    for worker in store.channel.workers where worker.phase == .running { store.stop(worker) }
                    let id = store.channel.id
                    store.state.remove(id)
                    store.save()
                    dismiss()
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
                "Stop local work and erase this channel’s messages, drafts, evidence and preferences? This won’t remove data already sent to services.",
                isPresented: $clear, titleVisibility: .visible
            ) {
                Button("Clear channel", role: .destructive) {
                    if !store.tour { ReminderDelegate.clear(store.channel.turns.map(\.id)) }
                    for worker in store.channel.workers where worker.phase == .running { store.stop(worker) }
                    store.channel = Channel(
                        id: store.channel.id, name: store.channel.name, pinned: store.channel.pinned)
                    store.save()
                    dismiss()
                }
            }
        }
    }
}
