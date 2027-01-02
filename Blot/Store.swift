import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

#if canImport(Combine)
    import Combine
#endif

struct RequestChoices {
    var omitHistory = false
    var omitPreference = false
    var excluded = Set<UUID>()
    var includeComparisonAnswer = false
    var omitSearchAnswer = false
    var useAnswerEnding = false
    var allowSecondTool = false
}

extension RequestChoices {
    func applying(to snapshot: Channel) -> Channel {
        var scope = snapshot
        if omitHistory { scope.recentMessages = false }
        if omitPreference { scope.setPreference("") }
        scope.savedItems = snapshot.sharedBrief.filter { !excluded.contains($0.id) }
        return scope
    }

}

/// Held only while the saved material is on screen. No durable send authorization.
struct ReplyReview: Identifiable {
    let id = UUID()
    let route: WorkerRoute
    let original: Worker
    let retry: Bool
    private(set) var excerpts: [ResultSummary]

    var isComparisonReply: Bool {
        planned.instructions.count > 1 && !original.references.isEmpty
    }

    private var priorAnswer: String? {
        guard let text = planned.priorContextAnswer?.text, !text.isEmpty
        else { return nil }
        return text
    }

    var hasLongAnswer: Bool { priorAnswer?.dropFirst(6000).isEmpty == false }

    func answerExcerpt(ending: Bool) -> String? {
        guard let text = priorAnswer else { return nil }
        if ending && hasLongAnswer {
            return ResultSummary.endingExcerpt(text)
        }
        return String(text.prefix(6000))
    }

    var comparisonAnswer: String? {
        isComparisonReply ? answerExcerpt(ending: false) : nil
    }

    func accepts(_ selected: Set<UUID>) -> Bool {
        let available = Set(excerpts.map(\.id))
        return retry && !isComparisonReply ? selected == available : selected.isSubset(of: available)
    }

    func selecting(_ selected: Set<UUID>) -> Self? {
        guard accepts(selected) else { return nil }
        var copy = self
        copy.excerpts.removeAll { !selected.contains($0.id) }
        return copy
    }
    let message: String
    let account: String
    let owner: UUID?
    let model: ModelReview
    private(set) var snapshot: Channel
    private(set) var planned: Worker
    private(set) var answerVersion: UUID?
    var continuing = false
    var channel: String { snapshot.name }

    // Refresh only this generation's answer. Rebuilding the review from the
    // live channel would silently pick up sibling results and new background.
    var capturedAnswer: String {
        guard !retry, planned.answerPositions?.last == original.instructions.count - 1
        else { return "" }
        return priorAnswer ?? ""
    }

    var reviewedAnswer: String { String(capturedAnswer.prefix(6000)) }

    func liveWorker(in channel: Channel) -> Worker? {
        guard !retry, original.phase == .running, let current = route.resolve(in: channel),
            current.generation == original.generation,
            current.instructions == original.instructions
        else { return nil }
        return current
    }

    func canRefresh(_ current: Worker) -> Bool {
        let prior = capturedAnswer
        return !retry && current.id == original.id && current.generation == original.generation
            && current.answer.utf8.count > prior.utf8.count && current.answer.utf8.starts(with: prior.utf8)
    }

    func refreshingAnswer(in channel: Channel) -> Self? {
        guard let current = liveWorker(in: channel), canRefresh(current),
            channel.reply(to: current.id) == message,
            let turn = snapshot.turns.firstIndex(where: { $0.id == route.turn }),
            let index = snapshot.turns[turn].workers.firstIndex(where: { $0.id == current.id })
        else { return nil }
        var preview = snapshot
        preview.turns[turn].workers[index].answer = current.answer
        guard let revised = preview.revise(current.id) else { return nil }
        var copy = self
        copy.planned = revised
        copy.answerVersion = UUID()
        return copy
    }

    // Preview the same thread and earlier exchanges used by the transport.
    // Separate controls already disclose files, repository data and quotations.
    var conversation: [[String: String]] {
        snapshot.context(for: planned, includingEvidence: false)
    }

    func scoped(_ choices: RequestChoices) -> Self {
        var copy = self
        copy.snapshot = choices.applying(to: snapshot)
        // A comparison may quote even a now-unavailable source. Suppress
        // only the outgoing copy. The user keeps the full local transcript.
        if (isComparisonReply && (!choices.includeComparisonAnswer || comparisonAnswer == nil))
            || (original.webGeneration != nil && choices.omitSearchAnswer)
        {
            copy.planned.previous = []
            copy.planned.answerPositions = []
        } else if continuing || choices.useAnswerEnding, hasLongAnswer, let end = answerExcerpt(ending: true),
            let prior = planned.priorContextAnswer
        {
            // This transient request contains only the already bounded excerpt.
            copy.planned.previous = [end]
            copy.planned.answerPositions = [prior.position]
            copy.planned.revisions = nil
        }
        return copy
    }

    func validate(in workspace: Workspace) throws {
        try workspace.checkContext(for: planned, from: snapshot)
        guard try workspace.quotes(for: planned, in: snapshot.id, reselected: excerpts) == excerpts else {
            throw Problem("A selected answer changed. Review the request again.")
        }
    }
}

/// A draft review is a one-use view of a channel. Choices can only remove
/// context. The channel itself keeps its current settings and live results.
struct DraftReview: Identifiable {
    let id = UUID()
    let snapshot: Channel
    let account: String
    let owner: UUID?
    let model: ModelReview
    let excerpts: [ResultSummary]

    var history: [Worker] {
        snapshot.passage?.textComparison == true
            ? [] : snapshot.recentExchanges(excludingSources: snapshot.references)
    }

    func scope(_ choices: RequestChoices) -> Channel { choices.applying(to: snapshot) }

    func matches(_ channel: Channel) -> Bool {
        channel.id == snapshot.id && channel.name == snapshot.name && channel.target == nil
            && channel.draft == snapshot.draft && channel.parallelReview == snapshot.parallelReview
            && channel.passage == snapshot.passage && channel.selection == snapshot.selection
            && channel.references == snapshot.references && channel.validReferences
    }
}

struct SearchConsent: Identifiable {
    let id = UUID()
    let draft: ChannelDraft
    let account: String
    let owner: UUID?
    let model: ModelReview
}

struct PreferenceReview: Identifiable, Equatable {
    let route: WorkerRoute
    let generation: UUID
    let owner: UUID?
    let identity: String?
    let name: String
    let correction: String
    let previous: String
    let source: UUID?
    var id: UUID { generation }

    // This only decides whether to surface the shortcut. Saving always
    // requires reviewing the actual text and the destination channel.
    var suggestsStyle: Bool {
        guard correction.count <= 400, !correction.contains("?"),
            WritingPreference.action(in: correction) == nil,
            !correction.contains("://"), !correction.contains("@")
        else { return false }
        let lines = correction.lowercased().split { ".!;\n".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return !lines.isEmpty
            && lines.allSatisfy { line in
                let text = line.hasPrefix("please ") ? String(line.dropFirst(7)) : line
                guard !text.contains(" and "), !text.contains(" then "), !text.contains(",") else {
                    return false
                }
                if text.hasPrefix("put ") && text.hasSuffix(" first") { return true }
                if [
                    "keep it short", "use bullets", "use bullet points", "use headings", "use plain language",
                    "use a table", "make it shorter",
                ].contains(text) {
                    return true
                }
                return ["lead with ", "start with ", "end with ", "only show ", "write in ", "summarize in "]
                    .contains { text.hasPrefix($0) }
            }
    }
}

struct DraftDirection: Identifiable {
    let id = UUID()
    let draft: ChannelDraft
    let review: DraftReview
    let options: [RunningTask]
    let questions: [QuestionAddition]

    func hasNewAnswers(in channel: Channel) -> Bool {
        guard review.matches(channel) else { return false }
        let attempts = Set(options.map(\.generation))
        return channel.recentExchanges().contains { attempts.contains($0.generation) }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var incoming: SharedItem?
    @Published var state: Workspace
    @Published var issue: String?
    // Never archive provider request IDs. One task failing must not displace
    // another task’s recovery details.
    @Published private var failures: [UUID: (generation: UUID, diagnostic: RequestDiagnostic)] = [:]

    func diagnostic(for worker: Worker) -> RequestDiagnostic? {
        guard let failure = failures[worker.id], failure.generation == worker.generation else { return nil }
        return failure.diagnostic
    }

    @Published private(set) var pendingReview: ReplyReview?
    @Published private(set) var draftReview: DraftReview?
    @Published private(set) var direction: DraftDirection?
    @Published private(set) var readingFile = false
    #if targetEnvironment(simulator)
        private var observedSteering: SteeringCheck?
    #endif
    private var fileSelection: (id: UUID, channel: UUID, owner: UUID?)?
    @Published var accountStatus = AccountStatus.signedOut
    var label: String? { accountStatus.planLabel }
    @Published var models = [Model]()
    #if !os(iOS)
        var model: String {
            get { availableModel(in: channel)?.slug ?? "" }
            set {
                models =
                    newValue.isEmpty ? [] : [Model(slug: newValue, displayName: newValue, visibility: "list")]
            }
        }
    #endif
    @Published private(set) var modelCheckIssue: Problem?
    var checkingModels: Bool { loading && catalogTask != nil }
    var planReady: Bool { canRequest && !models.isEmpty && !tour && !sourceTour && !testServerMode }

    // The session owns the persisted deadline. Wake only the interface when
    // the wait ends. Never start a request from the timer.
    @Published private(set) var renewalDeadline: Date?
    private var renewalTimer: Task<Void, Never>?

    private func waitForRenewal(until deadline: Date?) {
        guard renewalDeadline != deadline else { return }
        renewalTimer?.cancel()
        renewalTimer = nil
        renewalDeadline = deadline
        guard let deadline else { return }
        renewalTimer = Task { [weak self] in
            while deadline > Date() {
                let delay = max(0.01, deadline.timeIntervalSinceNow)
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard self != nil else { return }
            }
            guard !Task.isCancelled, self?.renewalDeadline == deadline else { return }
            self?.renewalDeadline = nil
        }
    }

    var suspended: Bool { state.requestPause != nil }
    @Published private(set) var identityMismatch = false
    @Published var loading = false
    let account: Account
    let tour: Bool
    /// Calendar and Reminders. Replaced by fictional records in checks and Debug tours.
    var deviceData: any DeviceDataSource = Store.systemDeviceData
    #if DEBUG
        private let testServer: FakeResponses?
        private let testFolderID: UUID?
    #endif
    var testServerMode: Bool {
        #if DEBUG
            return testFolderID != nil
        #else
            return false
        #endif
    }
    var connectTitle: String {
        #if DEBUG
            if testServerMode { return "Reconnect test server" }
        #endif
        return accountStatus.action
    }
    private let archive: Archive?
    private var testingDrafts = false
    var usesFictionalIntentWorkspace: Bool { tour || testingDrafts || testServerMode }
    var sourceTour: Bool {
        #if DEBUG
            return testingDrafts && ProcessInfo.processInfo.arguments.contains("--source-tour")
        #else
            return false
        #endif
    }
    @Published private(set) var resultAlerts = [UUID: ResultAlert]()
    var postResult: (ResultAlert.Notice) async throws -> Void = { notice in
        #if os(iOS)
            try await ReminderDelegate.post(notice)
        #endif
    }

    func enableResultAlert(_ alert: ResultAlert, authorize: () async throws -> Bool) async {
        let owner = state.owner
        func eligible() -> Bool {
            !tour && !sourceTour && !away && !locked && !identityMismatch && !Task.isCancelled
                && owner == state.owner && alert.canEnable(in: state) && resultAlerts[alert.id] == nil
        }
        guard eligible() else { return }
        do {
            let allowed = try await authorize()
            guard eligible() else { return }
            guard allowed else {
                issue = "To receive result alerts, allow notifications for Blot in Settings."
                return
            }
            resultAlerts[alert.id] = alert
        } catch {
            if eligible() { issue = "Couldn’t enable result alerts. Check notification settings." }
        }
    }

    func cancelResultAlert(_ id: UUID) {
        resultAlerts[id] = nil
    }

    var checkAlertAuthorization: () async -> Bool = {
        #if os(iOS)
            await ReminderDelegate.canPostCheck()
        #else
            true
        #endif
    }

    /// Set by the app from the channel's GitHub binding. Store reads are anonymous only.
    var usesPrivateGitHub: (UUID) -> Bool = { _ in false }

    /// Why a saved or scheduled check can't run in this channel, or nil when it can.
    /// Views ask this before offering an action, so no button leads to a refusal.
    func anonymousCheckRefusal(in id: UUID) -> String? {
        usesPrivateGitHub(id)
            ? "This channel reads GitHub with a connected account, and saved checks run without one. Preview the commits again from the + menu, or choose None under Private GitHub in channel settings to check without an account."
            : nil
    }

    /// What the composer does with a recognized check command. It is always
    /// handled locally: a command that can't run here is explained, never sent as chat.
    enum TimingOffer: Equatable {
        case review(CheckTiming)
        case unavailable(CheckTiming, reason: String)

        /// The repository to preview instead. Opening the commit review with it continues
        /// from the same reviewed boundary the refused check would have used.
        var proposal: CheckTiming {
            switch self {
            case .review(let proposal), .unavailable(let proposal, _): return proposal
            }
        }

        var continuing: String? {
            if case .unavailable(let proposal, _) = self { return proposal.permission.repo }
            return nil
        }
    }

    /// A one-time check typed in the composer is anonymous too.
    func timingOffer(_ proposal: CheckTiming?) -> TimingOffer? {
        guard let proposal else { return nil }
        if case .once = proposal.action, let reason = anonymousCheckRefusal(in: proposal.channel) {
            return .unavailable(proposal, reason: reason)
        }
        return .review(proposal)
    }

    var postPublicChange: (CheckAlert.Notice) async throws -> Void = { notice in
        #if os(iOS)
            try await ReminderDelegate.post(notice)
        #endif
    }

    private func clearPublicChange(_ id: UUID?) {
        #if os(iOS)
            if let id { ReminderDelegate.clearCheck(id) }
        #endif
    }

    func setCheckAlert(
        _ alert: CheckAlert?, permission: ReturnCheck, in id: UUID,
        authorize: () async throws -> Bool
    ) async throws {
        func valid() -> Bool {
            !locked && !tour && !testingDrafts && !identityMismatch && !away && !Task.isCancelled
                && channel.id == id && channel.archived != true && channel.onReturn == permission
                && permission.repo == channel.repo && permission.owner == state.owner
                && permission.onAppReturn == true && (alert == nil || channel.muteResults != true)
        }
        guard valid() else { throw Problem("Review this channel’s check settings again.") }
        let existingAuthorization =
            permission.alert != nil && alert?.phrase == permission.alert?.phrase
            && (permission.alert?.includeProblems == true || alert?.includeProblems != true)
        if alert != nil && !existingAuthorization {
            guard try await authorize() else {
                throw Problem("Allow notifications for Blot in Settings to receive change alerts.")
            }
        }
        guard valid(), let index = state.channels.firstIndex(where: { $0.id == id }) else {
            throw Problem("The check changed. Review its alert settings again.")
        }
        var next = state
        next.channels[index].onReturn?.alert = alert
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your alert preference.")
        }
        state = next
        clearPublicChange(channel.repositoryCheck?.id)
    }

    /// The person's answer for this channel. Turning it off stops any page
    /// still being opened before its text reaches the model.
    func allowWebPages(_ allowed: Bool) {
        channel.webPages = allowed
        save()
        guard !allowed else { return }
        // A read in progress ends with a receipt for what it contacted.
        // Only loaded history can hold running work.
        let live = channel.liveTurns.flatMap(\.workers)
        for worker in live { pageJobs[worker.id]?.cancel() }
        // A running request resends page text it already read with every
        // later round, so it stops here.
        stopReceiving(
            live.filter {
                $0.phase == .running
                    && $0.readings?.contains { $0.page?.failure == nil && $0.page != nil } == true
            })
    }

    func muteResults(_ muted: Bool) {
        channel.muteResults = muted
        if muted {
            if responseWindow?.route.channel == channel.id { windowAlert = nil }
            channel.onReturn?.alert = nil
            clearPublicChange(channel.repositoryCheck?.id)
            resultAlerts = resultAlerts.filter { $0.value.channel != state.selected }
        }
        save()
    }

    private func cancelAttemptOptions(for workers: Set<UUID>) {
        if let window = responseWindow, !workers.isDisjoint(with: window.workers) { cancelWindow() }
        guard !resultAlerts.isEmpty else { return }
        resultAlerts = resultAlerts.filter { workers.isDisjoint(with: $0.value.attempts.keys) }
    }

    private func checkAlert(after worker: Worker, saved: Bool) async {
        guard let alert = resultAlerts.values.first(where: { $0.attempts[worker.id] == worker.generation })
        else { return }
        let outcome = alert.outcome(in: state)
        guard outcome != .waiting else { return }
        resultAlerts[alert.id] = nil
        guard saved, case .deliver(let notice) = outcome else { return }
        do {
            try await postResult(notice)
        } catch {
            issue = "Couldn’t deliver a result alert. Check Channels for updates."
        }
    }

    private(set) var returnPass: Task<Void, Never>?
    private var publicHistoryRetryAt: Date?

    func publicGitHubTransport(
        using read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) -> PublicHistory.Read {
        { [self] request in
            let (data, response) = try await read(request)
            if let http = response as? HTTPURLResponse, let reset = PublicHistory.RateLimit(http)?.reset {
                publicHistoryRetryAt = max(publicHistoryRetryAt ?? .distantPast, reset)
            }
            return (data, response)
        }
    }

    private var repositoryJobs = [UUID: Task<Void, Never>]()
    private var jobs = [UUID: Task<Void, Never>]()
    private var investigationGenerations = Set<UUID>()
    var pages = PageReader.system
    /// Page reads in progress, by worker, so turning pages off can end them.
    private var pageJobs = [UUID: Task<PageOutcome, Error>]()
    @Published private(set) var responseWindow: ResponseWindow?
    @Published private(set) var windowAlert: UUID?
    private var endWindow: (@MainActor () -> Void)?
    private var away = false
    var wasInBackground: Bool { away }
    /// Decisions about actions outside Blot. No build has a write-capable connection, so the capability stays off.
    private(set) lazy var writes: WriteDesk = {
        var capability: WriteCapability?
        #if DEBUG
            capability = .tour(tour)
        #endif
        return WriteDesk(
            capability: capability, read: { [weak self] in self?.state ?? Workspace() },
            change: { [weak self] id, change in self?.state.changeWrite(id, change) },
            persist: { [weak self] in self?.save() ?? false })
    }()
    private var pendingSave: Task<Void, Never>?
    private var writing = false
    private var dirty = false
    private var checkpoint: UInt64 = 0
    #if targetEnvironment(simulator) || !os(iOS)
        var recordCatalogMilestone: (SessionMilestone) -> Void = { $0.record() }
    #endif
    private var catalogTask: Task<Void, Never>?
    private var locked = false
    private(set) var recoveryReport: Archive.RecoveryReport?
    private var selectedIndex = 0
    #if DEBUG || targetEnvironment(simulator) || !os(iOS)
        private var browserSession = UUID()
        @Published private var statusOnlyConnections = Set<UUID>()
    #endif

    init(
        localFolder: URL? = nil, account: Account = Account(), recovering: Bool = false,
        microsoft: MicrosoftAccounts = .device
    ) {
        self.account = account
        self.microsoft = microsoft
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            let testID = ProcessInfo.processInfo.environment["BLOT_UI_TEST"].flatMap(UUID.init(uuidString:))
            testServer = FakeResponses(arguments)
            testFolderID = arguments.contains("--fake-responses") ? (testID ?? Self.anonymousTestFolder) : nil
            if testFolderID == nil && arguments.contains("--tour") {
                tour = true
                archive = nil
                state = .example
                if ProcessInfo.processInfo.arguments.contains("--device-data-tour") {
                    deviceData = StaticDeviceData.fictional
                }
                if ProcessInfo.processInfo.arguments.contains("--plan-limit-tour") {
                    // Synthetic pause for visual checks. No account or request exists.
                    state.planPause = .limit
                    accountStatus = .enabled("Tour")
                }
                return
            }
        #endif
        tour = false
        var folder =
            localFolder
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Local")
        #if DEBUG
            if let testFolderID {
                folder = FileManager.default.temporaryDirectory.appending(path: "Blot-Test-Server")
                    .appending(path: testFolderID.uuidString)
            } else if let testID {
                folder = FileManager.default.temporaryDirectory.appending(path: testID.uuidString)
                testingDrafts = true
            }
            if testFolderID == nil { folder = account.slot.folder(in: folder) }
        #else
            folder = account.slot.folder(in: folder)
        #endif
        let disk = Archive(file: folder.appending(path: "workspace.json"))
        archive = disk
        do {
            let loaded = try disk.loadRecovering(allowNew: !recovering, lazyThreshold: 64)
            state = loaded.workspace
            if let preferred = state.preferredModel {
                for index in state.channels.indices where state.channels[index].selectedModel == nil {
                    state.channels[index].selectedModel = preferred
                }
                state.preferredModel = nil
            }
            recoveryReport = loaded.recovery
            if let report = loaded.recovery, report.droppedPages > 0 || report.salvagedLegacy {
                issue = "Recovered your workspace after a storage error. A backup of the bad file was kept."
            }
        } catch {
            state = Workspace()
            locked = true
        }
        #if DEBUG && targetEnvironment(simulator)
            if !testServerMode && StreamFixture.enabled {
                accountStatus = .enabled("Synthetic stream test")
                models = [Model(slug: "synthetic-model", displayName: "Synthetic model", visibility: "list")]
            }
        #endif
        Task { await refreshMicrosoft() }
    }

    // Microsoft 365. Tokens stay in Keychain. The workspace keeps only
    // which local account identifier a channel may read.
    let microsoft: MicrosoftAccounts
    @Published private(set) var microsoftAccounts = [MicrosoftAccount]()
    @Published private(set) var microsoftBusy = false
    private struct MicrosoftGate {
        let account: UUID
        let channel: UUID
        /// Held by the request’s connector, so it ends with the request.
        weak var gate: ConnectorGate?
    }
    private var microsoftGates = [MicrosoftGate]()
    var microsoftConfigured: Bool { microsoft.client != nil }
    var microsoftTestServer: Bool { microsoft.testServer != nil }

    /// The connected account this channel is bound to, if any.
    func microsoftAccount(for channel: Channel) -> MicrosoftAccount? {
        microsoftAccounts.first { $0.id == channel.microsoft && $0.connected }
    }

    /// What to offer inline while the draft asks about Outlook mail or
    /// calendar and this channel reads no account. Nil for ordinary chat.
    var microsoftOffer: ConnectorEntry.Purpose? {
        guard microsoftConfigured, !tour, state.owner != nil, channel.microsoftDeclined != true,
            microsoftAccount(for: channel) == nil
        else { return nil }
        return MicrosoftOffer.purpose(for: channel.draft)
    }

    func declineMicrosoftOffer() { channel.microsoftDeclined = true }

    func refreshMicrosoft() async {
        let owner = state.owner
        let saved = (try? await microsoft.accounts(owner: owner)) ?? []
        guard state.owner == owner else { return }
        microsoftAccounts = saved
    }

    /// Signs in through `open`, the system browser sheet, and binds a new
    /// account to `channel`. Returns what to tell the person on failure.
    func connectMicrosoft(
        reconnecting: UUID? = nil, channel: UUID?, open: (URL, String) async throws -> String
    ) async -> String? {
        guard !microsoftBusy else { return nil }
        microsoftBusy = true
        defer { microsoftBusy = false }
        // Sign-ins belong to one ChatGPT workspace. Without one there is nowhere to keep them.
        guard let owner = state.owner else { return MicrosoftFailure.unavailable.localizedDescription }
        do {
            let attempt = try await microsoft.begin(reconnecting: reconnecting, owner: owner)
            let callback: String
            do { callback = try await open(attempt.url, attempt.client.scheme) } catch {
                await microsoft.abandon(attempt)
                throw MicrosoftFailure.denied
            }
            let account = try await microsoft.finish(attempt, callback: callback, owner: owner)
            await refreshMicrosoft()
            if reconnecting == nil, let channel, state.owner == owner {
                bindMicrosoft(account.id, to: channel)
            }
            return nil
        } catch {
            await refreshMicrosoft()
            return (error as? MicrosoftFailure)?.localizedDescription
                ?? MicrosoftFailure.unavailable.localizedDescription
        }
    }

    /// Chooses which account this channel reads. Nil turns reads off here.
    func bindMicrosoft(_ account: UUID?, to channel: UUID) {
        guard let index = state.channels.firstIndex(where: { $0.id == channel }),
            account == nil || microsoftAccounts.contains(where: { $0.id == account })
        else { return }
        closeMicrosoftGates { $0.channel == channel && $0.account != account }
        state.channels[index].microsoft = account
        if account != nil { state.channels[index].microsoftDeclined = nil }
        save()
    }

    /// Stops reads in progress, unbinds every channel and erases the
    /// sign-in from Keychain. Microsoft offers public clients no revocation
    /// endpoint, so its consent page is where access is removed upstream.
    func disconnectMicrosoft(_ account: UUID) async -> String? {
        closeMicrosoftGates { $0.account == account }
        for index in state.channels.indices where state.channels[index].microsoft == account {
            state.channels[index].microsoft = nil
        }
        save()
        var failure: String?
        do { try await microsoft.disconnect(account) } catch {
            failure = "Couldn’t remove the sign-in from Keychain. Try again."
        }
        await refreshMicrosoft()
        return failure
    }

    private func closeMicrosoftGates(where match: ((account: UUID, channel: UUID)) -> Bool) {
        for entry in microsoftGates where match((entry.account, entry.channel)) { entry.gate?.close() }
        microsoftGates.removeAll { $0.gate?.isOpen != true }
    }

