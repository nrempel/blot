import SwiftUI

struct NewChannel: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = NewChannelDraft()
    @State private var failed = false
    @FocusState private var naming: Bool
    let created: () -> Void

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ChannelSeal(id: draft.id, name: draft.title, size: 40)
                        .scaleEffect(draft.title.isEmpty ? 0.7 : 1)
                        .animation(
                            reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.4),
                            value: draft.title.isEmpty)
                    TextField("Channel name", text: $draft.name)
                        .focused($naming).submitLabel(.done)
                        .accessibilityIdentifier("new-channel-name")
                }
                if !draft.title.isEmpty && !store.state.availableName(draft.title) {
                    Text("A channel already uses this name.").font(.footnote)
                }
            }
            Section {
                TextField("What should Blot look after?", text: $draft.responsibility, axis: .vertical)
                    .lineLimit(2...6).accessibilityIdentifier("new-channel-role")
                if !draft.role.isEmpty {
                    Toggle("Use in replies", isOn: $draft.useInReplies)
                }
            } header: {
                Text("Role · Optional")
            } footer: {
                if draft.role.count > 600 {
                    Text("Use 600 characters or fewer. Current length is \(draft.role.count).")
                } else if !draft.role.isEmpty {
                    Text(
                        draft.useInReplies
                            ? "OpenAI receives this role with messages you send here. It grants no access and schedules no work."
                            : "This role stays on your iPhone. Turn on Use in replies to include it in messages to Blot."
                    )
                }
            }
            ChannelSuggestionSection(draft: $draft)
        }
        .onChange(of: draft.role.isEmpty) { _, empty in
            if empty { draft.useInReplies = false }
        }
        .navigationTitle("New channel").navigationBarTitleDisplayMode(.inline)
        .defaultFocus($naming, true)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    if store.createChannel(draft) { created() } else { failed = true }
                }.disabled(!store.state.availableName(draft.title) || draft.role.count > 600)
            }
        }
        .alert("Couldn’t create this channel", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Check your account and available storage. Your text is still here.")
        }
    }
}

struct ChannelFromDraft: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let draft: ChannelDraft
    @State private var name = ""
    @FocusState private var naming: Bool
    @State private var role = false
    @State private var shared = false
    @State private var failed = false

    private var tooLong: Bool {
        draft.text.trimmingCharacters(in: .whitespacesAndNewlines).count > 600
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Channel name", text: $name)
                        .focused($naming).submitLabel(.done)
                        .accessibilityIdentifier("new-channel-name")
                    if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && !store.state.availableName(name)
                    {
                        Text("A channel already uses this name.").font(.footnote)
                    }
                }
                Section {
                    Text(draft.text).textSelection(.enabled)
                } header: {
                    Text("Draft from " + store.channel.name)
                } footer: {
                    Text(
                        "Only this text moves. Conversations, connections and preferences stay here. Nothing is sent."
                    )
                }
                Section {
                    Toggle("Make this the channel role", isOn: $role).disabled(tooLong)
                    if role { Toggle("Use in replies", isOn: $shared) }
                } footer: {
                    if tooLong {
                        Text("To use this text as a role, shorten the draft to 600 characters or fewer.")
                    } else if role {
                        Text(
                            shared
                                ? "OpenAI receives this role with each request in the new channel until you turn it off or forget it."
                                : "This role stays in the channel brief on this iPhone. Turn on Use in replies to apply it to requests."
                        )
                    } else {
                        Text("You can edit the draft in the new channel before sending.")
                    }
                }
            }
            .navigationTitle("New channel").navigationBarTitleDisplayMode(.inline)
            .defaultFocus($naming, true)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        if store.createChannel(
                            named: name, moving: draft, asRole: role, shared: role && shared)
                        {
                            dismiss()
                        } else {
                            failed = true
                        }
                    }.disabled(!store.state.availableName(name))
                }
            }
            .alert("Couldn’t move this draft", isPresented: $failed) {
                Button("Close") { dismiss() }
            } message: {
                Text("Check the original draft and available storage. Nothing moved.")
            }
        }
    }
}
