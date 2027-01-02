import SwiftUI
import UIKit

/// Settings -> Accounts: one row per model provider with capability chips and device-local key management.
struct ProviderAccountsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var providers: ProviderAccountCenter
    @State private var addingProvider: ProviderID?
    @State private var confirmingRemoval: ProviderID?
    @State private var managingChatGPT = false

    private var computers: ComputerCenter? {
        guard let computers = store.computers,
            !store.usesFictionalIntentWorkspace || computers.testServer
        else { return nil }
        return computers
    }

    var body: some View {
        List {
            Section {
                chatGPTRow
                ForEach(ProviderID.apiKeyProviders) { provider in
                    apiProviderRow(provider)
                }
            } footer: {
                Text("Keys stay in this iPhone’s Keychain only. Never synced, logged or sent to a model.")
            }
        }
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $addingProvider) { provider in
            AddProviderKeyView(provider: provider) {
                addingProvider = nil
            }
        }
        .navigationDestination(isPresented: $managingChatGPT) {
            AccountPicker(embedded: true)
        }
        .task {
            providers.bind(computers: computers)
            providers.reload()
        }
    }

    @ViewBuilder
    private var chatGPTRow: some View {
        let connected = store.label != nil
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    chatGPTHeader(connected: connected)
                    Spacer(minLength: 8)
                    chatGPTAction(connected: connected)
                }
                VStack(alignment: .leading, spacing: 10) {
                    chatGPTHeader(connected: connected)
                    chatGPTAction(connected: connected)
                }
            }
            InkCapabilityChipRow(
                titles: ProviderID.chatgpt.capabilities.map(\.label),
                emphasized: connected
            )
            if connected && !store.testServerMode {
                Link(destination: PlanPause.usage) {
                    Label("Manage ChatGPT plan usage", systemImage: "chart.bar")
                        .font(.inkMeta)
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func chatGPTHeader(connected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ProviderID.chatgpt.displayName)
                .font(.headline)
            Text(connected ? (store.label ?? "Signed in") : store.accountStatus.summary)
                .font(.inkMeta)
                .foregroundStyle(InkColor.secondary)
                .privacySensitive()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func chatGPTAction(connected: Bool) -> some View {
        if connected {
            Button("Manage") {
                managingChatGPT = true
            }
            .buttonStyle(.borderless)
            .font(.inkStatus)
            .frame(minHeight: 44)
            .accessibilityIdentifier("chatgpt-manage")
        } else {
            InkConnectPill(title: "Sign in with ChatGPT", prominent: true) {
                managingChatGPT = true
            }
            .accessibilityIdentifier("chatgpt-sign-in")
        }
    }

    @ViewBuilder
    private func apiProviderRow(_ provider: ProviderID) -> some View {
        let summary = providers.summary(for: provider)
        let connected = summary != nil
        let available = provider != .openai || computers != nil || providers.isFixtureMode
        VStack(alignment: .leading, spacing: 10) {
            ProviderAccountRow(
                provider: provider,
                summary: summary,
                actionIdentifier: "add-key-\(provider.rawValue)",
                onAddKey: available ? { addingProvider = provider } : nil,
                onRequestRemove: { confirmingRemoval = provider }
            )
            if connected && provider == .openai {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        "Always keep going",
                        isOn: Binding(
                            get: { store.state.keepGoingAutomatically },
                            set: { store.setAlwaysKeepGoing($0) }
                        )
                    )
                    .accessibilityIdentifier("always-keep-going")
                    Text("Let OpenAI finish long tasks on your API key if you leave Blot.")
                        .font(.inkMeta)
                        .foregroundStyle(InkColor.secondary)
                }
                .padding(.top, 2)
            }
            if confirmingRemoval == provider && connected {
                HStack(spacing: 12) {
                    Button("Remove \(provider.displayName) key", role: .destructive) {
                        Task {
                            _ = await providers.remove(provider)
                            confirmingRemoval = nil
                        }
                    }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("confirm-remove-\(provider.rawValue)")
                    Button("Cancel") {
                        confirmingRemoval = nil
                    }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                }
                .font(.inkStatus)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Reusable provider row shared by Settings -> Accounts and inline capability prompts.
struct ProviderAccountRow: View {
    let provider: ProviderID
    let summary: ProviderAccountSummary?
    var actionIdentifier: String? = nil
    let onAddKey: (() -> Void)?
    let onRequestRemove: (() -> Void)?

    private var connected: Bool { summary != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    header
                    Spacer(minLength: 8)
                    actionControl
                }
                VStack(alignment: .leading, spacing: 10) {
                    header
                    actionControl
                }
            }
            InkCapabilityChipRow(
                titles: provider.capabilities.map(\.label),
                emphasized: connected,
                activeTitles: summary.map { Set($0.activeCapabilities.map(\.label)) }
            )
            if let missingPrompt = summary?.missingKeyPrompt, let onAddKey {
                InkConnectPill(title: missingPrompt, action: onAddKey)
                    .accessibilityIdentifier("add-missing-key-\(provider.rawValue)")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(provider.displayName)
                    .font(.headline)
                if summary?.isFixture == true {
                    InkCapabilityChip(title: "Test fixture")
                }
            }
            if let summary {
                Text(summary.accountLabel)
                    .font(.inkMeta)
                    .foregroundStyle(InkColor.secondary)
                    .privacySensitive()
            } else {
                Text(provider.payerLabel)
                    .font(.inkMeta)
                    .foregroundStyle(InkColor.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var actionControl: some View {
        if connected {
            if let onRequestRemove {
                Button("Remove", role: .destructive, action: onRequestRemove)
                    .buttonStyle(.borderless)
                    .font(.inkStatus)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("remove-key-\(provider.rawValue)")
            }
        } else if let onAddKey {
            InkConnectPill(title: "Add key", action: onAddKey)
                .accessibilityIdentifier(actionIdentifier ?? "add-key-\(provider.rawValue)")
        } else {
            Text("Unavailable here")
                .font(.inkMeta)
                .foregroundStyle(InkColor.secondary)
        }
    }
}

/// One-screen Add Key flow: Paste, live validation, success state + haptic, payer line, Details disclosure and minimal permissions.
struct AddProviderKeyView: View {
    let provider: ProviderID
    var onSaved: (() -> Void)? = nil

    @EnvironmentObject private var providers: ProviderAccountCenter
    @Environment(\.dismiss) private var dismiss
    @State private var keyText = ""
    @State private var state: ProviderKeyValidationState = .idle
    @State private var successCount = 0
    @State private var copiedPermissions = false
    @State private var autoSaveTask: Task<Void, Never>?
    @State private var didFinish = false
    @FocusState private var fieldFocused: Bool

    private var spec: ProviderKeySpec? { ProviderKeySpec.spec(for: provider) }

    private var formatError: String? {
        guard !keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return spec?.formatError(for: keyText)
    }

    private var canSubmit: Bool {
        let trimmed = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, formatError == nil else { return false }
        if case .checking = state { return false }
        return true
    }

    var body: some View {
        Form {
            if let spec {
                Section {
                    HStack(spacing: 8) {
                        SecureField(spec.placeholder, text: $keyText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.password)
                            .focused($fieldFocused)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("provider-key-field")
                            .onChange(of: keyText) { _, newValue in
                                if case .invalid = state { state = .idle }
                                scheduleAutoSave(for: newValue)
                            }
                        InkConnectPill(title: "Paste", systemImage: "doc.on.clipboard") {
                            pasteFromClipboard()
                        }
                        .accessibilityIdentifier("provider-key-paste")
                    }
                    .listRowSeparator(.hidden)

                    if let formatError {
                        Text(formatError)
                            .font(.inkMeta)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("provider-key-format-error")
                    }

                    validationView

                    if case .invalid = state, canSubmit {
                        InkConnectPill(title: "Save key", prominent: true) {
                            Task { await validateAndSave() }
                        }
                        .accessibilityIdentifier("provider-key-save")
                    }
                }

                Section {
                    Text(spec.payerLine(for: keyText))
                        .font(.inkBody)
                        .accessibilityIdentifier("provider-key-payer")
                    DisclosureGroup("Details") {
                        detailRow("Why", spec.detailsWhy)
                        detailRow("What is sent", spec.detailsWhatIsSent)
                        detailRow("To whom", spec.detailsToWhom)
                        detailRow("Who pays", spec.detailsWhoPays)
                        detailRow("Retention", spec.detailsRetention)
                    }
                    .accessibilityIdentifier("provider-key-details")
                }

                Section(spec.permissionsTitle) {
                    Text(spec.permissionsGuidance)
                        .font(.inkMeta)
                        .foregroundStyle(InkColor.secondary)
                    if let copyText = spec.permissionsCopyText {
                        Button(copiedPermissions ? "Copied permissions" : "Copy permissions") {
                            UIPasteboard.general.string = copyText
                            copiedPermissions = true
                        }
                        .frame(minHeight: 44)
                    }
                    Link(spec.portalTitle, destination: spec.portalURL)
                        .frame(minHeight: 44, alignment: .leading)
                    if let limitsTitle = spec.limitsTitle, let limitsURL = spec.limitsURL {
                        Link(limitsTitle, destination: limitsURL)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
        }
        .navigationTitle("Add \(provider.displayName) key")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .inkHaptic(.decisionRecorded, trigger: successCount)
        .onDisappear {
            autoSaveTask?.cancel()
            autoSaveTask = nil
        }
    }

    @ViewBuilder
    private var validationView: some View {
        switch state {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                Text("Checking key…")
                    .font(.inkMeta)
                    .foregroundStyle(InkColor.secondary)
            }
            .padding(.vertical, 4)
        case .valid(let label, let isFixture, _):
            InkValidationSuccessBadge(
                title: isFixture ? "Key saved (test fixture)" : "Key saved",
                subtitle: label
            )
            .accessibilityIdentifier("provider-key-success")
        case .invalid(let message):
            Text(message)
                .font(.inkMeta)
                .foregroundStyle(.red)
                .accessibilityIdentifier("provider-key-error")
        }
    }

    private func detailRow(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.inkStatus)
                .foregroundStyle(InkColor.primary)
            Text(text)
                .font(.inkMeta)
                .foregroundStyle(InkColor.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func scheduleAutoSave(for rawKey: String) {
        guard !state.isValid else { return }
        autoSaveTask?.cancel()
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, spec?.formatError(for: trimmed) == nil else { return }
        if case .checking = state { return }
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await validateAndSave()
        }
    }

    private func pasteFromClipboard() {
        guard
            let pasted = UIPasteboard.general.string?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !pasted.isEmpty
        else { return }
        autoSaveTask?.cancel()
        keyText = pasted
        if spec?.formatError(for: pasted) == nil {
            autoSaveTask = Task { await validateAndSave() }
        }
    }

    private func validateAndSave() async {
        let trimmed = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state = .checking
        let result = await providers.connect(provider, key: trimmed)
        state = result
        if case .valid = result {
            fieldFocused = false
            keyText = ""
            successCount += 1
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        if let onSaved {
            onSaved()
        } else {
            dismiss()
        }
    }
}

/// Inline browser capability prompt reusing the exact same provider rows (OpenAI + Grok).
struct InlineBrowserProvidersSection: View {
    @EnvironmentObject private var providers: ProviderAccountCenter
    let onSelectProvider: (ProviderID) -> Void

    var body: some View {
        Section {
            ForEach(ProviderID.browserProviders) { provider in
                ProviderAccountRow(
                    provider: provider,
                    summary: providers.summary(for: provider),
                    actionIdentifier: provider == .openai
                        ? "computer-setup" : "inline-add-\(provider.rawValue)",
                    onAddKey: { onSelectProvider(provider) },
                    onRequestRemove: nil
                )
                .padding(.vertical, 2)
            }
        } header: {
            Text("Choose a browser provider")
        } footer: {
            Text("Add your own key to run a hosted browser. Never used as a fallback for chat.")
        }
    }
}