    /// The reads one request may use: only the account bound to its channel.
    private func microsoftToolbox(
        for worker: Worker, in channel: UUID, check: @escaping @MainActor () throws -> Void
    ) async -> ConnectorToolbox? {
        guard let account = state.channels.first(where: { $0.id == channel })?.microsoft,
            (try? await microsoft.account(account, owner: state.owner))?.connected == true
        else { return nil }
        let gate = ConnectorGate()
        microsoftGates.removeAll { $0.gate == nil }
        microsoftGates.append(MicrosoftGate(account: account, channel: channel, gate: gate))
        let connector = Connector(
            entry: .microsoft,
            server: MicrosoftGraph(
                account: account, accounts: microsoft, send: microsoft.graph, allowed: { gate.isOpen }),
            allowed: { gate.isOpen })
        return await ConnectorToolbox.microsoft(
            connector,
            ready: { [weak self] in
                guard let self else { throw CancellationError() }
                guard !self.away else {
                    throw Problem(
                        "ChatGPT requested Microsoft 365 while Blot was in the background. Nothing was read. Keep Blot open if you retry.",
                        recovery: .toolNeedsForeground)
                }
                try check()
            },
            bound: { [weak self] in
                gate.isOpen && self?.state.channels.first { $0.id == channel }?.microsoft == account
            },
            record: { [weak self] receipt, _ in
                guard let self else { throw CancellationError() }
                if self.responseWindow?.covers(worker) == true { self.cancelWindow() }
                guard self.state.update(worker.id, generation: worker.generation, { $0.recordRead(receipt) })
                else { throw CancellationError() }
                guard self.save() else {
                    throw Problem("Couldn’t save the read receipt. No follow-up request was sent.")
                }
            })
    }

    private func resolvedSelectedIndex() -> Int {
        if selectedIndex < state.channels.count && state.channels[selectedIndex].id == state.selected {
            return selectedIndex
        }
        if let found = state.channels.firstIndex(where: { $0.id == state.selected }) {
            selectedIndex = found
            return found
        }
        selectedIndex = 0
        return 0
    }

    #if DEBUG
        private static let anonymousTestFolder = UUID()
    #endif

    var channel: Channel {
        get { state.channels[resolvedSelectedIndex()] }
        set {
            let i = resolvedSelectedIndex()
            if state.channels[i].id == newValue.id {
                state.channels[i] = newValue
                scheduleSave()
                return
            }
            guard let found = state.channels.firstIndex(where: { $0.id == newValue.id }) else { return }
            state.channels[found] = newValue
            scheduleSave()
        }
    }

    var draft: String {
        get { state.channels[resolvedSelectedIndex()].draft }
        set {
            let i = resolvedSelectedIndex()
            guard state.channels[i].draft != newValue else { return }
            state.channels[i].draft = newValue
            scheduleSave()
        }
    }

    func setAnchor(_ id: UUID) {
        let i = resolvedSelectedIndex()
        guard state.channels[i].anchor != id else { return }
        state.channels[i].anchor = id
        scheduleSave()
    }

    /// Reading deferred history loads it. Do that where a pause is expected, such as
    /// opening a channel, and report damage or a failed read found on the way.
    func ensureChannelLoaded(_ id: UUID) {
        guard let channel = state.channels.first(where: { $0.id == id }), channel.turnsDeferred else {
            return
        }
        _ = channel.turns
        reportStorageNotices(channelOnly: true)
    }

    func ensureChannelsLoaded(where included: (Channel) -> Bool) {
        let pending = state.channels.filter { $0.turnsDeferred && included($0) }
        guard !pending.isEmpty else { return }
        for channel in pending { _ = channel.turns }
        reportStorageNotices(channelOnly: false)
    }

    /// How many channels had deferred history read from disk since launch.
    var deferredLoads: Int { archive?.deferredLoads ?? 0 }

    private func reportStorageNotices(channelOnly: Bool) {
        guard let notices = archive?.drainNotices() else { return }
        if let report = notices.recovery {
            recoveryReport = report
            issue =
                channelOnly
                ? "Recovered this channel after a storage error. A backup of the bad file was kept."
                : "Recovered your workspace after a storage error. A backup of the bad file was kept."
        } else if notices.unreadable {
            issue =
                "Some earlier messages couldn’t be read right now. They are still saved. Try again after unlocking."
        }
    }

    private func scheduleSave() {
        guard !locked, let archive else { return }
        dirty = true
        guard !writing, pendingSave == nil else { return }
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            pendingSave = nil
            dirty = false
            writing = true
            let revision = checkpoint
            archive.enqueue(state) { [weak self] success in
                Task { @MainActor in
                    guard let self else { return }
                    self.writing = false
                    if !success && self.checkpoint == revision {
                        self.issue = "Changes couldn’t be saved. Check available storage."
                    }
                    if self.dirty { self.scheduleSave() }
                }
            }
        }
    }

    @discardableResult func save() -> Bool { checkpointState(state) }

    #if targetEnvironment(simulator) || !os(iOS)
        /// The private launcher sees only a fixed flag. Verify the same active
        /// draft and recipient in memory and on disk without forcing a new save.
        func cancellationCheck(
            arguments: [String] = ProcessInfo.processInfo.arguments,
            root: URL = FileManager.default.temporaryDirectory
        ) -> () -> Void {
            guard arguments.contains("--verify-session"), let archive, !channel.draft.isEmpty else {
                return {}
            }
            let owner = state.owner
            let id = channel.id
            let recipient = channel.target
            let draft = channel.draft
            return { [weak self] in
                guard let self, self.state.owner == owner, self.state.selected == id,
                    self.channel.target == recipient, self.channel.draft == draft,
                    let restored = try? archive.load(allowNew: false), restored.owner == owner,
                    restored.selected == id, let saved = restored.channels.first(where: { $0.id == id }),
                    saved.target == recipient, saved.draft == draft
                else { return }
                SessionMilestone.cancelledDraft.record(arguments: arguments, root: root)
            }
        }
    #endif

    private func checkpointState(_ candidate: Workspace) -> Bool {
        checkpoint &+= 1
        dirty = false
        pendingSave?.cancel()
        pendingSave = nil
        guard !locked else { return false }
        do {
            try archive?.save(candidate)
            return true
        } catch {
            issue = "Changes couldn’t be saved. Check available storage."
            return false
        }
    }

    private var canChangeDraft: Bool {
        !tour && !sourceTour && !locked && !identityMismatch && !readingFile && fileSelection == nil
            && pendingReview == nil && draftReview == nil && direction == nil
    }

    func draftToSave(in id: UUID) -> DraftToSave? {
        guard canChangeDraft else { return nil }
        return state.channels.first { $0.id == id }?.draftToSave(owner: state.owner)
    }

    enum DraftAction {
        case save(DraftToSave)
        case open(SavedDraft, saving: DraftToSave?)
        case delete(SavedDraft)
    }

