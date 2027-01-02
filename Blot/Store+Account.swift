import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum ConsentProposal: Equatable {
    /// The one sentence for the two accounts. Used word for word wherever both come up.
    static let twoAccounts =
        "Chat uses your ChatGPT plan. Browser tasks are extra and are paid through your own OpenAI account."

    /// The full list, for Settings › Privacy. The sign-in sheet says the same in plain words.
    static func everythingSent(includesWebSearch: Bool) -> String {
        let chat =
            "When you send a message: your message, recent channel exchanges, writing preferences, shared brief entries and selected evidence. Signing in doesn’t send your draft."
        return includesWebSearch
            ? chat + " If you choose web search, only the search question is sent from your workspace."
            : chat
    }

    case chatGPTPlan(includesWebSearch: Bool)
    case github(channelName: String?, reconnecting: String?)
    case webSearch(account: String, model: String, query: String)

    var title: String {
        switch self {
        case .chatGPTPlan: "Use your ChatGPT plan?"
        case .github(_, let login): login == nil ? "Connect GitHub" : "Reconnect GitHub"
        case .webSearch: "Search the web?"
        }
    }

    var whatIsSent: String {
        switch self {
        case .chatGPTPlan(let includesWebSearch):
            let chat =
                "What you write, and the parts of earlier conversation Blot needs to answer. Nothing you write is sent until you send a message."
            return includesWebSearch
                ? chat + " If you choose web search, only the search question is sent."
                : chat
        case .github(let channel, let login):
            let binding =
                channel.map { " Access is used in \($0) only." }
                ?? " Choose which channels can use this account."
            let account =
                login.map { " Approve with @\($0); a different account won’t replace it." }
                ?? " Choose your account on GitHub."
            return
                "Blot requests read-only access to repository metadata, commits and pull requests in repositories you allow. Only evidence you select and send is shared with OpenAI; never your GitHub token."
                + account + binding
        case .webSearch(_, _, let query):
            return "Only this question from your workspace:\n\n" + query
        }
    }

    var toWhom: String {
        switch self {
        case .chatGPTPlan(let includesWebSearch):
            return includesWebSearch
                ? "OpenAI. Search queries may also go to its search providers." : "OpenAI."
        case .github:
            return "GitHub for approval and reads. OpenAI receives only the evidence you send."
        case .webSearch(let account, let model, _):
            return "OpenAI (\(account) · \(model)). Search queries may also go to its search providers."
        }
    }

    var whoPays: String {
        switch self {
        case .chatGPTPlan, .webSearch: "Your eligible ChatGPT plan. Nothing extra to pay."
        case .github:
            "Connecting doesn’t use your ChatGPT plan. Sending evidence to OpenAI uses your eligible plan."
        }
    }

    /// Shown under who pays when signing in, so the second account is never a surprise later.
    var accounts: String? {
        if case .chatGPTPlan = self { return Self.twoAccounts }
        return nil
    }

    var primaryAction: String {
        if case .chatGPTPlan = self { return "Continue with ChatGPT" }
        return "Continue"
    }

    var cancelAction: String { "Not now" }
}

struct AccountNotice: Equatable {
    enum Kind: Equatable {
        case keychainLocked, ineligible, limit, access, unavailable, renewalDelayed, modelCheck, planOff
    }

    let kind: Kind
    let message: String
    var actionTitle: String? = nil
    var retryAfter: Date? = nil
    var includesResetTime: Bool { kind == .limit && retryAfter != nil }

    static let keychainIssue = "Couldn’t open Keychain. Unlock this iPhone and try again."

    static func isKeychainIssue(_ message: String?) -> Bool {
        switch message {
        case keychainIssue, "Unlock Keychain and try again.", "Unlock Keychain to view accounts.",
            "Couldn’t save credentials to Keychain.":
            true
        default: false
        }
    }
}

extension Store {
    var canSwitch: Bool { !locked && !tour && !testingDrafts && !testServerMode && !loading }
    var historyAvailable: Bool { !locked }

    var accountNotice: AccountNotice? { accountNotice(at: .now) }

