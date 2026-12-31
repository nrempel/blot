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
                                if !channel.emptyComposer {
                                    Text("Has a draft").foregroundStyle(.secondary).font(.footnote)
                                } else if channel.id == destination?.id {
                                    Image(systemName: "checkmark").accessibilityHidden(true)
                                }
                            }.contentShape(Rectangle())
                        }.disabled(!channel.emptyComposer)
                            .accessibilityAddTraits(channel.id == destination?.id ? .isSelected : [])
                    }
                }
                Section {
                    Text(verbatim: item.text).textSelection(.enabled).privacySensitive()
                } footer: {
                    Text(
                        item.kind == .link
                            ? "Only the address is attached. Blot hasn’t opened the page."
                            : "Add a question in the channel when you’re ready to send.")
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
