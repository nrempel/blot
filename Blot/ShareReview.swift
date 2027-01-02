import SwiftUI

struct ShareReview<Add: View>: View {
    let item: SharedItem?
    @ViewBuilder let add: () -> Add
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var destination: Channel?
    @State private var discard = false
    @State private var problem: String?

    private var saving: DraftToSave? {
        guard let destination, let question = item?.question, destination.draft != question else {
            return nil
        }
        return destination.draftToSave(owner: store.state.owner)
    }

    var body: some View {
        NavigationStack {
            if let item {
                sharedItem(item)
            } else {
                Form { add() }
                    .navigationTitle("Add").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    }
            }
        }
    }

    private func sharedItem(_ item: SharedItem) -> some View {
        Form {
            if let question = item.question {
                Section("Your question") {
                    Text(verbatim: question).privacySensitive()
                }
            }
            Section("Attach to a draft") {
                ForEach(store.state.channels.filter { $0.archived != true }) { channel in
                    Button {
                        destination = channel
                    } label: {
                        HStack {
                            Text(verbatim: channel.name)
                            Spacer()
                            if !channel.accepts(item, owner: store.state.owner) {
                                Text("Draft in use").foregroundStyle(.secondary).font(.footnote)
                            } else {
                                if !channel.draft.isEmpty {
                                    Text("Draft").foregroundStyle(.secondary).font(.footnote)
                                }
                            }
                            if channel.id == destination?.id {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }.contentShape(Rectangle())
                    }.disabled(!channel.accepts(item, owner: store.state.owner))
                        .accessibilityAddTraits(channel.id == destination?.id ? .isSelected : [])
                }
            }
            if let saving {
                Section {
                    Text(verbatim: saving.text).privacySensitive()
                } header: {
                    Text("Save current draft")
                }
            } else if let destination, !destination.draft.isEmpty, item.question == nil {
                Section("Keep this draft") {
                    Text(verbatim: destination.draft).privacySensitive()
                }
            }
            Section {
                Text(verbatim: item.text).textSelection(.enabled).privacySensitive()
                Text("Draft only · Nothing is sent").foregroundStyle(ReviewDetailStyle())
                DisclosureGroup("Details") {
                    switch item.kind {
                    case .link: Text("Only the link is attached. Blot hasn’t opened the page.")
                    case .excerpt: Text("Only the excerpt and its address are attached.")
                    case .text: Text("You can edit the question in the selected channel.")
                    }
                    if saving != nil { Text("The old draft stays in Saved Drafts in the same channel.") }
                    Text("Review your draft in the channel before sending.")
                }
            } header: {
                switch item.kind {
                case .link: Text("Link")
                case .excerpt: Text("Excerpt and address")
                case .text: Text("Shared text")
                }
            }
            if let problem { Text(problem).foregroundStyle(.red) }
            Button("Discard share", role: .destructive) { discard = true }
                .confirmationDialog("Discard this share?", isPresented: $discard) {
                    Button("Discard", role: .destructive) { finish(nil) }
                }
        }
        .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(saving == nil ? "Attach" : "Save & Attach") {
                    if let destination { finish(destination) }
                }.disabled(
                    destination == nil)
            }
        }
    }

    private func finish(_ channel: Channel?) {
        guard let item else { return }
        do {
            try store.reviewShare(item, destination: channel, saving: channel == nil ? nil : saving)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
