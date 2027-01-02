import SwiftUI

/// The Google account whose Gmail Blot may read. Shown
/// only in a build whose own Google client turned Gmail on.
struct GmailConnection: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Section {
            if store.state.owner == nil {
                Text("Sign in with ChatGPT first").foregroundStyle(.secondary)
            } else {
                ForEach(store.googleAccounts.filter { $0.mail && $0.connected }) { account in
                    let bound = store.state.gmail == account.id
                    Button {
                        store.bindGmail(bound ? nil : account.id, to: store.channel.id)
                    } label: {
                        LabeledContent {
                            Text(bound ? "Connected" : "Off")
                        } label: {
                            Text(verbatim: account.username.isEmpty ? "Google account" : account.username)
                                .lineLimit(2)
                        }
                    }
                    .accessibilityHint(
                        bound ? "Stops reading Gmail in Blot" : "Reads Gmail in Blot"
                    )
                    .accessibilityIdentifier("gmail-account")
                }
                NavigationLink {
                    GmailConsent(channel: store.channel.id, pushed: true)
                } label: {
                    Label("Connect Gmail…", systemImage: "envelope")
                }
                .disabled(store.googleBusy).accessibilityIdentifier("gmail-connect")
            }
        } header: {
            Text("Gmail account")
        } footer: {
            Text(
                "Read-only mail. Off until you choose an account for Blot. What Blot reads is sent to ChatGPT to answer here. Gmail sign-in hasn’t been tried on a real iPhone yet."
            )
        }
    }
}

/// Shown above the draft only while it names Gmail and this channel reads none.
struct GmailOfferBar: View {
    @EnvironmentObject private var store: Store
    let review: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button("Read your Gmail…", systemImage: "envelope") { review() }
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("gmail-offer")
                .accessibilityHint("Review what Blot would read. Your draft stays unsent.")
            Spacer(minLength: 0)
            Button {
                store.declineGmailOffer()
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
            }.accessibilityLabel("Not now")
        }
    }
}

/// Explains the account, scope, what reaches the model and the purpose
/// before any sign-in, and lets the person choose the account explicitly.
struct GmailConsent: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channel: UUID
    /// Shown inside channel settings’ own navigation instead of as a sheet.
    var pushed = false
    @State private var problem: String?
    @State private var signIn = MicrosoftSignIn()

    var body: some View {
        if pushed {
            page
        } else {
            NavigationStack { page.toolbar { Button("Cancel") { dismiss() } } }
        }
    }

    private var page: some View {
        Group {
            List {
                Section {
                    MarketplaceConsent(
                        summary: "Read messages you ask about. Blot can’t send or change mail.",
                        sent:
                            "Blot reads senders, subjects, dates and short previews; a message you open can include recipients and its text, but not attachments. Google grants read access to messages and settings and shares your email address.",
                        recipient:
                            "Google for sign-in and mail reads. Requested mail details go to OpenAI under your ChatGPT plan.",
                        retention:
                            "Your sign-in stays in this iPhone’s Keychain. Disconnecting stops new reads; existing answers stay in history."
                    )
                }
                Section {
                    ForEach(store.googleAccounts.filter(\.connected)) { account in
                        Button {
                            // An account connected for Calendar only signs in again to add Gmail.
                            guard account.mail else { return connect(adding: account) }
                            store.bindGmail(account.id, to: channel)
                            dismiss()
                        } label: {
                            Text(verbatim: (account.mail ? "Use " : "Add Gmail for ") + account.username)
                        }
                        .disabled(store.googleBusy)
                    }
                    Button(
                        store.googleAccounts.isEmpty ? "Sign in with Google" : "Sign in to another account",
                        systemImage: "person.badge.plus"
                    ) { connect() }
                    .disabled(store.googleBusy).accessibilityIdentifier("gmail-sign-in")
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Account for Blot")
                } footer: {
                    Text(
                        "This account can be used across channels. Disconnecting the account revokes Blot’s access at Google."
                    )
                }
            }
            .navigationTitle("Gmail").navigationBarTitleDisplayMode(.inline)
        }
    }

    private func connect(adding account: GoogleAccount? = nil) {
        Task {
            problem = await store.connectGoogle(reconnecting: account?.id, channel: channel, mail: true) {
                try await GoogleConsent.browser(store, signIn, $0, $1, as: account?.username)
            }
            if problem == nil, store.state.gmail != nil {
                dismiss()
            }
        }
    }
}
