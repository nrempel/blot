import SwiftUI

/// Offers a name and a one-line role for a new channel when Apple's on-device model is ready.
/// Shows nothing otherwise, so the form works the same on every iPhone.
struct ChannelSuggestionSection: View {
    @EnvironmentObject private var store: Store
    @Binding var draft: NewChannelDraft
    @State private var suggestion: ChannelSuggestion?
    @State private var source = ""
    @State private var working = false
    @State private var empty = false
    @State private var request: Task<Void, Never>?

    private var current: ChannelSuggestion? { source == draft.role ? suggestion : nil }

    var body: some View {
        if ChannelSuggestions.offered(role: draft.role, using: OnDevice.channelSuggester) {
            Section {
                if let name = current?.name, name != draft.title, store.state.availableName(name) {
                    Button {
                        draft.name = name
                    } label: {
                        row("Use name", name)
                    }.accessibilityIdentifier("new-channel-use-name")
                }
                if let summary = current?.summary {
                    Button {
                        draft.responsibility = summary
                        source = draft.role
                        suggestion?.summary = nil
                    } label: {
                        row("Use shorter role", summary)
                    }.accessibilityIdentifier("new-channel-use-summary")
                }
                if working {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Suggesting on this iPhone…")
                    }.accessibilityElement(children: .combine)
                } else if current == nil {
                    Button("Suggest a name and shorter role", action: suggest)
                        .accessibilityIdentifier("new-channel-suggest")
                }
            } footer: {
                if empty && current == nil && !working {
                    Text("No suggestion this time. Nothing left your iPhone.")
                } else {
                    Text("Suggestions come from Apple Intelligence on this iPhone. Nothing is sent anywhere.")
                }
            }
            .onDisappear { request?.cancel() }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Text(value).foregroundStyle(.primary).multilineTextAlignment(.leading)
        }.accessibilityElement(children: .combine)
    }

    private func suggest() {
        let role = draft.role
        let names = store.state
        working = true
        empty = false
        request?.cancel()
        request = Task {
            let result = await ChannelSuggestions.suggest(role: role, using: OnDevice.channelSuggester) {
                names.availableName($0)
            }
            guard !Task.isCancelled else { return }
            suggestion = result
            source = role
            empty = result == nil
            working = false
        }
    }
}
