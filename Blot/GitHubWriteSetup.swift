import SwiftUI

/// One row in channel details. Absent when this build has no GitHub registration or shows the demo.
struct GitHubWriteSection: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if let access = GitHubWriteAccess.device, !store.tour {
            Section {
                NavigationLink {
                    GitHubWriteSettings(access: access, channel: store.channel.id)
                } label: {
                    LabeledContent("Publish to GitHub", value: store.channel.writeAccess?.repo ?? "Off")
                }
                .accessibilityIdentifier("github-write")
            } header: {
                Text("Connections · GitHub publishing")
            } footer: {
                Text(
                    "Comments and pull requests in one repository you choose. You review the exact text before anything is sent."
                )
            }
        }
    }
}

/// Choose where this channel may publish, start a comment or pull request, or disconnect.
struct GitHubWriteSettings: View {
    private enum Draft: String, Identifiable {
        case comment = "github.issue-comment"
        case pull = "github.pull-request"
        var id: String { rawValue }
    }

    let access: GitHubWriteAccess
    let channel: UUID
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var accounts = [GitHubWriteAccount]()
    @State private var status: GitHubWriteStatus?
    @State private var connecting = false
    @State private var draft: Draft?
    @State private var notice: String?

    private var binding: GitHubWriteBinding? {
        store.state.channels.first { $0.id == channel }?.writeAccess
    }

    var body: some View {
        List {
            if let binding {
                Section {
                    LabeledContent("Repository", value: binding.repo)
                    LabeledContent("Account", value: binding.login)
                    Text(
                        store.publisher == nil
                            ? "Sign in with ChatGPT to publish from this channel."
                            : status?.summary ?? "Checking GitHub"
                    )
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("github-write-status")
                } footer: {
                    Text(
                        "Only this channel uses this choice. Blot checks the account and repository with GitHub again each time you approve."
                    )
                }
                Section {
                    Button("Write a comment") { draft = .comment }.accessibilityIdentifier(
                        "github-write-comment")
                    Button("Open a pull request") { draft = .pull }.accessibilityIdentifier(
                        "github-write-pull")
                } footer: {
                    Text("Each one appears in the conversation for review. Nothing is sent from this screen.")
                }
                Section {
                    Button("Stop publishing from this channel") { choose(nil) }
                        .accessibilityIdentifier("github-write-stop")
                    Button("Disconnect \(binding.login) from \(binding.repo)", role: .destructive) {
                        disconnect(binding.account)
                    }
                    .accessibilityIdentifier("github-write-disconnect")
                } footer: {
                    Text(
                        "Stopping withdraws this channel’s undecided reviews and keeps the sign-in. Disconnect deletes the sign-in from this iPhone’s Keychain, asks GitHub to revoke it and withdraws reviews that could still be sent in every channel. Finished reviews stay in the conversation. To remove the GitHub App itself, use GitHub’s Applications settings."
                    )
                }
            } else if store.publisher == nil {
                Section {
                    Text(
                        "Sign in with ChatGPT first. A GitHub sign-in for publishing belongs to one workspace."
                    )
                    .foregroundStyle(.secondary).accessibilityIdentifier("github-write-signed-out")
                }
            } else {
                if !accounts.isEmpty {
                    Section("Use a connected repository") {
                        ForEach(accounts) { account in
                            Button {
                                choose(account)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(account.repo).foregroundStyle(.primary)
                                    Text(account.stale ? "\(account.login) · Connect again" : account.login)
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .disabled(account.stale)
                            .swipeActions {
                                Button("Disconnect", role: .destructive) { disconnect(account.id) }
                            }
                        }
                    }
                }
                Section {
                    Button("Connect a repository", systemImage: "plus") { connecting = true }
                        .accessibilityIdentifier("github-write-connect")
                } footer: {
                    Text(
                        "Publishing uses its own sign-in, kept apart from anything Blot reads. It can post comments and open pull requests in one repository, and only after you approve each one."
                    )
                }
            }
            if let notice {
                Section { Text(notice).accessibilityIdentifier("github-write-notice") }
            }
        }
        .navigationTitle("Publish to GitHub").navigationBarTitleDisplayMode(.inline)
        .task(id: [binding?.account, store.publisher]) { await reload() }
        .sheet(isPresented: $connecting) {
            if let owner = store.publisher {
                GitHubWriteConnect(access: access, owner: owner, suggested: store.channel.repo ?? "") {
                    account in
                    // The workspace changed while GitHub was asked: this sign-in is not chosen here.
                    guard store.publisher == owner else { return }
                    choose(account)
                }
            }
        }
        .sheet(item: $draft) { kind in
            if let binding {
                GitHubWriteDraft(channel: channel, binding: binding, adapter: kind.rawValue) { dismiss() }
            }
        }
    }

    private func reload() async {
        status = nil
        guard let owner = store.publisher else {
            accounts = []
            return
        }
        accounts = await access.accounts(owner: owner)
        if let binding { status = await access.status(binding.account, owner: owner) }
    }

    private func choose(_ account: GitHubWriteAccount?) {
        store.state.setWriteAccess(
            account.map { GitHubWriteBinding(account: $0.id, login: $0.login, repo: $0.repo) }, in: channel)
        store.save()
        notice = nil
    }

    private func disconnect(_ id: UUID) {
        // Removing access stays possible after ChatGPT sign-out, for the workspace still on screen.
        guard let owner = store.state.owner else { return }
        Task {
            do {
                let accepted = try await access.disconnect(id, owner: owner)
                guard store.state.owner == owner else { return }
                store.state.removeWriteAccess(id)
                store.save()
                notice =
                    accepted
                    ? "Disconnected. GitHub accepted the request to revoke this sign-in."
                    : "Removed from this iPhone. GitHub didn’t confirm revoking it. Blot asks again when it next opens. To be sure now, revoke it in GitHub’s Applications settings."
            } catch {
                notice = error.localizedDescription
            }
            await reload()
        }
    }
}

/// Consent first, then a code to enter on github.com. No token is typed or shown.
private struct GitHubWriteConnect: View {
    let access: GitHubWriteAccess
    let owner: UUID
    let suggested: String
    let connected: (GitHubWriteAccount) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var repo = ""
    @State private var code: GitHubWriteCode?
    @State private var problem: GitHubWriteFailure?
    @State private var waiting: Task<Void, Never>?
    @State private var starting = false