    func changeDraft(_ action: DraftAction, in id: UUID, owner: UUID?) throws {
        guard canChangeDraft, owner == state.owner, state.selected == id,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { throw Problem("Return to this channel and try again.") }
        var updated = state.channels[index]
        let stale = Problem("Your drafts changed. Review them again.")
        switch action {
        case .save(let expected):
            guard updated.makeRoom(saving: expected, owner: owner) else { throw stale }
        case .open(let item, let current):
            guard updated.openSavedDraft(item, saving: current, owner: owner) else { throw stale }
        case .delete(let item):
            guard updated.savedDrafts?.contains(item) == true else { throw stale }
            updated.savedDrafts?.removeAll { $0.id == item.id }
        }
        if updated.savedDrafts?.isEmpty == true { updated.savedDrafts = nil }
        var next = state
        next.channels[index] = updated
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your drafts. Check available storage.")
        }
        state = next
    }

    enum FollowUpAction { case prepare, complete }

    /// The sidebar can outlive the data it displayed. Commit the reviewed
    /// item and destination together, without moving any text between channels.
    func actOnFollowUp(
        _ row: AttentionItem, action: FollowUpAction, saving: DraftToSave? = nil, now: Date = .now
    ) throws {
        guard case .followUp(let id, let key, let due) = row.id,
            let item = row.followUp, item.id == key, item.due == due, item.kind == .commitment,
            !item.done, due <= FollowUpWindow.horizon(from: now),
            let index = state.channels.firstIndex(where: { $0.id == id }),
            state.channels[index].name == row.channel,
            let position = state.channels[index].brief.firstIndex(of: item)
        else { throw Problem("This follow-up changed. Check Needs you again.") }

        var next = state
        var successor: BriefItem?
        switch action {
        case .prepare:
            guard !readingFile, pendingReview == nil, draftReview == nil,
                saving == nil || canChangeDraft,
                next.channels[index].makeRoom(saving: saving, owner: state.owner),
                let draft = next.channels[index].preparation(for: [item])
            else { throw Problem("Finish the draft in " + row.channel + " first. Nothing changed.") }
            next.channels[index].installPreparation(draft, for: [item])
            next.open(id)
        case .complete:
            if item.recurrence == nil {
                next.channels[index].savedItems?[position].done = true
            } else {
                var completed = item
                completed.done = true
                guard next.channels[index].recordBrief(completed, now: now, successor: &successor) else {
                    throw Problem("Check the follow-up date and repeat settings.")
                }
            }
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save that change. Check available storage.")
        }
        state = next
        if action == .prepare { cancelFileSelection() }
        scheduleSuccessor(successor, in: id)
        #if os(iOS)
            if action == .complete && !tour { ReminderDelegate.clear([item.reminderID]) }
        #endif
    }

    func revisit(_ id: UUID, choice: Revisit.Choice? = nil) -> Revisit? {
        guard !tour, !sourceTour, !locked, !identityMismatch,
            let turn = (channel.turns.last?.id == id ? channel.turns.last : nil)
                ?? channel.turns.first(where: { $0.id == id }),
            !turn.workers.contains(where: { $0.phase == .running }), turn.needsDecision == nil
        else { return nil }
        let review = Revisit(
            choice: choice, owner: state.owner, channel: channel.id, name: channel.name, turn: turn)
        return review.options.isEmpty ? nil : review
    }

    /// Resolve an opaque reminder against local history. Never fall back
    /// to newer instructions when a specific version was requested.
    func reminderReview(_ id: UUID, version: String?) -> Revisit? {
        guard let version else { return revisit(id) }
        guard let generation = UUID(uuidString: version),
            let turn = channel.turns.first(where: { $0.id == id })
        else { return nil }
        let key = SavedAnswer.Key.generation(generation)
        let matches = turn.workers.flatMap { worker in
            worker.savedAnswers.filter { $0.id == key }.map { _ in worker.id }
        }
        guard matches.count == 1, let worker = matches.first else { return nil }
        let route = WorkerRoute(channel: channel.id, turn: id, worker: worker)
        return revisit(id, choice: .init(route: route, version: key))
    }

    func formatRequest(now: Date = .now, calendar: Calendar = .current) -> FormatRequest? {
        guard canChangeDraft, !testingDrafts else { return nil }
        return FormatRequest(channel, owner: state.owner, now: now, calendar: calendar)
    }

    func attachFormat(
        _ match: FormatRequest.Match, for request: FormatRequest,
        now: Date = .now, calendar: Calendar = .current
    ) throws {
        guard formatRequest(now: now, calendar: calendar) == request,
            request.matches(in: channel).contains(match),
            state.reviewed(match.sample.link, in: request.id) == match.sample,
            selectAnswer(match.sample.link, in: request.id, adding: true)
        else { throw Problem("The draft, day or answer changed. Review the example again.") }
    }

    var recurringRevisit: RecurringRevisit? {
        guard canChangeDraft, RecurringRevisit.mightMatch(channel.draft),
            channel.archived != true, channel.target == nil, channel.reference == nil,
            channel.additionalReferences?.isEmpty != false, channel.passage == nil,
            !channel.includeSource, channel.parallelReview != true, channel.preparedFollowUps == nil,
            let latest = channel.turns.last, let sample = revisit(latest.id)
        else { return nil }
        return RecurringRevisit(sample: sample, draft: channel.draft)
    }

    /// The fictional tour shows the routine proposal without scheduling anything.
    var tourRoutine: RecurringRevisit? {
        guard tour, let latest = channel.turns.last else { return nil }
        let sample = Revisit(owner: state.owner, channel: channel.id, name: channel.name, turn: latest)
        return RecurringRevisit(sample: sample, draft: channel.draft)
    }

    // Scheduling belongs to iOS. Only consume the reviewed phrase after the
    // notification center has accepted the request, never on cancellation.
    func finishRevisitReminder(_ proposal: RecurringRevisit) {
        guard recurringRevisit == proposal,
            let index = state.channels.firstIndex(where: { $0.id == proposal.sample.channel })
        else { return }
        var next = state
        next.channels[index].draft = ""
        if checkpointState(next) {
            state = next
        } else {
            issue = "The reminder is set. Your draft couldn’t be cleared."
        }
    }

    var canRevisit: Bool {
        channel.emptyComposer && channel.preparedFollowUps == nil && !readingFile && fileSelection == nil
            && pendingReview == nil && draftReview == nil && direction == nil
    }

    func prepareAgain(
        _ review: Revisit, worker: Worker, text: String, saving: DraftToSave? = nil,
        includeSample: Bool = false
    ) throws {
        guard channel.archived != true, revisit(review.id, choice: review.choice) == review,
            review.options.contains(worker),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let index = state.channels.firstIndex(where: { $0.id == review.channel })
        else { throw Problem("This request changed. Review it again.") }
        var next = state
        guard canChangeDraft, next.channels[index].makeRoom(saving: saving, owner: state.owner)
        else { throw Problem("Check the current draft first. It’s still here.") }
        if includeSample {
            guard let link = review.sampleLink, link.worker == worker.id,
                state.reviewed(link, in: review.channel) != nil
            else { throw Problem("Review the saved version again before adding it.") }
            next.channels[index].references = [link]
        }
        next.channels[index].draft = text
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the draft. Check available storage.")
        }
        state = next
    }

    func markCommitsReviewed(_ reviewed: SourceDestination, selected: Set<String>, now: Date = .now) throws {
        guard !tour, !sourceTour, !locked, !away, !identityMismatch, channel.archived != true,
            reviewed == SourceDestination(channel, owner: state.owner),
            let check = reviewed.check, let rows = reviewed.reviewableCommits(at: now),
            Set(rows.map(\.id)) == selected,
            let index = state.channels.firstIndex(where: { $0.id == reviewed.channel })
        else { throw Problem("Open the latest complete commit list in this channel and select all commits.") }
        var next = state
        let record = CommitCheck(
            id: check.id, repo: check.repo, window: check.window,
            result: .reviewed, date: now, commits: rows)
        next.channels[index].commitChecks = [record] + (channel.commitChecks ?? [])
        if channel.repo == nil { next.channels[index].repo = check.repo }
        next.channels[index].repositoryCheck = nil
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your review. The commit list is still here.")
        }
        state = next
        clearPublicChange(check.id)
    }

    func keepCheck(
        _ history: PublicHistory, from previous: Channel.ReviewContinuation,
        response: PublicHistory.Result?, in id: UUID, owner: UUID?, now: Date = .now
    ) throws {
        guard !tour, !sourceTour, !locked, !identityMismatch, state.owner == owner, channel.id == id,
            let index = state.channels.firstIndex(where: { $0.id == id }),
            let result = channel.commitCheckResult(history, from: previous, response: response, now: now)
        else { throw Problem("Check the source and dates again.") }
        var next = state
        let check = CommitCheck(
            id: UUID(), repo: history.repo, window: history.window, result: result, date: now)
        next.channels[index].commitChecks = [check] + (channel.commitChecks ?? [])
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this check. The previous dates still apply.")
        }
        state = next
    }

    func prepare(_ item: BriefItem, saving: DraftToSave? = nil) -> Bool {
        prepare([item], in: channel.id, saving: saving)
    }

    func prepare(_ items: [BriefItem], in id: UUID, saving: DraftToSave? = nil) -> Bool {
        guard state.selected == id, !readingFile, pendingReview == nil, saving == nil || canChangeDraft,
            let index = state.channels.firstIndex(where: { $0.id == id }),
            let text = channel.preparation(for: items)
        else { return false }
        var next = state
        guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else { return false }
        next.channels[index].installPreparation(text, for: items)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func resolveFollowUpDraft(_ review: FollowUpReview, choice: FollowUpReview.Choice) -> Bool {
        guard channel.followUpReview == review, pendingReview == nil, draftReview == nil,
            direction == nil, let index = state.channels.firstIndex(where: { $0.id == review.id })
        else { return false }
        var next = state
        switch choice {
        case .keep: next.channels[index].preparedFollowUps = nil
        case .replace:
            guard let replacement = review.replacement else { return false }
            next.channels[index].installPreparation(replacement, for: review.current)
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    // Persist uncertainty before presenting the system editor. A crash cannot
    // tell us whether Add was tapped. Never present a replacement on launch.
    func beginCalendarDraft(_ draft: CalendarDraft, now: Date = .now) -> Bool {
        guard !locked, !identityMismatch, !tour, !sourceTour, draft.channel == state.selected,
            draft.start > now, let index = state.channels.firstIndex(where: { $0.id == draft.channel }),
            let position = channel.brief.firstIndex(of: draft.item)
        else { return false }
        var next = state
        next.channels[index].savedItems?[position].calendarReceipt = CalendarReceipt(id: draft.id)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    enum CalendarOutcome { case added, canceled, found, absent }

    @discardableResult
    func resolveCalendarDraft(_ id: UUID, item: UUID, in channelID: UUID, as outcome: CalendarOutcome) -> Bool
    {
        guard !locked, !identityMismatch, !tour, !sourceTour,
            let index = state.channels.firstIndex(where: { $0.id == channelID }),
            let position = state.channels[index].brief.firstIndex(where: {
                $0.id == item && $0.calendarReceipt == CalendarReceipt(id: id)
            })
        else { return false }
        var next = state
        switch outcome {
        case .added: next.channels[index].savedItems?[position].calendarReceipt?.status = .added
        case .found: next.channels[index].savedItems?[position].calendarReceipt?.status = .found
        case .canceled, .absent: next.channels[index].savedItems?[position].calendarReceipt = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func saveCalendarBatch(_ batch: CalendarBatch, current: [CalendarMoment], now: Date = .now) throws {
        guard !tour, !sourceTour, !locked, batch.channel == state.selected,
            let index = state.channels.firstIndex(where: { $0.id == batch.channel })
        else { throw Problem("Choose events in the current channel again.") }
        let copies = try batch.copies(in: channel, current: current, now: now)
        var next = state
        next.channels[index].savedItems = copies + channel.brief
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save these events. Check available storage.")
        }
        state = next
    }

    func dismissFollowUp(_ source: UUID) {
        guard let index = channel.turns.firstIndex(where: { $0.id == source }) else { return }
        channel.turns[index].suggestedDate = nil
        save()
    }

    func stopSharingBrief(_ review: BriefSharingReview) -> Bool {
        guard !review.entries.isEmpty, state.selected == review.channelID,
            review == BriefSharingReview(channel, owner: state.owner),
            let index = state.channels.firstIndex(where: { $0.id == review.channelID })
        else { return false }
        var next = state
        var items = channel.brief
        for i in items.indices { items[i].shared = false }
        next.channels[index].savedItems = items
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func saveAnswerFollowUps(_ plan: AnswerFollowUps) throws {
        guard !locked, !tour, !sourceTour, !identityMismatch,
            let index = state.channels.firstIndex(where: { $0.id == state.selected })
        else { throw Problem("Check the active account and channel.") }
        let items = try plan.entries(in: state)
        var next = state
        for item in items.reversed() {
            guard next.channels[index].keep(item) else {
                throw Problem("Check the follow-ups and try again.")
            }
        }
        if let turn = next.channels[index].turns.firstIndex(where: { $0.id == plan.capture.route.turn }) {
            next.channels[index].turns[turn].suggestedDate = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save these follow-ups. Check available storage.")
        }
        state = next
    }

    func reviseBrief(
        in id: UUID, replacing old: BriefItem?, with value: BriefItem?, consuming draft: String? = nil,
        answer: AnswerCapture? = nil, now: Date = .now, excluding exchanges: [BriefExchange] = []
    ) -> Bool {
        guard state.selected == id, let index = state.channels.firstIndex(where: { $0.id == id }),
            let key = old?.id ?? value?.id, channel.brief.first(where: { $0.id == key }) == old
        else { return false }
        if let answer {
            guard old == nil, draft == nil, value?.answerCopy == true, value?.source == answer.route.turn,
                answer.available(in: channel)
            else { return false }
        } else if let value, value.answerCopy != old?.answerCopy {
            return false
        }
        var next = state
        if !exchanges.isEmpty {
            guard let old, !identityMismatch else { return false }
            let recent = channel.briefExchanges(for: old, owner: state.owner)
            guard exchanges.allSatisfy(recent.contains) else { return false }
            for exchange in exchanges {
                guard let turn = next.channels[index].turns.firstIndex(where: { $0.id == exchange.id }) else {
                    return false
                }
                next.channels[index].turns[turn].omitFromContext = true
            }
        }
        var successor: BriefItem?
        if let draft {
            guard channel.draft == draft, channel.draftRole != nil, value != nil else { return false }
            next.channels[index].draft = ""
        }
        if var value {
            guard value.calendarReceipt == old?.calendarReceipt else { return false }
            // Moving an imported start never moves the original event.
            value.calendarEnd = value.due == old?.due ? old?.calendarEnd : nil
            value.inheritReminder(from: old)
            guard value.id == key, next.channels[index].recordBrief(value, now: now, successor: &successor)
            else { return false }
            if let source = value.source,
                let turn = next.channels[index].turns.firstIndex(where: { $0.id == source })
            {
                next.channels[index].turns[turn].suggestedDate = nil
            }
        } else {
            next.channels[index].savedItems?.removeAll { $0.id == key }
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        scheduleSuccessor(successor, in: id)
        #if os(iOS)
            if !tour, let old, old.due != nil, value?.done == true || value?.due != old.due {
                ReminderDelegate.clear([old.reminderID])
            }
        #endif
        return true
    }

    private var dueAlertSession = UUID()
    var authorizeDueAlert: () async throws -> Bool = {
        #if os(iOS)
            try await ReminderDelegate.requestDueAccess()
        #else
            false
        #endif
    }
    var addDueAlert: (UUID, ReminderSchedule) async throws -> Void = { id, schedule in
        #if os(iOS)
            try await ReminderDelegate.addDueAlert(id, schedule: schedule)
        #endif
    }
    var clearDueAlert: (UUID) -> Void = { id in
        #if os(iOS)
            ReminderDelegate.clear([id])
        #endif
    }

    private func scheduleSuccessor(_ item: BriefItem?, in id: UUID) {
        guard let item, item.alertOnRepeat == true, item.recurrence != nil,
            !tour, !sourceTour, !testingDrafts, !identityMismatch
        else { return }
        let owner = state.owner
        let session = dueAlertSession
        Task {
            guard session == dueAlertSession else { return }
            do {
                try await scheduleDueAlert(
                    item, in: id, owner: owner, authorize: authorizeDueAlert,
                    add: addDueAlert, clear: clearDueAlert, successor: true)
            } catch {
                guard session == dueAlertSession, state.owner == owner,
                    state.channels.first(where: { $0.id == id })?.upcoming.contains(item) == true
                else { return }
                issue =
                    "The next follow-up was saved without an alert. Check notification settings and set one in the brief."
            }
        }
    }

    /// A saved follow-up survives denied permission. Never schedule for a
    /// replacement entry, even if it has the same deadline.
    func scheduleDueAlert(
        _ item: BriefItem, in id: UUID, owner: UUID?,
        authorize: () async throws -> Bool, add: (UUID, ReminderSchedule) async throws -> Void,
        clear: (UUID) -> Void, now: () -> Date = { .now }, successor: Bool = false
    ) async throws {
        let changed = Problem("The follow-up changed. Check the channel brief.")
        let session = dueAlertSession
        func current() -> Bool {
            session == dueAlertSession && !locked && !identityMismatch && !tour && !sourceTour
                && state.owner == owner
                && (channel.id == id || (successor && item.alertOnRepeat == true && item.recurrence != nil))
                && state.channels.first(where: { $0.id == id })?.upcoming.contains(item) == true
        }
        guard item.kind == .commitment, let due = item.due, current() else { throw changed }
        let schedule = ReminderSchedule(date: due, frequency: .once, zone: .current)
        let late = Problem("Choose a future minute in the brief.")
        guard let minute = schedule.components.date, minute > now() else { throw late }
        guard try await authorize() else {
            throw Problem("Allow notifications for Blot in Settings, then set an alert from the brief.")
        }
        guard current() else { throw changed }
        guard minute > now() else { throw late }
        try await installDueAlert(
            item, in: id, owner: owner, session: session, schedule: schedule, add: add, clear: clear)
    }

    private func installDueAlert(
        _ item: BriefItem, in id: UUID, owner: UUID?, session: UUID, schedule: ReminderSchedule,
        add: (UUID, ReminderSchedule) async throws -> Void, clear: (UUID) -> Void
    ) async throws {
        try await add(item.reminderID, schedule)
        guard session == dueAlertSession, state.owner == owner,
            state.channels.first(where: { $0.id == id })?.upcoming.contains(item) == true
        else {
            clear(item.reminderID)
            throw Problem("The follow-up changed. Check the channel brief.")
        }
    }

    /// Keep dispatch gated until the device has an authorized host. A client
    /// that loses the acknowledgement must reconcile the saved ID first.
    func reserveSnapshot(_ job: SnapshotJob, question: DraftToSave? = nil) throws {
        guard !locked, !tour, !identityMismatch, job.owner == state.owner, job.channel == state.selected,
            BrowserSource.supports(job.address), channel.snapshotJob == nil,
            channel.importedPage == nil,
            !state.channels.contains(where: { $0.snapshotJob?.id == job.id }),
            let index = state.channels.firstIndex(where: { $0.id == job.channel })
        else { throw Problem("Review this page and its destination again.") }
        var next = state
        next.channels[index].snapshotQuestionID = nil
        if let question {
            guard canChangeDraft, channel.archived != true,
                next.channels[index].makeRoom(saving: question, owner: state.owner),
                let saved = next.channels[index].savedDrafts?.first
            else { throw Problem("Review the question again before starting this read.") }
            next.channels[index].snapshotQuestionID = saved.id
        }
        next.channels[index].snapshotStopPending = nil
        next.channels[index].snapshotFailure = nil
        next.channels[index].snapshotJob = job
        next.channels[index].snapshotReservedAt = Date()
        next.channels[index].snapshotProgress = nil
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the job. Nothing was started.")
        }
        state = next
    }

    /// Hide controls before dispatch. A lost response can only be
    /// reconciled by checking this same job, never by replaying finish.
    func beginHandback(_ job: SnapshotJob, screen: BrowserScreen) throws {
        guard !locked, !tour, !identityMismatch, job.owner == state.owner,
            job.inspection == true, channel.id == job.channel, channel.snapshotJob == job,
            channel.snapshotStopPending == nil, let progress = channel.snapshotProgress,
            progress.screen == screen, screen.allows(.finish),
            let index = state.channels.firstIndex(where: { $0.id == job.channel })
        else { throw Problem("Check the current screen in its original channel.") }
        var next = state
        next.channels[index].snapshotProgress = SnapshotProgress(
            step: .handingBack(UUID(), screen), confirmed: progress.confirmed)
        try saveSnapshot(next)
    }

    /// Callbacks can arrive after switching channels, or out of order.
    /// Never replace a finished preview or move the selected channel.
    @discardableResult
    func recordSnapshot(_ job: SnapshotJob, response: Data, status: Int, handback: UUID? = nil) throws
        -> SnapshotJob.Outcome
    {
        guard !locked, !tour, !identityMismatch, job.owner == state.owner,
            let index = state.channels.firstIndex(where: { $0.id == job.channel && $0.snapshotJob == job })
        else { throw Problem("Check the original job and account.") }
        let outcome = try job.outcome(response, status: status)
        let previous = state.channels[index].snapshotProgress
        if let file = previous?.preview {
            guard outcome == .ready(file) else {
                throw Problem("The result changed. The saved page is still available.")
            }
            return outcome
        }
        var next = state
        next.channels[index].snapshotReservedAt = nil
        let step: SnapshotProgress.Step
        var priorScreen = previous?.screen
        if case .handingBack(_, let screen) = previous?.step { priorScreen = screen }
        switch outcome {
        case .accepted:
            if previous?.handback != nil || previous?.step == .handedBack { return .running }
            if let screen = previous?.screen { return .inspecting(screen) }
            if previous?.step == .running { return .running }
            step = .accepted
        case .scheduled, .waiterStopped:
            if previous?.step == .running { return .running }
            if status == 202 && previous?.step == .waiterStopped { return .waiterStopped }
            step = outcome == .scheduled ? .scheduled : .waiterStopped
        case .inspecting(let screen):
            guard previous?.handback == handback, previous?.step != .handedBack else { return .running }
            if let latest = priorScreen {
                if latest.revision > screen.revision {
                    return handback == nil ? .inspecting(latest) : .running
                }
                guard latest.expires == screen.expires, latest.revision != screen.revision || latest == screen
                else { throw Problem.invalid }
                if latest == screen && handback == nil { return outcome }
            }
            step = .inspecting(screen)
        case .running:
            // A status read may have started before the new screen arrived.
            if previous?.screen != nil || previous?.handback != handback { return .running }
            step = handback != nil || previous?.step == .handedBack ? .handedBack : .running
        case .ready(let file):
            next.channels[index].snapshotStopPending = nil
            step = .ready(file)
        case .interrupted, .unavailable, .missed:
            next.channels[index].snapshotStopPending = nil
            next.channels[index].snapshotFailure = SnapshotFailure(
                job: job,
                reason: outcome == .missed
                    ? .missed : (outcome == .interrupted ? .interrupted : .unavailable), confirmed: Date(),
                stopRequested: state.channels[index].snapshotStopPending == job.id,
                questionID: state.channels[index].snapshotQuestion?.id
            )
            // Only a confirmed terminal failure can free the reservation.
            next.channels[index].snapshotJob = nil
            next.channels[index].snapshotQuestionID = nil
            next.channels[index].snapshotProgress = nil
            try saveSnapshot(next)
            return outcome
        }
        var progress = SnapshotProgress(step: step, confirmed: Date())
        if step == .handedBack {
            progress.awaitingFrame = previous?.chosenScreen
        } else if case .ready(let file) = step, job.inspection == true {
            progress.nearbyText = previous?.matchingExcerpt(in: file)
        }
        next.channels[index].snapshotProgress = progress
        try saveSnapshot(next)
        return outcome
    }

    struct BrowserQuestionRecovery: Identifiable, Equatable {
        let notice: SnapshotFailure
        let question: SavedDraft
        let saving: DraftToSave?
        var id: UUID { notice.job.id }
    }

    func browserQuestionRecovery(_ notice: SnapshotFailure) -> BrowserQuestionRecovery? {
        guard canChangeDraft, channel.archived != true, channel.snapshotJob == nil,
            notice.job.channel == channel.id, notice.job.owner == state.owner,
            channel.snapshotFailure == notice, let id = notice.questionID,
            let question = channel.savedDrafts?.first(where: { $0.id == id })
        else { return nil }
        let saving = channel.draftToSave(owner: state.owner)
        guard
            saving != nil
                || (channel.emptyComposer && channel.preparedFollowUps == nil
                    && channel.additionalReferences?.isEmpty != false)
        else { return nil }
        return BrowserQuestionRecovery(notice: notice, question: question, saving: saving)
    }

    func restoreBrowserQuestion(_ review: BrowserQuestionRecovery) throws {
        var next = state
        guard browserQuestionRecovery(review.notice) == review,
            let index = next.channels.firstIndex(where: { $0.id == review.notice.job.channel }),
            next.channels[index].openSavedDraft(review.question, saving: review.saving, owner: state.owner)
        else { throw Problem("The browser notice or drafts changed. Review them again.") }
        next.channels[index].snapshotFailure = nil
        try saveSnapshot(next)
    }

    func dismissBrowserFailure(_ failure: SnapshotFailure) throws {
        guard !locked, !identityMismatch, failure.job.owner == state.owner,
            channel.id == failure.job.channel, channel.snapshotFailure == failure,
            let index = state.channels.firstIndex(where: { $0.id == failure.job.channel })
        else { throw Problem("Open the latest result in its original channel.") }
        var next = state
        next.channels[index].snapshotFailure = nil
        try saveSnapshot(next)
    }

    func sidebarPreview(for channel: Channel, now: Date = .now) -> String {
        if !locked, !identityMismatch, channel.muteResults != true, channel.blocked == nil,
            channel.repositoryCheck?.active != true,
            let handoff = channel.browserHandoff(owner: state.owner, now: now)
        {
            return handoff
        }
        guard channel.muteResults != true, channel.repositoryCheck == nil, channel.blocked == nil,
            let page = pageReview(in: channel)?.file, let source = page.source, !channel.quietPageMatch
        else { return channel.preview }
        return PageComparison(saved: channel.comparisonPage, incoming: page)?.summary
            ?? "Review page · " + (source.title.isEmpty ? source.address : source.title)
    }

    private func saveSnapshot(_ next: Workspace) throws {
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the page update. Check available storage.")
        }
        state = next
    }

    enum SnapshotChoice: Equatable {
        case attach, discard
        case replaceLink(draft: String)
        case resume(SavedDraft, saving: DraftToSave?)
        case keep(replacing: Passage?)
    }

    func forgetComparison(_ saved: Passage, in id: UUID, owner: UUID?) throws {
        guard !locked, !identityMismatch, !tour, state.owner == owner,
            channel.id == id, channel.comparisonPage == saved,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { throw Problem("Reopen the saved page in its original channel.") }
        var next = state
        next.channels[index].comparisonPage = nil
        try saveSnapshot(next)
    }

    var pageReview: PageReview? { pageReview(in: channel) }

    func pageReview(in channel: Channel) -> PageReview? {
        guard !locked, !tour, !identityMismatch else { return nil }
        let job = channel.snapshotJob
        let candidate: Passage?
        if let job {
            guard job.channel == channel.id, job.owner == state.owner else { return nil }
            candidate = channel.snapshotProgress?.preview
        } else {
            candidate = channel.importedPage
        }
        guard let file = candidate, let source = file.source, source.link != nil,
            job == nil || job?.address == source.address
        else { return nil }
        var review = PageReview(id: channel.id, owner: state.owner, job: job, file: file)
        if job?.inspection == true, let text = channel.snapshotProgress?.nearbyText {
            review.nearby = Passage(nearby: text, source: source)
        }
        return review
    }

    var canAttachPage: Bool {
        channel.passage == nil && channel.target == nil && !readingFile && pendingReview == nil
            && draftReview == nil
    }

    func canReplaceLink(with review: PageReview) -> Bool {
        guard canChangeDraft, channel.archived != true, channel.target == nil,
            !channel.includeSource, channel.references.isEmpty, channel.parallelReview != true,
            channel.preparedFollowUps == nil, let link = channel.passage, link.sharedKind == .link,
            let source = review.file.source, source.address == link.text
        else { return false }
        return pageReview == review
    }

    func preparePageQuestion(
        _ question: PageQuestion, resuming original: SavedDraft? = nil, saving: DraftToSave? = nil
    ) throws {
        guard canChangeDraft, channel.archived != true, pageReview == question.review,
            channel.comparisonPage == question.saved,
            let index = state.channels.firstIndex(where: { $0.id == question.review.id })
        else { throw Problem("The page or channel changed. Review both copies again.") }
        var next = state
        if let original {
            guard channel.snapshotQuestion == original,
                next.channels[index].openSavedDraft(original, saving: saving, owner: state.owner)
            else { throw Problem("Review the saved question and your current draft again.") }
            next.channels[index].snapshotQuestionID = nil
        } else {
            guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                throw Problem("Check the existing draft before preparing this question.")
            }
            next.channels[index].draft = PageQuestion.question
        }
        next.channels[index].passage = question.file
        // Both originals stay available until the user explicitly keeps or discards a copy.
        try saveSnapshot(next)
    }

    /// Use only the locally reviewed result. No new host request or automatic send.
    func finishSnapshot(_ review: PageReview, choice: SnapshotChoice, useNearby: Bool = false) throws {
        guard pageReview == review,
            let index = state.channels.firstIndex(where: { $0.id == review.id })
        else { throw Problem("Review the page in its original channel again.") }
        let attachment: Passage
        if useNearby {
            guard let excerpt = review.nearby else { throw Problem("Review the selected screen again.") }
            if case .keep = choice { throw Problem("Switch back to the page to keep it for comparison.") }
            attachment = excerpt
        } else {
            attachment = review.file
        }
        var next = state
        if case .resume(let question, let saving) = choice {
            guard canChangeDraft, canAttachPage, channel.archived != true,
                channel.snapshotQuestion == question,
                next.channels[index].openSavedDraft(question, saving: saving, owner: state.owner)
            else { throw Problem("Review your drafts again before adding this page.") }
            next.channels[index].passage = attachment
        } else if case .replaceLink(let draft) = choice {
            guard canReplaceLink(with: review), channel.draft == draft else {
                throw Problem("The link or draft changed. Review the page again.")
            }
            next.channels[index].passage = attachment
        } else if choice == .attach {
            guard canAttachPage
            else { throw Problem("Finish the current draft before adding this page.") }
            next.channels[index].passage = attachment
        } else if case .keep(let previous) = choice {
            guard channel.comparisonPage == previous else {
                throw Problem("Your saved page changed. Review it again before replacing it.")
            }
            next.channels[index].comparisonPage = review.file
        }
        next.channels[index].importedPage = nil
        next.channels[index].snapshotJob = nil
        next.channels[index].snapshotQuestionID = nil
        next.channels[index].snapshotProgress = nil
        try saveSnapshot(next)
        if choice == .attach { cancelFileSelection() }
    }

    func beginFileSelection() -> UUID? {
        guard !locked, !identityMismatch, channel.target == nil, channel.passage == nil, !readingFile else {
            return nil
        }
        let id = UUID()
        fileSelection = (id, channel.id, state.owner)
        return id
    }

    func cancelFileSelection(_ id: UUID? = nil) {
        guard id == nil || id == fileSelection?.id else { return }
        fileSelection = nil
        readingFile = false
    }

    func attachFile(_ id: UUID, read: () async throws -> Passage) async -> Bool {
        func current() -> Bool {
            guard let selection = fileSelection else { return false }
            return !locked && !identityMismatch && selection.id == id
                && selection.owner == state.owner && selection.channel == channel.id
        }
        guard !readingFile, current() else { return false }
        readingFile = true
        defer { cancelFileSelection(id) }
        do {
            let file = try await read()
            guard !Task.isCancelled, current(),
                channel.target == nil, channel.passage == nil
            else { return false }
            if file.source != nil {
                guard !tour, channel.importedPage == nil, channel.snapshotJob == nil,
                    let index = state.channels.firstIndex(where: { $0.id == state.selected })
                else { throw Problem("Review the existing page before importing another.") }
                var next = state
                next.channels[index].importedPage = file
                try saveSnapshot(next)
                return true
            }
            return setAttachment(file)
        } catch {
            if current() && !Task.isCancelled && !(error is CancellationError)
                && (error as? CocoaError)?.code != .userCancelled
            {
                issue = (error as? Problem)?.message ?? "Couldn’t read that file. Choose it again in Files."
            }
            return false
        }
    }

    func prepareComparison(_ pair: TextComparison, full: Bool, draft: String) throws {
        guard canChangeDraft, !away, channel.acceptsShare, channel.draft == draft,
            pair.available(in: channel, owner: state.owner),
            let index = state.channels.firstIndex(where: { $0.id == pair.channel })
        else { throw Problem("The drafts or sources changed. Review both texts again.") }
        var next = state
        next.channels[index].passage = try pair.attachment(full: full)
        if draft.isEmpty { next.channels[index].draft = TextComparison.question }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the comparison. Your draft is unchanged.")
        }
        state = next
    }

    func reuse(_ row: ChannelFile) -> Bool {
        guard !tour, canAttachPage, row.id.resolve(in: channel)?.passage == row.file else {
            return false
        }
        guard setAttachment(row.file) else { return false }
        cancelFileSelection()
        return true
    }

    func removeAttachment(_ file: Passage, from origin: UUID) -> Bool {
        guard channel.id == origin, channel.passage == file else { return false }
        return setAttachment(nil)
    }

    private func setAttachment(_ file: Passage?) -> Bool {
        guard !locked, !identityMismatch,
            let index = state.channels.firstIndex(where: { $0.id == state.selected })
        else { return false }
        var next = state
        next.channels[index].passage = file
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func createChannel(_ draft: NewChannelDraft) -> Bool {
        guard !identityMismatch, !locked, pendingReview == nil, state.availableName(draft.title),
            !state.channels.contains(where: { $0.id == draft.id })
        else { return false }
        var created = Channel(id: draft.id, name: draft.title)
        if !draft.role.isEmpty {
            guard created.keep(BriefItem(kind: .remit, text: draft.role, shared: draft.useInReplies))
            else { return false }
        }
        return insertChannel(created, into: state)
    }

    /// Move only the exact reviewed text, atomically with selecting the new channel.
    func createChannel(
        named name: String, moving draft: ChannelDraft? = nil, asRole: Bool = false, shared: Bool = false,
        copying transfer: BriefTransfer? = nil
    ) -> Bool {
        guard state.availableName(name), !locked, pendingReview == nil else { return false }
        var created = Channel(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        var next = state
        if let transfer {
            guard draft == nil, !asRole, !shared, !identityMismatch, !tour, !sourceTour,
                !readingFile, draftReview == nil, direction == nil
            else { return false }
            created.savedItems = transfer.entries.map {
                BriefItem(kind: $0.kind, text: $0.text, copiedBrief: true)
            }
        } else if let draft {
            guard !readingFile, channel.movableDraft == draft,
                let index = next.channels.firstIndex(where: { $0.id == draft.id })
            else { return false }
            if asRole {
                guard var role = channel.draftRole else { return false }
                role.shared = shared
                guard created.keep(role) else { return false }
            } else {
                created.draft = draft.text
            }
            next.channels[index].draft = ""
        } else if asRole || shared {
            return false
        }
        return insertChannel(created, into: next)
    }

    private func insertChannel(_ created: Channel, into workspace: Workspace) -> Bool {
        var next = workspace
        next.channels.append(created)
        next.open(created.id)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        cancelFileSelection()
        state = next
        return true
    }

    func moveConversation(_ preview: ConversationMove, selected: Set<UUID>, named name: String) throws {
        guard !tour, !sourceTour, !locked, !identityMismatch, !away, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil, state.availableName(name),
            let current = ConversationMove(state, startingAt: preview.id),
            current.origin == preview.origin, current.owner == preview.owner, current.name == preview.name,
            current.recent == preview.recent, current.muted == preview.muted,
            selected.contains(preview.id),
            let index = state.channels.firstIndex(where: { $0.id == preview.origin })
        else { throw Problem("The channel changed. Check the name and reopen the conversation.") }
        let moved = preview.turns.filter { selected.contains($0.id) }
        guard moved.count == selected.count, moved == current.turns.filter({ selected.contains($0.id) })
        else { throw Problem("A selected message changed or is now linked to other work. Review it again.") }

        var next = state
        var created = Channel(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            recentMessages: current.recent, muteResults: current.muted)
        created.turns = moved
        created.anchor = preview.id
        let workers = Set(moved.flatMap(\.workers).map(\.id))
        if let sample = channel.onReturn?.sample, selected.contains(sample.turn) {
            next.channels[index].onReturn?.sample = nil
        }
        next.channels[index].turns.removeAll { selected.contains($0.id) }
        next.channels[index].updates?.removeAll { workers.contains($0) }
        if let anchor = channel.anchor, selected.contains(anchor) { next.channels[index].anchor = nil }
        next.channels.append(created)
        next.open(created.id)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the new channel. Your messages are still here.")
        }
        reading = nil
        state = next
    }

    private var reading: WorkerRoute?
    private var reviewingUpdates: UUID?

    func startReturnReview(now: Date) -> ReturnReview {
        reviewingUpdates = channel.id
        return ReturnReview(channel: channel, owner: state.owner, now: now)
    }

    func endReturnReview() { reviewingUpdates = nil }

    func readThread(_ route: WorkerRoute?) {
        reading = nil
        guard let route, route.resolve(in: channel) != nil else { return }
        reading = route
        if let change = channel.changes.first(where: { $0.route == route }) {
            acknowledge([change])
        }
    }

    func acknowledge(_ displayed: [ChannelChange]) {
        channel.acknowledge(displayed)
        save()
    }

    func open(_ id: UUID) {
        prepareToOpen(id)
        ensureChannelLoaded(id)
        state.open(id)
        _ = resolvedSelectedIndex()
        save()
    }

    func openSettingIntentDraft(_ destination: Channel) -> Bool {
        guard !locked, !identityMismatch, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil,
            let index = state.channels.firstIndex(where: { $0.id == destination.id })
        else { return false }
        var next = state
        next.channels[index] = destination
        next.open(destination.id)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        prepareToOpen(destination.id)
        state = next
        ensureChannelLoaded(destination.id)
        _ = resolvedSelectedIndex()
        return true
    }

    private func prepareToOpen(_ id: UUID) {
        if id != channel.id { reading = nil }
        cancelFileSelection()
        direction = nil
        pendingReview = nil
        draftReview = nil
    }

    func refreshShare(in inbox: ShareInbox? = .shared) {
        incoming = nil
        guard !locked, !testingDrafts, !testServerMode, !tour, !identityMismatch, let inbox,
            let home = state.channels.first?.id
        else { return }
        do {
            if inbox.active != home {
                guard save() else { return }
                try inbox.select(home)
            }
            guard let item = try inbox.pending(home) else { return }
            if item.id == state.lastShare { try inbox.remove(item) } else { incoming = item }
        } catch {
            issue = "Couldn’t read shared items. Reopen Blot to try again."
        }
    }

    func reviewShare(
        _ item: SharedItem, destination: Channel?, saving: DraftToSave? = nil, in inbox: ShareInbox? = .shared
    ) throws {
        guard let inbox, !locked, !testingDrafts, !tour, !identityMismatch,
            incoming == item, state.lastShare != item.id, state.channels.first?.id == item.workspace,
            inbox.active == item.workspace, try inbox.pending(item.workspace) == item
        else {
            throw Problem("This share is no longer available.")
        }
        if let destination {
            guard !readingFile, pendingReview == nil, draftReview == nil, direction == nil,
                let index = state.channels.firstIndex(where: {
                    $0.id == destination.id && $0.name == destination.name
                }),
                state.channels[index].accepts(item, owner: state.owner),
                state.channels[index].draft == destination.draft,
                fileSelection == nil
            else {
                throw Problem("The draft changed. Choose the channel again.")
            }
            var passage = try Passage(name: item.title, bytes: Data(item.text.utf8))
            passage.sharedKind = item.kind
            var next = state
            if let question = item.question, question != destination.draft {
                guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                    throw Problem("Review the existing draft before attaching this question.")
                }
                next.channels[index].draft = question
            } else if saving != nil {
                throw Problem("Review this share again.")
            }
            next.lastShare = item.id
            next.channels[index].passage = passage
            next.open(destination.id)
            guard checkpointState(next) else {
                throw Problem("Couldn’t save the draft. Your share is still here.")
            }
            state = next
            incoming = nil
            do { try inbox.remove(item) } catch {
                issue = "Draft saved. Reopen Blot to finish clearing the share."
            }
        } else {
            try inbox.remove(item)
            incoming = nil
        }
    }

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

    // The account picker finishes authorization before SwiftUI presents the new store.
    // Consume this once, on the first load of that workspace. Never persist it.
    fileprivate var activationOwner: UUID?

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
        if models.isEmpty { loadCatalog(checkingAccess: false, loadModels: loadModels) }
    }

    var needsModelChoice: Bool {
        !loading && !identityMismatch && !suspended && label != nil && !models.isEmpty
            && availableModel(in: channel) == nil
    }

    private func availableModel(in channel: Channel) -> Model? {
        guard let slug = channel.selectedModel else { return models.first }
        return models.first { $0.slug == slug }
    }

    private func reviewModel(in channel: Channel) -> ModelReview {
        ModelReview(selected: channel.selectedModel, catalog: channel.selectedModel == nil ? models : [])
    }

    func chooseModel(_ slug: String?) {
        guard !locked, !loading, !identityMismatch, !suspended, label != nil,
            !models.isEmpty,
            slug == nil || models.contains(where: { $0.slug == slug && $0.visibility == "list" })
        else { return }
        var next = state
        guard let index = next.channels.firstIndex(where: { $0.id == channel.id }) else { return }
        next.channels[index].selectedModel = slug
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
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

    private func handle(_ error: Error) {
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

    func allowFinish(
        _ window: ResponseWindow,
        begin: (@escaping @MainActor () -> Void) -> (@MainActor () -> Void)?
    ) -> Bool {
        guard !away, !tour, !sourceTour, !locked, !identityMismatch, !suspended,
            responseWindow == nil, state.selected == window.route.channel,
            window.workers.allSatisfy({ jobs[$0] != nil }), window.current(in: state), save()
        else { return false }
        guard
            let end = begin({ [weak self] in
                guard let self, self.responseWindow?.id == window.id else { return }
                if self.away { self.interrupt() } else { self.cancelWindow() }
            })
        else { return false }
        responseWindow = window
        endWindow = end
        return true
    }

    func setWindowAlert(
        _ enabled: Bool, for window: ResponseWindow, authorize: () async throws -> Bool
    ) async {
        func eligible() -> Bool {
            !Task.isCancelled && !away && !locked && !identityMismatch && !suspended
                && !window.paired && responseWindow == window && window.current(in: state)
                && state.selected == window.route.channel && channel.muteResults != true
                && channel.archived != true
        }
        guard eligible() else { return }
        guard enabled else {
            windowAlert = nil
            return
        }
        do {
            let allowed = try await authorize()
            guard eligible() else { return }
            guard allowed else {
                issue = "Allow notifications for Blot in Settings to receive this alert."
                return
            }
            windowAlert = window.id
        } catch {
            if eligible() { issue = "Couldn’t enable this alert. Check notification settings." }
        }
    }

    private func finishWindow(_ window: ResponseWindow, saved: Bool) async {
        defer {
            // Returning, expiration or a newer grant may have retired this window during delivery.
            if responseWindow == window { cancelWindow() }
        }
        guard saved, away, windowAlert == window.id, !identityMismatch, !locked, !Task.isCancelled,
            let origin = state.channels.first(where: { $0.id == window.route.channel }),
            origin.muteResults != true, origin.archived != true,
            let result = window.route.resolve(in: origin), result.generation == window.generation,
            [.finished, .partial, .blocked].contains(result.phase)
        else { return }
        windowAlert = nil
        do {
            try await postResult(
                .init(
                    turn: window.route.turn, attempt: window.generation,
                    needsReview: result.phase != .finished))
        } catch {
            if responseWindow == window { issue = "Couldn’t deliver the alert. Check Channels for updates." }
        }
    }

    func cancelWindow() {
        windowAlert = nil
        let end = endWindow
        endWindow = nil
        responseWindow = nil
        end?()
    }

    func enterBackground() {
        away = true
        guard let window = responseWindow, window.current(in: state),
            window.workers.allSatisfy({ jobs[$0] != nil }), !suspended, !identityMismatch
        else {
            interrupt()
            return
        }
        if !pauseExcept(window.workers) { interrupt() }
    }

    func enterForeground() {
        guard away else { return }
        away = false
        cancelWindow()
        save()
    }

    @discardableResult func interrupt() -> Bool {
        defer { cancelWindow() }
        return pauseExcept([])
    }

    private func pauseExcept(_ allowed: Set<UUID>) -> Bool {
        direction = nil
        pendingReview = nil
        draftReview = nil
        failures.removeAll()
        resultAlerts.removeAll()
        docsPass?.cancel()
        docsPass = nil
        for task in docsChecks.values { task.cancel() }
        docsChecks.removeAll()
        returnPass?.cancel()
        returnPass = nil
        for task in repositoryJobs.values { task.cancel() }
        repositoryJobs.removeAll()
        for id in Array(jobs.keys) where !allowed.contains(id) { jobs.removeValue(forKey: id)?.cancel() }
        let background = away ? Date() : nil
        for i in state.channels.indices {
            state.channels[i].pauseRunning(except: allowed, background: background)
        }
        return save()
    }

    func stop(_ worker: Worker) {
        stopReceiving([worker])
    }

    func stop(_ scope: AssignmentStop) {
        guard let remaining = scope.remaining(in: channel) else {
            issue = "The active tasks changed. Check the request again. Nothing was stopped."
            return
        }
        guard !remaining.isEmpty else {
            issue = "No tasks are still running for this request."
            return
        }
        stopReceiving(remaining)
    }

    func interruptVoice(_ route: WorkerRoute, generation: UUID) {
        guard let worker = route.resolve(in: channel), worker.generation == generation else { return }
        stopReceiving([worker], keepVoiceContext: true)
    }

    private func stopReceiving(_ workers: [Worker], keepVoiceContext: Bool = false) {
        var next = state
        var cancelled = [UUID]()
        for worker in workers {
            let current = next.update(worker.id, generation: worker.generation) {
                $0.phase = .stopped
                $0.note = $0.stoppedNotice
                $0.voiceInterruptedContext = keepVoiceContext ? true : nil
            }
            if current { cancelled.append(worker.id) }
        }
        guard !cancelled.isEmpty else { return }
        state = next
        cancelAttemptOptions(for: Set(cancelled))
        for id in cancelled { jobs.removeValue(forKey: id)?.cancel() }
        save()
    }

    enum Erasure {
        case request(UUID)
        case clear
        case delete
    }

    /// Publish one durable snapshot before cancelling streams or removing reminders.
    /// On a storage failure the old channel, active jobs and drafts are still intact.
    func erase(_ scope: Erasure, in channelID: UUID) -> Bool {
        guard !tour, !locked, state.selected == channelID,
            let index = state.channels.firstIndex(where: { $0.id == channelID })
        else { return false }
        let original = state.channels[index]
        var next = state
        let removed: [Turn]
        switch scope {
        case .request(let id):
            guard let turn = original.turns.first(where: { $0.id == id }) else { return false }
            removed = [turn]
            next.channels[index].removeRequest(id)
        case .clear:
            removed = original.turns
            next.channels[index] = Channel(
                id: original.id, name: original.name,
                pinned: original.pinned, recentMessages: original.recentMessages, archived: original.archived,
                muteResults: original.muteResults)
        case .delete:
            guard index != 0 else { return false }
            removed = original.turns
            next.remove(channelID)
        }

        let deleted = Set(removed.map(\.id))
        var cancelled = Set(removed.flatMap(\.workers).map(\.id))
        // A draft reference must stay visibly invalid. Removing it silently
        // would allow an unrelated send without the user's chosen evidence.
        let dependents = next.channels.flatMap(\.liveTurns).flatMap(\.workers).filter { worker in
            worker.phase == .running
                && worker.references.contains {
                    $0.channel == channelID && deleted.contains($0.turn)
                }
        }
        for worker in dependents {
            next.update(worker.id, generation: worker.generation) {
                $0.phase = .stopped
                $0.note = "Source removed. " + $0.stoppedNotice
            }
            cancelled.insert(worker.id)
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        direction = nil
        pendingReview = nil
        draftReview = nil
        cancelFileSelection()
        state = next
        #if os(iOS) && (DEBUG || targetEnvironment(simulator))
            if let job = original.snapshotJob, !next.channels.contains(where: { $0.snapshotJob == job }) {
                Task { await BrowserTickets.shared.forget(job) }
            }
        #endif
        if let watch = original.docsWatch, !next.channels.contains(where: { $0.docsWatch?.id == watch.id }) {
            docsChecks.removeValue(forKey: watch.id)?.cancel()
        }
        if let check = original.repositoryCheck,
            !next.channels.contains(where: { $0.repositoryCheck?.id == check.id })
        {
            repositoryJobs.removeValue(forKey: check.id)?.cancel()
            clearPublicChange(check.id)
        }
        for id in cancelled { failures[id] = nil }
        cancelAttemptOptions(for: Set(cancelled))
        for id in cancelled { jobs.removeValue(forKey: id)?.cancel() }
        #if os(iOS)
            let retained = Set(next.channels.first { $0.id == channelID }?.brief.map(\.reminderID) ?? [])
            ReminderDelegate.clear(
                Array(deleted) + original.brief.map(\.reminderID).filter { !retained.contains($0) },
                includingResults: true)
        #endif
        return true
    }

    func weeklyStart(now: Date = .now, calendar: Calendar = .current) -> WeeklyStart? {
        guard canChangeDraft, !testingDrafts, !away, !loading, channel.onReturn == nil,
            channel.repo != nil, !channel.draft.isEmpty
        else { return nil }
        return WeeklyStart(
            channel, owner: state.owner, sample: recurringRevisit, now: now, calendar: calendar)
    }

    func startWeekly(_ proposal: WeeklyStart, now: Date = .now, calendar: Calendar = .current) throws {
        guard weeklyStart(now: now, calendar: calendar) == proposal,
            let index = state.channels.firstIndex(where: { $0.id == proposal.id })
        else { throw Problem("The source, draft or time changed. Review the schedule again.") }
        var next = state
        next.channels[index].onReturn = ReturnCheck(
            repo: proposal.repo, owner: state.owner, weekly: proposal.weekly,
            sample: ReturnCheck.Sample(proposal.sample))
        next.channels[index].draft = ""
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the schedule. Your message is still here.")
        }
        state = next
    }

    func setCheckOnReturn(_ enabled: Bool, repo: String, in id: UUID, now: Date = .now) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch,
            channel.id == id, channel.repo == repo,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return }
        var next = state
        var stop: UUID?
        if enabled {
            guard channel.onReturn == nil, channel.archived != true,
                channel.nextReview(for: repo, now: now) != nil
            else { return }
            next.channels[index].onReturn = ReturnCheck(repo: repo, owner: state.owner)
        } else {
            guard let permission = channel.onReturn else { return }
            next.channels[index].onReturn = nil
            if let check = channel.repositoryCheck, check.permission == permission.id, check.active {
                stop = check.id
                next.channels[index].repositoryCheck = nil
            }
        }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        if !enabled { clearPublicChange(channel.repositoryCheck?.id) }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    func setWorkspaceReturn(_ enabled: Bool, permission: ReturnCheck, in id: UUID) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch,
            channel.id == id, channel.onReturn == permission, channel.archived != true,
            permission.repo == channel.repo, permission.owner == state.owner,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return }
        var next = state
        next.channels[index].onReturn?.onAppReturn = enabled ? true : nil
        if !enabled {
            next.channels[index].onReturn?.background = nil
            next.channels[index].onReturn?.alert = nil
        }
        var stop: UUID?
        if !enabled, let check = channel.repositoryCheck, check.active, check.permission == permission.id {
            stop = check.id
            next.channels[index].repositoryCheck = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        if !enabled { clearPublicChange(channel.repositoryCheck?.id) }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    func applyTiming(
        _ proposal: CheckTiming, now: Date = .now, calendar: Calendar = .current,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        let permission = proposal.permission
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away,
            channel.id == proposal.channel, channel.onReturn == permission, channel.archived != true,
            permission.repo == channel.repo, permission.owner == state.owner,
            proposal.draft == nil || channel.timingProposal(now: now, calendar: calendar) == proposal,
            let index = state.channels.firstIndex(where: { $0.id == proposal.channel })
        else { throw Problem("The check changed. Review its timing again.") }
        var next = state
        switch proposal.action {
        case .frequency(let weekly):
            guard channel.repositoryCheck?.active != true else {
                throw Problem("Finish the current check before changing its schedule.")
            }
            if let weekly {
                guard let zone = TimeZone(identifier: weekly.zone),
                    WeeklyCheck(
                        weekday: weekly.weekday, hour: weekly.hour, minute: weekly.minute,
                        zone: zone, after: now) == weekly
                else {
                    throw Problem("That time has passed. Review the next check.")
                }
            }
            next.channels[index].onReturn?.weekly = weekly
        case .once(let previous):
            guard canChangeDraft, let command = proposal.draft else { throw Problem.invalid }
            let source = try previous.history(permission.repo, now: now)
            try startRepositoryCheck(
                source, in: proposal.channel, automatic: nil,
                command: command, read: read)
            return
        case .pause(let date):
            guard date > now else { throw Problem("Choose a future date.") }
            next.channels[index].onReturn?.pausedUntil = date
        case .resume:
            guard let until = permission.pausedUntil, until > now else {
                throw Problem("The pause has ended.")
            }
            next.channels[index].onReturn?.pausedUntil = nil
        case .stop: next.channels[index].onReturn = nil
        }
        var stop: UUID?
        if proposal.action != .resume, let check = channel.repositoryCheck,
            check.active, check.permission == permission.id
        {
            stop = check.id
            next.channels[index].repositoryCheck = nil
        }
        if proposal.draft != nil { next.channels[index].draft = "" }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this change. Check your storage and try again.")
        }
        if proposal.action == .stop { clearPublicChange(channel.repositoryCheck?.id) }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    func setBackgroundCheck(_ enabled: Bool, permission: ReturnCheck, in id: UUID) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch,
            channel.id == id, channel.onReturn == permission, permission.onAppReturn == true,
            permission.owner == state.owner, permission.repo == channel.repo, channel.archived != true,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return }
        var next = state
        next.channels[index].onReturn?.background = enabled ? true : nil
        var stop: UUID?
        if !enabled, permission.lastInBackground == true, let check = channel.repositoryCheck,
            check.active, check.permission == permission.id
        {
            stop = check.id
            next.channels[index].repositoryCheck = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    // A system wake grants time, never permission. Recheck the active workspace
    // and choose at most one due source, giving the oldest attempt priority.
    private func refreshCandidate(at now: Date) -> Channel? {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch else { return nil }
        return state.channels.filter { origin in
            guard let permission = origin.onReturn, permission.background == true,
                permission.onAppReturn == true, permission.owner == state.owner,
                permission.repo == origin.repo, origin.archived != true, origin.repositoryCheck == nil,
                origin.target == nil, !origin.includeSource, origin.parallelReview != true,
                // A bound channel is never read anonymously. Skip it so the others keep their turn.
                !usesPrivateGitHub(origin.id)
            else { return false }
            return origin.nextReview(for: permission.repo, now: now) != nil
        }.min { ($0.onReturn?.next ?? .distantPast) < ($1.onReturn?.next ?? .distantPast) }
    }

    func nextPublicRefresh(at now: Date = .now) -> Date? {
        guard let candidate = refreshCandidate(at: now) else { return nil }
        return max(now.addingTimeInterval(900), candidate.onReturn?.next ?? now, publicHistoryRetryAt ?? now)
    }

    func cancelPublicRefresh() {
        for channel in state.channels {
            guard let check = channel.repositoryCheck, check.active, let permission = channel.onReturn,
                check.permission == permission.id, permission.lastInBackground == true
            else { continue }
            repositoryJobs[check.id]?.cancel()
        }
    }

    func refreshPublicHistory(
        now: Date = .now, available: @MainActor () -> Bool,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) async {
        guard !testServerMode, !Task.isCancelled, available(),
            publicHistoryRetryAt.map({ $0 <= now }) ?? true, let candidate = refreshCandidate(at: now),
            let permission = candidate.onReturn, permission.next.map({ $0 <= now }) ?? true
        else { return }
        let owner: UUID?
        do { owner = try await account.owner() } catch { return }
        guard !Task.isCancelled, available(), owner == state.owner, responseWindow == nil,
            repositoryJobs.isEmpty,
            let origin = refreshCandidate(at: now), origin.id == candidate.id, origin.onReturn == permission,
            let task = beginReturnCheck(origin, now: now, background: true, read: read)
        else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    @Published private(set) var docsChecks = [UUID: Task<Void, Never>]()

    private var docsPass: Task<Void, Never>?

    enum DocsAction {
        case start(Passage, onAppReturn: Bool = false)
        case accept, attach, stop
    }

    func changeDocsWatch(
        _ action: DocsAction, channel id: UUID, owner: UUID?,
        expected: DocsWatch?, now: Date = .now
    ) throws {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away,
            state.owner == owner, state.selected == id, channel.docsWatch == expected,
            let index = state.channels.firstIndex(where: { $0.id == id && $0.archived != true })
        else { throw Problem("Reopen this check in its original channel.") }
        var next = state
        switch action {
        case .start(let file, let onAppReturn):
            guard expected == nil, var watch = DocsWatch(file, channel: id, owner: owner, now: now)
            else { throw Problem("Choose one public excerpt to check.") }
            watch.onAppReturn = onAppReturn ? true : nil
            next.channels[index].docsWatch = watch
        case .stop:
            guard expected != nil else { throw Problem.invalid }
            next.channels[index].docsWatch = nil
        case .accept, .attach:
            guard let expected, expected.owner == owner, expected.channel == id,
                let incoming = expected.pending
            else { throw Problem.invalid }
            if case .attach = action {
                guard canChangeDraft, channel.acceptsShare else {
                    throw Problem("Finish the current reply or attachment first.")
                }
                next.channels[index].passage = incoming
            } else {
                next.channels[index].docsWatch?.baseline = incoming
                next.channels[index].docsWatch?.outcome = .saved
            }
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the check. Nothing changed.")
        }
        state = next
        if case .stop = action, let expected { docsChecks.removeValue(forKey: expected.id)?.cancel() }
    }

    @discardableResult func checkDocsOnReturn(
        now: Date = .now, includingOtherChannels: Bool = false,
        fetch: @escaping (Passage) async throws -> Documentation.Review = {
            try await Documentation().refresh($0)
        }
    ) -> Task<Void, Never>? {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away else { return nil }
        let first = beginDocsCheck(channel, now: now, fetch: fetch)
        guard includingOtherChannels, docsPass == nil else { return first }
        // Queue only grant IDs. Resolve the current permission again before each read.
        let queue = state.channels.compactMap { entry -> (UUID, UUID)? in
            guard entry.id != state.selected, entry.archived != true, let watch = entry.docsWatch,
                watch.onAppReturn == true, watch.owner == state.owner, watch.pending == nil,
                watch.next <= now
            else { return nil }
            return (entry.id, watch.id)
        }
        guard !queue.isEmpty else { return first }
        let selected = channel.docsWatch?.id
        let pass = Task {
            defer { if !Task.isCancelled { docsPass = nil } }
            if let first {
                await first.value
                if state.channels.contains(where: {
                    $0.docsWatch?.id == selected && $0.docsWatch?.outcome == .failed
                }) {
                    return
                }
            }
            for (id, grant) in queue {
                guard !Task.isCancelled, !away else { return }
                guard let current = state.channels.first(where: { $0.id == id }),
                    current.docsWatch?.id == grant, current.docsWatch?.onAppReturn == true,
                    let read = beginDocsCheck(current, now: now, fetch: fetch)
                else { continue }
                await read.value
                if state.channels.contains(where: {
                    $0.docsWatch?.id == grant && $0.docsWatch?.outcome == .failed
                }) {
                    return
                }
            }
        }
        docsPass = pass
        return pass
    }

    private func beginDocsCheck(
        _ channel: Channel, now: Date, fetch: @escaping (Passage) async throws -> Documentation.Review
    ) -> Task<Void, Never>? {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away,
            var watch = channel.docsWatch, watch.channel == channel.id, channel.archived != true,
            watch.owner == state.owner, watch.baseline.documentation?.link != nil,
            watch.pending == nil, watch.next <= now, docsChecks[watch.id] == nil,
            let index = state.channels.firstIndex(where: { $0.id == watch.channel })
        else { return nil }
        // Reserve the attempt before contacting Docs. A killed process must
        // never report a match or silently retry when the app reopens.
        watch.attempted = now
        watch.outcome = .failed
        var next = state
        next.channels[index].docsWatch = watch
        guard checkpointState(next) else {
            scheduleSave()
            return nil
        }
        state = next
        let attempt = watch
        let task = Task { [weak self] in
            defer { if !Task.isCancelled { self?.docsChecks[attempt.id] = nil } }
            guard !Task.isCancelled,
                let review = try? await fetch(attempt.baseline),
                let result = try? attempt.compare(review), !Task.isCancelled,
                let self, !self.away, !self.locked, !self.identityMismatch,
                self.state.owner == attempt.owner,
                let position = self.state.channels.firstIndex(where: {
                    $0.id == attempt.channel && $0.archived != true && $0.docsWatch == attempt
                })
            else { return }
            var committed = self.state
            committed.channels[position].docsWatch?.outcome = result
            guard self.checkpointState(committed) else {
                self.scheduleSave()
                return
            }
            self.state = committed
        }
        docsChecks[attempt.id] = task
        return task
    }

    /// Ordinary navigation can only check the channel just opened. On a
    /// foreground return, serialize additional approved GitHub reads.
    func checkOnReturn(
        now: Date = .now, includingOtherChannels: Bool = false,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away else { return }
        checkDocsOnReturn(now: now, includingOtherChannels: includingOtherChannels)
        let others =
            includingOtherChannels && returnPass == nil
            ? state.channels.filter { $0.id != state.selected && $0.onReturn?.onAppReturn == true }
                .compactMap { entry in entry.onReturn.map { (entry.id, $0.id) } }
            : []
        var halt = false
        let checked: PublicHistory.Read = { request in
            do {
                let (data, response) = try await read(request)
                if let http = response as? HTTPURLResponse, PublicHistory.RateLimit(http) != nil {
                    halt = true
                }
                return (data, response)
            } catch {
                if !Task.isCancelled { halt = true }
                throw error
            }
        }
        let first = beginReturnCheck(channel, now: now, read: checked)
        guard !others.isEmpty else { return }
        returnPass = Task {
            defer { if !Task.isCancelled { returnPass = nil } }
            await first?.value
            for (id, permission) in others {
                guard !Task.isCancelled, !halt, !away else { return }
                guard let origin = state.channels.first(where: { $0.id == id }),
                    origin.onReturn?.id == permission, origin.onReturn?.onAppReturn == true
                else { continue }
                await beginReturnCheck(origin, now: now, read: checked)?.value
            }
        }
    }

    private func beginReturnCheck(
        _ origin: Channel, now: Date, background: Bool = false, read: @escaping PublicHistory.Read
    )
        -> Task<Void, Never>?
    {
        guard publicHistoryRetryAt.map({ $0 <= now }) ?? true,
            let permission = origin.onReturn, permission.owner == state.owner,
            permission.repo == origin.repo, permission.next.map({ $0 <= now }) ?? true,
            let previous = origin.nextReview(for: permission.repo, now: now, watching: permission.alert),
            let source = try? previous.history(permission.repo, now: now),
            source.window.end > previous.through
        else { return nil }
        do {
            try startRepositoryCheck(
                source, in: origin.id, automatic: (permission, previous, now, background), read: read)
            guard let check = state.channels.first(where: { $0.id == origin.id })?.repositoryCheck
            else { return nil }
            return repositoryJobs[check.id]
        } catch { return nil }
    }

    var questionAdditions: [QuestionAddition] {
        guard canChangeDraft, channel.archived != true, channel.suggestsRevision,
            let draft = channel.draftToSave(owner: state.owner), draft.followUps == nil
        else { return [] }
        var choices = [QuestionAddition]()
        if let check = channel.repositoryCheck, check.permission == nil,
            check.active || check.stage == .ready,
            let id = check.questionID, let saved = channel.savedDrafts?.first(where: { $0.id == id }),
            saved.followUps == nil
        {
            choices.append(.init(id: .history(check.id, check.repo), original: saved, draft: draft))
        }
        if let job = channel.snapshotJob, job.channel == channel.id, job.owner == state.owner,
            channel.snapshotStopPending == nil, let saved = channel.snapshotQuestion,
            saved.followUps == nil
        {
            choices.append(.init(id: .page(job.id, job.address), original: saved, draft: draft))
        }
        return choices
    }

    func addToQuestion(_ addition: QuestionAddition) throws {
        guard questionAdditions.contains(addition),
            let index = state.channels.firstIndex(where: { $0.id == addition.draft.channel }),
            let position = channel.savedDrafts?.firstIndex(of: addition.original)
        else { throw Problem("The check or draft changed. Review the question again.") }
        var next = state
        next.channels[index].savedDrafts?[position] = SavedDraft(
            id: addition.original.id, text: addition.combined)
        next.channels[index].draft = ""
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the question. Both drafts are unchanged.")
        }
        state = next
    }

    var publicQuestion: PublicQuestion? {
        guard canChangeDraft, !testingDrafts else { return nil }
        return PublicQuestion(channel, owner: state.owner)
    }

    func canInvestigate(
        _ proposal: PublicQuestion, source: any GitHubEvidenceSource = PublicGitHubSource()
    ) -> Bool {
        canChangeDraft && canRequest && !testingDrafts && !testServerMode && proposal.prior == nil
            && (source.scopeID != PublicGitHubSource.scope || !usesPrivateGitHub(proposal.question.channel))
    }

    @discardableResult
    func investigate(
        _ proposal: PublicQuestion, source: any GitHubEvidenceSource = PublicGitHubSource(),
        synthesis: ReadOnlyInvestigation.Synthesis? = nil
    ) throws -> Task<Void, Never> {
        guard canInvestigate(proposal, source: source), draftToSave(in: channel.id) == proposal.question,
            channel.repo == proposal.source.repo, channel.name == proposal.channelName,
            let index = state.channels.firstIndex(where: { $0.id == proposal.question.channel })
        else { throw Problem("The question or ChatGPT access changed. Review it again.") }
        let send = try investigationSynthesis(synthesis)
        let metadata = InvestigationMetadata(
            repo: proposal.source.repo, dateWindow: proposal.source.window, accountScope: source.accountScope,
            scopeID: source.scopeID, includePulls: true)
        var worker = Worker(
            title: "Checking " + channel.name, instructions: [proposal.question.text], repo: metadata.repo,
            requestWithheld: true, note: "Checking commits on this iPhone",
            coverage: metadata.scope, sourceWindow: metadata.dateWindow, investigation: metadata)
        worker.updated = .now
        let turn = Turn(prompt: proposal.question.text, workers: [worker])
        var next = state
        next.channels[index].draft = ""
        next.channels[index].turns.append(turn)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this investigation. Nothing was sent.")
        }
        state = next
        let route = WorkerRoute(channel: proposal.question.channel, turn: turn.id, worker: worker.id)
        return runInvestigation(worker, at: route, source: source, synthesis: send)
    }

    func investigationRecovery(_ worker: Worker) -> InvestigationRecovery? {
        guard canChangeDraft, !away, !testServerMode, channel.archived != true,
            let info = worker.investigation, channel.repo == info.repo,
            [.partial, .blocked, .paused, .stopped].contains(worker.phase)
        else { return nil }
        let blocksAnonymous = info.scopeID == PublicGitHubSource.scope && usesPrivateGitHub(channel.id)
        guard let part = info.failedPart(allowModel: canRequest), part == .modelSynthesis || !blocksAnonymous
        else { return nil }
        return part
    }

    @discardableResult
    func retryInvestigation(
        _ original: Worker, at route: WorkerRoute,
        source: any GitHubEvidenceSource = PublicGitHubSource(),
        synthesis: ReadOnlyInvestigation.Synthesis? = nil
    ) throws -> Task<Void, Never> {
        guard let part = investigationRecovery(original), route.resolve(in: channel) == original,
            let info = original.investigation, source.scopeID == info.scopeID,
            source.accountScope == info.accountScope,
            let index = state.channels.firstIndex(where: { $0.id == route.channel }),
            let turn = channel.turns.firstIndex(where: { $0.id == route.turn }),
            let position = channel.turns[turn].workers.firstIndex(of: original)
        else { throw Problem("The investigation or GitHub access changed. Review the original task.") }
        let send = try investigationSynthesis(synthesis)
        var worker = original
        worker.generation = UUID()
        worker.phase = .running
        worker.note = "Recovering this investigation"
        worker.requestWithheld = true
        worker.responseStarted = nil
        worker.updated = .now
        if part != .modelSynthesis && !worker.answer.isEmpty && info.answerEvidence == nil {
            worker.investigation?.answerEvidence = worker.evidence
            worker.investigation?.answerCoverage = worker.coverage
        }
        var next = state
        next.channels[index].turns[turn].workers[position] = worker
        next.channels[index].updates?.removeAll { $0 == worker.id }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the retry. Nothing was sent.")
        }
        state = next
        return runInvestigation(worker, at: route, source: source, synthesis: send, retry: part)
    }

    private func investigationSynthesis(_ provided: ReadOnlyInvestigation.Synthesis?) throws
        -> ReadOnlyInvestigation.Synthesis
    {
        if let provided { return provided }
        #if os(iOS)
            return ReadOnlyInvestigation.live
        #else
            throw Problem.invalid
        #endif
    }

    private func steerInvestigation(_ worker: Worker, at route: WorkerRoute) {
        let text = channel.reply(to: worker.id)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let index = state.channels.firstIndex(where: { $0.id == route.channel })
        else { return }
        var next = state
        guard
            next.update(
                worker.id, generation: worker.generation,
                {
                    if !$0.answer.isEmpty {
                        let stamp = RevisionStamp(
                            offset: $0.previous.count, generation: UUID(), updated: $0.updated,
                            phase: .stopped, requestModel: $0.requestModel, requestEffort: $0.requestEffort,
                            effortUnsupported: $0.effortUnsupported, autoModelFallback: $0.autoModelFallback,
                            responseStarted: $0.responseStarted,
                            citationEvidence: $0.investigationCitationEvidence,
                            citationCoverage: $0.investigationCitationCoverage)
                        $0.revisions = ($0.revisions ?? []) + [stamp]
                        $0.answerPositions =
                            ($0.answerPositions ?? $0.legacyPositions)
                            + [$0.instructions.count - 1]
                        $0.previous.append($0.answer)
                        $0.answer = ""
                        $0.investigation?.answerEvidence = nil
                        $0.investigation?.answerCoverage = nil
                    }
                    $0.instructions.append(text)
                    $0.note =
                        $0.requestWithheld == true
                        ? "Correction saved for the answer"
                        : "Correction saved. ChatGPT will answer again using it."
                    $0.responseStarted = nil
                    $0.requestWithheld = true
                })
        else { return }
        next.channels[index].setReply("", for: worker.id)
        if next.channels[index].target == worker.id { next.channels[index].address(nil) }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
    }

    private func runInvestigation(
        _ worker: Worker, at route: WorkerRoute, source: any GitHubEvidenceSource,
        synthesis: @escaping ReadOnlyInvestigation.Synthesis, retry: InvestigationRecovery? = nil
    ) -> Task<Void, Never> {
        let scopedSource: any GitHubEvidenceSource
        if let source = source as? PublicGitHubSource {
            scopedSource = PublicGitHubSource { [weak self] request in
                guard await self?.usesPrivateGitHub(route.channel) == false else {
                    throw Problem("This channel no longer allows anonymous GitHub reads.")
                }
                return try await source.read(request)
            }
        } else {
            scopedSource = source
        }
        let choice = AutoModelPolicy.choose(
            from: models, selected: channel.selectedModel, characters: 0, isComplex: true)
        let owner = state.owner
        let identity = accountStatus.identity
        failures[worker.id] = nil
        investigationGenerations.insert(worker.generation)
        let task = Task {
            @MainActor func current() throws -> Worker {
                try Task.checkCancellation()
                guard !away, !locked, !identityMismatch, state.owner == owner,
                    accountStatus.identity == identity,
                    let origin = state.channels.first(where: { $0.id == route.channel }),
                    let turn = origin.liveTurns.first(where: { $0.id == route.turn }),
                    let live = turn.workers.first(where: { $0.id == route.worker }),
                    live.generation == worker.generation,
                    live.phase == .running
                else { throw CancellationError() }
                return live
            }

            @MainActor func record(_ edit: (inout Worker) -> Void) throws {
                _ = try current()
                var next = state
                guard
                    next.update(
                        worker.id, generation: worker.generation, reading: reading,
                        reviewingUpdates: reviewingUpdates, edit)
                else { throw CancellationError() }
                guard checkpointState(next) else {
                    scheduleSave()
                    throw Problem("Couldn’t save investigation progress on this iPhone.")
                }
                state = next
            }

            @MainActor func saveEvidence(_ info: InvestigationMetadata, _ rows: [Evidence]) throws {
                try record {
                    $0.investigation = info
                    $0.evidence = rows
                    $0.coverage = info.coverage(for: rows)
                    if info.pullTargets?.isEmpty == false {
                        $0.note = "Checking linked pull requests"
                    } else if info.commitRecovery == .commitPage2 {
                        $0.note = "First commit page saved"
                    } else {
                        $0.note = "Commit evidence saved"
                    }
                }
            }

            var modelPhase = false
            defer { investigationGenerations.remove(worker.generation) }
            let saved: Bool
            do {
                guard let metadata = try current().investigation else { throw Problem.invalid }
                let investigation = ReadOnlyInvestigation(source: scopedSource)
                let (gathered, rows) =
                    if let retry {
                        try await investigation.retryFailedPart(
                            retry, metadata: metadata, evidence: worker.evidence, save: saveEvidence)
                    } else {
                        try await investigation.gather(
                            metadata, evidence: worker.evidence, save: saveEvidence)
                    }
                var info = gathered
                let sourceRetry = retry != nil && retry != .modelSynthesis
                let wasSteered = try current().instructions != worker.instructions
                if sourceRetry && (rows != worker.evidence || info != metadata || wasSteered) {
                    info.modelPending = true
                    info.modelAttempted = false
                } else if !sourceRetry && info.modelPending && !info.modelRetryDenied {
                    modelPhase = true
                    guard let choice else {
                        throw Problem("No eligible model is selected for this channel.", recovery: .catalog)
                    }
                    info.modelAttempted = true
                    try saveEvidence(info, rows)
                    let grant = CheckedGrant(account: account) {
                        _ = try current()
                        if let reason = self.state.requestPause { throw reason.problem }
                        guard self.label != nil else { throw Problem.login }
                    }
                    while true {
                        let live = try current()
                        var hasDelivered = false
                        try record { $0.note = "Waiting for ChatGPT" }
                        let inference = Inference(
                            account: grant, allowTools: false, effort: choice.effort,
                            beforeOpen: { effortUnsupported in
                                try grant.check()
                                guard try current().instructions == live.instructions else {
                                    throw InvestigationCorrection()
                                }
                                try record {
                                    $0.requestWithheld = nil
                                    $0.requestModel = choice.model.displayName
                                    $0.requestEffort = effortUnsupported ? nil : choice.effort
                                    $0.effortUnsupported = effortUnsupported ? true : nil
                                    $0.autoModelFallback = choice.fellBackToDefault ? true : nil
                                }
                            })
                        do {
                            try await synthesis(
                                inference, choice.model.slug,
                                ReadOnlyInvestigation.input(for: live, metadata: info),
                                {
                                    guard (try? current().instructions) == live.instructions else { return }
                                    try? record { $0.recordResponseStart(.now) }
                                },
                                { text in
                                    guard (try? current().instructions) == live.instructions else { return }
                                    if self.state.update(
                                        worker.id, generation: worker.generation, reading: self.reading,
                                        reviewingUpdates: self.reviewingUpdates,
                                        {
                                            $0.note = "Writing"
                                            if !hasDelivered {
                                                $0.answer = ""
                                                $0.investigation?.answerEvidence = nil
                                                $0.investigation?.answerCoverage = nil
                                            }
                                            $0.answer += text
                                        })
                                    {
                                        hasDelivered = true
                                        self.scheduleSave()
                                    }
                                })
                        } catch {
                            if case .pause = (error as? Problem)?.recovery { throw error }
                            if try current().instructions != live.instructions, state.requestPause == nil {
                                continue
                            }
                            throw error
                        }
                        if try current().instructions != live.instructions { continue }
                        if !hasDelivered { try record { $0.answer = "" } }
                        break
                    }
                    info.modelPending = false
                    info.answerEvidence = nil
                    info.answerCoverage = nil
                }
                let finalInfo = info
                try record {
                    $0.investigation = finalInfo
                    $0.coverage = finalInfo.coverage(for: rows)
                    let report = ReadOnlyInvestigation.report(for: $0, metadata: finalInfo)
                    $0.limitedCoverage = report.isPartial
                    $0.phase = report.isPartial ? .partial : .finished
                    $0.note =
                        finalInfo.modelPending
                        ? "Review saved evidence before asking ChatGPT for an updated answer"
                        : (rows.isEmpty
                            ? "No commits returned in the reviewed window" : "Read-only GitHub review")
                }
                saved = true
            } catch {
                guard (try? current()) != nil else { return }
                let problem = (error as? Problem) ?? (error as? URLError).map(Problem.transport)
                if modelPhase, let problem {
                    handle(problem)
                    if let diagnostic = problem.diagnostic {
                        failures[worker.id] = (worker.generation, diagnostic)
                    }
                }
                // Account handling may clear the label. The route and generation
                // still protect this local record from a stale completion.
                guard
                    state.update(
                        worker.id, generation: worker.generation, reading: reading,
                        reviewingUpdates: reviewingUpdates,
                        {
                            if modelPhase {
                                $0.investigation?.modelRetryDenied = problem?.retryDenied == true
                            }
                            if let info = $0.investigation { $0.coverage = info.coverage(for: $0.evidence) }
                            $0.limitedCoverage = true
                            $0.phase = $0.evidence.isEmpty && $0.answer.isEmpty ? .blocked : .partial
                            $0.note =
                                modelPhase
                                ? (problem?.message ?? "ChatGPT didn’t finish the answer.")
                                : "GitHub couldn’t complete the commit check."
                        })
                else { return }
                saved = save()
            }
            jobs[worker.id] = nil
            await checkAlert(after: worker, saved: saved)
        }
        jobs[worker.id] = task
        return task
    }

    func checkChanges(
        _ proposal: PublicQuestion,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard canChangeDraft, channel.repo == proposal.source.repo, channel.name == proposal.channelName,
            draftToSave(in: channel.id) == proposal.question
        else { throw Problem("The channel or question changed. Review the source again.") }
        if let prior = proposal.prior,
            channel.nextReview(for: proposal.source.repo, now: .now) != prior
        {
            throw Problem("The reviewed dates changed. Check the new window before continuing.")
        }
        try startRepositoryCheck(
            proposal.source, in: proposal.question.channel, automatic: nil,
            question: proposal.question, comparePrior: proposal.prior != nil, read: read)
    }

    /// The only authority granted here is a public, bounded read. Never attach to a
    /// moving draft, follow provider-supplied links or send evidence on completion.
    func checkRepository(
        _ source: PublicHistory, in destination: UUID, saving question: DraftToSave? = nil,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        try startRepositoryCheck(source, in: destination, automatic: nil, question: question, read: read)
    }

    /// A manual recovery repeats the original commit read only. It cannot
    /// expand the time window or authorize linked pull request lookups.
    func repeatCommitRead(
        _ check: RepositoryCheck, in destination: UUID,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard check.canRepeatWindow else { throw Problem("Review the existing results first.") }
        let source = try PublicHistory(check.repo, since: check.window.start, until: check.window.end)
        try startRepositoryCheck(source, in: destination, automatic: nil, replacing: check, read: read)
    }

    func resumeCommitPage(
        _ review: SourceDestination,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard !sourceTour, review == SourceDestination(channel, owner: state.owner),
            let check = review.check, check.canResumeCommits
        else { throw Problem("The saved commits changed. Review the check again.") }
        let source = try PublicHistory(check.repo, since: check.window.start, until: check.window.end)
        try startRepositoryCheck(
            source, in: review.channel, automatic: nil, replacing: check, resumePage: true, read: read)
    }

    func resumePullChecks(
        _ review: SourceDestination,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard !sourceTour, review == SourceDestination(channel, owner: state.owner),
            let check = review.check, !check.unfinishedPulls.isEmpty
        else { throw Problem("This check changed. Review the remaining commits again.") }
        let source = try PublicHistory(check.repo, since: check.window.start, until: check.window.end)
        try startRepositoryCheck(
            source, in: review.channel, automatic: nil, replacing: check, resumeLinks: true, read: read)
    }

    func reviewAndContinue(
        _ selection: SourceSelection, to reviewed: SourceDestination,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard !sourceTour, reviewed == SourceDestination(channel, owner: state.owner),
            let check = reviewed.check, let (record, remaining) = reviewed.splitReview(selection, now: .now)
        else { throw Problem("Review the complete earlier period in its original channel.") }
        try startRepositoryCheck(
            remaining, in: reviewed.channel, automatic: nil,
            replacing: check, reviewedPrefix: record, read: read)
    }

    private func startRepositoryCheck(
        _ source: PublicHistory, in destination: UUID,
        automatic: (
            permission: ReturnCheck, prior: Channel.ReviewContinuation, date: Date, background: Bool
        )?,
        replacing: RepositoryCheck? = nil,
        resumeLinks: Bool = false, resumePage: Bool = false,
        reviewedPrefix: CommitCheck? = nil,
        command: String? = nil,
        question: DraftToSave? = nil, comparePrior: Bool = false,
        read: @escaping PublicHistory.Read
    ) throws {
        let background = automatic?.background == true
        // These reads are anonymous. A channel bound to a GitHub account never falls back to them.
        if let refusal = anonymousCheckRefusal(in: destination) { throw Problem(refusal) }
        guard !locked, !tour, !testingDrafts, !identityMismatch, !away || background,
            !background || automatic?.permission.background == true,
            let index = state.channels.firstIndex(where: { $0.id == destination }),
            channel.id == destination || automatic?.permission.onAppReturn == true,
            state.channels[index].archived != true, state.channels[index].repositoryCheck == replacing,
            state.channels[index].target == nil, !state.channels[index].includeSource,
            state.channels[index].parallelReview != true
        else { throw Problem("Review this check in its original channel.") }
        var check = RepositoryCheck(id: UUID(), repo: source.repo, window: source.window, range: source.range)
        var next = state
        check.questionID = replacing?.questionID
        check.remainingDates = replacing?.remainingDates
        if resumePage || resumeLinks { check.review = replacing?.review }
        if resumePage {
            guard let replacing, replacing.canResumeCommits, replacing.repo == source.repo,
                replacing.window == source.window, !resumeLinks, automatic == nil, command == nil,
                reviewedPrefix == nil, question == nil
            else { throw Problem.invalid }
            check.rows = replacing.rows
            check.incomplete = true
            check.missingSecondPage = true
        }
        if resumeLinks {
            guard let replacing, let rows = replacing.rows, !replacing.unfinishedPulls.isEmpty,
                replacing.repo == source.repo, replacing.window == source.window,
                automatic == nil, command == nil, reviewedPrefix == nil, question == nil
            else { throw Problem.invalid }
            check.rows = rows
            check.stage = .linking
        }
        if let reviewedPrefix {
            check.remainingDates = true
            next.channels[index].commitChecks = [reviewedPrefix] + (next.channels[index].commitChecks ?? [])
            if next.channels[index].repo == nil { next.channels[index].repo = source.repo }
        }
        if let command {
            guard next.channels[index].draft == command else { throw Problem.invalid }
            next.channels[index].draft = ""
        }
        if let question {
            guard automatic == nil, replacing == nil, canChangeDraft,
                next.channels[index].makeRoom(saving: question, owner: state.owner),
                let saved = next.channels[index].savedDrafts?.first
            else { throw Problem("The question changed. Review it before starting the check.") }
            check.questionID = saved.id
        }
        if let automatic {
            check.permission = automatic.permission.id
            check.alertID = automatic.permission.alert?.id
            next.channels[index].onReturn?.attempted = automatic.date
            next.channels[index].onReturn?.pausedUntil = nil
            next.channels[index].onReturn?.lastInBackground = background ? true : nil
        }
        next.channels[index].repositoryCheck = check
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the check. Nothing was started.")
        }
        state = next
        clearPublicChange(replacing?.id)
        let owner = state.owner
        let id = check.id
        repositoryJobs[id] = Task {
            defer { repositoryJobs[id] = nil }
            let checked = publicGitHubTransport(using: read)
            @MainActor func update() -> Bool {
                guard !Task.isCancelled, !locked, !away || background, !identityMismatch,
                    owner == state.owner,
                    let i = state.channels.firstIndex(where: { $0.id == destination }),
                    state.channels[i].repositoryCheck?.id == id, state.channels[i].archived != true
                else { return false }
                if let automatic {
                    let channel = state.channels[i]
                    guard channel.onReturn?.id == automatic.permission.id, channel.repo == source.repo
                    else { return false }
                    let result = check.rows.map {
                        PublicHistory.Result(rows: $0, incomplete: check.incomplete)
                    }
                    if let outcome = channel.commitCheckResult(
                        source, from: automatic.prior, response: result, now: automatic.date,
                        watching: automatic.permission.alert)
                    {
                        let entry = CommitCheck(
                            id: id, repo: source.repo, window: source.window,
                            result: outcome, date: automatic.date,
                            commits: outcome == .filtered ? check.rows : nil,
                            filterID: outcome == .filtered ? check.alertID : nil)
                        var saved = state
                        saved.channels[i].commitChecks = [entry] + (channel.commitChecks ?? [])
                        if outcome == .unchanged || outcome == .filtered {
                            saved.channels[i].repositoryCheck = nil
                            guard checkpointState(saved) else { return false }
                            state = saved
                            return true
                        }
                        state.channels[i].commitChecks = saved.channels[i].commitChecks
                    }
                }
                state.channels[i].repositoryCheck = check
                if !check.active && (state.selected != destination || (background && away)) {
                    state.channels[i].unread = true
                }
                if !save() {
                    if check.active { state.channels[i].repositoryCheck?.stage = .paused }
                    scheduleSave()
                    return false
                }
                return true
            }
            defer {
                if let i = state.channels.firstIndex(where: { $0.id == destination }),
                    state.channels[i].repositoryCheck?.id == id,
                    state.channels[i].repositoryCheck?.active == true
                {
                    state.channels[i].repositoryCheck?.stage = .paused
                    save()
                }
            }
            do {
                guard !Task.isCancelled, !identityMismatch, !away || background, state.owner == owner,
                    state.channels.contains(where: {
                        $0.id == destination && $0.repositoryCheck?.id == id && $0.archived != true
                    })
                else { return }
                let checkLinks = resumeLinks || (automatic == nil && replacing == nil && command == nil)
                var limit: PublicHistory.RateLimit?
                if !resumeLinks {
                    let result = try await source.readPages(after: check.rows ?? [], using: checked) { rows in
                        guard automatic == nil else { return true }
                        check.rows = rows
                        check.incomplete = true
                        check.missingSecondPage = true
                        return update()
                    }
                    check.rows = result.rows
                    check.incomplete = result.incomplete
                    check.missingSecondPage = automatic == nil && result.missingSecondPage ? true : nil
                    limit = result.rateLimit
                    if result.incomplete { check.message = limit?.message }
                    if (!checkLinks && !resumePage) || comparePrior {
                        guard let origin = state.channels.first(where: { $0.id == destination }) else {
                            return
                        }
                        check.rows = origin.comparingCommits(
                            result.rows, for: source.repo, now: automatic?.date ?? .now)
                    }
                }
                // A partial commit read can be caused by rate limiting. Stop there.
                if checkLinks, !check.incomplete, let rows = check.rows {
                    let batch = PullLookup(repo: source.repo, selected: Array(rows.prefix(5)))
                    let pending = resumeLinks ? Set(replacing?.unfinishedPulls.map(\.id) ?? []) : nil
                    for commit in batch.commits {
                        guard pending?.contains(commit.id) ?? true else { continue }
                        if let limit {
                            check.message = limit.message
                            break
                        }
                        guard let index = rows.firstIndex(of: commit) else { continue }
                        check.stage = .linking
                        guard update() else { return }
                        do {
                            let result = try await source.linkedPulls(
                                for: commit, cache: .shared, using: checked)
                            check.rows?[index].pulls = result.review
                            limit = result.rateLimit
                        } catch {
                            try Task.checkCancellation()
                            check.rows?[index].pulls = PullReview(items: [], limited: true, unavailable: true)
                            check.message = (error as? PublicHistory.RateLimit)?.message
                            break
                        }
                    }
                }
                check.stage = .ready
            } catch {
                guard !Task.isCancelled else { return }
                check.stage = .failed
                check.message = (error as? Problem)?.message ?? "Check your connection or paste the changes."
            }
            guard update(), let automatic, let rule = automatic.permission.alert,
                let origin = state.channels.first(where: { $0.id == destination }),
                let notice = origin.publicNotice(owner: state.owner), notice.check == id,
                notice.rule == rule.id,
                state.selected != destination || away || (background && Self.systemBackground)
            else { return }
            // The person may have muted the channel or opened the review while
            // notification settings were being read. Never retry a delivery.
            let allowed = await checkAlertAuthorization()
            @MainActor func pending() -> Bool {
                !Task.isCancelled && !identityMismatch && state.owner == owner
                    && state.channels.first(where: { $0.id == destination })?.publicNotice(owner: owner)
                        == notice
            }
            guard pending(), state.selected != destination || away || (background && Self.systemBackground)
            else { return }
            guard allowed else {
                issue = "Change alerts are unavailable. Check notification settings for Blot."
                return
            }
            do {
                try await postPublicChange(notice)
                if !pending() { clearPublicChange(id) }
            } catch {
                if pending() { issue = "Couldn’t deliver a change alert. The review is saved in Channels." }
            }
        }
    }

    private static var systemBackground: Bool {
        #if os(iOS)
            ReminderDelegate.inBackground
        #else
            false
        #endif
    }

    func saveCommitReview(_ rows: [Evidence], selected: Set<String>, to reviewed: SourceDestination) throws {
        guard canChangeDraft, !away, channel.archived != true, channel.selection == nil,
            reviewed == SourceDestination(channel, owner: state.owner), let check = reviewed.check,
            let index = state.channels.firstIndex(where: { $0.id == reviewed.channel })
        else { throw Problem("The draft or check changed. Open the latest review in this channel.") }
        var next = state
        next.channels[index].repositoryCheck = try check.savingReview(rows, selected: selected)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your choices. Keep the review open and try again.")
        }
        state = next
    }

    /// Attach only after explicit review. Restoring a question and saving the
    /// current draft are one transaction, even if a disk write fails.
    func attachSource(
        _ source: SourceSelection, to reviewed: SourceDestination, useQuestion: Bool,
        markAllReviewed: Bool = false
    ) throws {
        guard !locked, !identityMismatch, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil,
            channel.target == nil, channel.parallelReview != true,
            reviewed == SourceDestination(channel, owner: state.owner),
            reviewed.check?.active != true,
            let index = state.channels.firstIndex(where: { $0.id == reviewed.channel })
        else { throw Problem("The draft or check changed. Open the latest review in this channel.") }
        var next = state
        if markAllReviewed {
            guard !tour, !sourceTour, !away, channel.archived != true,
                let record = reviewed.reviewAlongside(source, at: .now)
            else { throw Problem("Review the complete list and your selection again.") }
            next.channels[index].commitChecks = [record] + (channel.commitChecks ?? [])
        }
        if useQuestion {
            guard canChangeDraft, reviewed.canRestoreQuestion, reviewed.check?.repo == source.repo
            else { throw Problem("Check the question and current attachments before continuing.") }
            let saving = channel.draftToSave(owner: state.owner)
            if let question = reviewed.question {
                guard next.channels[index].openSavedDraft(question, saving: saving, owner: state.owner)
                else { throw Problem("Check the saved question and current attachments before continuing.") }
            } else if let routine = reviewed.routine {
                guard let check = reviewed.check, source.window == check.window,
                    next.channels[index].makeRoom(saving: saving, owner: state.owner)
                else { throw Problem("Review the scheduled dates and current draft again.") }
                next.channels[index].draft = routine.text
                next.channels[index].preparedFollowUps = nil
            } else {
                throw Problem.invalid
            }
        }
        if let old = channel.repo, old != source.repo {
            guard !channel.workers.contains(where: { $0.repo != nil && $0.phase == .running }) else {
                throw Problem("Finish or stop the current repository task before switching sources.")
            }
            next.channels[index].onReturn = nil
        }
        next.channels[index].repositoryCheck = nil
        next.channels[index].repo = source.repo
        next.channels[index].selection = source
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the selection. Your drafts and check are unchanged.")
        }
        state = next
        clearPublicChange(reviewed.check?.id)
    }

    func endRepositoryCheck(_ id: UUID, discard: Bool = false) {
        guard let check = channel.repositoryCheck, check.id == id else { return }
        repositoryJobs.removeValue(forKey: id)?.cancel()
        clearPublicChange(id)
        if discard || check.rows == nil {
            channel.repositoryCheck = nil
        } else {
            channel.repositoryCheck?.stage = .paused
        }
        save()
    }

    func detachSource() {
        if let check = channel.repositoryCheck { endRepositoryCheck(check.id, discard: true) }
        direction = nil
        pendingReview = nil
        draftReview = nil
        for worker in channel.workers where worker.repo != nil && worker.phase == .running { stop(worker) }
        channel.onReturn = nil
        channel.repo = nil
        channel.selection = nil
        save()
    }

    func setContext(_ enabled: Bool, for turn: UUID? = nil) {
        var updated = state
        guard let index = updated.channels.firstIndex(where: { $0.id == state.selected }) else { return }
        if let turn {
            guard let position = updated.channels[index].turns.firstIndex(where: { $0.id == turn }) else {
                return
            }
            updated.channels[index].turns[position].omitFromContext = !enabled
        } else {
            updated.channels[index].recentMessages = enabled
        }
        guard checkpointState(updated) else {
            scheduleSave()
            return
        }
        state = updated
    }

    /// Recompute the suggestion just before committing. A new event, a
    /// changed title or a different profile invalidates the old preview.
    private func movePositions(_ moves: [DayPlan.Move], now: Date) throws -> [(Int, Int)] {
        let stale = Problem("The schedule changed. Review the new times again.")
        guard !locked, !tour, !sourceTour, !identityMismatch, !moves.isEmpty,
            Set(moves.map { $0.entry.id }).count == moves.count
        else { throw stale }
        let scope = moves.first?.channelOnly
        guard scope == nil || scope == state.selected else { throw stale }
        let available = DayPlan.available(in: state, at: now, only: scope)
        let suggestions = DayPlan.moves(among: available, owner: state.owner, at: now, only: scope)
        return try moves.map { move in
            guard suggestions.contains(move),
                let index = state.channels.firstIndex(where: { $0.id == move.entry.channel }),
                let position = state.channels[index].brief.firstIndex(of: move.entry.item)
            else { throw stale }
            return (index, position)
        }
    }

    @discardableResult func moveFollowUp(_ move: DayPlan.Move, now: Date = .now) throws -> BriefItem {
        try moveFollowUps([move], now: now)[0]
    }

    /// One checkpoint across all selected channels. A stale choice or failed
    /// write leaves every deadline and notification intact.
    @discardableResult func moveFollowUps(_ moves: [DayPlan.Move], now: Date = .now) throws -> [BriefItem] {
        let positions = try movePositions(moves, now: now)
        var next = state
        var updated = [BriefItem]()
        for (move, (index, position)) in zip(moves, positions) {
            var item = move.entry.item
            item.due = move.date
            item.inheritReminder(from: move.entry.item)
            next.channels[index].savedItems?[position] = item
            updated.append(item)
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the new schedule. Check available storage.")
        }
        state = next
        for move in moves { clearDueAlert(move.entry.item.reminderID) }
        return updated
    }

    enum MoveAlertResult { case scheduled, unconfirmed }

    /// Permission comes before the change. Only the newly saved deadline
    /// can receive an alert, including when its channel is not selected.
    func moveAndAlert(_ move: DayPlan.Move, now: () -> Date = { .now }) async throws -> MoveAlertResult {
        let session = dueAlertSession
        _ = try movePositions([move], now: now())
        guard try await authorizeDueAlert() else {
            throw Problem("Allow notifications in Settings or choose Move without alert.")
        }
        try Task.checkCancellation()
        guard session == dueAlertSession else { throw Problem("Check the active account and try again.") }
        let moved = try moveFollowUp(move, now: now())
        let schedule = ReminderSchedule(date: move.date, frequency: .once, zone: .current)
        do {
            try await installDueAlert(
                moved, in: move.entry.channel, owner: move.owner, session: session,
                schedule: schedule, add: addDueAlert, clear: clearDueAlert)
            return .scheduled
        } catch {
            // The deadline is durable. An uncertain delivery must never replay the move.
            return .unconfirmed
        }
    }

    var roleChange: RoleChange? {
        guard canChangeDraft, !testingDrafts, !loading else { return nil }
        return RoleChange(state)
    }

    func applyRole(
        _ change: RoleChange, replacing target: UUID?, text: String, shared: Bool,
        excluding exchanges: [BriefExchange] = []
    ) throws {
        let original = change.roles.first { $0.id == target }
        guard roleChange == change, change.roles.isEmpty ? target == nil : original != nil else {
            throw Problem("The channel or role changed. Review your draft again.")
        }
        let value = BriefItem(
            id: original?.id ?? UUID(), kind: .remit,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines), shared: shared)
        guard value.valid,
            reviseBrief(
                in: change.id, replacing: original, with: value, consuming: change.draft, excluding: exchanges
            )
        else {
            throw Problem("Couldn’t save the role. Check available storage and the 12-entry sharing limit.")
        }
    }

    var homeRequest: HomeRequest? {
        guard canChangeDraft, !testingDrafts, !loading else { return nil }
        return HomeRequest(state)
    }

    private func prepareHome(
        _ next: inout Workspace, for kind: HomeRequest.Kind,
        replacing request: HomeRequest?, saving: DraftToSave?
    ) throws {
        if let request {
            guard saving == nil, request.kind == kind, homeRequest == request else {
                throw Problem("The original message changed. Review it again.")
            }
            next.channels[0].draft = ""
        }
        guard next.channels[0].makeRoom(saving: saving, owner: state.owner) else {
            throw Problem("Review the existing draft in the first channel.")
        }
    }

    func prepareDay(
        _ review: DayPlan, saving: DraftToSave? = nil,
        replacing request: HomeRequest? = nil, now: Date = .now
    ) throws {
        guard canChangeDraft, !away, state.owner == review.owner,
            let index = state.channels.firstIndex(where: { $0.id == review.destination }),
            state.channels[index].name == review.name, state.channels[index].archived != true
        else { throw Problem("Check the destination and finish any existing draft first.") }
        let available = DayPlan.available(in: state, at: now, only: review.channelOnly)
        guard review.entries.allSatisfy(available.contains) else {
            throw Problem("A follow-up changed. Review the selection again.")
        }
        var next = state
        if let scope = review.channelOnly {
            guard scope == state.selected, scope == review.destination else {
                throw Problem("Return to the original channel to prepare the plan.")
            }
            if let request {
                guard request.kind == .day, request.channelOnly, homeRequest == request, saving == nil
                else { throw Problem("The original message changed. Review it again.") }
                next.channels[index].draft = ""
            }
            guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                throw Problem("Review the current draft before preparing a plan.")
            }
        } else {
            guard index == 0, request?.channelOnly != true else { throw Problem.invalid }
            try prepareHome(&next, for: .day, replacing: request, saving: saving)
        }
        next.open(review.destination)
        next.channels[index].draft = review.prompt
        next.channels[index].passage = review.file
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the day plan. Check available storage.")
        }
        reading = nil
        state = next
    }

    func prepareCatchUp(
        _ answers: [ResultSummary], in destination: UUID, saving: DraftToSave? = nil,
        replacing request: HomeRequest? = nil, from review: ReturnReview? = nil
    ) throws {
        guard canChangeDraft, !away
        else {
            throw Problem("Finish the current review before preparing a catch-up.")
        }
        var next = state
        if let review {
            guard review.channel == destination, review.owner == state.owner, state.selected == destination,
                let index = next.channels.firstIndex(where: { $0.id == destination })
            else {
                throw Problem("Reopen the original channel to catch up.")
            }
            if let request {
                guard request.channelOnly, request.kind == .catchUp, homeRequest == request, saving == nil
                else { throw Problem("Your message changed. Review it again.") }
                next.channels[index].draft = ""
            }
            guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                throw Problem("Check the existing draft in this channel.")
            }
        } else {
            guard request?.channelOnly != true, next.channels.first?.id == destination else {
                throw Problem("Check the destination again.")
            }
            try prepareHome(&next, for: .catchUp, replacing: request, saving: saving)
        }
        try next.prepareCatchUp(answers, in: destination, from: review)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the catch-up. Both drafts are unchanged.")
        }
        reading = nil
        state = next
    }

    func answerPair(_ id: UUID) -> AnswerPair? {
        guard canChangeDraft, let turn = channel.turns.first(where: { $0.id == id }) else { return nil }
        return AnswerPair(turn, in: channel, owner: state.owner)
    }

    func prepareDecision(
        _ pair: AnswerPair, question: String, includeFile: Bool = false, endings: Set<UUID> = []
    ) throws {
        var next = state
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !includeFile || pair.originalFile != nil, answerPair(pair.id) == pair,
            let index = next.channels.firstIndex(where: { $0.id == pair.channel }),
            next.channels[index].makeRoom(saving: pair.saving, owner: state.owner)
        else { throw Problem("The answers or draft changed. Review both answers again.") }
        next.channels[index].references = try pair.selected(endings).map(\.link)
        next.channels[index].passage = includeFile ? pair.originalFile : nil
        next.channels[index].draft = question
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the new draft. Your answers and draft are unchanged.")
        }
        state = next
    }

    func selectAnswer(_ link: ResultLink, in destination: UUID, adding: Bool) -> Bool {
        guard destination == channel.id, channel.target == nil,
            let index = state.channels.firstIndex(where: { $0.id == destination })
        else { return false }
        var links = channel.references
        if adding {
            guard links.count < ResultLink.limit, !links.contains(where: { $0.id == link.id }),
                state.reviewed(link, in: destination) != nil
            else { return false }
            links.append(link)
        } else {
            guard let i = links.firstIndex(of: link) else { return false }
            links.remove(at: i)
        }
        var next = state
        next.channels[index].references = links
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func setSharing(_ enabled: Bool) {
        let origin = channel.id
        if enabled == (channel.sharingGrant != nil) { return }
        channel.sharingGrant = enabled ? UUID() : nil
        if !enabled {
            for target in state.channels where target.id != origin {
                for worker in target.workers
                where worker.phase == .running && worker.references.contains(where: { $0.channel == origin })
                {
                    stop(worker)
                }
            }
        }
        save()
    }

    private var deviceTour: Bool {
        #if DEBUG
            return tour && ProcessInfo.processInfo.arguments.contains("--device-data-tour")
        #else
            return false
        #endif
    }

    /// Calendars or lists offered on the consent card. This is the only place
    /// that may show the iOS permission prompt.
    func deviceContainers(_ kind: DeviceDataKind) async throws -> [DeviceContainer] {
        do {
            return try await deviceData.containers(kind, asking: true)
                .sorted { ($0.title, $0.account) < ($1.title, $1.account) }
        } catch is DeviceDataProblem {
            throw Problem(
                "Allow Full Access for Blot in Settings under Privacy & Security → " + kind.name
                    + ". Blot only reads.")
        }
    }

    /// Save the person's choice for the open channel. An empty choice turns the kind off.
    @discardableResult
    func setDeviceData(_ kind: DeviceDataKind, containers: [String], owner: UUID?) -> Bool {
        guard canChangeDraft || deviceTour, state.owner == owner, channel.archived != true,
            let index = state.channels.firstIndex(where: { $0.id == channel.id })
        else { return false }
        var next = state
        var grant = next.channels[index].deviceData ?? DeviceDataGrant()
        grant.set(containers, for: kind)
        next.channels[index].deviceData = grant.isEmpty ? nil : grant
        guard checkpointState(next) else {
            scheduleSave()
            issue = "Couldn’t save this choice. Nothing was read."
            return false
        }
        state = next
        return true
    }

    /// Change a worker that is no longer running, such as one waiting for consent.
    private func edit(_ route: WorkerRoute, _ worker: Worker, _ change: (inout Worker) -> Void) -> Bool {
        guard let index = state.channels.firstIndex(where: { $0.id == route.channel }),
            let turn = state.channels[index].turns.firstIndex(where: { $0.id == route.turn }),
            let position = state.channels[index].turns[turn].workers.firstIndex(of: worker)
        else { return false }
        change(&state.channels[index].turns[turn].workers[position])
        return true
    }

    /// The person answered the consent card. Nothing is read here: the waiting
    /// request becomes retryable and the retry review opens.
    func allowDeviceData(
        _ route: WorkerRoute, worker: Worker, containers: [String], owner: UUID?, now: Date = .now
    ) {
        guard !containers.isEmpty, route.channel == channel.id, route.resolve(in: channel) == worker,
            worker.phase == .blocked, let query = worker.pendingTool?.query,
            setDeviceData(query.kind, containers: containers, owner: owner)
        else { return }
        #if DEBUG
            if tour {
                Task { await finishDeviceExample(route, worker, query: query, now: now) }
                return
            }
        #endif
        guard
            edit(
                route, worker,
                {
                    $0.pendingTool = nil
                    $0.retryable = true
                    $0.updated = now
                    $0.note =
                        query.kind.name
                        + " is on for this channel. Nothing was read yet. Review a retry to ask again."
                })
        else { return }
        if !save() { scheduleSave() }
        if let updated = route.resolve(in: channel) { reviewRetry(updated, in: route.turn) }
    }

    func prepareDeviceReply(
        _ route: WorkerRoute, worker: Worker, owner: UUID?, now: Date = .now
    ) throws {
        guard canChangeDraft, !away, state.owner == owner, channel.archived != true,
            let index = state.channels.firstIndex(where: { $0.id == route.channel }),
            route.resolve(in: channel) == worker, worker.phase == .blocked,
            let tool = worker.pendingTool, tool.query == nil,
            worker.currentReading == nil || worker.currentReading?.followUpStarted != nil,
            channel.reply(to: worker.id).isEmpty,
            let turn = channel.turns.firstIndex(where: { $0.id == route.turn }),
            let position = channel.turns[turn].workers.firstIndex(of: worker)
        else { throw Problem("Check the original task and finish any reply before continuing.") }

        let calculation = try tool.calculate()
        let value = calculation?.equation ?? ISO8601DateFormatter().string(from: now)
        var updated = worker
        updated.pendingTool = nil
        updated.recordTool(now, calculation: calculation)
        guard let last = updated.readings?.indices.last else { throw Problem.invalid }
        updated.readings?[last].followUpWithheld = true
        updated.readings?[last].draftedLocally = true
        updated.note = "Device result prepared locally. Review the reply before sending."
        updated.retryable = false
        updated.updated = now
        var next = state
        next.channels[index].turns[turn].workers[position] = updated
        next.channels[index].setReply(
            "Continue using this result from my iPhone.\n" + value, for: worker.id)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the result. Your task is unchanged.")
        }
        state = next
    }

    func resolve(_ worker: Worker, in turn: UUID) {
        var candidate = state
        guard let index = candidate.channels.firstIndex(where: { $0.id == state.selected }),
            candidate.channels[index].resolve(worker, in: turn)
        else { return }
        guard checkpointState(candidate) else {
            scheduleSave()
            return
        }
        state = candidate
    }

    var readStops: ReadStops? {
        guard !locked, !identityMismatch, channel.target == nil, channel.requestsStop else { return nil }
        var check: ReadStops.Check?
        if let active = channel.repositoryCheck, active.active {
            check = .init(id: active.id, repo: active.repo, range: active.range)
        }
        let browser = channel.snapshotJob.flatMap { job -> SnapshotJob? in
            guard job.channel == channel.id, job.owner == state.owner,
                channel.snapshotProgress?.preview == nil
            else { return nil }
            return job
        }
        guard check != nil || browser != nil else { return nil }
        return ReadStops(
            channel: channel.id, owner: state.owner, command: channel.draft,
            check: check, browser: browser)
    }

    func confirmReadStop(_ review: ReadStops) {
        guard let check = review.check, review.matches(readStops), readStops?.check == check else {
            issue = "That check ended or changed. Nothing was stopped."
            return
        }
        channel.draft = ""
        endRepositoryCheck(check.id)
    }

    func browserForStop(_ review: ReadStops) -> SnapshotJob? {
        guard let job = review.browser, review.matches(readStops), readStops?.browser == job else {
            issue = "That browser job ended or changed. Nothing was stopped."
            return nil
        }
        channel.draft = ""
        save()
        return job
    }

    func confirmStop(_ option: RunningTask) {
        guard channel.id == option.channel, channel.requestsStop,
            channel.target == nil || channel.target == option.worker,
            let worker = channel.workers.first(where: { $0.id == option.worker }),
            worker.generation == option.generation, worker.phase == .running
        else {
            issue = "That task is no longer running as selected. Nothing was stopped."
            return
        }
        channel.draft = ""
        channel.address(nil)
        stop(worker)
    }

    var canRequest: Bool {
        canRequest(in: channel)
    }

    private func canRequest(in channel: Channel) -> Bool {
        !away
            && ((tour && !suspended)
                || (!suspended && renewalDeadline == nil && !identityMismatch && !loading
                    && availableModel(in: channel) != nil
                    && label != nil))
    }

    var voicePause: VoicePauseReason? {
        if channel.archived == true { return .unavailable("Unarchive this channel to start voice.") }
        if tour { return nil }
        if label == nil || identityMismatch || locked { return .signedOut }
        if suspended || renewalDeadline != nil { return .planPaused }
        if availableModel(in: channel) == nil || loading {
            return .unavailable("Choose an available ChatGPT model first.")
        }
        return nil
    }

    func sendVoice(_ transcript: String, in channelID: UUID) -> (route: WorkerRoute, generation: UUID)? {
        guard state.selected == channelID, channel.id == channelID, !sourceTour, canRequest,
            voicePause == nil,
            pendingReview == nil, draftReview == nil, direction == nil
        else { return nil }
        var next = channel
        guard let route = next.appendVoiceTurn(transcript), let worker = route.resolve(in: next) else {
            return nil
        }
        dispatch([worker], in: next)
        return route.resolve(in: channel) == nil ? nil : (route, worker.generation)
    }

    // Commit the unsent draft and its recipient before a review can interrupt
    // typing. Review choices stay in memory and must never resume on relaunch.
    private func preserveBeforeReview() -> Bool {
        guard save() else {
            scheduleSave()
            return false
        }
        return true
    }

    func submitReply(_ route: WorkerRoute, generation: UUID) {
        submitReply(route, generation: generation, directionScope: nil)
    }

    private func submitReply(_ route: WorkerRoute, generation: UUID, directionScope: Channel?) {
        guard let current = route.resolve(in: channel), current.generation == generation else {
            issue = "This task changed. Review the latest answer before replying."
            return
        }
        if Channel.isStop(channel.reply(to: current.id)) {
            guard current.phase == .running else {
                issue = "That task is no longer running."
                return
            }
            channel.setReply("", for: current.id)
            if channel.target == current.id { channel.address(nil) }
            stop(current)
            return
        }
        guard canRequest else { return }
        if current.phase == .running, investigationGenerations.contains(current.generation) {
            steerInvestigation(current, at: route)
            return
        }
        let prior = current.answer.isEmpty ? current.priorContextAnswer?.text : current.answer
        if current.passage != nil || current.repo != nil || current.reference != nil
            || current.webGeneration != nil || prior?.dropFirst(6000).isEmpty == false
        {
            guard let label else { return }
            var preview = channel
            guard let planned = preview.revise(current.id), preserveBeforeReview() else { return }
            pendingReview = ReplyReview(
                route: route, original: current, retry: false,
                excerpts: current.references.compactMap { state.reviewed($0, in: channel.id) },
                message: channel.reply(to: current.id),
                account: label, owner: state.owner, model: reviewModel(in: channel),
                snapshot: (directionScope ?? channel).requestScope(for: planned), planned: planned)
        } else {
            dispatchRevision(current.id, directionScope: directionScope)
        }
    }

    func reviewContinuation(_ worker: Worker, at route: WorkerRoute) {
        guard canRequest, !tour, !sourceTour, let label, channel.archived != true,
            pendingReview == nil, worker.canContinueAnswer,
            route.resolve(in: channel) == worker, channel.reply(to: worker.id).isEmpty
        else { return }
        // Stage the instruction in a copy. Cancellation must leave even an
        // empty reply field alone, and relaunch must never authorize a send.
        let message =
            "Continue the interrupted answer from where it stopped. Avoid repeating the part I already have. Flag any missing context."
        var preview = channel
        preview.setReply(message, for: worker.id)
        guard let planned = preview.revise(worker.id, continuing: true),
            planned.priorContextAnswer?.text == worker.answer, preserveBeforeReview()
        else { return }
        pendingReview = ReplyReview(
            route: route, original: worker, retry: false, excerpts: [],
            message: message, account: label, owner: state.owner, model: reviewModel(in: channel),
            snapshot: channel.requestScope(for: planned), planned: planned, continuing: true)
    }

    func reviewRetry(_ worker: Worker, in turn: UUID) {
        let route = WorkerRoute(channel: channel.id, turn: turn, worker: worker.id)
        guard !tour, canRequest, let label, worker.canRetry,
            route.resolve(in: channel) == worker
        else { return }
        let excerpts: [ResultSummary]
        if worker.instructions.count > 1 {
            // A correction can proceed without the original sources. No
            // selection from the interrupted attempt carries over.
            excerpts = worker.references.compactMap { state.reviewed($0, in: route.channel) }
        } else if let current = try? state.quotes(for: worker, in: route.channel) {
            excerpts = current
        } else {
            issue = "An earlier answer changed or is no longer shared. Use Edit copy to choose answers again."
            return
        }
        var preview = channel
        guard let planned = preview.retry(worker, in: turn) else { return }
        pendingReview = ReplyReview(
            route: route, original: worker, retry: true, excerpts: excerpts,
            message: worker.contextRequest, account: label, owner: state.owner,
            model: reviewModel(in: channel), snapshot: channel.requestScope(for: planned), planned: planned)
    }

    func dismissReview() { pendingReview = nil }

    func refreshReplyAnswer(_ id: UUID) {
        guard let review = pendingReview, review.id == id, canRequest, label == review.account,
            state.owner == review.owner, reviewModel(in: channel) == review.model,
            let refreshed = review.refreshingAnswer(in: channel)
        else { return }
        pendingReview = refreshed
    }

    func confirmReview(
        _ id: UUID, selected: Set<UUID> = [], choices: RequestChoices = .init(),
        answerVersion: UUID? = nil
    ) {
        guard let pendingReview = self.pendingReview, pendingReview.id == id,
            pendingReview.answerVersion == answerVersion
        else { return }
        self.pendingReview = nil
        guard let review = pendingReview.scoped(choices).selecting(selected) else {
            issue = "Review and select each earlier answer again. Nothing was sent."
            return
        }
        let source = review.original
        do {
            try review.validate(in: state)
        } catch {
            issue = "Context changed. Review the request again. Nothing was sent."
            return
        }
        guard canRequest, label == review.account, state.owner == review.owner,
            reviewModel(in: channel) == review.model, channel.name == review.channel,
            let current = review.route.resolve(in: channel),
            current.generation == source.generation, current.instructions == source.instructions,
            current.answer.utf8.starts(with: pendingReview.capturedAnswer.utf8),
            current.previous == source.previous, current.answerPositions == source.answerPositions,
            current.passage == source.passage, current.repo == source.repo,
            current.references == source.references,
            current.evidence == source.evidence, current.coverage == source.coverage,
            review.retry || review.continuing
                ? current == source : channel.reply(to: current.id) == review.message
        else {
            issue = "The request or account changed. Review your reply again before sending."
            return
        }
        if review.continuing {
            var next = channel
            guard next.archived != true, current.canContinueAnswer, next.reply(to: current.id).isEmpty else {
                issue = "Your draft or task changed. Nothing was sent."
                return
            }
            next.setReply(review.message, for: current.id)
            guard let revised = next.revise(current.id, continuing: true) else { return }
            dispatch([revised], in: next, review: review)
        } else if review.retry {
            var next = channel
            guard let retry = next.retry(current, in: review.route.turn) else { return }
            dispatch([retry], in: next, review: review)
        } else {
            dispatchRevision(
                current.id, review: review, reviewedBytes: pendingReview.capturedAnswer.utf8.count)
        }
    }

    private func dispatchRevision(
        _ id: UUID, review: ReplyReview? = nil, reviewedBytes: Int? = nil, directionScope: Channel? = nil
    ) {
        var next = channel
        guard let revised = next.revise(id, reviewedBytes: reviewedBytes) else { return }
        if let directionScope {
            do {
                try state.checkContext(for: revised, from: directionScope.requestScope(for: revised))
            } catch {
                issue = "Context changed. Review your reply again. Nothing was sent."
                return
            }
        }
        dispatch([revised], in: next, review: review, draftScope: directionScope)
    }

    var canReviewDraft: Bool {
        !tour && !sourceTour && !readingFile && canRequest && channel.target == nil
            && !channel.needsFollowUpReview
            && !channel.requestsStop && !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && pendingReview == nil && draftReview == nil
    }

    func reviewDraft() {
        guard direction == nil, canReviewDraft, let label else { return }
        let sources = channel.references.compactMap { state.reviewed($0, in: channel.id) }
        guard channel.validReferences, sources.count == channel.references.count else {
            issue = "Check the selected answers before reviewing this draft."
            return
        }
        guard preserveBeforeReview() else { return }
        let snapshot = channel.passage?.timeOnlyPlan == true ? channel.withoutAutomaticContext : channel
        draftReview = DraftReview(
            snapshot: snapshot, account: label, owner: state.owner,
            model: reviewModel(in: channel), excerpts: sources)
    }

    func dismissDraftReview() { draftReview = nil }

    func confirmDraft(_ id: UUID, choices: RequestChoices) {
        guard let review = draftReview, review.id == id else { return }
        draftReview = nil
        guard canReviewDraft, review.matches(channel), label == review.account,
            state.owner == review.owner, reviewModel(in: channel) == review.model
        else {
            issue = "The draft or account changed. Review it again. Nothing was sent."
            return
        }
        sendDraft(review: review, choices: choices)
    }

    // Keep the route private until verified with an eligible account.
    var searchEnabled: Bool {
        #if targetEnvironment(simulator)
            return ProcessInfo.processInfo.arguments.contains("--verify-web-search")
        #elseif os(iOS)
            return false
        #else
            return true  // Portable test executable only
        #endif
    }

    var searchConsent: SearchConsent? {
        guard searchEnabled, canReviewDraft, direction == nil, let draft = channel.movableDraft,
            let label, channel.preparedFollowUps == nil
        else { return nil }
        return SearchConsent(
            draft: draft, account: label, owner: state.owner, model: reviewModel(in: channel))
    }

    func search(_ consent: SearchConsent) {
        guard let current = searchConsent, current.draft == consent.draft,
            current.account == consent.account, current.owner == consent.owner, current.model == consent.model
        else {
            issue = "The draft or account changed. Review your search again."
            return
        }
        var next = channel
        var worker = Worker(
            title: "Web search", instructions: [consent.draft.text], note: "Requesting web search")
        worker.webGeneration = worker.generation
        next.turns.append(Turn(prompt: consent.draft.text, omitFromContext: true, workers: [worker]))
        next.draft = ""
        dispatch([worker], in: next)
    }

    var canDirectDraft: Bool {
        canReviewDraft && direction == nil
            && channel.movableDraft != nil && channel.validReferences && channel.runningCount > 0
    }

    func chooseDirection(including questions: [QuestionAddition] = []) {
        guard questions.isEmpty || questions == questionAdditions else {
            issue = "The saved questions changed. Review the destinations again."
            return
        }
        guard canDirectDraft, let draft = channel.movableDraft, let label, preserveBeforeReview()
        else { return }
        let review = DraftReview(
            snapshot: channel, account: label, owner: state.owner, model: reviewModel(in: channel),
            excerpts: [])
        direction = DraftDirection(
            draft: draft, review: review, options: channel.runningTasks, questions: questions)
    }

    /// A local correction consumes the picker just like a worker reply. Never
    /// fall through to dispatch when a read ends or a saved question changes.
    func directToQuestion(_ id: UUID, addition: QuestionAddition) {
        guard let choice = direction, choice.id == id else { return }
        direction = nil
        guard choice.questions.contains(addition), choice.draft == channel.movableDraft else {
            issue = "The draft or destination changed. Nothing was sent."
            return
        }
        do { try addToQuestion(addition) } catch { issue = error.localizedDescription }
    }

    func cancelDirection() { direction = nil }

    /// A choice is one-use. Both dispatch and a local handoff must still
    /// refer to the draft, account and destination shown in the picker.
    private func takeDirection(_ id: UUID) -> DraftDirection? {
        guard let choice = direction, choice.id == id else { return nil }
        direction = nil
        guard canReviewDraft, choice.draft == channel.movableDraft, choice.review.owner == state.owner,
            choice.review.matches(channel),
            choice.review.snapshot.preparedFollowUps == channel.preparedFollowUps,
            choice.review.account == label, choice.review.model == reviewModel(in: channel)
        else {
            issue = "The draft or account changed. Check your message again. Nothing was sent."
            return nil
        }
        return choice
    }

    /// A finished attempt can receive an unsent draft only. A tap on the
    /// former Revise action must never turn into a different operation.
    func moveDraftToFinishedThread(_ id: UUID, task: RunningTask) -> WorkerRoute? {
        guard let choice = takeDirection(id) else { return nil }
        guard choice.options.contains(task), let route = task.finishedRoute(in: channel),
            channel.reply(to: task.worker).isEmpty
        else {
            issue = "The task or its draft changed. Your message is still here."
            return nil
        }
        return moveUnsentReply(choice.draft.text, to: route)
    }

    func combineDrafts(_ id: UUID, pair: ThreadDraftPair) -> WorkerRoute? {
        guard let choice = takeDirection(id) else { return nil }
        guard choice.options.contains(pair.task), let route = pair.destination(in: channel) else {
            issue = "The task or a draft changed. Nothing was combined."
            return nil
        }
        return moveUnsentReply(pair.combined, to: route)
    }

    private func moveUnsentReply(_ text: String, to route: WorkerRoute) -> WorkerRoute? {
        guard let index = state.channels.firstIndex(where: { $0.id == route.channel }) else { return nil }
        var next = state
        next.channels[index].setReply(text, for: route.worker)
        next.channels[index].draft = ""
        guard checkpointState(next) else {
            scheduleSave()
            return nil
        }
        state = next
        return route
    }

    func reviewNewAnswers(_ id: UUID) {
        guard let choice = takeDirection(id) else { return }
        guard choice.hasNewAnswers(in: channel) else {
            issue = "Those answers changed. Review your draft again. Nothing was sent."
            return
        }
        reviewDraft()
    }

    @discardableResult func directDraft(_ id: UUID, to task: RunningTask?) -> UUID? {
        guard let choice = takeDirection(id) else { return nil }
        guard let task else {
            if choice.questions.isEmpty {
                sendDraft(review: choice.review)
            } else {
                draftReview = choice.review
            }
            return nil
        }
        guard choice.options.contains(task), channel.runningTasks.contains(task) else {
            issue = "That task finished or changed. Your draft is still here. Open the task to reply."
            return nil
        }
        guard channel.reply(to: task.worker).isEmpty else {
            issue = "That task already has a draft. Resume it from the task first. Both drafts are unchanged."
            return nil
        }
        var next = channel
        next.draft = ""
        next.address(task.worker)
        next.draft = choice.draft.text
        guard next.target == task.worker else { return nil }
        channel = next
        let route = WorkerRoute(channel: task.channel, turn: task.turn, worker: task.worker)
        // Keep the selected thread live but freeze the other exchanges and
        // shared background at the moment the picker opened.
        var scope = choice.review.snapshot
        scope.setReply(choice.draft.text, for: task.worker)
        submitReply(route, generation: task.generation, directionScope: scope)
        guard let current = route.resolve(in: channel),
            current.generation != task.generation
                || (current.investigation != nil && channel.reply(to: task.worker).isEmpty)
        else {
            return nil
        }
        return route.turn
    }

    func submit(keepingSeparate choices: [QuestionAddition] = []) {
        guard draftReview == nil, pendingReview == nil, direction == nil else { return }
        guard questionAdditions == choices else {
            issue = "Review the saved questions before sending this separately."
            return
        }
        if channel.requestsStop {
            guard readStops == nil else {
                issue = "Choose which task to stop."
                return
            }
            let options = channel.stopOptions
            if options.count == 1 && !channel.asksWhichTaskToStop {
                confirmStop(options[0])
            } else if options.isEmpty {
                issue =
                    channel.target == nil
                    ? "Nothing is running in this channel." : "That task is no longer running."
            } else {
                issue = "Choose a task to stop."
            }
            return
        }
        guard canRequest else { return }
        if let target = channel.target {
            guard let turn = channel.turns.first(where: { $0.workers.contains { $0.id == target } }),
                let worker = channel.recipient, channel.passage == nil, channel.reference == nil,
                !channel.includeSource, channel.parallelReview != true
            else { return }
            let route = WorkerRoute(channel: channel.id, turn: turn.id, worker: target)
            submitReply(route, generation: worker.generation)
            return
        }
        if channel.suggestsRevision && canDirectDraft {
            chooseDirection()
            return
        }
        sendDraft()
    }

    private func sendDraft(review: DraftReview? = nil, choices: RequestChoices = .init()) {
        guard channel.validReferences,
            channel.references.allSatisfy({ state.reviewed($0, in: channel.id) != nil })
        else {
            issue = "A selected answer changed or is no longer shared. Review it again or remove it."
            return
        }
        var next = channel
        guard let worker = next.submit(), let assignment = next.turns.last else { return }
        let scope = review?.scope(choices)
        if let scope, let review {
            do {
                try state.checkContext(for: worker, from: scope)
                guard try state.quotes(for: worker, in: channel.id) == review.excerpts else {
                    throw Problem.invalid
                }
            } catch {
                issue = "Context changed. Review your draft again. Nothing was sent."
                return
            }
        }
        #if os(iOS)
            if !tour { next.suggestFollowUp(now: .now, detect: BriefItem.dates) }
        #endif
        dispatch(
            assignment.workers, in: next, draftScope: scope,
            allowSecondTool: review != nil && choices.allowSecondTool)
    }

    func preferenceReview(_ route: WorkerRoute) -> PreferenceReview? {
        guard !locked, !sourceTour, !identityMismatch, state.selected == route.channel,
            channel.archived != true, let worker = route.resolve(in: channel),
            !worker.isolatesContext, worker.phase == .finished, !worker.answer.isEmpty,
            let correction = worker.latestCorrection,
            !correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return PreferenceReview(
            route: route, generation: worker.generation, owner: state.owner, identity: accountStatus.identity,
            name: channel.name, correction: correction, previous: channel.preference,
            source: channel.preferenceSource)
    }

    /// Apply the reviewed edit or restore the exact rule that it replaced.
    /// Revalidate the source and destination even when undoing an earlier edit.
    func changePreference(_ review: PreferenceReview, text: String, undo: Bool = false) throws {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !away, !value.isEmpty, value != review.previous,
            let current = preferenceReview(review.route),
            let index = state.channels.firstIndex(where: { $0.id == review.route.channel })
        else { throw Problem("Check the correction and reopen the channel.") }
        if !undo, WritingPreference.action(in: value) != nil { throw Problem(WritingPreference.rejected) }
        let expected = PreferenceReview(
            route: review.route, generation: review.generation, owner: review.owner,
            identity: review.identity, name: review.name, correction: review.correction,
            previous: value, source: review.route.turn)
        guard current == (undo ? expected : review),
            !undo || review.source == nil || channel.turns.contains(where: { $0.id == review.source })
        else { throw Problem("The correction or preference changed. Review it again.") }
        var next = state
        next.channels[index].setPreference(
            undo ? review.previous : value, from: undo ? review.source : review.route.turn)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the preference. Check available storage.")
        }
        state = next
    }

    /// Update or clear the current channel's writing preference from channel details.
    /// Applies the same action-request guard as `changePreference(_:text:undo:)`.
    func setChannelPreference(_ text: String) throws {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !locked, !away, !sourceTour, !identityMismatch,
            value.isEmpty || channel.archived != true,
            let index = state.channels.firstIndex(where: { $0.id == state.selected })
        else { throw Problem("Reopen the channel to update its writing preference.") }
        if !value.isEmpty, WritingPreference.action(in: value) != nil {
            throw Problem(WritingPreference.rejected)
        }
        guard value != channel.preference else { return }
        var next = state
        next.channels[index].setPreference(value)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the preference. Check available storage.")
        }
        state = next
    }

    /// Saving and editing a specialist never starts work. Only the explicit
    /// fields from the editor survive, never the source thread or its grants.
    func editSpecialist(
        in home: SpecialistHome, replacing previous: Specialist?, with value: Specialist?,
        source: WorkerRoute? = nil, generation: UUID? = nil
    ) throws {
        guard !locked, !tour, !sourceTour, !identityMismatch, !away,
            let original = home.resolve(in: state),
            let index = state.channels.firstIndex(where: { $0.id == home.channel })
        else { throw Problem("Reopen the original channel to make this change.") }
        var list = original.specialists ?? []
        var next = state
        if let previous {
            guard let position = list.firstIndex(of: previous), value == nil || value?.id == previous.id
            else {
                throw Problem("This specialist changed. Open it again.")
            }
            list.remove(at: position)
            if value == nil { next.channels[index].specialistDrafts?[previous.id] = nil }
        } else {
            guard value != nil, state.selected == home.channel, let source,
                let worker = source.resolve(in: original), worker.phase == .finished,
                worker.generation == generation, worker.reusableInstructions.count > 1,
                worker.specialist == nil
            else { throw Problem("Reopen the finished thread to keep this specialist.") }
        }
        if let value {
            guard value.valid,
                !list.contains(where: {
                    $0.id == value.id || $0.name.localizedCaseInsensitiveCompare(value.name) == .orderedSame
                })
            else { throw Problem("Choose a unique name in this channel and check the role and preferences.") }
            list.append(value)
        }
        next.channels[index].specialists = list.isEmpty ? nil : list
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this change.")
        }
        state = next
    }

    func writeSpecialistDraft(_ text: String, profile: Specialist, in home: SpecialistHome) {
        guard !locked, !tour, !sourceTour, !identityMismatch,
            home.resolve(in: state)?.specialists?.contains(profile) == true,
            let index = state.channels.firstIndex(where: { $0.id == home.channel })
        else { return }
        var drafts = state.channels[index].specialistDrafts ?? [:]
        drafts[profile.id] = text.isEmpty ? nil : text
        state.channels[index].specialistDrafts = drafts.isEmpty ? nil : drafts
        scheduleSave()
    }

    func specialistRequest(_ profile: Specialist, in home: SpecialistHome) -> SpecialistRequest? {
        guard !locked, !tour, !sourceTour, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil, let label,
            let original = home.resolve(in: state), canRequest(in: original),
            original.specialists?.contains(profile) == true,
            let draft = original.specialistDrafts?[profile.id],
            !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return SpecialistRequest(
            home: home, profile: profile, message: draft, account: label, model: reviewModel(in: original))
    }

    func startSpecialist(_ request: SpecialistRequest) throws -> WorkerRoute {
        let profile = request.profile
        let home = request.home
        guard specialistRequest(profile, in: home) == request,
            let index = state.channels.firstIndex(where: { $0.id == home.channel })
        else {
            throw Problem("The message, account or specialist changed. Review the request again.")
        }
        ensureChannelLoaded(home.channel)
        var worker = Worker(title: profile.name, specialist: profile, instructions: [request.message])
        worker.requestWithheld = true
        let turn = Turn(prompt: request.message, omitFromContext: true, workers: [worker])
        var next = state
        next.channels[index].specialistDrafts?[profile.id] = nil
        next.channels[index].turns.append(turn)
        next.open(home.channel)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this assignment. Nothing was sent.")
        }
        reading = nil
        state = next
        run(worker, in: next.channels[index], review: nil)
        return WorkerRoute(channel: home.channel, turn: turn.id, worker: worker.id)
    }

    /// Ask for one living-document update as an ordinary request in the open channel.
    /// The rest of living documents is in LivingDocument.swift.
    func startDocumentRefresh(_ id: UUID, manual: Bool, now: Date = .now) -> Bool {
        let index = resolvedSelectedIndex()
        guard !tour, !locked, canRequest, !state.channels[index].turnsDeferred,
            let document = state.channels[index].document(id), document.refresh == nil
        else { return false }
        var worker = Worker(title: "Living document", instructions: [document.updateRequest])
        worker.requestWithheld = true
        let turn = Turn(prompt: "Update “" + document.title + "”", omitFromContext: true, workers: [worker])
        var next = state
        next.channels[index].turns.append(turn)
        next.channels[index].changeDocument(id) {
            $0.begin(
                DocumentRefresh(
                    turn: turn.id, worker: worker.id, started: now, base: document.version, manual: manual))
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        run(worker, in: next.channels[index], review: nil)
        return true
    }

    private func dispatch(
        _ workers: [Worker], in next: Channel, review: ReplyReview? = nil, draftScope: Channel? = nil,
        allowSecondTool: Bool = false
    ) {
        let before = channel
        var committed = next
        let generations = Set(workers.map(\.generation))
        if !tour {
            for i in committed.turns.indices {
                for j in committed.turns[i].workers.indices
                where generations.contains(committed.turns[i].workers[j].generation) {
                    committed.turns[i].workers[j].requestWithheld = true
                }
            }
        }
        channel = committed
        guard save() else {
            channel = before
            return
        }
        cancelFileSelection()
        #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--verify-session"), workers.count == 1,
                let worker = workers.first,
                let check = SteeringCheck(
                    before: before, after: committed, changed: worker, owner: state.owner)
            {
                observedSteering = check
            }
        #endif
        cancelAttemptOptions(for: Set(workers.map(\.id)))
        for worker in workers {
            run(
                worker, in: next, review: review, draftScope: draftScope, allowSecondTool: allowSecondTool)
        }
    }

    /// Declined channels never see the tool. An unanswered channel sees it
    /// so the first request can ask inline. Permission is read from the
    /// live channel before the fetch and again before the text is used.
    private func pageOpener(
        for worker: Worker, in channel: Channel, input: [[String: String]], check: @escaping () throws -> Void
    ) -> (@MainActor (String, Date) async throws -> PageOutcome)? {
        guard channel.webPages != false else { return nil }
        // Only addresses the person wrote or attached. Retrieved evidence
        // such as GitHub titles is written by other people.
        // Text left out of this request does not count either.
        let written = Set(
            channel.context(for: worker, includingEvidence: false).filter { $0["role"] == "user" }
                .compactMap { $0["content"] } + [worker.passage?.modelContent].compactMap { $0 })
        let texts = input.filter { $0["role"] == "user" }.compactMap { $0["content"] }.filter(
            written.contains)
        return { [weak self] address, date in
            guard let self else { throw CancellationError() }
            try Task.checkCancellation()
            @MainActor func setting() -> Bool? {
                self.state.channels.first(where: { $0.id == channel.id })?.webPages
            }
            // Every call leaves a receipt before its result is used.
            @MainActor func record(_ outcome: PageOutcome) throws -> PageOutcome {
                guard
                    self.state.update(
                        worker.id, generation: worker.generation,
                        { current in
                            current.recordTool(date, page: outcome.receipt)
                            if let index = current.readings?.indices.last {
                                current.readings?[index].followUpWithheld = true
                            }
                        })
                else { throw CancellationError() }
                guard self.save() else {
                    throw Problem("Couldn’t save the page receipt. No follow-up request was sent.")
                }
                return outcome
            }
            guard let answer = setting() else {
                throw PagePermission(host: PageReader.destination(address)?.host)
            }
            guard answer else {
                // Turned off after this request started. Nothing is contacted.
                return try record(
                    PageReader.withheld(PageReceipt(host: PageReader.destination(address)?.host, url: nil)))
            }
            guard !self.away else {
                throw Problem(
                    "ChatGPT requested a web page while Blot was in the background. Nothing was opened. Keep Blot open if you retry.",
                    recovery: .toolNeedsForeground)
            }
            try check()
            if self.responseWindow?.covers(worker) == true { self.cancelWindow() }
            if self.state.update(worker.id, generation: worker.generation, { $0.note = "Opening a web page" })
            {
                self.scheduleSave()
            }
            let reader = self.pages
            let read = Task {
                try await reader.open(
                    address, mentionedIn: texts, now: date, proceed: { @MainActor in setting() == true })
            }
            self.pageJobs[worker.id] = read
            defer { self.pageJobs[worker.id] = nil }
            var outcome = try await withTaskCancellationHandler {
                try await read.value
            } onCancel: {
                read.cancel()
            }
            if Task.isCancelled {
                // Turning pages off also stops a request that already read a
                // page. Keep the receipt for what this read contacted.
                _ = try? record(outcome)
                throw CancellationError()
            }
            try check()
            // Turned off while the page was read. Its text is not used.
            if setting() != true, outcome.receipt.failure == nil {
                outcome = PageReader.withheld(outcome.receipt)
            }
            return try record(outcome)
        }
    }

    private func run(
        _ worker: Worker, in next: Channel, review: ReplyReview?, draftScope: Channel? = nil,
        allowSecondTool: Bool = false
    ) {
        jobs[worker.id]?.cancel()
        failures[worker.id] = nil
        #if DEBUG
            if tour {
                if ProcessInfo.processInfo.arguments.contains("--stream-tour") {
                    streamExample(worker)
                } else {
                    finishExample(worker)
                }
                return
            }
        #endif
        let catalog = models
        // Keep late output in local revision history. Only the text available
        // when the sheet opened may be included in the reviewed request.
        let scope = (review?.snapshot ?? draftScope ?? next).requestScope(for: worker)
        let requestWorker = review?.planned ?? worker
        #if targetEnvironment(simulator)
            let otherDrafts: [DraftToSave] =
                ProcessInfo.processInfo.arguments.contains("--verify-session")
                    && !requestWorker.evidence.isEmpty && state.selected == next.id
                    && requestWorker.repo == worker.repo && requestWorker.coverage == worker.coverage
                    && requestWorker.evidence == worker.evidence
                ? state.channels.filter { $0.id != next.id && $0.archived != true }
                    .compactMap { $0.draftToSave(owner: state.owner) } : []
        #endif
        jobs[worker.id] = Task {
            @MainActor func change(_ edit: (inout Worker) -> Void) {
                if self.state.update(
                    worker.id, generation: worker.generation, reading: self.reading,
                    reviewingUpdates: self.reviewingUpdates, edit)
                {
                    self.state.settleDocuments(now: .now)
                    self.scheduleSave()
                }
            }
            do {
                try Task.checkCancellation()
                guard worker.repo == nil || !worker.coverage.isEmpty else {
                    throw Problem(
                        "This request has no saved evidence. Edit a copy and review the source again.")
                }
                try review?.validate(in: state)
                let input =
                    worker.isWebSearch
                    ? [] : try state.input(for: requestWorker, in: scope, reselected: review?.excerpts ?? [])
                let characters = input.reduce(scope.preference.count) { $0 + ($1["content"]?.count ?? 0) }
                let complex =
                    requestWorker.role != nil || allowSecondTool || worker.isWebSearch
                    || requestWorker.repo != nil
                    || !requestWorker.evidence.isEmpty || requestWorker.instructions.count > 1
                guard
                    let choice = AutoModelPolicy.choose(
                        from: catalog, selected: next.selectedModel, characters: characters,
                        isComplex: complex)
                else { throw Problem("No eligible model is selected for this channel.", recovery: .catalog) }
                let selectedModel = choice.model.slug
                #if DEBUG
                    change {
                        $0.note = self.testServerMode ? "Waiting for test server" : "Waiting for ChatGPT"
                    }
                #else
                    change { $0.note = "Waiting for ChatGPT" }
                #endif
                let check: @MainActor @Sendable () throws -> Void = { [weak self] in
                    guard let self else { throw CancellationError() }
                    guard !self.away else { throw Problem.interrupted }
                    if let reason = self.state.requestPause {
                        throw reason.problem
                    }
                    guard self.label != nil, !self.identityMismatch else { throw Problem.login }
                    if let review {
                        try review.validate(in: self.state)
                    } else if !worker.isWebSearch {
                        try self.state.checkContext(for: worker, from: scope)
                    }
                }
                let beforeOpen: @MainActor @Sendable (Bool) throws -> Void = {
                    [weak self] effortUnsupported in
                    guard let self else { throw CancellationError() }
                    try Task.checkCancellation()
                    try check()
                    // Turning Calendar or Reminders off also holds a result already read.
                    let home = self.state.channels.first { $0.id == next.id }
                    let held = home?.liveTurns.lazy.flatMap(\.workers).first { $0.id == worker.id }
                    // Every result of this request is resent with each follow-up,
                    // not only the latest one.
                    let sent = (held?.readings ?? []).filter {
                        $0.instruction == (held?.instructions.count ?? 0) - 1
                    }
                    for kind in sent.compactMap({ $0.data?.kind })
                    where home?.deviceData?.allowed(kind) == nil {
                        throw Problem(
                            kind.name + " was turned off for this channel. Blot did not send what it read.")
                    }
                    if home?.webPages != true,
                        sent.contains(where: { $0.page != nil && $0.page?.failure == nil })
                    {
                        throw Problem(
                            "Web pages were turned off for this channel. Blot did not send what it read.")
                    }
                    var sending = self.state
                    guard
                        sending.update(
                            worker.id, generation: worker.generation,
                            { current in
                                if current.currentReading != nil,
                                    let index = current.readings?.indices.last
                                {
                                    current.readings?[index].followUpWithheld = nil
                                } else {
                                    current.requestWithheld = nil
                                    current.requestModel = choice.model.displayName
                                    current.requestEffort = effortUnsupported ? nil : choice.effort
                                    current.effortUnsupported = effortUnsupported ? true : nil
                                    current.autoModelFallback = choice.fellBackToDefault ? true : nil
                                }
                            })
                    else { throw CancellationError() }
                    guard self.checkpointState(sending) else {
                        self.scheduleSave()
                        throw Problem(
                            "Couldn’t save delivery status. Blot held the request on this iPhone.")
                    }
                    self.state = sending
                }
                var plan: any PlanGrant = account
                #if DEBUG && targetEnvironment(simulator)
                    if !testServerMode && StreamFixture.enabled { plan = StreamFixture() }
                #endif
                var inference: Inference
                #if DEBUG
                    if let testServer {
                        inference = Inference(
                            testServer: testServer, check: check, allowSecondTool: allowSecondTool,
                            effort: choice.effort,
                            beforeOpen: beforeOpen)
                    } else {
                        guard !testServerMode else { throw Problem.invalid }
                        inference = Inference(
                            account: CheckedGrant(account: plan, check: check),
                            allowSecondTool: allowSecondTool, effort: choice.effort, beforeOpen: beforeOpen)
                    }
                #else
                    inference = Inference(
                        account: CheckedGrant(account: plan, check: check),
                        allowSecondTool: allowSecondTool, effort: choice.effort, beforeOpen: beforeOpen)
                #endif
                inference.allowTools = worker.investigation == nil
                inference.mayRetryStream = { [weak self] in self?.away == false }
                if worker.isWebSearch {
                    #if DEBUG && targetEnvironment(simulator)
                        guard testServerMode || !StreamFixture.enabled else { throw Problem.invalid }
                    #endif
                    guard searchEnabled, worker.instructions.count == 1 else { throw Problem.invalid }
                    let result = try await inference.lookup(
                        model: selectedModel, question: worker.instructions[0])
                    try Task.checkCancellation()
                    change {
                        $0.webAnswer = result
                        $0.answer = result.plain
                        $0.note = "Web search · " + selectedModel
                        $0.phase = .finished
                    }
                } else {
                    let connectors = await self.microsoftToolbox(for: worker, in: next.id) { try check() }
                    try Task.checkCancellation()
                    try await inference.stream(
                        model: selectedModel, input: input,
                        preference: scope.preference,
                        image: requestWorker.passage?.cameraImage, connectors: connectors,
                        started: {
                            // Save the start receipt before consuming more events. Text
                            // deltas still use the normal coalesced background writer.
                            guard
                                self.state.update(
                                    worker.id, generation: worker.generation,
                                    {
                                        $0.recordResponseStart(Date())
                                    })
                            else { return }
                            if !self.save() { self.scheduleSave() }
                            #if targetEnvironment(simulator)
                                SessionMilestone.verifyOverlap(
                                    started: worker, in: next.id, state: self.state)
                            #endif
                        },
                        performTool: { call, date in
                            try Task.checkCancellation()
                            guard !self.away else {
                                if let pending = call.pending { throw pending }
                                throw call.needsForeground
                            }
                            try check()
                            let calculation = try call.calculate()
                            if self.responseWindow?.covers(worker) == true { self.cancelWindow() }
                            guard
                                self.state.update(
                                    worker.id, generation: worker.generation,
                                    { current in
                                        current.recordTool(date, calculation: calculation)
                                        if let index = current.readings?.indices.last {
                                            current.readings?[index].followUpWithheld = true
                                        }
                                    })
                            else { throw CancellationError() }
                            guard self.save() else {
                                throw Problem(
                                    "Couldn’t save the tool result. No follow-up request was sent.")
                            }
                            return calculation
                        },
                        openPage: self.pageOpener(
                            for: worker, in: next, input: input, check: { try check() }),
                        readData: { query, date in
                            try Task.checkCancellation()
                            guard !self.away else {
                                throw Problem(
                                    "ChatGPT requested " + query.kind.name
                                        + " while Blot was in the background. Nothing was read. Keep Blot open if you retry.",
                                    recovery: .toolNeedsForeground)
                            }
                            try check()
                            // Consent is checked here, outside the model, and again after the read.
                            @MainActor func allowed() -> [String]? {
                                guard let current = self.state.channels.first(where: { $0.id == next.id }),
                                    current.archived != true
                                else { return nil }
                                return current.deviceData?.allowed(query.kind)
                            }
                            guard let chosen = allowed() else { throw PendingDeviceTool.data(query) }
                            let reading: DeviceDataReading
                            do {
                                reading = try await DeviceDataReader.read(
                                    query, allowed: chosen, from: self.deviceData, now: date)
                            } catch is DeviceDataProblem {
                                throw PendingDeviceTool.data(query)
                            }
                            try Task.checkCancellation()
                            guard !self.away, allowed() == chosen else { throw PendingDeviceTool.data(query) }
                            try check()
                            if self.responseWindow?.covers(worker) == true { self.cancelWindow() }
                            guard
                                self.state.update(
                                    worker.id, generation: worker.generation,
                                    { current in
                                        current.recordTool(date, data: reading.receipt)
                                        if let index = current.readings?.indices.last {
                                            current.readings?[index].followUpWithheld = true
                                        }
                                    })
                            else { throw CancellationError() }
                            guard self.save() else {
                                throw Problem(
                                    "Couldn’t save the tool result. No follow-up request was sent.")
                            }
                            return reading
                        },
                        deliver: { text in
                            change { $0.appendStreamText(text) }
                        })
                    change {
                        $0.completeToolResponse()
                        $0.citePages()
                        if var info = $0.investigation {
                            info.modelPending = false
                            $0.investigation = info
                            $0.coverage = info.coverage(for: $0.evidence)
                            $0.limitedCoverage =
                                ReadOnlyInvestigation.report(for: $0, metadata: info).isPartial
                            $0.phase = $0.limitedCoverage == true ? .partial : .finished
                        } else {
                            $0.phase =
                                (worker.limitedCoverage ?? worker.coverage.contains("Partial"))
                                ? .partial : .finished
                        }
                        $0.note = self.away ? selectedModel + " · Finished while away" : selectedModel
                    }
                }
            } catch {
                if Task.isCancelled { return }
                handle(error)
                let problem = (error as? Problem) ?? (error as? URLError).map(Problem.transport)
                if let diagnostic = problem?.diagnostic {
                    failures[worker.id] = (worker.generation, diagnostic)
                }
                change {
                    $0.phase = .blocked
                    if var info = $0.investigation {
                        info.modelRetryDenied = problem?.retryDenied == true
                        $0.investigation = info
                        $0.coverage = info.coverage(for: $0.evidence)
                    }
                    if let request = error as? PagePermission {
                        $0.pageRequest = request.host ?? "a web page"
                        $0.retryable = true
                        $0.note =
                            "ChatGPT asked to open " + (request.host ?? "a web page")
                            + ". Nothing was opened. Web pages are off in this channel."
                        return
                    }
                    if let pending = error as? PendingDeviceTool {
                        $0.pendingTool = pending
                        $0.retryable = true
                        if let query = pending.query {
                            $0.retryable = false
                            $0.note =
                                "ChatGPT asked to read " + query.kind.name
                                + ". Nothing was read. Choose what this channel may read."
                            return
                        }
                        $0.note =
                            "ChatGPT requested the " + pending.name
                            + " while you were away. Open the thread to prepare a reply."
                        return
                    }
                    let recovery = problem?.recovery
                    if !worker.isWebSearch, let reason = problem?.streamInterruption,
                        recovery == .interrupted, problem?.retryDenied != true
                    {
                        $0.phase = .paused
                        $0.networkPaused = true
                        $0.retryable = true
                        $0.note = $0.pauseNote(reason.rawValue, at: .now)
                        return
                    }
                    // Only offer a review. Login or consent clears the model
                    // above, so a fresh authorized selection is still required.
                    $0.retryable =
                        problem?.retryDenied != true
                        && (recovery == .interrupted || problem?.renewalDeadline != nil
                            || recovery == .contextChanged || recovery == .toolNeedsForeground
                            || recovery == .login || recovery == .consent
                            || recovery == .pause(.limit) || recovery == .pause(.unavailable)
                            || recovery == .pause(.access))
                    $0.note = problem?.message ?? "Connection interrupted. Delivery is uncertain."
                    if problem?.renewalDeadline != nil {
                        $0.note +=
                            $0.currentReading == nil
                            ? " Your request stayed on this iPhone."
                            : " Your device result stayed on this iPhone."
                    } else if recovery == .contextChanged {
                        $0.withholdChangedContext()
                    } else if recovery == .interrupted {
                        if $0.requestWithheld == true {
                            $0.note = "Connection interrupted before sending to OpenAI."
                        } else if problem?.retryDenied == true {
                            $0.note = "OpenAI couldn’t finish this request and advised against retrying it."
                        } else if $0.currentReading != nil {
                            $0.note = $0.toolInterruption
                        } else if !$0.answer.isEmpty {
                            $0.note =
                                "The answer stopped early. You can keep the partial text or review a retry."
                        } else if $0.responseStarted != nil {
                            $0.note =
                                "OpenAI started responding. The connection ended before an answer arrived."
                        }
                    }
                }
            }
            if !Task.isCancelled {
                jobs[worker.id] = nil
                let window = responseWindow
                let covered = window?.covers(worker) == true
                if covered, away, let window,
                    let i = state.channels.firstIndex(where: { $0.id == window.route.channel }),
                    let result = state.channels[i].workers.first(where: { $0.id == worker.id }),
                    result.generation == worker.generation,
                    state.channels[i].muteResults != true || result.phase == .blocked
                        || result.phase == .paused
                {
                    state.channels[i].recordUpdate(worker.id)
                    state.channels[i].unread = state.selected != window.route.channel
                }
                let saved = save()
                if covered, let window {
                    if let remaining = window.remaining(after: worker) {
                        if saved {
                            responseWindow = remaining
                        } else if away {
                            interrupt()
                        } else {
                            cancelWindow()
                        }
                    } else {
                        await finishWindow(window, saved: saved)
                    }
                }
                #if targetEnvironment(simulator)
                    if saved, let archive {
                        SessionMilestone.verifyAnswer(
                            started: worker, in: next.id, state: state, archive: archive,
                            steering: observedSteering, otherDrafts: otherDrafts)
                    }
                #endif
                await checkAlert(after: worker, saved: saved)
            }
        }
    }
}

