import SwiftUI

/// Native Liquid Glass model picker menu shared by the conversation toolbar, Settings and Composer.
struct ModelPickerMenu<LabelView: View>: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var providers: ProviderAccountCenter
    let onAddProvider: ((ProviderID) -> Void)?
    @ViewBuilder let label: (ModelPickerSnapshot) -> LabelView

    private var snapshot: ModelPickerSnapshot {
        ModelPickerSnapshot.build(
            channelProviderRaw: store.channel.selectedProvider,
            channelModelSlug: store.channel.selectedModel,
            chatGPTConnected: store.label != nil,
            chatGPTModels: store.models,
            chatGPTTestServer: store.testServerMode,
            connectedAPIProviders: providers.connected,
            testServer: providers.isFixtureMode
        )
    }

    private func isSelected(_ option: ProviderModelOption) -> Bool {
        let selectedProvider = store.channel.selectedProvider ?? ProviderID.chatgpt.rawValue
        guard option.provider.rawValue == selectedProvider else { return false }
        if option.provider == .chatgpt && option.slug.isEmpty {
            return store.channel.selectedModel == nil
        }
        return store.channel.selectedModel == option.slug
    }

    var body: some View {
        let current = snapshot
        Menu {
            ForEach(current.sections) { section in
                Section {
                    ForEach(section.options) { item in
                        let selected = isSelected(item)
                        Button {
                            let slug: String? =
                                (section.provider == .chatgpt && item.slug.isEmpty) ? nil : item.slug
                            store.chooseModel(slug, provider: section.provider)
                        } label: {
                            if selected {
                                Label {
                                    Text(item.displayName)
                                    Text(item.payerLine)
                                } icon: {
                                    Image(systemName: "checkmark")
                                }
                            } else {
                                Text(item.displayName)
                                Text(item.payerLine)
                            }
                        }
                    }
                } header: {
                    Text("\(section.header) · \(section.payerLine)")
                }
            }

            if !current.addableProviders.isEmpty, let onAddProvider {
                Section("Add provider") {
                    ForEach(current.addableProviders) { provider in
                        Button {
                            onAddProvider(provider)
                        } label: {
                            Label("Add \(provider.displayName)…", systemImage: "plus.circle")
                        }
                    }
                }
            }
        } label: {
            label(current)
        }
        .accessibilityLabel("Model: \(current.currentLabel)")
        .accessibilityValue(current.currentPayer ?? "Choose model")
        .accessibilityHint("Switches the model and billing account for this channel")
    }
}

/// Compact toolbar trigger showing the current model name and opening the Liquid Glass model menu.
struct ModelPickerToolbarButton: View {
    let onAddProvider: (ProviderID) -> Void

    var body: some View {
        ModelPickerMenu(onAddProvider: onAddProvider) { snapshot in
            HStack(spacing: 4) {
                Text(snapshot.currentLabel)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier("model-picker-toolbar")
    }
}

extension Conversation {
    @ToolbarContentBuilder
    func conversationToolbar(needsYouCount: Int) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showSidebar()
            } label: {
                InkCountDrop(count: needsYouCount)
            }
            .accessibilityLabel("Channels")
            .accessibilityValue("\(needsYouCount) need you")
            .accessibilityIdentifier("channels")
        }
        ToolbarItem(placement: .principal) {
            channelTitleButton
        }
        ToolbarItem(placement: .topBarTrailing) {
            ModelPickerToolbarButton { router.path.append(.addProviderKey($0)) }
        }
    }

    var channelTitleButton: some View {
        let title = channel.name + ((store.tour || store.sourceTour) ? " · Tour" : "")
        return Button {
            showChannelPage()
        } label: {
            HStack(spacing: 5) {
                if channel.id != store.state.channels.first?.id {
                    ChannelSeal(id: channel.id, name: channel.name, size: 25)
                }
                Text(title).font(.headline).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.bold())
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .accessibilityHint("Channel details and connections")
        .accessibilityIdentifier("details")
    }
}