    var body: some View {
        NavigationStack {
            Form {
                if let code {
                    Section {
                        Text(verbatim: code.userCode).font(.title.monospaced().weight(.semibold))
                            .textSelection(.enabled).accessibilityLabel(
                                "Code " + code.userCode.map(String.init).joined(separator: " ")
                            )
                            .accessibilityIdentifier("github-write-code")
                        Button("Copy code") { UIPasteboard.general.string = code.userCode }
                        Link("Open GitHub to enter it", destination: code.page)
                    } header: {
                        Text("Enter this code on GitHub")
                    } footer: {
                        Text(
                            "GitHub asks you to sign in and confirm. Come back here afterwards. Blot is waiting for \(code.repo)."
                        )
                    }
                    if !code.narrowed {
                        Section {
                            Text(
                                "Blot couldn’t look up \(code.repo) before sign-in, as with any private repository. GitHub’s sign-in will cover every repository this GitHub App is installed on for you. Blot still publishes only to \(code.repo)."
                            )
                            .accessibilityIdentifier("github-write-broad")
                        }
                    }
                    Section { ProgressView("Waiting for GitHub") }
                } else {
                    Section {
                        TextField("owner/project", text: $repo).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().keyboardType(.URL)
                            .accessibilityIdentifier("github-write-repo")
                    } header: {
                        Text("Repository")
                    } footer: {
                        Text(
                            "You choose the GitHub account on github.com. This build’s GitHub App must be installed on the repository with Issues and Pull requests set to Read and write. Blot keeps the sign-in in this iPhone’s Keychain, sends it only to GitHub and never to OpenAI. It can’t merge, push code or change settings."
                        )
                    }
                    Section {
                        Button(starting ? "Asking GitHub" : "Get a code") { start() }
                            .disabled(starting || !GitHubWrite.names(trimmed))
                            .accessibilityIdentifier("github-write-start")
                    }
                }
                if let problem {
                    Section {
                        Text(problem.localizedDescription).accessibilityIdentifier("github-write-problem")
                        if case .notInstalled(let page?) = problem {
                            Link("Install the GitHub App", destination: page)
                        }
                    }
                }
            }
            .navigationTitle("Connect GitHub").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear { if repo.isEmpty { repo = suggested } }
        .onDisappear {
            waiting?.cancel()
            if let code { Task { await access.cancel(code.id) } }
        }
    }

    private var trimmed: String { repo.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func start() {
        starting = true
        problem = nil
        waiting = Task {
            defer { starting = false }
            do {
                let issued = try await access.begin(repo: trimmed, owner: owner)
                code = issued
                let account = try await access.finish(issued.id)
                // Cancelled while GitHub answered: the sign-in is kept but this channel doesn't choose it.
                guard !Task.isCancelled else { return }
                connected(account)
                dismiss()
            } catch {
                code = nil
                if !Task.isCancelled { problem = error as? GitHubWriteFailure ?? .unavailable }
            }
        }
    }
}

/// A person writes the comment or pull request themselves. Saving creates a review, not a request.
private struct GitHubWriteDraft: View {
    let channel: UUID
    let binding: GitHubWriteBinding
    let adapter: String
    let created: () -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var target = [String: String]()
    @State private var content = [String: String]()
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let adapter = GitHubWrite.registry[adapter] {
                    Section {
                        LabeledContent("Repository", value: binding.repo)
                        LabeledContent("Account", value: binding.login)
                        ForEach(adapter.targetFields.filter { $0.key != "repo" }) { field in
                            TextField(field.label, text: value($target, field.key))
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .keyboardType(field.key == "number" ? .numberPad : .default)
                                .accessibilityIdentifier("github-draft-" + field.key)
                        }
                    }
                    ForEach(adapter.contentFields) { field in
                        Section(field.label) {
                            TextField(
                                field.label, text: value($content, field.key),
                                axis: field.multiline ? .vertical : .horizontal
                            )
                            .lineLimit(field.multiline ? 4...14 : 1...3)
                            .accessibilityIdentifier("github-draft-" + field.key)
                        }
                    }
                    if let problem {
                        Section { Text(problem).accessibilityIdentifier("github-draft-problem") }
                    }
                }
            }
            .navigationTitle(GitHubWrite.registry[adapter]?.title ?? "").navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Review") { review() }.accessibilityIdentifier("github-draft-review")
                }
            }
        }
    }

    private func value(_ fields: Binding<[String: String]>, _ key: String) -> Binding<String> {
        Binding(get: { fields.wrappedValue[key] ?? "" }, set: { fields.wrappedValue[key] = $0 })
    }

    private func review() {
        var fields = target.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        fields["repo"] = binding.repo
        var text = content
        for field in GitHubWrite.registry[adapter]?.contentFields ?? [] where !field.multiline {
            text[field.key] = (text[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        do {
            let id = try store.state.proposeWrite(
                in: channel, adapter: adapter, target: fields, content: text)
            guard store.save() else {
                // Keep the text on screen instead of a review that would vanish on relaunch.
                if let index = store.state.channels.firstIndex(where: { $0.id == channel }) {
                    store.state.channels[index].writes?.removeAll { $0.id == id }
                }
                problem = "Blot couldn’t save this. Free some storage and try again."
                return
            }
            dismiss()
            created()
        } catch {
            problem = (error as? WriteProblem)?.message ?? "This can’t be sent as written."
        }
    }
}
