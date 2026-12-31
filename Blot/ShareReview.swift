import SwiftUI

struct ShareReview: View {
    let item: SharedItem
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var destination: Channel?
    @State private var discard = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Attach to a draft") {
                    ForEach(store.state.channels.filter { $0.archived != true }) { channel in
                        Button {
                            destination = channel
                        } label: {
                            HStack {
                                Text(verbatim: channel.name)
                                Spacer()
                                if !channel.acceptsShare {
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
                        }.disabled(!channel.acceptsShare)
                            .accessibilityAddTraits(channel.id == destination?.id ? .isSelected : [])
                    }
                }
                if let destination, !destination.draft.isEmpty {
                    Section("Keep this draft") {
                        Text(verbatim: destination.draft).privacySensitive()
                    }
                }
                Section {
                    Text(verbatim: item.text).textSelection(.enabled).privacySensitive()
                } footer: {
                    switch item.kind {
                    case .link: Text("Only the address is attached. Blot hasn’t opened the page.")
                    case .excerpt:
                        Text("Only this excerpt and address will be attached. Review both before sending.")
                    case .text: Text("You can edit your question in the channel before sending.")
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
                    Button("Attach") { if let destination { finish(destination) } }.disabled(
                        destination == nil)
                }
            }
        }
    }

    private func finish(_ channel: Channel?) {
        do {
            try store.reviewShare(item, destination: channel)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
