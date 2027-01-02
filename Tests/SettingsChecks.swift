import Foundation

/// Portable checks for settings and consent. See the ownership table in docs/design.md.
enum SettingsChecks {
    @MainActor static func run() async throws {
        let plan = ConsentProposal.chatGPTPlan(includesWebSearch: false)
        let searchPlan = ConsentProposal.chatGPTPlan(includesWebSearch: true)
        assert(plan.title == "Use your ChatGPT plan?" && plan.primaryAction == "Continue with ChatGPT")
        let sent = plan.whatIsSent
        assert(sent.contains("until you send a message") && !sent.contains("web search"))
        assert(!sent.contains("brief") && !sent.contains("evidence"))
        assert(ConsentProposal.everythingSent(includesWebSearch: false).contains("shared brief entries"))
        assert(plan.whoPays.hasSuffix("Nothing extra to pay."))
        assert(plan.accounts == ConsentProposal.twoAccounts && searchPlan.accounts == plan.accounts)
        assert(plan.toWhom == "OpenAI." && plan.whoPays.contains("eligible ChatGPT plan"))
        assert(
            searchPlan.whatIsSent.contains("search question")
                && searchPlan.toWhom.contains("search providers"))
        let github = ConsentProposal.github(channelName: "Work", reconnecting: "reviewer")
        assert(github.title == "Reconnect GitHub" && github.primaryAction == "Continue")
        assert(github.whatIsSent.contains("read-only") && github.whatIsSent.contains("across channels"))
        assert(github.whatIsSent.contains("@reviewer") && github.toWhom.contains("GitHub"))
        assert(github.whoPays.contains("Connecting doesn’t use your ChatGPT plan"))
        let newGitHub = ConsentProposal.github(channelName: nil, reconnecting: nil)
        assert(newGitHub.title == "Connect GitHub" && newGitHub.whatIsSent.contains("Choose the account"))
        let search = ConsentProposal.webSearch(account: "Profile", model: "Auto", query: "Public question")
        assert(search.title == "Search the web?" && search.primaryAction == "Continue")
        assert(search.whatIsSent.hasSuffix("Public question") && search.toWhom.contains("Profile · Auto"))
        assert(search.whoPays == plan.whoPays)
        assert([plan, searchPlan, github, newGitHub, search].allSatisfy { $0.cancelAction == "Not now" })

        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let secondAccount = Account(slot: AccountSlot(id: UUID()))
        let first = Store(localFolder: folder)
        let second = Store(localFolder: folder, account: secondAccount)
        assert(first.account.slot != second.account.slot)
        let now = Date.now
        assert(first.accountNotice == nil && first.searchConsent == nil)
        first.accountStatus = .planOff("First identity")
        assert(first.label == nil && first.accountNotice?.kind == .planOff)
        assert(second.accountStatus == .signedOut && second.accountNotice == nil)
        first.channel.draft = "First draft"
        assert(first.save())
        second.channel.draft = "Public question"
        assert(second.save())
        await secondAccount.confirm()
        await second.loadAccount { _ in [.init(slug: "test", displayName: "Test", visibility: "list")] }
        try await Responses.waitFor { !second.loading }
        assert(second.label != nil && first.label == nil)
        let calls = Set(Responses.calls.keys)
        let turns = second.channel.turns.count
        let router = Router()
        let proposal = try requireSearch(second)
        router.present(.consent(proposal))
        router.appeared("consent")
        router.dismiss()
        if case .consent(let result) = router.closed() {
            assert(result?.id == proposal.id)
        } else {
            assertionFailure("Search consent didn’t close")
        }
        assert(Set(Responses.calls.keys) == calls && second.channel.turns.count == turns)
        assert(second.channel.draft == "Public question" && first.channel.draft == "First draft")
        assert(Store(localFolder: folder, account: secondAccount).channel.draft == "Public question")
        assert(Store(localFolder: folder).channel.draft == "First draft")

        second.state.planEligibilityDenied = true
        assert(
            second.accountNotice?.kind == .ineligible && second.accountNotice?.actionTitle == "Check access")
        second.state.planEligibilityDenied = nil
        second.state.planPause = .limit
        assert(second.accountNotice?.kind == .limit && second.accountNotice?.includesResetTime == false)
        let reset = now.addingTimeInterval(60)
        second.state.planRetryAfter = reset
        assert(second.accountNotice(at: now)?.includesResetTime == true)
        assert(second.accountNotice(at: now)?.retryAfter == reset)
        assert(second.accountNotice(at: reset)?.includesResetTime == false)
        second.state.planRetryAfter = nil
        second.state.planPause = .access
        assert(second.accountNotice?.kind == .access)
        second.state.planPause = .unavailable
        assert(second.accountNotice?.kind == .unavailable)
        second.state.planPause = nil
        second.modelCheckIssue = Problem("Catalog unavailable")
        assert(second.accountNotice?.kind == .modelCheck)
        let renewal = Date.now.addingTimeInterval(60)
        second.waitForRenewal(until: renewal)
        assert(second.accountNotice?.kind == .renewalDelayed && second.accountNotice?.retryAfter == renewal)
        assert(second.accountNotice?.includesResetTime == false)
        second.waitForRenewal(until: nil)

        first.accountStatus = .signedOut
        first.issue = "Other failure"
        assert(first.accountNotice == nil)
        first.issue = "Unlock Keychain and try again."
        assert(
            first.accountNotice?.kind == .keychainLocked && first.accountNotice?.actionTitle == "Try again")
        await first.retryKeychain { _ in [.init(slug: "test", displayName: "Test", visibility: "list")] }
        try await Responses.waitFor { !first.loading }
        assert(first.issue == nil && first.label != nil && first.accountNotice == nil)
        assert(first.channel.draft == "First draft" && second.channel.draft == "Public question")
        print("Settings checks passed: consent cancellation, account notices and isolated workspaces")
    }

    @MainActor private static func requireSearch(_ store: Store) throws -> SearchConsent {
        guard let proposal = store.searchConsent else { throw Problem("Expected web search consent") }
        return proposal
    }
}
