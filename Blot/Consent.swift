import SwiftUI

/// System secondary text can fall below 4.5:1 on both grouped backgrounds and list rows.
struct ReviewDetailStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        InkColor.primary.opacity(environment.inkContrast == .increased ? 0.9 : 0.7)
    }
}

struct ConsentSheet: View {
    let proposal: ConsentProposal
    var canContinue = true
    var primaryIdentifier = "consent-continue"
    var extra: String? = nil
    var relatedLink: (title: String, destination: URL)? = nil
    let proceed: () -> Void
    let cancel: () -> Void

    var body: some View {
        List {
            Section {
                switch proposal {
                case .chatGPTPlan(let search):
                    Text("OpenAI · Your eligible ChatGPT plan")
                    Text("Messages and relevant channel context go to OpenAI when you send.")
                    if search { Text("Search queries may go to OpenAI’s search providers.") }
                    Text("Browser tasks are extra, billed to your OpenAI API account.")
                case .github(let channel, let login):
                    Text("GitHub · Read-only access · No plan use to connect")
                    if let login { LabeledContent("Account", value: "@" + login) }
                    if let channel { LabeledContent("Channel", value: channel) }
                    Text("OpenAI gets only evidence you select and send, using your ChatGPT plan.")
                case .webSearch(let account, let model, let query):
                    Text("OpenAI · Your eligible ChatGPT plan")
                    LabeledContent("Account", value: account)
                    LabeledContent("Model", value: model)
                    Text("Only this query is sent. It may go to OpenAI’s search providers.")
                    Text(verbatim: query).textSelection(.enabled)
                        .accessibilityIdentifier("consent-query")
                }
                DisclosureGroup("Details") {
                    switch proposal {
                    case .chatGPTPlan, .github:
                        Text(verbatim: proposal.whatIsSent)
                    case .webSearch:
                        Text("No other workspace content is sent for this search.")
                    }
                    Text(verbatim: proposal.whoPays)
                }.foregroundStyle(ReviewDetailStyle())
            }
            if let relatedLink { Link(relatedLink.title, destination: relatedLink.destination) }
            if let extra { Section { Text(extra).foregroundStyle(ReviewDetailStyle()) } }
        }
        .navigationTitle(proposal.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Button(action: proceed) {
                    Text(proposal.primaryAction)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(uiColor: .label))
                .foregroundStyle(Color(uiColor: .systemBackground))
                .disabled(!canContinue)
                .accessibilityIdentifier(primaryIdentifier)
                Button(proposal.cancelAction, role: .cancel, action: cancel)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("consent-cancel")
            }
            .padding([.horizontal, .top])
            .background(.bar)
        }
    }
}

extension Conversation {
    func consentContent(_ search: SearchConsent?) -> some View {
        let proposal =
            search.map {
                ConsentProposal.webSearch(account: $0.account, model: $0.model.label, query: $0.draft.text)
            } ?? .chatGPTPlan(includesWebSearch: store.searchEnabled)
        return NavigationStack {
            ConsentSheet(
                proposal: proposal,
                proceed: {
                    router.dismiss()
                    if let search { store.search(search) } else { signIn() }
                },
                cancel: { router.dismiss() }
            )
        }
    }

    var resumeTitle: String {
        if ineligible && typeSize.isAccessibilitySize { return "Check access?" }
        return checkingAccess ? "Check ChatGPT access?" : "Resume plan requests?"
    }

    var resumeActionTitle: String {
        if ineligible && typeSize.isAccessibilitySize { return "Check" }
        return checkingAccess ? "Check access" : "Resume"
    }

    var resumeMessage: String {
        #if DEBUG
            if store.testServerMode {
                return "The next request goes to the test server. Nothing will be sent now."
            }
        #endif
        if ineligible {
            if typeSize.isAccessibilitySize { return "No message is sent." }
            return
                "Choose another account or workspace. If your eligibility changed, choose Check access to reload the model list. Your previous request won’t be repeated."
        }
        return checkingAccess
            ? "Check access reloads the model list. If that fails, sign in again with the same ChatGPT account to renew plan access and check its models. Neither action sends a message."
            : "No messages will be sent now. Your next request will use your ChatGPT plan and may still be limited."
    }

    func connect() {
        focused = false
        #if DEBUG
            if store.testServerMode {
                Task { await store.loadAccount() }
                return
            }
        #endif
        router.present(.consent(nil))
    }

    func signIn() {
        guard !store.testServerMode else { return }
        focused = false
        guard store.save() else { return }
        #if targetEnvironment(simulator)
            let checkCancellation = store.cancellationCheck()
        #endif
        login.start(store.account) { result in
            switch result {
            case .success:
                Task { await store.loadAccount(afterSignIn: true) }
            case .failure(let error):
                if error is CancellationError {
                    #if targetEnvironment(simulator)
                        checkCancellation()
                    #endif
                } else {
                    let problem = error as? Problem
                    store.issue = problem?.message ?? "Sign-in failed. Try again."
                    if problem?.recovery == .consent {
                        Task { await store.loadAccount() }
                    }
                }
            }
        }
    }
}
