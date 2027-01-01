import SwiftUI

/// Keep the same small ink signature through renames and new assignments.
struct SpecialistInk: View {
    let id: UUID
    @ScaledMetric private var side: CGFloat = 27

    var body: some View {
        Canvas { context, size in
            let seed = id.uuid
            let marks = 3 + Int(seed.0 % 4)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: .degrees(Double(seed.1)))
            for index in 0..<marks {
                let length = side * (index.isMultiple(of: 2) ? 0.48 : 0.37)
                let width = side * (0.22 + CGFloat(seed.2 % 12) / 100)
                let oval = CGRect(x: -width / 2, y: -length, width: width, height: length * 1.3)
                context.fill(Path(ellipseIn: oval), with: .foreground)
                context.rotate(by: .degrees(360 / Double(marks)))
            }
            let eye = side * 0.075
            context.fill(
                Path(ellipseIn: CGRect(x: -eye, y: -eye, width: 2 * eye, height: 2 * eye)),
                with: .color(Color(uiColor: .systemBackground)))
        }.frame(width: side, height: side).accessibilityHidden(true)
    }
}

struct SpecialistEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let home: SpecialistHome
    let original: Specialist?
    let source: WorkerRoute?
    let generation: UUID?
    let instructions: [String]
    @State private var identity = UUID()
    @State private var name: String
    @State private var role: String
    @State private var preferences: String
    @State private var errorMessage: String?

    init(home: SpecialistHome, original: Specialist? = nil, source: WorkerRoute? = nil, worker: Worker? = nil)
    {
        self.home = home
        self.original = original
        self.source = source
        generation = worker?.generation
        instructions = worker?.reusableInstructions ?? []
        _name = State(initialValue: original?.name ?? "")
        _role = State(initialValue: original?.role ?? "")
        _preferences = State(initialValue: original?.preferences ?? "")
    }

    private var value: Specialist {
        Specialist(id: original?.id ?? identity, name: name, role: role, preferences: preferences)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        SpecialistInk(id: value.id)
                        TextField("Name", text: $name).font(.headline)
                    }
                    TextField("What should this specialist do?", text: $role, axis: .vertical).lineLimit(
                        2...6)
                    if name.count > 40 || role.count > 600 {
                        Text("Use up to 40 characters for the name and 600 for the role.").font(.footnote)
                    }
                } header: {
                    Label(home.name, systemImage: "number")
                }
                Section {
                    TextField("How should they work?", text: $preferences, axis: .vertical).lineLimit(2...8)
                    if preferences.count > 1200 { Text("Use up to 1,200 characters.").font(.footnote) }
                    if !instructions.isEmpty {
                        DisclosureGroup("Choose from your instructions") {
                            ForEach(instructions.indices, id: \.self) { index in
                                Button {
                                    if !preferences.isEmpty { preferences += "\n" }
                                    preferences += instructions[index]
                                } label: {
                                    Label(instructions[index], systemImage: "plus.circle")
                                        .multilineTextAlignment(.leading)
                                }.buttonStyle(.borderless).accessibilityHint(
                                    "Add to working preferences for editing")
                            }
                        }
                    }
                } header: {
                    Text("Working preferences")
                } footer: {
                    Text(
                        "Review anything you copy. Only these fields carry over to new assignments in \(home.name). Nothing is sent now. No access or schedule is added."
                    )
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
            }
            .navigationTitle(original == nil ? "Keep as specialist" : "Edit specialist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try store.editSpecialist(
                                in: home, replacing: original, with: value, source: source,
                                generation: generation)
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    }.disabled(!value.valid)
                }
            }
        }
    }
}

struct SavedWorkers: View {
    @EnvironmentObject private var store: Store
    let open: (AttentionItem.Target) -> Void

