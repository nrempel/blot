import AuthenticationServices
import SwiftUI

extension WebAuthenticationSession {
    /// Opens the sign-in page for one attempt and returns the address the
    /// system handed back. The browser makes this request itself, so where
    /// it leads is checked first.
    func reply(to attempt: OAuthAttempt) async throws -> String {
        let host = attempt.url.host ?? ""
        let found = await Task.detached { Peer.addresses(of: host) }.value
        guard !found.isEmpty, !found.contains(where: Peer.isInternal) else { throw OAuthFailure.unavailable }
        do {
            // A private session shares no cookies, so a second account stays separate.
            return try await authenticate(
                using: attempt.url, callback: .customScheme(OAuthConnections.scheme),
                preferredBrowserSession: .ephemeral, additionalHeaderFields: [:]
            ).absoluteString
        } catch {
            throw OAuthFailure.denied
        }
    }
}

/// The explicit, off-by-default choice to let hosted jobs use one
/// connected account. Shown inside that account’s page.
struct BackgroundSection: View {
    let account: OAuthAccount
    let tools: [String]
    let access: BackgroundAccess?
    let keyed: Bool
    let link: BackgroundLink?
    let changed: () async -> Void
    @State private var confirming = false
    @State private var busy = false
    @State private var notice: String?

    private var on: Bool { link?.phase == .on }
    /// Made with another key or project, so this key can neither use nor delete it.
    private var foreign: Bool {
        guard let link, let access else { return false }
        return !access.owns(link)
    }

    var body: some View {
        Section {
            if let link, link.phase != .on || foreign {
                BackgroundLeftoverRows(link: link, access: access, changed: changed)
            } else {
                if let link, on {
                    LabeledContent("Use in background jobs", value: "On")
                        .accessibilityIdentifier("background-use")
                    LabeledContent(
                        "Held in", value: "OpenAI vault" + (link.organization.map { " · " + $0 } ?? ""))
                    LabeledContent(
                        "Kept fresh by",
                        value: link.refreshes
                            ? "OpenAI"
                            : link.expires.map {
                                "Nobody · expires " + $0.formatted(date: .abbreviated, time: .shortened)
                            }
                                ?? "Nobody")
                    LabeledContent("A job may call", value: link.tools.joined(separator: ", "))
                    NavigationLink("Sign in again for background jobs") { consent }
                        .disabled(busy || !keyed || tools.isEmpty)
                        .accessibilityIdentifier("background-renew")
                    if confirming {
                        Text(
                            "Blot deletes the sign-in from OpenAI’s vault and asks \(account.signIn) to revoke it. A task that is already running keeps its access until it ends, so stop those from their cards."
                        ).font(.footnote)
                        Button("Turn off and remove from OpenAI", role: .destructive) {
                            confirming = false
                            remove()
                        }.accessibilityIdentifier("background-off-confirm")
                        Button("Keep on") { confirming = false }
                    } else {
                        Button("Turn off…", role: .destructive) { confirming = true }
                            .disabled(busy)
                            .accessibilityIdentifier("background-off")
                    }
                } else {
                    NavigationLink {
                        consent
                    } label: {
                        LabeledContent("Use in background jobs", value: "Off")
                    }
                    .disabled(busy || access == nil || !keyed || tools.isEmpty || !account.connected)
                    .accessibilityIdentifier("background-use")
                }
            }
            if busy { ProgressView("Removing from OpenAI’s vault…") }
            if let notice {
                Text(notice).foregroundStyle(.secondary).accessibilityIdentifier("background-notice")
            }
        } header: {
            Text("Computer tasks")
        } footer: {
            Text(footer)
        }
    }

    /// Review first; nothing is sent until the person continues in the browser.
    @ViewBuilder private var consent: some View {
        if let access {
            BackgroundConsent(account: account, tools: tools, access: access, replacing: on) {
                notice = nil
                await changed()
            }
        }
    }

    private var footer: String {
        if on {
            return
                "Choose this account for each computer task that may read from it. Turning this off deletes the sign-in from OpenAI’s vault."
        }
        if link != nil { return "" }
        if !account.connected { return "Sign in again on this iPhone first." }
        if !keyed {
            return
                "Off. Background jobs are paid through your own OpenAI account, so this needs your OpenAI key first. Add it from Use a computer…"
        }
        if tools.isEmpty { return "Off. This server has no read-only tools to offer a job." }
        return
            "Off. Turning this on signs in a second time and stores that sign-in in the vault of your own OpenAI account, where OpenAI keeps it fresh. You review the details first."
    }

