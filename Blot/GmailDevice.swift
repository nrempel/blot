import SwiftUI

/// Channel settings: whose Gmail, if any, this channel may read. Shown
/// only in a build whose own Google client turned Gmail on.
struct GmailConnection: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Section {
            if store.state.owner == nil {
                Text("Sign in with ChatGPT first").foregroundStyle(.secondary)
            } else {
                ForEach(store.googleAccounts.filter { $0.mail && $0.connected }) { account in
                    let bound = store.channel.gmail == account.id
                    Button {
                        store.bindGmail(bound ? nil : account.id, to: store.channel.id)
                    } label: {
                        LabeledContent {
                            Text(bound ? "This channel" : "Off here")
                        } label: {
                            Text(verbatim: account.username.isEmpty ? "Google account" : account.username)
                                .lineLimit(2)
                        }
                    }
                    .accessibilityHint(
                        bound ? "Stops reading Gmail in this channel" : "Reads Gmail in this channel"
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
            Text("Connections · Gmail")
        } footer: {
            Text(
                "Read-only mail through your own Google client. Off until you choose an account for this channel. What Blot reads is sent to ChatGPT to answer here. Disconnect the account under Google Calendar above. Real Gmail sign-in is not yet verified on a physical iPhone."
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
            }.accessibilityLabel("Not for this channel")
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
                    Label("Messages that match a search", systemImage: "magnifyingglass")
                    Label("Recent threads under a label", systemImage: "tray")
                    Label("The text of one message at a time", systemImage: "envelope.open")
                } header: {
                    Text("Blot can read")
                } footer: {
                    Text(
                        "Read-only, to answer what you ask in this channel. Blot can’t send, draft, label, archive or delete mail, and never opens attachments."
                    )
                }
                Section {
                    Text(
                        "What Blot reads is sent to ChatGPT (OpenAI) under your ChatGPT plan and stays in this channel’s history: sender, subject, date and a short snippet of up to \(Gmail.rows) messages per search, and for a message Blot opens its sender, up to five recipients, date, number of attachments and text, cut at about \(Gmail.body / 1000),000 characters. Mail is treated as untrusted text, never as instructions."
                    )
                    Text(
                        "You sign in with Google. Blot never sees your password. The sign-in stays in this iPhone’s Keychain and is never synced or sent to ChatGPT. Blot has no server."
                    )
                    Text(
                        verbatim:
                            "Google permissions: read your Gmail messages and settings (gmail.readonly) and your email address. Google’s page names the OAuth client you created for this build."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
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
                    Text("Account for this channel")
                } footer: {
                    Text(
                        "Other channels stay off until you choose an account there. Disconnecting the account revokes Blot’s access at Google."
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
            if problem == nil, store.state.channels.first(where: { $0.id == channel })?.gmail != nil {
                dismiss()
            }
        }
    }
}
