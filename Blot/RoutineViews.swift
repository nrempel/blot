#if os(iOS)
    import SwiftUI

    struct ChannelRoutines: View {
        @EnvironmentObject private var store: Store
        @State private var editing: SavedRoutine?
        @State private var creating = false

        var body: some View {
            List {
                let routines = store.channel.routines ?? []
                if routines.isEmpty {
                    ContentUnavailableView(
                        "No routines", systemImage: "bolt",
                        description: Text(
                            "Save instructions you repeat in this channel. Run one here, or from a Shortcuts automation."
                        )
                    ).listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(routines) { routine in
                            Button {
                                editing = routine
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(routine.name).font(.body.weight(.medium))
                                    Text(routine.instructions).font(.footnote).foregroundStyle(.secondary)
                                        .lineLimit(2)
                                    if routine.shortcutsMaySend == true {
                                        Text("Shortcuts can send this").font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityHint("Opens the routine")
                        }
                    } footer: {
                        Text(
                            "In Shortcuts, add “Run a Blot Routine” to an automation. Blot opens and asks you to unlock. Saving a routine schedules nothing."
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
            .navigationTitle("Routines").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New routine", systemImage: "plus") { creating = true }
                        .disabled(store.channel.archived == true)
                }
            }
            .sheet(item: $editing) { RoutineEditor(channel: store.channel.id, routine: $0) }
            .sheet(isPresented: $creating) { RoutineEditor(channel: store.channel.id, routine: nil) }
            .deferReminderNavigation(while: editing != nil || creating)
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
                        TextField("Morning summary", text: $name).accessibilityIdentifier("routine-name")
                    }
                    Section {
                        TextField("What should Blot do?", text: $instructions, axis: .vertical)
                            .lineLimit(4...12).accessibilityIdentifier("routine-instructions")
                    } header: {
                        Text("Instructions")
                    } footer: {
                        Text("Sent as a normal request in this channel with your ChatGPT sign-in.")
                    }
                    Section {
                        Toggle("Let Shortcuts send this", isOn: $shortcutsMaySend)
                    } footer: {
                        Text(
                            shortcutsMaySend
                                ? "A Shortcuts automation sends these instructions once Blot is open and unlocked. Each run uses your ChatGPT plan."
                                : "A Shortcuts automation puts these instructions in the composer and waits for you to send."
                        )
                    }
                    if let problem {
                        Section { Label(problem, systemImage: "exclamationmark.triangle") }
                    }
                    if let routine {
                        Section {
                            Button("Run now", systemImage: "play") { run(routine) }
                                .disabled(edited != routine)
                            Button("Delete routine", systemImage: "trash", role: .destructive) {
                                confirmingDelete = true
                            }
                        } footer: {
                            if edited != routine { Text("Save your changes before running.") }
                        }
                    }
                }
                .navigationTitle(routine == nil ? "New routine" : "Routine")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(!edited.valid)
                    }
                }
                .confirmationDialog("Delete this routine?", isPresented: $confirmingDelete) {
                    Button("Delete routine", role: .destructive) { remove() }
                } message: {
                    Text("Shortcuts that run it will stop working. Earlier requests stay in the channel.")
                }
                .onAppear {
                    guard let routine else { return }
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
                problem = "This routine changed. Open it again."
                return
            }
            if run.outcome != .sent { store.issue = nil }
            problem = run.outcome == .sent ? nil : run.reason
            if run.outcome == .sent { dismiss() }
        }
    }
#endif