    private func remove() {
        guard let access, !busy else { return }
        busy = true
        Task {
            let removal = await access.remove(account.id)
            notice = BackgroundLeftoverRows.report(removal, revocable: account.revocable)
            await changed()
            busy = false
        }
    }
}

/// A vault Blot turned off but could not confirm deleted.
struct BackgroundLeftoverRows: View {
    let link: BackgroundLink
    let access: BackgroundAccess?
    let changed: () async -> Void
    @State private var busy = false
    @State private var notice: String?

    static func report(_ removal: BackgroundAccess.Removal, revocable: Bool) -> String {
        guard removal.deleted else {
            return
                "OpenAI didn’t confirm the vault is gone, so it stays listed here. Try again when you’re online with your API key."
        }
        if removal.revoked {
            return "Removed from OpenAI’s vault. The server confirmed revoking the sign-in Blot handed over."
        }
        return
            "Removed from OpenAI’s vault. "
            + (revocable ? "The server didn’t confirm revoking it" : "This server offers no way to revoke it")
            + ", and OpenAI may have refreshed it since, so also remove Blot in your account settings there."
    }

    var body: some View {
        Text(
            link.phase == .on
                ? "Made with a different OpenAI key or account, so jobs with this key can’t use it."
                : link.phase == .starting
                    ? "Turning this on didn’t finish. OpenAI may hold part of it."
                    : "Off, but OpenAI didn’t confirm the vault is gone."
        ).accessibilityIdentifier("background-leftover")
        if let vault = link.vault {
            LabeledContent("Vault") { Text(vault).font(.footnote.monospaced()).textSelection(.enabled) }
        }
        Button("Try removing again") {
            act { await $0.remove(link.account).deleted ? nil : "OpenAI still didn’t confirm." }
        }
        .disabled(busy || access == nil)
        Button("Forget on this iPhone", role: .destructive) {
            act {
                do { try await $0.forget(link.account) } catch { return error.localizedDescription }
                return nil
            }
        }
        .disabled(busy || access == nil)
        Text(
            "Forgetting only clears this iPhone. Delete the vault yourself under Vaults in your OpenAI account."
        ).font(.footnote).foregroundStyle(.secondary)
        if let notice { Text(notice).foregroundStyle(.secondary) }
    }

    private func act(_ work: @escaping (BackgroundAccess) async -> String?) {
        guard let access, !busy else { return }
        busy = true
        Task {
            notice = await work(access)
            await changed()
            busy = false
        }
    }
}

/// Everything the person should know before a sign-in leaves for OpenAI,
/// then the system sign-in sheet. Pushed from the connection’s page.
struct BackgroundConsent: View {
    let account: OAuthAccount
    let tools: [String]
    let access: BackgroundAccess
    let replacing: Bool
    let done: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var browser
    @State private var plan: OAuthPlan?
    @State private var busy = false
    @State private var problem: String?
    @State private var accepted = false
    @State private var work: Task<Void, Never>?
    @State private var sending = false

    private var host: String { account.endpoint.host ?? "" }
    private var names: [String] { BackgroundLink.names(tools) }