    func accountNotice(at now: Date) -> AccountNotice? {
        if accountStatus == .signedOut, AccountNotice.isKeychainIssue(issue) {
            return .init(
                kind: .keychainLocked, message: "Unlock Keychain to check your account.",
                actionTitle: "Try again")
        }
        if case .planOff = accountStatus {
            return .init(
                kind: .planOff, message: "ChatGPT plan access is off.", actionTitle: accountStatus.action)
        }
        guard label != nil, !identityMismatch else { return nil }
        if let deadline = renewalDeadline, deadline > now {
            return .init(kind: .renewalDelayed, message: "Session renewal delayed.", retryAfter: deadline)
        }
        let wait = state.planRetryAfter.flatMap { $0 > now ? $0 : nil }
        switch state.requestPause {
        case .ineligible:
            return .init(
                kind: .ineligible, message: "This workspace isn’t eligible.", actionTitle: "Check access")
        case .limit:
            return .init(
                kind: .limit, message: "Usage limit reached.",
                actionTitle: wait == nil ? "Resume" : "Manage usage",
                retryAfter: wait)
        case .access:
            return .init(kind: .access, message: "ChatGPT access paused.", actionTitle: "Check access")
        case .unavailable:
            return .init(kind: .unavailable, message: "ChatGPT plan unavailable.", actionTitle: "Resume")
        case nil: break
        }
        if modelCheckIssue != nil {
            return .init(kind: .modelCheck, message: "Couldn’t check models.", actionTitle: "Reload models")
        }
        return nil
    }

