import SwiftUI

/// The decisions that belong under one request, or the ones with no request left to sit under.
struct WriteReviews: View {
    let channel: Channel
    let turn: UUID?

    private var items: [WriteProposal] {
        (channel.writes ?? []).filter { item in
            if let turn { return item.origin == turn }
            return !channel.turns.contains { $0.id == item.origin }
        }
    }

    var body: some View {
        ForEach(items) { item in
            WriteReview(item: item).padding(.horizontal, 20).id(item.id)
        }
    }
}

/// Inline review of one action outside Blot: where it goes, who sends it, exactly what is sent
/// and what happens. Leaving the card alone keeps the decision pending.
struct WriteReview: View {
    let item: WriteProposal
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing = false
    @State private var working = false

    private var desk: WriteDesk { store.writes }

    var body: some View {
        if let adapter = desk.adapter(for: item) {
            VStack(alignment: .leading, spacing: 12) {
                header(adapter)
                if item.phase == .declined || item.phase == .withdrawn {
                    Text(summary(adapter)).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    details(adapter)
                }
                if let note = item.note {
                    Text(note).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("write-note")
                }
                controls(adapter)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                if item.needsDecision {
                    RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.35), lineWidth: 1)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("write-review")
            .sheet(isPresented: $editing) { WriteEditor(item: item, adapter: adapter) }
        }
    }

    private func header(_ adapter: WriteAdapter) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(adapter.title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(status(adapter)).font(.subheadline).foregroundStyle(.secondary)
                .accessibilityIdentifier("write-status")
        }
    }

    private func status(_ adapter: WriteAdapter) -> String {
        switch item.phase {
        case .pending: "Needs your decision. Nothing has been sent."
        case .approved: "Checking access"
        case .sending: "Sending"
        case .unconfirmed: "Not confirmed. It may have gone through."
        case .completed: adapter.done
        case .declined: "Declined. Nothing was sent."
        case .notSent: "Not sent"
        case .withdrawn: "Withdrawn. Nothing was sent."
        }
    }

    private func summary(_ adapter: WriteAdapter) -> String {
        adapter.targetFields.compactMap { item.target[$0.key] }.joined(separator: " · ")
    }

    @ViewBuilder private func details(_ adapter: WriteAdapter) -> some View {
        // After approval the card shows the approved copy, which is the only one that can be sent.
        let content = item.sealed?.content ?? item.content
        VStack(alignment: .leading, spacing: 10) {
            ForEach(adapter.targetFields) { field in
                row(field.label, item.target[field.key] ?? "", exact: true)
            }
            row("Account", "\(item.identity.login) on \(item.identity.provider)", exact: false)
            Divider()
            ForEach(adapter.contentFields) { field in
                let text = content[field.key] ?? ""
                row(field.label, text.isEmpty ? "Empty" : text, exact: false, dim: text.isEmpty)
            }
            if let preview = item.preview, !preview.isEmpty {
                row("Changes", preview, exact: true)
            }
            Divider()
            row("Effect", adapter.effect(target: item.target, identity: item.identity), exact: false)
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String, exact: Bool, dim: Bool = false) -> some View {
        let text = Text(verbatim: value).font(exact ? .subheadline.monospaced() : .subheadline)
            .foregroundStyle(dim ? .secondary : .primary).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        let name = Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    name
                    text
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    name.frame(width: 84, alignment: .leading)
                    text
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("write-" + label.lowercased())
    }

    @ViewBuilder private func controls(_ adapter: WriteAdapter) -> some View {
        switch item.phase {
        case .pending:
            if !desk.available {
                Text("This build can’t send it. Publishing needs a separate connection with write access.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true
                    )
                    .accessibilityIdentifier("write-unavailable")
            }
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(adapter.action) {
                    // The revision on screen is the one approved. A card that is out of date does nothing.
                    run { await desk.approve(item.id, revision: item.revision) }
                }
                .buttonStyle(.borderedProminent).disabled(!desk.available || working)
                .accessibilityIdentifier("write-approve")
                Button("Edit") { editing = true }.buttonStyle(.bordered).disabled(working)
                    .accessibilityIdentifier("write-edit")
                Button("Decline") { desk.decline(item.id) }.buttonStyle(.bordered).disabled(working)
                    .accessibilityIdentifier("write-decline")
            }
            .tint(.primary).font(.subheadline.weight(.medium))
        case .approved, .sending:
            ProgressView().accessibilityLabel(status(adapter))
        case .unconfirmed:
            // Checking only reads. There is deliberately no way to send again from here.
            Button(working ? "Checking" : "Check \(item.identity.provider)") {
                run { await desk.reconcile(item.id) }
            }
            .buttonStyle(.bordered).tint(.primary).disabled(working).font(.subheadline.weight(.medium))
            .accessibilityIdentifier("write-check")
        case .completed:
            if store.tour, item.receipt != nil {
                // The demo created nothing, so there is nothing real to open.
                Text("Demo only. Nothing was created on \(item.identity.provider).")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("write-receipt")
            } else if let receipt = item.receipt {
                Link(destination: receipt.url) {
                    Label("Open on \(item.identity.provider)", systemImage: "arrow.up.right")
                }
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("write-receipt")
            }
        case .notSent:
            Button("Review again") { desk.reviewAgain(item.id) }
                .buttonStyle(.bordered).tint(.primary).font(.subheadline.weight(.medium))
                .accessibilityIdentifier("write-review-again")
        case .declined, .withdrawn:
            EmptyView()
        }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        guard !working else { return }
        working = true
        Task { @MainActor in
            await work()
            working = false
        }
    }
}