    var body: some View {
        Form {
            Section {
                Text(
                    "Blot signs in to \(host) a second time, in the browser. That second sign-in goes straight to the credential vault of your own OpenAI account and nowhere else. The sign-in on this iPhone stays here."
                )
                Text(
                    "OpenAI stores it, refreshes it when it expires, and connects to \(host) itself when a hosted task you choose runs, including while Blot is closed."
                )
            } header: {
                Text(replacing ? "Replace the background sign-in" : "Use in background jobs")
            }.accessibilityIdentifier("background-consent")
            Section {
                LabeledContent("Server", value: account.endpoint.absoluteString)
                LabeledContent("Account", value: account.label)
                LabeledContent("Signs in at", value: plan?.signIn ?? account.signIn)
                LabeledContent(
                    "Stored in",
                    value: "OpenAI vault"
                        + (access.organization.map { " · " + $0 } ?? " · your OpenAI account"))
                LabeledContent("Kept fresh by", value: "OpenAI")
            }
            Section {
                ForEach(names, id: \.self) { Text($0).font(.body.monospaced()) }
            } header: {
                Text("Read-only tools a job may call")
            } footer: {
                Text(
                    "OpenAI is told to offer only these. It talks to the server directly, so Blot can’t check each call or what the server tells the model about its tools. Nothing is used until you choose this server for a task."
                )
            }
            if let plan, let warning = plan.warning {
                Section {
                    Text(warning).font(.headline)
                    ForEach(plan.unconfirmed, id: \.self) { Text($0).font(.body.monospaced()) }
                    Button {
                        accepted.toggle()
                    } label: {
                        Label(
                            "Let OpenAI hold access that can make changes",
                            systemImage: accepted ? "checkmark.circle.fill" : "circle")
                    }
                    .accessibilityAddTraits(accepted ? .isSelected : [])
                    .accessibilityIdentifier("background-accept-scopes")
                } header: {
                    Text("Can make changes")
                } footer: {
                    Text(
                        "Jobs are limited to the read-only tools above, but the sign-in itself would permit more. Blot can’t narrow it."
                    )
                }
            }
            Section {
                Text(
                    "Other API keys in the same OpenAI project can attach this vault to their own sessions. Nobody can read the sign-in back out of it."
                )
                Text(
                    "Blot keeps what it handed over in this iPhone’s Keychain, only so it can ask \(plan?.signIn ?? account.signIn) to revoke it. Blot can’t check that you choose the same account as before."
                )
                Text(
                    "Turning this off, or disconnecting the account, deletes it from the vault. Your OpenAI API key is never sent to \(host)."
                )
            } header: {
                Text("Good to know")
            }.font(.footnote)
            Section {
                if busy {
                    ProgressView(
                        plan == nil ? "Asking the server how it signs in…" : "Waiting for sign-in…")
                }
                if let problem {
                    Text(problem).foregroundStyle(.secondary).accessibilityIdentifier(
                        "background-problem")
                }
                Button("Continue in browser") { signIn() }
                    .disabled(
                        busy || plan == nil || names.isEmpty
                            || (plan?.unconfirmed.isEmpty == false && !accepted)
                    )
                    .accessibilityIdentifier("background-continue")
            }
        }
        .navigationTitle("Background jobs").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(sending).interactiveDismissDisabled(sending)
        .onDisappear {
            if !sending { work?.cancel() }
            // The connection’s page reads the result once this one has left.
            Task { await done() }
        }
        .task { await discover() }
    }

    private func discover() async {
        guard plan == nil, !busy else { return }
        busy = true
        do {
            let found = try await access.connections.plan(for: account.endpoint, reconnecting: account.id)
            // A reviewed server is asked only for what its entry was reviewed for.
            plan =
                try ServerDirectory.bundled.listing(at: account.endpoint).map { try $0.narrow(found) }
                ?? found
        } catch { problem = error.localizedDescription }
        busy = false
    }

    private func signIn() {
        guard let plan, !busy, plan.unconfirmed.isEmpty || accepted else { return }
        busy = true
        problem = nil
        work = Task {
            do {
                let attempt = try await access.connections.begin(plan, accepting: accepted)
                let callback = try await browser.reply(to: attempt)
                // From here OpenAI may hold a vault, so leaving no longer cancels.
                sending = true
                defer { sending = false }
                _ = try await access.enable(account.id, attempt: attempt, callback: callback, tools: names)
                dismiss()
            } catch is CancellationError {
            } catch {
                problem = error.localizedDescription
                await done()
            }
            busy = false
        }
    }
}

/// Vaults left behind by accounts that are no longer connected here.
struct BackgroundLeftovers: View {
    let links: [BackgroundLink]
    let access: BackgroundAccess?
    let changed: () async -> Void

    var body: some View {
        ForEach(links) { link in
            Section {
                LabeledContent("Server", value: link.host)
                LabeledContent("Account", value: link.label)
                BackgroundLeftoverRows(link: link, access: access, changed: changed)
            } header: {
                Text("Still in OpenAI’s vault")
            }
        }
    }
}