#if DEBUG
    extension Workspace {
        static var example: Workspace {
            #if os(iOS)
                if ProcessInfo.processInfo.arguments.contains("--investigation-tour") {
                    return investigationExample
                }
            #endif
            if ProcessInfo.processInfo.arguments.contains("--stream-tour") { return Workspace() }
            let prompt = "Why are fewer people starting trials? Just investigate."
            let review = Worker(title: "Checkout review", instructions: [prompt], note: "Reading iOS changes")
            let funnel = Worker(
                title: "Funnel comparison", instructions: [prompt], note: "Checking trial starts")
            var studio = Channel(name: "Studio", pinned: true)
            studio.turns = [Turn(prompt: prompt, workers: [review, funnel])]
            var personal = Channel(name: "Personal", unread: true)
            personal.turns = [
                Turn(
                    prompt: "Library hours?",
                    workers: [
                        Worker(
                            title: "Library", instructions: ["Library hours?"], phase: .finished,
                            answer: "The library closes at six today.")
                    ])
            ]
            var result = Workspace()
            if ProcessInfo.processInfo.arguments.contains("--device-data-tour") {
                let question = "What’s on my week?"
                let start = Date(timeIntervalSince1970: 1_790_000_000)
                var waiting = Worker(
                    title: "Week ahead", instructions: [question], phase: .blocked,
                    note:
                        "ChatGPT asked to read Calendar. Nothing was read. Choose what this channel may read."
                )
                waiting.pendingTool = .data(
                    .events(start: start, end: start + 7 * 86400, capped: false, calendars: nil))
                personal.turns.append(Turn(prompt: question, workers: [waiting]))
                personal.unread = false
                result.channels += [personal]
                result.open(personal.id)
                return result
            }
            result.channels += [studio, personal, Channel(name: "Travel", draft: "Book the early train")]
            if ProcessInfo.processInfo.arguments.contains("--review-updates") {
                result.update(review.id, generation: review.generation) {
                    $0.phase = .finished
                    $0.answer = "The latest checkout adds a confirmation step."
                }
                result.update(funnel.id, generation: funnel.generation) {
                    $0.phase = .blocked
                    $0.note = "Trial figures are missing. Keep the partial findings?"
                }
                result.open(studio.id)
                return result
            }
            if ProcessInfo.processInfo.arguments.contains("--write-tour") { return .writeExample }
            if ProcessInfo.processInfo.arguments.contains("--comparison-tour") {
                var plan = Workspace()
                plan.channels[0].draft = "Where do these plans overlap?"
                for (name, question, answer) in [
                    ("Field notes", "When is the survey?", "We’re counting shorebirds on Saturday at 7 AM."),
                    ("Friends", "What did we decide?", "Meet at the ferry at 8 AM on Saturday."),
                    ("Travel", "How long is the crossing?", "The crossing takes 25 minutes."),
                ] {
                    var source = Channel(name: name, sharingGrant: UUID())
                    let worker = Worker(
                        title: question, instructions: [question], phase: .finished, answer: answer)
                    let turn = Turn(prompt: question, workers: [worker])
                    source.turns = [turn]
                    plan.channels.append(source)
                    if plan.channels[0].references.count < 2 {
                        plan.channels[0].references.append(
                            ResultSummary(origin: source, turn: turn, worker: worker, local: false).link)
                    }
                }
                return plan
            }
            if ProcessInfo.processInfo.arguments.contains("--routine-tour") {
                let ask = "What changed in Studio this week?"
                let worker = Worker(
                    title: "Weekly changes",
                    instructions: [ask, "Only show changes customers can see. Put the screenshots first."],
                    phase: .finished,
                    answer: "Screenshots: the new checkout sheet and the calmer empty state.\n\n"
                        + "• Checkout confirms the plan before payment.\n• Empty channels suggest a first question."
                )
                var routine = Channel(name: "Studio")
                routine.turns = [Turn(prompt: ask, workers: [worker])]
                routine.draft = "Do this every Friday. Only bother me if something changed."
                let now = Date.now
                let week = DateInterval(start: now.addingTimeInterval(-14 * 86_400), duration: 7 * 86_400)
                routine.commitChecks = [
                    CommitCheck(
                        id: UUID(), repo: "example/studio", window: DateInterval(start: week.end, end: now),
                        result: .failed, date: now),
                    CommitCheck(
                        id: UUID(), repo: "example/studio", window: week, result: .unchanged, date: week.end),
                ]
                var plan = Workspace()
                plan.channels.append(routine)
                plan.open(routine.id)
                return plan
            }
            if ProcessInfo.processInfo.arguments.contains("--brief-tour") {
                var finance = Channel(name: "Finance")
                finance.savedItems = [
                    BriefItem(
                        kind: .remit, text: "Keep me ahead of renewals and flag avoidable costs.",
                        shared: true),
                    BriefItem(
                        kind: .commitment, text: "Decide whether to renew the annual studio lease",
                        due: Date.now.addingTimeInterval(10800)),
                    BriefItem(
                        kind: .decision, text: "Keep three months of expenses in reserve.", shared: true),
                    BriefItem(kind: .fact, text: "The landlord offered a monthly option."),
                ]
                var design = Channel(name: "Design")
                design.savedItems = [
                    BriefItem(
                        kind: .remit, text: "Keep our visual direction consistent across the app.",
                        shared: true),
                    BriefItem(
                        kind: .commitment, text: "Review the first-run experience",
                        due: Date.now.addingTimeInterval(3600)),
                    BriefItem(
                        kind: .decision, text: "Use one ink color and let typography carry the hierarchy.",
                        shared: true),
                ]
                let question = "Draft a note to the landlord about the lease."
                let answer = Worker(
                    title: "Lease options",
                    instructions: [question, "Keep it short. Ask about the monthly option first."],
                    updated: .now, phase: .finished,
                    answer:
                        "Hi Alex,\n\nCould you confirm the monthly rate for the studio and how much notice you’d need if we move out? I’d also like to compare it with the annual renewal before deciding.\n\nThanks!",
                    previous: ["Hi Alex, could we discuss the renewal terms for the studio?"],
                    revisions: [
                        RevisionStamp(
                            offset: 0, generation: UUID(), updated: Date.now.addingTimeInterval(-3600),
                            phase: .finished)
                    ])
                finance.turns = [Turn(prompt: question, workers: [answer])]
                result.channels[1].turns[0].workers[1].phase = .blocked
                result.channels[1].turns[0].workers[1].note =
                    "Trial figures are missing. Keep the partial findings?"
                result.channels += [finance, design]
                result.open(finance.id)
                return result
            }
            result.open(studio.id)
            return result
        }
    }

    extension Store {
        /// Fictional Debug tour only. Reads the seeded records through the real
        /// reader and shows its receipt. No model request is made.
        func finishDeviceExample(
            _ route: WorkerRoute, _ worker: Worker, query: DeviceDataQuery, now: Date
        ) async {
            guard let allowed = channel.deviceData?.allowed(query.kind),
                let reading = try? await DeviceDataReader.read(
                    query, allowed: allowed, from: deviceData, now: now)
            else { return }
            _ = edit(route, worker) {
                $0.pendingTool = nil
                $0.recordTool(now, data: reading.receipt)
                $0.completeToolResponse()
                $0.phase = .finished
                $0.note = "Fictional example"
                $0.answer =
                    "Fictional example. You have " + reading.receipt.summary
                    + ". The harbour shorebird survey at North pier is the first one."
            }
        }

        private func streamExample(_ worker: Worker) {
            jobs[worker.id] = Task {
                for line in 1...240 {
                    guard !Task.isCancelled,
                        state.update(
                            worker.id, generation: worker.generation,
                            { current in
                                current.requestWithheld = true
                                current.appendStreamText(
                                    "Field note \(line): The tide was low when the shorebird survey began.\n\n"
                                )
                            })
                    else { return }
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                }
                state.update(worker.id, generation: worker.generation) {
                    $0.phase = .finished
                    $0.note = "Example complete"
                }
                jobs[worker.id] = nil
            }
        }

        func finishExample(_ worker: Worker) {
            state.update(worker.id, generation: worker.generation) {
                $0.phase = .finished
                $0.note = "Review complete"
                $0.coverage = "Jun 12–19 · Pacific time"
                $0.answer =
                    "On Friday, iOS added a second tap to start a trial. I couldn’t verify whether trial starts fell."
                $0.evidence = [
                    Evidence(
                        id: "example", title: "Checkout · Plan selection",
                        url: URL(string: "https://example.org")!)
                ]
            }
            if let funnel = channel.workers.first(where: { $0.title == "Funnel comparison" }) {
                state.update(funnel.id, generation: funnel.generation) {
                    $0.phase = .blocked
                    $0.note = "Analytics access expired"
                }
            }
        }
    }
