import SwiftUI

struct PlanModelMenu: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Menu {
            if store.needsModelChoice {
                Text("Your saved model isn’t listed for this account.")
            }
            Button {
                store.chooseModel(nil)
            } label: {
                if store.channel.selectedModel == nil {
                    Label("Auto", systemImage: "checkmark")
                } else {
                    Text("Auto")
                }
            }
            ForEach(store.models) { choice in
                Button {
                    store.chooseModel(choice.slug)
                } label: {
                    if choice.slug == store.channel.selectedModel {
                        Label(choice.displayName, systemImage: "checkmark")
                    } else {
                        Text(choice.displayName)
                    }
                }
            }
        } label: {
            if store.needsModelChoice {
                Label("Choose another model", systemImage: "arrow.triangle.2.circlepath")
                    .frame(minHeight: 44)
            } else {
                let name =
                    store.models.first { $0.slug == store.channel.selectedModel }?.displayName ?? "Auto"
                Label("Model · " + name, systemImage: "cpu")
            }
        }
        .disabled(store.loading || store.suspended)
        .accessibilityIdentifier("plan-model")
    }
}

struct AccountPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var hub: WorkspaceHub
    @Environment(\.dismiss) private var dismiss
    @StateObject private var login = Login()
    @State private var saved = [SavedAccount]()
    @State private var loading = true
    @State private var newAccount = AccountSlot(id: UUID())
    @State private var pending: AccountSlot?
    @State private var signingOut: SavedAccount?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List {
                if loading || login.busy { ProgressView("Checking accounts…") }
                if let problem { Text(problem).foregroundStyle(.secondary) }
                if !saved.isEmpty {
                    Section("On this iPhone") {
                        ForEach(saved) { profile in accountRow(profile) }
                    }
                    Section {
                        Button("Add ChatGPT account", systemImage: "person.badge.plus") {
                            pending = newAccount
                        }.disabled(login.busy || loading)
                    } footer: {
                        Text(
                            "Each registration has its own channels, drafts and ChatGPT plan. To use a saved workspace, select it above. Switching interrupts local work."
                        )
                    }
                } else if !loading && problem == nil {
                    Text(
                        "Continue with ChatGPT in your conversation first. You can then add another account here."
                    )
                }
            }
            .navigationTitle("ChatGPT accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.disabled(login.busy || loading) }
            .interactiveDismissDisabled(login.busy || loading)
            .task {
                await reloadProfiles()
                loading = false
            }
            .sheet(item: $login.browser, onDismiss: login.dismissed) { $0.ignoresSafeArea() }
            .confirmationDialog(
                "Sign out of this saved account?",
                isPresented: Binding(get: { signingOut != nil }, set: { if !$0 { signingOut = nil } }),
                titleVisibility: .visible, presenting: signingOut
            ) { profile in
                Button("Sign out of Account \(profile.number)", role: .destructive) { disconnect(profile) }
                Button("Cancel", role: .cancel) {}
            } message: { profile in
                if profile.requiresSignIn {
                    Text(
                        profile.label + " · Account " + String(profile.number)
                            + "\nHistory stays on this iPhone. Blot can only revoke the last saved session. Disconnect Blot in ChatGPT Settings to remove any newer access."
                    )
                } else {
                    Text(
                        profile.label + " · Account " + String(profile.number)
                            + "\nHistory stays on this iPhone. Your current account and its tasks stay open.")
                }
            }
            .alert(
                "Switch after sign-in?",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                presenting: pending
            ) { slot in
                Button("Continue with ChatGPT") { start(slot) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(
                    "After authorization, this iPhone will pause current tasks and open a separate workspace. New requests use the selected ChatGPT plan. Nothing in this workspace will be sent to that account."
                )
            }
        }
    }

    private func accountRow(_ profile: SavedAccount) -> some View {
        let current = profile.id == store.account.slot
        return HStack(spacing: 8) {
            Button {
                pending = profile.id
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(profile.label).font(.headline)
                    Text(
                        "Account \(profile.number) · "
                            + (profile.cleanupPending
                                ? "Sign-out pending"
                                : (profile.requiresSignIn ? "Sign in again" : profile.status.summary))
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                }.multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(current)
                .accessibilityAddTraits(current ? .isSelected : [])
            if current {
                Image(systemName: "checkmark").accessibilityLabel("Current account")
            }
            if current
                ? canClearInterrupted(profile)
                : (profile.status != .signedOut || profile.cleanupPending || profile.requiresSignIn)
            {
                Button {
                    signingOut = profile
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.borderless).accessibilityLabel("Sign out of Account \(profile.number)")
            }
        }.disabled(login.busy || loading)
    }

    private func reloadProfiles() async {
        guard !store.testServerMode else { return }
        do {
            saved = try await store.account.profiles()
            if saved.contains(where: { $0.id == newAccount }) {
                newAccount = AccountSlot(id: UUID())
            }
        } catch {
            // An exchange may have succeeded before Keychain became unavailable.
            // Never offer a potentially registered slot as a fresh account.
            saved = []
            problem = [problem, "Unlock this iPhone and reopen accounts to check which sign-ins were saved."]
                .compactMap { $0 }.joined(separator: " ")
        }
    }

    private func canClearInterrupted(_ profile: SavedAccount) -> Bool {
        profile.requiresSignIn && !store.loading && store.accountStatus == .signedOut
    }

    private func disconnect(_ profile: SavedAccount) {
        guard !store.testServerMode, !loading, !login.busy else { return }
        if profile.id == store.account.slot {
            guard canClearInterrupted(profile), store.interrupt() else { return }
        }
        loading = true
        problem = nil
        Task {
            defer { loading = false }
            do {
                try await store.account.disconnectSaved(profile)
            } catch {
                problem = (error as? Problem)?.message ?? "Check Keychain access and try signing out again."
            }
            await reloadProfiles()
        }
    }

    private func start(_ slot: AccountSlot) {
        guard !store.testServerMode, !login.busy, !loading else { return }
        problem = nil
        guard store.save() else {
            problem = "Couldn’t save the workspace before sign-in. Check available storage."
            return
        }
        let candidate = Account(slot: slot)
        login.start(candidate) { result in
            loading = true
            Task {
                defer { loading = false }
                do {
                    _ = try result.get()
                    try await hub.activate(candidate, afterSignIn: true)
                } catch {
                    if !(error is CancellationError) {
                        problem =
                            (error as? Problem)?.message
                            ?? "Couldn’t switch accounts. Your workspace is unchanged."
                    }
                    await reloadProfiles()
                }
            }
        }
    }
}