    func retryKeychain(
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await (Inference(account: $0) as any ChatProvider).models()
        }
    ) async {
        guard accountStatus == .signedOut, !loading else { return }
        issue = nil
        await loadAccount(loadModels: loadModels)
    }

    func retire() -> Bool {
        dueAlertSession = UUID()
        #if DEBUG || targetEnvironment(simulator) || !os(iOS)
            browserSession = UUID()
            statusOnlyConnections.removeAll()
        #endif
        cancelFileSelection()
        cancelCatalog()
        return interrupt()
    }

    func validateOwner() async throws {
        guard !testServerMode else { return }
        try validateWorkspaceOwner(await account.owner())
    }

    private func validateWorkspaceOwner(_ owner: UUID?) throws {
        guard state.owner == nil || state.owner == owner else {
            identityMismatch = true
            throw Problem(
                "The saved account for this history is unavailable. Choose another workspace in ChatGPT accounts. No messages will be sent."
            )
        }
        if state.owner == nil, let owner {
            state.owner = owner
            guard save() else { throw Problem("Couldn’t bind this workspace to its account.") }
        }
        identityMismatch = false
    }

    private var canRestoreLocalAccount: Bool {
        historyAvailable && !usesFictionalIntentWorkspace && !sourceTour
            && !startedForegroundAccountLoad && !loading && accountStatus == .signedOut
    }

    func restoreLocalAccount() async {
        guard canRestoreLocalAccount else { return }
        do {
            guard let local = try await account.localStatus(),
                !Task.isCancelled, canRestoreLocalAccount
            else { return }
            // The foreground path assigns legacy registrations a local owner before opening history.
            guard local.status == .signedOut || local.owner != nil else { return }
            try validateWorkspaceOwner(local.owner)
            accountStatus = local.status
        } catch {
            guard !Task.isCancelled, canRestoreLocalAccount else { return }
            let message = accountRestoreMessage(error)
            localAccountIssue = message
            issue = message
        }
    }

    private func accountRestoreMessage(_ error: Error) -> String {
        let message = (error as? Problem)?.message
        return AccountNotice.isKeychainIssue(message)
            ? AccountNotice.keychainIssue : message ?? AccountNotice.keychainIssue
    }

    func loadAccount(
        afterSignIn signedInHere: Bool = false,
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await (Inference(account: $0) as any ChatProvider).models()
        }
    ) async {
        guard !locked && !tour && !testingDrafts else { return }
        startedForegroundAccountLoad = true
        if let localAccountIssue, issue == localAccountIssue { issue = nil }
        localAccountIssue = nil
        #if DEBUG
            if testServerMode {
                guard testServer != nil else {
                    issue = "Invalid test server address. Relaunch with a loopback HTTP URL and port."
                    return
                }
                guard !loading else { return }
                accountStatus = .enabled("Test server")
                if !suspended || state.requestPause == .access || state.requestPause == .ineligible {
                    loadCatalog(checkingAccess: suspended, loadModels: loadModels)
                }
                return
            }
        #endif
        let afterSignIn = signedInHere || (activationOwner != nil && activationOwner == state.owner)
        activationOwner = nil
        cancelCatalog()
        loading = true
        do {
            try await validateOwner()
            accountStatus = try await account.status()
            if afterSignIn || label == nil { waitForRenewal(until: nil) }
            loading = false
            if label == nil {
                models = []
            } else if afterSignIn && state.requestPause == .access && !state.waitingToResume {
                // A fresh grant is not evidence that the selected workspace
                // accepts requests. Only a successful catalog read lifts this pause.
                loadCatalog(checkingAccess: true, newGrantOwner: state.owner, loadModels: loadModels)
            } else if !suspended {
                loadCatalog(
                    checkingAccess: false, newGrantOwner: afterSignIn ? state.owner : nil,
                    loadModels: loadModels)
            }
        } catch {
            loading = false
            models = []
            accountStatus = .signedOut
            issue = accountRestoreMessage(error)
        }
    }

    /// User initiated only. Loading models cannot verify remaining plan usage.
    func resumePlan(
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await (Inference(account: $0) as any ChatProvider).models()
        }
    ) {
        guard suspended, !tour, !state.waitingToResume, renewalDeadline == nil, !loading,
            !identityMismatch, label != nil
        else { return }
        if state.requestPause == .access || state.requestPause == .ineligible {
            loadCatalog(checkingAccess: true, loadModels: loadModels)
            return
        }
        var next = state
        next.planPause = nil
        next.planRetryAfter = nil
        guard checkpointState(next) else {
            issue = "Couldn’t save the change. Requests are still paused."
            return
        }
        state = next
        if models.isEmpty { loadCatalog(checkingAccess: false, loadModels: loadModels) }
    }

    var needsModelChoice: Bool {
        !loading && !identityMismatch && !suspended && label != nil && !models.isEmpty
            && availableModel(in: channel) == nil
    }

    func chooseModel(_ slug: String?, provider: ProviderID = .chatgpt) {
        guard !locked else { return }
        if provider == .chatgpt {
            guard !loading, !identityMismatch, !suspended, label != nil,
                !models.isEmpty,
                slug == nil || models.contains(where: { $0.slug == slug && $0.visibility == "list" })
            else { return }
        } else {
            guard let slug, !slug.isEmpty else { return }
        }
        var next = state
        guard let index = next.channels.firstIndex(where: { $0.id == channel.id }) else { return }
        next.channels[index].selectedModel = slug
        next.channels[index].selectedProvider = provider == .chatgpt ? nil : provider.rawValue
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
    }

    func discover(
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await (Inference(account: $0) as any ChatProvider).models()
        }
    ) {
        guard !loading, !away, !locked, !suspended, renewalDeadline == nil, !identityMismatch, label != nil
        else { return }
        loadCatalog(checkingAccess: false, loadModels: loadModels)
    }

    func stopCheckingModels() {
        guard checkingModels else { return }
        cancelCatalog()
        loading = false
    }

    private func cancelCatalog() {
        catalogTask?.cancel()
        catalogTask = nil
        modelCheckIssue = nil
    }

    private func loadCatalog(
        checkingAccess: Bool, newGrantOwner: UUID? = nil,
        loadModels: @escaping (Account) async throws -> [Model]
    ) {
        cancelCatalog()
        // A previous list cannot establish availability for a new grant.
        models = []
        let reviewedPause = state.requestPause
        loading = true
        catalogTask = Task {
            do {
                let list: [Model]
                #if DEBUG
                    if let testServer {
                        list = try await (Inference(testServer: testServer) as any ChatProvider).models()
                    } else {
                        guard !testServerMode else { throw Problem.invalid }
                        list = try await loadModels(account)
                    }
                #else
                    list = try await loadModels(account)
                #endif
                try Task.checkCancellation()
                guard let first = list.first, !first.slug.isEmpty else {
                    throw Problem("No eligible models were listed for this account.", recovery: .catalog)
                }
                waitForRenewal(until: nil)
                if checkingAccess, reviewedPause == state.requestPause, !state.waitingToResume, label != nil,
                    !identityMismatch
                {
                    var next = state
                    next.planEligibilityDenied = nil
                    next.planRetryAfter = nil
                    if next.planPause != .limit { next.planPause = nil }
                    if checkpointState(next) {
                        state = next
                    } else {
                        issue = "Couldn’t save the access check. Requests are still paused."
                    }
                }
                if !suspended, label != nil, !identityMismatch {
                    models = list
                    #if targetEnvironment(simulator) || !os(iOS)
                        recordCatalogMilestone(.modelsLoaded)
                        // A restored session or a later retry cannot prove a fresh connection.
                        if let newGrantOwner, newGrantOwner == state.owner {
                            recordCatalogMilestone(.planConnected)
                        }
                    #endif
                }
            } catch {
                if Task.isCancelled { return }
                handle(error)
                let problem = error as? Problem
                let diagnostic = problem?.diagnostic.map { "\n\n" + $0.summary } ?? ""
                if !suspended, !identityMismatch, label != nil,
                    problem?.recovery == .catalog || error is URLError || problem?.diagnostic?.status == 500
                {
                    if let network = error as? URLError {
                        modelCheckIssue = Problem(
                            network.code == .notConnectedToInternet
                                ? "You’re offline. Reconnect to load ChatGPT models."
                                : "Couldn’t reach ChatGPT to check available models.")
                    } else {
                        modelCheckIssue = problem
                    }
                    #if targetEnvironment(simulator)
                        SessionMilestone.modelsUnavailable.record()
                    #endif
                } else if problem?.renewalDeadline == nil {
                    issue = (problem?.message ?? "Couldn’t load models. Check your connection.") + diagnostic
                }
            }
            catalogTask = nil
            loading = false
        }
    }

    func handle(_ error: Error) {
        guard let failure = error as? Problem else { return }
        switch failure.recovery {
        case .renewalDelayed(let deadline):
            if label != nil, deadline > (renewalDeadline ?? .distantPast) {
                waitForRenewal(until: deadline)
            }
        case .catalog:
            // Keep the saved choice for a later valid catalog. The last list
            // no longer establishes eligibility for a new request.
            models = []
        case .pause(let reason):
            if let date = failure.planRetryAfter, date > (state.planRetryAfter ?? .distantPast) {
                state.planRetryAfter = date
            }
            if reason == .access || reason == .ineligible {
                models = []
            }
            if reason == .ineligible {
                // A catalog read already underway predates this denial.
                cancelCatalog()
                loading = false
                state.planEligibilityDenied = true
            } else if reason == .limit || (state.planPause != .limit && state.planPause != .access) {
                state.planPause = reason
            }
            save()
        case .login, .consent:
            waitForRenewal(until: nil)
            models = []
            if failure.recovery == .consent, let identity = accountStatus.identity {
                accountStatus = .planOff(identity)
            } else {
                accountStatus = .signedOut
            }
        default: break
        }
    }

    func disconnect() {
        startedForegroundAccountLoad = true
        waitForRenewal(until: nil)
        dueAlertSession = UUID()
        let running = Set(
            state.channels.flatMap(\.liveTurns).flatMap(\.workers).filter { $0.phase == .running }.map(\.id))
        interrupt()
        if !running.isEmpty {
            var next = state
            for i in next.channels.indices where !next.channels[i].turnsDeferred {
                for j in next.channels[i].turns.indices {
                    for k in next.channels[i].turns[j].workers.indices
                    where running.contains(next.channels[i].turns[j].workers[k].id)
                        && next.channels[i].turns[j].workers[k].phase == .paused
                    {
                        next.channels[i].turns[j].workers[k].note =
                            "Paused when you signed out. " + next.channels[i].turns[j].workers[k].note
                    }
                }
            }
            state = next
            save()
        }
        cancelCatalog()
        models = []
        #if DEBUG
            if testServerMode {
                accountStatus = .signedOut
                loading = false
                return
            }
        #endif
        loading = true
        Task {
            do {
                try await account.disconnect()
                accountStatus = .signedOut
            } catch {
                do {
                    accountStatus = try await account.status()
                    issue =
                        accountStatus == .signedOut
                        ? Problem.unconfirmedSignOut.message
                        : "Couldn’t clear Keychain. Try signing out again."
                } catch {
                    issue = "Couldn’t verify sign-out. Unlock this iPhone and try again."
                }
            }
            loading = false
        }
    }
}
