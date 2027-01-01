import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension Store {
    var canSwitch: Bool { !locked && !tour && !testingDrafts && !testServerMode && !loading }
    var historyAvailable: Bool { !locked }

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
        let owner = try await account.owner()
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

    func loadAccount(
        afterSignIn signedInHere: Bool = false,
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await Inference(account: $0).catalog()
        }
    ) async {
        guard !locked && !tour && !testingDrafts else { return }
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
                model = ""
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
            model = ""
            models = []
            accountStatus = .signedOut
            issue = (error as? Problem)?.message ?? "Couldn’t open Keychain. Unlock and reopen Blot."
        }
    }

    /// User initiated only. Loading models cannot verify remaining plan usage.
    func resumePlan(
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await Inference(account: $0).catalog()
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
        if model.isEmpty { loadCatalog(checkingAccess: false, loadModels: loadModels) }
    }

    var needsModelChoice: Bool {
        !loading && !identityMismatch && !suspended && label != nil && model.isEmpty && !models.isEmpty
    }

    func chooseModel(_ slug: String) {
        guard !locked, !loading, !identityMismatch, !suspended, label != nil,
            !slug.isEmpty, models.contains(where: { $0.slug == slug && $0.visibility == "list" })
        else { return }
        var next = state
        next.preferredModel = slug
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
        model = slug
    }

    func discover(
        loadModels: @escaping (Account) async throws -> [Model] = {
            try await Inference(account: $0).catalog()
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
        model = ""
        let reviewedPause = state.requestPause
        loading = true
        catalogTask = Task {
            do {
                let list: [Model]
                #if DEBUG
                    if let testServer {
                        list = try await Inference(testServer: testServer).catalog()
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
                    if let preferred = state.preferredModel {
                        model = list.first(where: { $0.slug == preferred })?.slug ?? ""
                    } else {
                        model = first.slug
                    }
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
            model = ""
            models = []
        case .pause(let reason):
            if let date = failure.planRetryAfter, date > (state.planRetryAfter ?? .distantPast) {
                state.planRetryAfter = date
            }
            if reason == .access || reason == .ineligible {
                model = ""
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
            model = ""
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
        model = ""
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