#endif

/// Switch the entire workspace together. In-flight callbacks retain the old Store
/// and cannot mutate or read the replacement session.
@MainActor final class WorkspaceHub: ObservableObject {
    @Published private(set) var current: Store
    private let defaults: UserDefaults
    private let root: URL?
    private static let key = "activeLocalAccount"

    init(defaults: UserDefaults = .standard, root: URL? = nil) {
        self.defaults = defaults
        self.root = root
        let slot = AccountSlot(id: defaults.string(forKey: Self.key).flatMap { UUID(uuidString: $0) })
        current = Store(localFolder: root, account: Account(slot: slot))
    }

    func reopenHistory() -> Bool {
        guard !current.historyAvailable else { return true }
        let restored = Store(localFolder: root, account: current.account, recovering: true)
        guard restored.historyAvailable else { return false }
        current = restored
        return true
    }

    func activate(_ candidate: Account, afterSignIn: Bool = false) async throws {
        let previous = current
        guard previous.canSwitch, candidate.slot != previous.account.slot,
            try await candidate.status().planLabel != nil, !Task.isCancelled,
            previous === current, previous.canSwitch
        else { throw Problem.login }
        let next = Store(localFolder: root, account: candidate)
        guard next.historyAvailable else { throw Problem("Couldn’t open this account’s local history.") }
        try await next.validateOwner()
        // Reading history and validating its owner both leave time for sign-out.
        guard try await candidate.status().planLabel != nil, previous === current,
            previous.canSwitch, !Task.isCancelled
        else { throw Problem.login }
        guard previous.retire() else { throw Problem("Couldn’t save the current workspace. Check storage.") }
        if afterSignIn { next.activationOwner = next.state.owner }
        defaults.set(candidate.slot.key, forKey: Self.key)
        current = next
    }
}