private struct WriteEditor: View {
    let item: WriteProposal
    let adapter: WriteAdapter
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var content = [String: String]()
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(adapter.targetFields) { field in
                        LabeledContent(field.label, value: item.target[field.key] ?? "")
                    }
                    LabeledContent("Account", value: "\(item.identity.login) on \(item.identity.provider)")
                } footer: {
                    Text("The destination and account are fixed. Decline and ask again to change them.")
                }
                ForEach(adapter.contentFields) { field in
                    Section(field.label) {
                        TextField(
                            field.label,
                            text: Binding(
                                get: { content[field.key] ?? "" }, set: { content[field.key] = $0 }),
                            axis: field.multiline ? .vertical : .horizontal
                        )
                        .lineLimit(field.multiline ? 4...14 : 1...3)
                        .accessibilityIdentifier("write-field-" + field.key)
                    }
                }
                if let problem {
                    Section { Text(problem).accessibilityIdentifier("write-problem") }
                }
            }
            .navigationTitle(adapter.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.accessibilityIdentifier("write-save")
                }
            }
        }
        .onAppear { content = item.content }
    }

    /// Saving only changes the text. The updated card still needs its own decision.
    private func save() {
        var next = content
        for field in adapter.contentFields where !field.multiline {
            next[field.key] = (next[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        do {
            try store.writes.edit(item.id, content: next)
            guard store.state.write(item.id)?.content == next else {
                problem = "This decision is no longer open."
                return
            }
            dismiss()
        } catch {
            problem = (error as? WriteProblem)?.message ?? "This can’t be sent as written."
        }
    }
}

#if DEBUG
    extension Workspace {
        /// A fictional fix that was asked for explicitly, then a request to publish it.
        static var writeExample: Workspace {
            let me = WriteProposal.Identity(account: UUID(), provider: "GitHub", login: "finn-example")
            let ask = "Open a pull request for the trial label fix."
            var studio = Channel(name: "Studio", pinned: true)
            let turn = Turn(
                prompt: ask,
                workers: [
                    Worker(
                        title: "Trial label", instructions: [ask], phase: .finished,
                        answer:
                            "The fix is on fix/trial-label. Review the pull request below before it is opened."
                    )
                ])
            let reply = "Reply on issue 12 that the fix covers it."
            let second = Turn(
                prompt: reply,
                workers: [
                    Worker(
                        title: "Issue reply", instructions: [reply], phase: .finished,
                        answer: "Here is the comment for your review.")
                ])
            studio.turns = [turn, second]
            studio.anchor = turn.id
            studio.writes = [
                WriteProposal(
                    channel: studio.id, origin: turn.id, adapter: "github.pull-request", identity: me,
                    target: ["repo": "example-studio/checkout", "base": "main", "head": "fix/trial-label"],
                    content: [
                        "title": "Restore the one-tap trial label",
                        "body": "Starting a trial took two taps after the confirmation step was added."
                            + " This restores the original label and keeps the confirmation for paid plans.",
                    ], preview: "Checkout.swift +6 −14\nTrialTests.swift +22"),
                WriteProposal(
                    channel: studio.id, origin: second.id, adapter: "github.issue-comment", identity: me,
                    target: ["repo": "example-studio/checkout", "number": "12"],
                    content: ["body": "Confirmed on iOS 26. The trial label fix covers it."]),
            ]
            var result = Workspace()
            result.channels.append(studio)
            result.open(studio.id)
            return result
        }
    }
#endif
