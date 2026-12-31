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
    @State private var source = false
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
                    store.setSharing(false)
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
                    store.setSharing(false)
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
