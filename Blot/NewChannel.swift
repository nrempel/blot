import SwiftUI

struct NewChannel: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = NewChannelDraft()
    @State private var failed = false
    @State private var pickingIcon = false
    @FocusState private var focus: Field?
    let created: () -> Void

    private enum Field { case description, name }

    private var suggestedName: String { store.state.nextAvailableChannelName(draft.suggestedTitle) }
    private var title: String {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? suggestedName : draft.title
    }
    private var canCreate: Bool { store.state.availableName(title) && draft.role.count <= 600 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                describe
                presets
            }.padding(.horizontal, 20).padding(.vertical, 16)
        }
        .navigationTitle("New channel").navigationBarTitleDisplayMode(.inline)
        .defaultFocus($focus, .description)
        .task { focus = .description }
        .scrollDismissesKeyboard(.interactively)
        .onSubmit { createDraft() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create", action: createDraft).disabled(!canCreate)
            }
        }
        .alert("Couldn’t create this channel", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Your text is still here. Check your account or storage, then try again.")
        }
    }

    private var describe: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            Text("Describe it…").font(.inkRole).accessibilityAddTraits(.isHeader)
            TextField("Describe it", text: $draft.responsibility, prompt: Text("e.g. Plan a trip to Japan"))
                .focused($focus, equals: .description)
                .submitLabel(.done)
                .accessibilityIdentifier("new-channel-role")
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(minHeight: 48)
                .modifier(ChannelWash(shape: RoundedRectangle(cornerRadius: 16)))
            if !draft.role.isEmpty || !draft.name.isEmpty {
                layout {
                    Button {
                        focus = nil
                        pickingIcon.toggle()
                    } label: {
                        ChannelSymbol(symbol: draft.resolvedIcon, size: 44)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 9, weight: .bold))
                                    .frame(width: 16, height: 16)
                                    .background(InkColor.paper, in: Circle())
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change channel icon")
                    .accessibilityValue(ChannelIconPicker.name(for: draft.resolvedIcon))
                    .accessibilityIdentifier("new-channel-icon")

                    TextField("Channel name", text: $draft.name, prompt: Text(suggestedName))
                        .focused($focus, equals: .name)
                        .submitLabel(.done)
                        .accessibilityIdentifier("new-channel-name")
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .modifier(ChannelWash(shape: RoundedRectangle(cornerRadius: 14)))
                }
                if pickingIcon {
                    ChannelIconPicker(selected: draft.resolvedIcon) { symbol in
                        draft.icon = symbol
                        pickingIcon = false
                    }
                }
                if draft.role.count > 600 {
                    Text("Use 600 characters or fewer.").font(.footnote)
                } else if !title.isEmpty && !store.state.availableName(title) {
                    Text("A channel already uses this name.").font(.footnote)
                }
            }
        }
    }

    private var presets: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
            count: typeSize.isAccessibilitySize ? 1 : 2)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Or start with one tap").font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(ChannelPresets.suggestions) { preset in
                    Button {
                        create(
                            NewChannelDraft(
                                name: store.state.nextAvailableChannelName(preset.name),
                                responsibility: preset.purpose, icon: preset.icon))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ChannelSymbol(symbol: preset.icon, size: 32)
                            Text(preset.name).font(.headline)
                            let purpose = Text(preset.purpose).font(.subheadline).foregroundStyle(.secondary)
                            if typeSize.isAccessibilitySize {
                                purpose
                            } else {
                                purpose.lineLimit(2, reservesSpace: true)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(12)
                        .modifier(ChannelWash(shape: RoundedRectangle(cornerRadius: 18)))
                        .contentShape(RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(preset.name), \(preset.purpose)")
                    .accessibilityHint("Creates this channel")
                    .accessibilityIdentifier("channel-preset-\(preset.id)")
                }
            }
        }
    }

    private func createDraft() {
        guard canCreate else { return }
        var resolved = draft
        resolved.name = title
        create(resolved)
    }

    private func create(_ value: NewChannelDraft) {
        if store.createChannel(value) {
            focus = nil
            created()
        } else {
            failed = true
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
    @State private var shared = true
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
