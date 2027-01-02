import SwiftUI

/// Where a hand-off starts: the details of a channel that already follows a repository.
/// Absent unless this build holds a write-capable connection, which no released build does.
struct HandoffEntry: View {
    @EnvironmentObject private var store: Store
    let done: () -> Void

    var body: some View {
        if let identity = store.writes.handoffAccount(for: store.channel), let repo = store.channel.repo,
            !store.channel.turns.isEmpty
        {
            Section {
                // A further screen on the channel page, not another sheet.
                NavigationLink {
                    HandoffComposer(channel: store.channel, repo: repo, identity: identity, added: done)
                } label: {
                    Label("Hand off to coding agent", systemImage: "arrow.up.forward.app")
                }
                .accessibilityIdentifier("handoff-start")
                Text("\(CodingHandoff.agent) · \(identity.login) · \(repo)")
                    .font(.footnote).foregroundStyle(ReviewDetailStyle())
                DisclosureGroup("Details") {
                    Text("Review the exact request before approving. Nothing is sent before approval.")
                }.font(.footnote)
            }
        }
    }
}

private struct HandoffComposer: View {
    let channel: Channel
    let repo: String
    let identity: WriteProposal.Identity
    let added: () -> Void
    @EnvironmentObject private var store: Store
    @State private var task = ""
    @State private var base = "main"
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("To", value: CodingHandoff.agent)
                    .accessibilityIdentifier("handoff-recipient")
                LabeledContent("Repository", value: repo)
                    .accessibilityIdentifier("handoff-repository")
                LabeledContent("Account", value: "\(identity.login) on \(identity.provider)")
                LabeledContent("Base branch") {
                    TextField("Base branch", text: $base).multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("handoff-branch")
                }
                Text("Copilot works on a new branch.")
                    .foregroundStyle(ReviewDetailStyle())
                DisclosureGroup("Details") {
                    Text("Copilot starts from the base branch above. Review the exact task before approving.")
                }
            }
            Section("Task") {
                TextField("What should it do?", text: $task, axis: .vertical).lineLimit(4...14)
                    .accessibilityIdentifier("handoff-task")
            }
            if let problem {
                Section { Text(problem).accessibilityIdentifier("handoff-problem") }
            }
        }
        .navigationTitle("Hand off").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Review") { review() }.accessibilityIdentifier("handoff-review")
            }
        }
    }

    private func review() {
        do {
            let proposal = try store.writes.handoff(
                from: channel, base: base.trimmingCharacters(in: .whitespaces), task: task)
            guard store.state.addWrite(proposal), store.save() else {
                store.state.changeWrite(proposal.id) { _ = $0.withdraw("Blot couldn’t save this.") }
                problem = "Blot couldn’t save this. Nothing was sent."
                return
            }
            added()
        } catch {
            problem = (error as? WriteProblem)?.message ?? "Blot couldn’t prepare this."
        }
    }
}

/// What the agent is doing after a hand-off, with its task and pull request as evidence.
struct HandoffProgress: View {
    let item: WriteProposal
    @EnvironmentObject private var store: Store
    @State private var checking = false

    private var desk: WriteDesk { store.writes }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.progress?.status.label ?? "Working").font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("handoff-status")
                Text(item.progress?.detail ?? "Sent. Waiting for the first status.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true
                    )
                    .accessibilityIdentifier("handoff-detail")
            }
            .accessibilityElement(children: .combine)
            if store.tour {
                // The demo created nothing, so there is nothing real to open.
                Text(
                    item.progress?.evidence == nil
                        ? "Demo only. Nothing was sent to GitHub."
                        : "Demo only. No pull request exists."
                )
                .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("handoff-evidence")
            } else {
                if let pull = item.progress?.evidence {
                    Link(destination: pull) { Label("Open pull request", systemImage: "arrow.up.right") }
                        .frame(minHeight: 44).accessibilityIdentifier("handoff-evidence")
                }
                if let receipt = item.receipt {
                    Link(destination: receipt.url) {
                        Label("Open task on GitHub", systemImage: "arrow.up.right")
                    }
                    .frame(minHeight: 44).accessibilityIdentifier("write-receipt")
                }
            }
            if desk.follows(item) {
                Button(checking ? "Checking" : "Check now") { check() }
                    .buttonStyle(.bordered).tint(.primary).disabled(checking)
                    .accessibilityIdentifier("handoff-check")
            }
        }
        .font(.subheadline.weight(.medium))
        // Looks only while the card is on screen. Nothing runs when Blot is closed.
        .task(id: item.id) {
            while !Task.isCancelled, desk.follows(item), desk.proposal(item.id).map(desk.follows) == true {
                await desk.track(item.id)
                try? await Task.sleep(for: .seconds(store.tour ? 2 : 45))
            }
        }
    }

    private func check() {
        guard !checking else { return }
        checking = true
        Task {
            await desk.track(item.id)
            checking = false
        }
    }
}