#if DEBUG || targetEnvironment(simulator) || !os(iOS)
    struct BrowserStatusRetry {
        struct HostUnavailable: Error {}
        // A computer may be offline for the entire wait and still finish
        // the read. Keep the due-time budget independent of early checks.
        private var beforeDue = [1, 3][...]
        private var remaining = [1, 3][...]
        private var waitedForScreen = false
        private var waitedForSchedule = false
        // The independent host collects an open read for up to 120 seconds.
        // Check promptly at first, then leave room for the final receipt.
        private var polls: ArraySlice<TimeInterval> = [1, 2, 4, 8, 8, 8, 8, 8, 12, 15, 15, 15, 15, 15]

        mutating func nextCheck(
            after outcome: SnapshotJob.Outcome, due: Date?, expires: Double,
            now: Date = .now
        ) -> TimeInterval? {
            switch outcome {
            case .scheduled:
                guard let due, due.timeIntervalSince1970 < expires else { return nil }
                if !waitedForSchedule && due > now {
                    waitedForSchedule = true
                    return min(86400, due.timeIntervalSince(now))
                }
            case .running: break
            default: return nil
            }
            guard let delay = polls.popFirst(), now.timeIntervalSince1970 + delay < expires else {
                return nil
            }
            return delay
        }

        // The host bounds inspection to four minutes. Allow for whole-second
        // timestamps and process exit, then ask once about the original job.
        mutating func inspectionDelay(_ screen: BrowserScreen, expires: Double, now: Date = .now)
            -> TimeInterval?
        {
            let check = Double(screen.expires) + 2
            let delay = check - now.timeIntervalSince1970
            guard !waitedForScreen, delay > 0, delay <= 302, check < expires else { return nil }
            waitedForScreen = true
            return delay
        }

        private func transient(_ error: Error) -> Bool {
            if let network = error as? URLError {
                switch network.code {
                case .notConnectedToInternet, .networkConnectionLost, .timedOut,
                    .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                    return true
                default: return false
                }
            }
            return error is HostUnavailable
        }

        // A failed early check must not consume the scheduled wake-up.
        // This shares the same one-shot wait as a successful scheduled GET.
        mutating func retryAtDue(after error: Error, due: Date?, expires: Double, now: Date = .now)
            -> TimeInterval?
        {
            guard transient(error), beforeDue.isEmpty, !waitedForSchedule, let due, due > now,
                due.timeIntervalSince(now) <= 86400
            else { return nil }
            return nextCheck(after: .scheduled, due: due, expires: expires, now: now)
        }

        mutating func delay(after error: Error, due: Date? = nil, expires: Double, now: Date = .now) -> Int? {
            guard transient(error) else { return nil }
            let early = due.map { now < $0 } ?? false
            guard let delay = (early ? beforeDue : remaining).first,
                now.timeIntervalSince1970 + Double(delay) < expires
            else { return nil }
            return early ? beforeDue.removeFirst() : remaining.removeFirst()
        }
    }

    extension Store {
        func recoverableBrowser(in destination: UUID) -> SnapshotJob? {
            guard !locked, !identityMismatch, !tour, !loading, !away,
                let channel = state.channels.first(where: { $0.id == destination }),
                channel.archived != true, channel.snapshotProgress?.preview == nil,
                let job = channel.snapshotJob, job.computer != nil, job.channel == destination,
                job.owner == state.owner
            else { return nil }
            return job
        }

        func recoverBrowser(_ ticket: LocalBrowserGrant.Ticket, in destination: UUID) -> LocalBrowserGrant? {
            guard ticket.allowsRecovery(selected: state.selected),
                let job = recoverableBrowser(in: destination),
                let grant = try? LocalBrowserGrant.restore(ticket, for: job),
                pendingBrowser(grant) == job
            else { return nil }
            return grant
        }

        func pendingBrowser(_ grant: LocalBrowserGrant) -> SnapshotJob? {
            guard !locked, !identityMismatch, !tour,
                let channel = state.channels.first(where: { $0.snapshotJob?.id == grant.id }),
                channel.archived != true, let job = channel.snapshotJob, job.owner == state.owner,
                job.channel == channel.id,
                channel.snapshotProgress?.preview == nil, job.address == grant.url, job.computer == grant.host
            else { return nil }
            return job
        }

        func browserIsReadOnly(_ grant: LocalBrowserGrant) -> Bool {
            grant.readOnly || statusOnlyConnections.contains(grant.connectionID)
        }

        /// A background listener cannot accept DELETE. Only a direct rejection
        /// of this attempt can clear its marker. A later GET proves no such thing.
        func observeBrowserAccess(
            _ grant: LocalBrowserGrant, job: SnapshotJob, request: URLRequest, response: HTTPURLResponse
        ) throws {
            guard job.independent == true, job.computer != nil, pendingBrowser(grant) == job,
                response.url == request.url, response.mimeType == "application/json",
                response.value(forHTTPHeaderField: "Blot-Browser-Access") == "status-only"
            else { return }
            if !browserIsReadOnly(grant) { statusOnlyConnections.insert(grant.connectionID) }
            guard request.httpMethod == "DELETE", response.statusCode == 403,
                let index = state.channels.firstIndex(where: { $0.snapshotJob == job }),
                state.channels[index].snapshotStopPending == job.id
            else { return }
            var next = state
            next.channels[index].snapshotStopPending = nil
            try saveSnapshot(next)
            throw Problem(
                "The computer is sharing status only. Use the job ID on your computer to stop this read.")
        }

        /// Read the reserved job only. A missing acknowledgement never permits
        /// another start. Only status GETs may be retried, twice per phase.
        func followBrowser(
            _ grant: LocalBrowserGrant, job: SnapshotJob, checked: () -> Void = {},
            reconnecting: (Bool) -> Void = { _ in }, waitingForDue: (Date?) -> Void = { _ in }
        ) async throws -> SnapshotJob.Outcome {
            let session = browserSession
            var retry = BrowserStatusRetry()
            while true {
                let result: SnapshotJob.Outcome
                while true {
                    try Task.checkCancellation()
                    guard !away, session == browserSession, pendingBrowser(grant) == job else {
                        throw CancellationError()
                    }
                    do {
                        let status = try await localBrowser(grant, job: job, action: .check)
                        try Task.checkCancellation()
                        checked()
                        reconnecting(false)
                        if case .inspecting(let screen) = status,
                            let wait = retry.inspectionDelay(screen, expires: grant.expires)
                        {
                            try await Task.sleep(for: .seconds(wait))
                            guard !away, let origin = state.channels.first(where: { $0.snapshotJob == job }),
                                origin.snapshotStopPending == nil, origin.snapshotProgress?.screen == screen
                            else { throw CancellationError() }
                            continue
                        }
                        result = status
                        break
                    } catch {
                        try Task.checkCancellation()
                        if let pause = retry.delay(
                            after: error, due: job.scheduledDate, expires: grant.expires)
                        {
                            reconnecting(true)
                            try await Task.sleep(for: .seconds(pause))
                        } else if let pause = retry.retryAtDue(
                            after: error, due: job.scheduledDate, expires: grant.expires)
                        {
                            reconnecting(false)
                            waitingForDue(job.scheduledDate)
                            try await Task.sleep(for: .seconds(pause))
                            try Task.checkCancellation()
                            waitingForDue(nil)
                            reconnecting(true)
                        } else {
                            throw error
                        }
                    }
                }
                guard
                    let delay = retry.nextCheck(after: result, due: job.scheduledDate, expires: grant.expires)
                else { return result }
                try await Task.sleep(for: .seconds(delay))
            }
        }

        /// A request with recovery enabled can start only after both the
        /// read-only key and its matching local reservation are durable.
        func reserveWithRecovery(
            _ grant: LocalBrowserGrant, job: SnapshotJob, question: DraftToSave?,
            save: (LocalBrowserGrant.Ticket) async throws -> Void,
            forget: (SnapshotJob) async -> Void
        ) async throws -> URLRequest {
            let session = browserSession
            let ticket = try grant.ticket(for: job, onAppReturn: true)
            do {
                try await save(ticket)
            } catch {
                throw Problem(
                    "Couldn’t save reconnect access. Nothing started. Try again or turn off Reconnect after closing."
                )
            }
            do {
                try Task.checkCancellation()
                guard !away, session == browserSession else { throw CancellationError() }
                let request = try grant.request(.start, job: job, recoverAfterClose: true)
                try reserveSnapshot(job, question: question)
                return request
            } catch {
                await forget(job)
                throw error
            }
        }

        /// Capture the destination at review time. Commit the receipt before
        /// opening a connection, even if the caller subsequently disappears.
        func localBrowser(
            _ grant: LocalBrowserGrant, job: SnapshotJob, action: LocalBrowserGrant.Action,
            recoverAfterClose: Bool = false, control: (BrowserScreen.Command, BrowserScreen)? = nil,
            question: DraftToSave? = nil
        ) async throws -> SnapshotJob.Outcome {
            var request: URLRequest
            if let (command, screen) = control {
                guard action == .check, pendingBrowser(grant) == job, channel.id == job.channel,
                    channel.snapshotProgress?.screen == screen, channel.snapshotStopPending == nil
                else { throw Problem("Check the current screen in its original channel.") }
                request = try grant.control(command, screen: screen, job: job)
            } else {
                request = try grant.request(action, job: job, recoverAfterClose: recoverAfterClose)
            }
            try Task.checkCancellation()
            guard !locked, !tour, !identityMismatch, state.owner == job.owner else { throw Problem.invalid }
            if action == .start {
                #if os(iOS)
                    if recoverAfterClose {
                        request = try await reserveWithRecovery(
                            grant, job: job, question: question,
                            save: { try await BrowserTickets.shared.save($0) },
                            forget: { _ = await BrowserTickets.shared.forget($0) })
                    } else {
                        try reserveSnapshot(job, question: question)
                    }
                #else
                    try reserveSnapshot(job, question: question)
                #endif
            } else {
                guard let index = state.channels.firstIndex(where: { $0.id == job.channel }),
                    state.channels[index].snapshotJob == job
                else { throw Problem("Check this page in the original channel.") }
                if action == .stop {
                    guard !browserIsReadOnly(grant), pendingBrowser(grant) == job else {
                        throw Problem("Check this job on your computer.")
                    }
                    guard state.channels[index].snapshotStopPending == nil else {
                        throw Problem("Check the earlier stop request before trying again.")
                    }
                    // A failed or lost DELETE response must survive relaunch.
                    // Recovery only checks status, never repeats the stop.
                    var next = state
                    next.channels[index].snapshotStopPending = job.id
                    try saveSnapshot(next)
                }
            }
            if let (command, screen) = control, command == .finish {
                try beginHandback(job, screen: screen)
            }
            let handback = state.channels.first(where: { $0.snapshotJob == job })?.snapshotProgress?.handback
            let session = browserSession
            let (data, response) = try await LocalBrowserGrant.receive(request, limit: Passage.snapshotLimit)
            try Task.checkCancellation()
            guard session == browserSession else { throw CancellationError() }
            guard let http = response as? HTTPURLResponse, http.url == request.url,
                http.mimeType == "application/json"
            else { throw Problem.invalid }
            try observeBrowserAccess(grant, job: job, request: request, response: http)
            if request.httpMethod == "GET", http.statusCode == 503,
                http.value(forHTTPHeaderField: "Retry-After") == nil
            {
                throw BrowserStatusRetry.HostUnavailable()
            }
            guard http.statusCode == (action == .start ? 202 : 200)
            else { throw Problem("The host couldn’t confirm this job. Check the same job again.") }
            let result = try recordSnapshot(job, response: data, status: http.statusCode, handback: handback)
            #if os(iOS)
                if job.computer != nil, pendingBrowser(grant) == nil {
                    await BrowserTickets.shared.forget(job)
                }
            #endif
            return result
        }
    }
#endif

#if !os(iOS)
    extension Store {
        /// Portable builds have no EventKit. Checks inject their own records.
        static var systemDeviceData: any DeviceDataSource {
            StaticDeviceData(denied: [.calendar, .reminders])
        }
    }
#endif
