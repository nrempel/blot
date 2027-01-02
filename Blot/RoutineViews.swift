#if os(iOS)
    import SwiftUI

    struct ChannelRoutines: View {
        @Environment(\.dismiss) private var dismiss
        @EnvironmentObject private var store: Store
        @State private var editing: SavedRoutine?
        @State private var creating = false
        @State private var problem: String?
        let close: () -> Void

        var body: some View {
            List {
                let routines = store.channel.routines ?? []
                if routines.isEmpty {
                    ContentUnavailableView(
                        "No saved requests", systemImage: "bookmark",
                        description: Text(
                            "Save a request you ask often."
                        )
                    ).listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(routines) { routine in
                            HStack(spacing: 12) {
                                Button {
                                    run(routine)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(routine.name).font(.body.weight(.medium))
                                        Text(routine.instructions).font(.footnote)
                                            .foregroundStyle(.secondary).lineLimit(2)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityHint("Asks this now")
                                .disabled(store.channel.archived == true)
                                Button("Edit " + routine.name, systemImage: "ellipsis") { editing = routine }
                                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }
                        }
                        if let problem { Label(problem, systemImage: "exclamationmark.triangle") }
                    }
                }
                Section {
                    Label("Saved requests don’t repeat on their own.", systemImage: "clock.arrow.circlepath")
                        .foregroundStyle(ReviewDetailStyle())
                    DisclosureGroup("Details") {
                        Text(
                            "To repeat a request, add Run a Blot Routine to an automation in Shortcuts. Blot opens and asks you to unlock."
                        )
                    }
                }
                if let runs = store.channel.routineRuns, !runs.isEmpty {
                    Section("Recent runs") {
                        ForEach(runs.reversed()) { run in
                            let status = run.status(in: store.channel)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(status.rawValue).font(.body.weight(.medium))
                                    Spacer()
                                    Text(run.date, format: .dateTime.month().day().hour().minute())
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Text(run.caption).font(.footnote)
                                Text(run.detail(in: store.channel)).font(.footnote)
                                    .foregroundStyle(.secondary)
                            }.accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .navigationTitle("Saved requests").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New saved request", systemImage: "plus") { creating = true }
                        .disabled(store.channel.archived == true)
                }
            }
            .sheet(item: $editing) { RoutineEditor(channel: store.channel.id, routine: $0) }
            .sheet(isPresented: $creating) { RoutineEditor(channel: store.channel.id, routine: nil) }
            .deferReminderNavigation(while: editing != nil || creating)
        }

        private func run(_ routine: SavedRoutine) {
            guard let run = store.startRoutine(routine.id, in: store.channel.id, trigger: .manual) else {
                problem = "This saved request changed. Open it again."
                return
            }
            if run.outcome == .held {
                if store.issue == run.reason { store.issue = nil }
                problem = run.reason
            } else {
                // Sent, or waiting in the composer: either way the conversation shows it.
                problem = nil
                close()
                dismiss()
            }
        }
    }

    private struct RoutineEditor: View {
        @EnvironmentObject private var store: Store
        @Environment(\.dismiss) private var dismiss
        let channel: UUID
        let routine: SavedRoutine?
        @State private var name = ""
        @State private var instructions = ""
        @State private var shortcutsMaySend = false
        @State private var problem: String?
        @State private var confirmingDelete = false

        private var edited: SavedRoutine {
            SavedRoutine(
                id: routine?.id ?? UUID(), name: name, instructions: instructions,
                shortcutsMaySend: shortcutsMaySend)
        }

        var body: some View {
            NavigationStack {
                Form {
                    Section("Name") {
                        TextField("This week", text: $name).accessibilityIdentifier("routine-name")
                    }
                    Section {
                        TextField("What’s on this week?", text: $instructions, axis: .vertical)
                            .lineLimit(4...12).accessibilityIdentifier("routine-instructions")
                        Text("Uses your ChatGPT plan when sent. Saving doesn’t schedule it.")
                            .font(.footnote).foregroundStyle(ReviewDetailStyle())
                    } header: {
                        Text("Request")
                    }
                    Section {
                        Toggle("Let Shortcuts send this", isOn: $shortcutsMaySend)
                        Text(
                            shortcutsMaySend
                                ? "Shortcuts sends after you unlock Blot." : "Shortcuts prepares a draft."
                        )
                        .font(.footnote).foregroundStyle(ReviewDetailStyle())
                        DisclosureGroup("Details") {
                            Text(
                                shortcutsMaySend
                                    ? "Each run sends these instructions in this channel using your ChatGPT plan."
                                    : "These instructions wait in the composer until you tap Send."
                            )
                        }
                    }
                    if let problem {
                        Section { Label(problem, systemImage: "exclamationmark.triangle") }
                    }
                    if let routine {
                        Section {
                            Button("Run now", systemImage: "play") { run(routine) }
                                .disabled(edited != routine)
                            Button("Delete saved request", systemImage: "trash", role: .destructive) {
                                confirmingDelete = true
                            }
                        } footer: {
                            if edited != routine { Text("Save your changes before running.") }
                        }
                    }
                }
                .navigationTitle(routine == nil ? "New request" : "Saved request")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(!edited.valid)
                    }
                }
                .confirmationDialog("Delete this saved request?", isPresented: $confirmingDelete) {
                    Button("Delete saved request", role: .destructive) { remove() }
                } message: {
                    Text("Shortcuts that run it will stop working. Earlier requests stay in the channel.")
                }
                .onAppear {
                    guard let routine else {
                        if let draft = store.draftToSave(in: channel),
                            draft.followUps == nil,
                            draft.text.count <= SavedRoutine.instructionLimit
                        {
                            instructions = draft.text
                        }
                        return
                    }
                    name = routine.name
                    instructions = routine.instructions
                    shortcutsMaySend = routine.shortcutsMaySend == true
                }
            }
        }

        private func save() {
            do {
                try store.editRoutine(edited, replacing: routine?.id, in: channel)
                dismiss()
            } catch { problem = error.localizedDescription }
        }

        private func remove() {
            guard let routine else { return }
            do {
                try store.editRoutine(nil, replacing: routine.id, in: channel)
                dismiss()
            } catch { problem = error.localizedDescription }
        }

        private func run(_ routine: SavedRoutine) {
            guard let run = store.startRoutine(routine.id, in: channel, trigger: .manual) else {
                problem = "This saved request changed. Open it again."
                return
            }
            if run.outcome != .sent { store.issue = nil }
            problem = run.outcome == .sent ? nil : run.reason
            if run.outcome == .sent { dismiss() }
        }
    }
#endif