    var body: some View {
        List {
            ForEach(store.state.channels.filter { $0.archived != true && $0.specialists?.isEmpty == false }) {
                channel in
                Section(channel.name) {
                    ForEach(channel.specialists ?? []) { profile in
                        NavigationLink {
                            SpecialistDetail(
                                home: SpecialistHome(channel, owner: store.state.owner), id: profile.id,
                                open: open)
                        } label: {
                            HStack(spacing: 12) {
                                SpecialistInk(id: profile.id)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(profile.name).font(.headline)
                                    Text(profile.role).lineLimit(2).font(.subheadline).foregroundStyle(
                                        .secondary)
                                    if channel.specialistDrafts?[profile.id] != nil {
                                        Label("Draft", systemImage: "pencil").font(.caption)
                                    }
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }
            }
        }.navigationTitle("Saved workers")
    }
}

private struct SpecialistDetail: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let home: SpecialistHome
    let id: UUID
    let open: (AttentionItem.Target) -> Void
    @State private var editing: Specialist?
    @State private var removing: Specialist?
    @State private var sending: SpecialistRequest?
    @State private var failure: String?

    private var channel: Channel? { home.resolve(in: store.state) }
    private var profile: Specialist? { channel?.specialists?.first { $0.id == id } }

    var body: some View {
        Group {
            if let channel, let profile {
                List {
                    Section {
                        HStack(spacing: 12) {
                            SpecialistInk(id: id)
                            Text(profile.name).font(.title2.bold())
                        }.accessibilityAddTraits(.isHeader)
                        Text(profile.role)
                        if !profile.preferences.isEmpty {
                            Text(profile.preferences).foregroundStyle(.secondary)
                        }
                    } header: {
                        Label(home.name, systemImage: "number")
                    }
                    compose(profile)
                    let threads = channel.specialistThreads(id)
                    if !threads.isEmpty {
                        Section("Assignments") {
                            ForEach(threads, id: \.self) { route in
                                if let worker = route.resolve(in: channel) {
                                    Button {
                                        open(.active(route, generation: worker.generation))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(worker.instructions.first ?? worker.title).lineLimit(3)
                                            Text("\(worker.title) · \(worker.phase.rawValue)")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }.multilineTextAlignment(.leading)
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        Button("Remove specialist", role: .destructive) { removing = profile }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = profile } }
                }
            } else {
                ContentUnavailableView("Specialist unavailable", systemImage: "person.crop.circle")
            }
        }
        .navigationTitle("Specialist").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { SpecialistEditor(home: home, original: $0) }
        .alert(
            "Remove specialist?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { snapshot in
            Button("Remove", role: .destructive) {
                do {
                    try store.editSpecialist(in: home, replacing: snapshot, with: nil)
                    dismiss()
                } catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { snapshot in
            Text(removalMessage(for: snapshot))
        }
        .alert(
            "Send to ChatGPT?",
            isPresented: Binding(get: { sending != nil }, set: { if !$0 { sending = nil } }),
            presenting: sending
        ) { request in
            Button("Send") {
                do {
                    let route = try store.startSpecialist(request)
                    if let worker = route.resolve(in: store.channel) {
                        open(.active(route, generation: worker.generation))
                    }
                } catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(confirmationMessage(for: request))
        }
        .alert(
            "Couldn’t make that change",
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func removalMessage(for snapshot: Specialist) -> String {
        String(
            localized:
                "Remove \(snapshot.name) and their unsent draft from \(home.name). Existing assignments keep their original instructions and results."
        )
    }

    private func confirmationMessage(for request: SpecialistRequest) -> String {
        String(
            localized: """
                \(request.profile.name) in \(request.home.name)
                \(request.account) · \(request.model)

                OpenAI receives the specialist’s name, role, preferences and this message. Uses your ChatGPT plan.
                """
        )
    }

    private func compose(_ profile: Specialist) -> some View {
        Section {
            TextField(
                "Message \(profile.name)",
                text: Binding(
                    get: { channel?.specialistDrafts?[id] ?? "" },
                    set: { store.writeSpecialistDraft($0, profile: profile, in: home) }
                ), axis: .vertical
            ).lineLimit(2...8)
            Button("Review and send", systemImage: "arrow.up.circle.fill") {
                sending = store.specialistRequest(profile, in: home)
            }.disabled(store.specialistRequest(profile, in: home) == nil)
        } header: {
            Text("New assignment")
        } footer: {
            if store.canRequest {
                Text(
                    "Starts a fresh thread in \(home.name). The channel draft, history, files and brief stay out of this request."
                )
            } else {
                Text(
                    "Your draft stays on this iPhone. Check your ChatGPT account and model in the conversation before sending."
                )
            }
        }
    }
}
