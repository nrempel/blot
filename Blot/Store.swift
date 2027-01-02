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
    @Published var incoming: SharedItem?
    @Published var state: Workspace {
        didSet {
            if !editingDraft { attentionTranscript = nil }
        }
    }
    private var editingDraft = false
    private var attentionTranscript: Attention.Transcript?

    func attention(at now: Date) -> Attention {
        let transcript = attentionTranscript ?? Attention.Transcript(state)
        attentionTranscript = transcript
        return Attention(state, at: now, transcript: transcript)
    }
    @Published var issue: String?
    @Published var acceptedTurn: UUID?
    @Published var creationFeedback = 0
    @Published var voiceStopFeedback = 0
    @Published private(set) var decisionFeedback = 0
    var decisionFeedbackActive = false
    private var reportedDecisions = Set<UUID>()
    private var liftedTurn: UUID?

    func recordDecisionArrival(_ attempt: Worker, in channelID: UUID) {
        guard attempt.phase == .running,
            let origin = state.channels.first(where: { $0.id == channelID }),
            let worker = origin.liveTurns.lazy.flatMap(\.workers).first(where: { $0.id == attempt.id }),
            worker.generation == attempt.generation,
            worker.phase == .blocked || worker.phase == .paused
        else { return }
        reportDecision(worker.generation)
    }

    func recordWriteDecision(_ id: UUID) {
        guard state.write(id)?.needsDecision == true else { return }
        reportDecision(id)
    }

    private func reportDecision(_ id: UUID) {
        guard reportedDecisions.insert(id).inserted, decisionFeedbackActive, !away else { return }
        decisionFeedback += 1
    }

    func takeMessageLift(_ id: UUID) -> Bool {
        guard acceptedTurn == id, liftedTurn != id else { return false }
        liftedTurn = id
        return true
    }
    // Never archive provider request IDs. One task failing must not displace
    // another task’s recovery details.
    @Published var failures: [UUID: (generation: UUID, diagnostic: RequestDiagnostic)] = [:]

    func diagnostic(for worker: Worker) -> RequestDiagnostic? {
        guard let failure = failures[worker.id], failure.generation == worker.generation else { return nil }
        return failure.diagnostic
    }

    @Published var pendingReview: ReplyReview?
    @Published var draftReview: DraftReview?
    @Published var direction: DraftDirection?
    @Published var readingFile = false
    #if targetEnvironment(simulator)
        private var observedSteering: SteeringCheck?
    #endif
    var fileSelection: (id: UUID, channel: UUID, owner: UUID?)?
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
    @Published var modelCheckIssue: Problem?
    var checkingModels: Bool { loading && catalogTask != nil }
    var planReady: Bool { canRequest && !models.isEmpty && !tour && !sourceTour && !testServerMode }

    // The session owns the persisted deadline. Wake only the interface when
    // the wait ends. Never start a request from the timer.
    @Published private(set) var renewalDeadline: Date?
    private var renewalTimer: Task<Void, Never>?

    func waitForRenewal(until deadline: Date?) {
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
    @Published var identityMismatch = false
    @Published var loading = false
    var startedForegroundAccountLoad = false
    var localAccountIssue: String?
    let account: Account
    let tour: Bool
    #if DEBUG
        static func isTourLaunch(_ arguments: [String]) -> Bool {
            arguments.contains("--tour") || arguments.contains("--personal-tour")
        }

    #endif
    var personalTour: Bool {
        #if DEBUG
            tour && ProcessInfo.processInfo.arguments.contains("--personal-tour")
        #else
            false
        #endif
    }
    /// Calendar and Reminders. Replaced by fictional records in checks and Debug tours.
    var deviceData: any DeviceDataSource = Store.systemDeviceData
    #if DEBUG
        let testServer: FakeResponses?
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
    var testingDrafts = false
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

    var proactive = ProactiveDesk()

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

    func clearPublicChange(_ id: UUID?) {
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
            channel.onReturn?.alert = nil
            clearPublicChange(channel.repositoryCheck?.id)
            resultAlerts = resultAlerts.filter { $0.value.channel != state.selected }
        }
        save()
        Task { await reconcileProactiveUpdates() }
    }

    func cancelAttemptOptions(for workers: Set<UUID>) {
        for id in workers { continuedRuns.removeValue(forKey: id)?.finish(false) }
        guard !resultAlerts.isEmpty else { return }
        resultAlerts = resultAlerts.filter { workers.isDisjoint(with: $0.value.attempts.keys) }
    }

    func checkAlert(after worker: Worker, saved: Bool) async {
        var suppressed = Set<UUID>()
        if let alert = resultAlerts.values.first(where: { $0.attempts[worker.id] == worker.generation }) {
            let outcome = alert.outcome(in: state)
            if outcome != .waiting {
                resultAlerts[alert.id] = nil
                if saved, case .deliver(let notice) = outcome,
                    let origin = state.channels.first(where: { $0.id == alert.channel }),
                    notice.needsReview || origin.alerts != .whenItNeedsMe,
                    claimExplicitResultAlert(in: origin, turnID: alert.id)
                {
                    suppressed.insert(alert.id)
                    do {
                        try await postResult(notice)
                    } catch {
                        issue = "Couldn’t deliver a result alert. Check Channels for updates."
                    }
                }
            }
        }
        if saved {
            await reconcileProactiveUpdates(inBackground: away, suppressedTurns: suppressed)
        }
    }

    private func claimExplicitResultAlert(in origin: Channel, turnID: UUID) -> Bool {
        guard origin.alerts?.isEnabled == true, let turn = origin.liveTurns.first(where: { $0.id == turnID })
        else { return true }
        let now = proactive.now()
        guard !quietHours.isQuiet(at: now) else { return false }
        return proactive.scheduler.claimAssignmentAlert(channelID: origin.id, turn: turn, now: now)
    }

    var returnPass: Task<Void, Never>?
    var publicHistoryRetryAt: Date?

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

    var repositoryJobs = [UUID: Task<Void, Never>]()
    var jobs = [UUID: Task<Void, Never>]()
    var investigationGenerations = Set<UUID>()
    var pages = PageReader.system
    /// Page reads in progress, by worker, so turning pages off can end them.
    private var pageJobs = [UUID: Task<PageOutcome, Error>]()
    private var continuedRuns = [UUID: ContinuedProcessingRun]()
    var hasContinuedWork: Bool { !continuedRuns.isEmpty }
    var onContinuedProcessingExpiring: ((UUID) -> Void)?
    var continuedBundleID = Bundle.main.bundleIdentifier ?? ""
    var submitContinuedRun: (ContinuedProcessingRun) -> Bool = { run in
        #if os(iOS)
            SystemContinuedProcessing.shared.submit(run)
        #else
            false
        #endif
    }
    var away = false
    var wasInBackground: Bool { away }
    /// Decisions about actions outside Blot. Off unless this build has its own GitHub registration.
    private(set) lazy var writes: WriteDesk = {
        var capability: WriteCapability?
        #if DEBUG
            capability = .tour(tour)
        #endif
        capability = capability ?? .github(demo: tour) { [weak self] in self?.publisher }
        return WriteDesk(
            capability: capability, read: { [weak self] in self?.state ?? Workspace() },
            change: { [weak self] id, change in self?.state.changeWrite(id, change) },
            persist: { [weak self] in self?.save() ?? false })
    }()
    private var pendingSave: Task<Void, Never>?
    private var writing = false
    private(set) var dirty = false
    var checkpoint: UInt64 = 0
    #if targetEnvironment(simulator) || !os(iOS)
        var recordCatalogMilestone: (SessionMilestone) -> Void = { $0.record() }
    #endif
    var catalogTask: Task<Void, Never>?
    var locked = false
    private(set) var recoveryReport: Archive.RecoveryReport?
    private var selectedIndex = 0
    #if DEBUG || targetEnvironment(simulator) || !os(iOS)
        var browserSession = UUID()
        @Published var statusOnlyConnections = Set<UUID>()
    #endif

    init(
        localFolder: URL? = nil, account: Account = Account(), recovering: Bool = false,
        microsoft: MicrosoftAccounts = .device, google: GoogleAccounts = .device, localArchive: Archive? = nil
    ) {
        self.account = account
        self.microsoft = microsoft
        self.google = google
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            let testID = ProcessInfo.processInfo.environment["BLOT_UI_TEST"].flatMap(UUID.init(uuidString:))
            testServer = FakeResponses(arguments)
            testFolderID = arguments.contains("--fake-responses") ? (testID ?? Self.anonymousTestFolder) : nil
            if testServer != nil, arguments.contains("--device-data-tour") {
                deviceData = StaticDeviceData.fictional
            }
            let personalTour = arguments.contains("--personal-tour")
            if testFolderID == nil && Self.isTourLaunch(arguments) {
                tour = true
                archive = nil
                if personalTour {
                    state = .personalExample
                } else {
                    state = arguments.contains("--perf-500") ? .performanceExample : .example
                }
                if ProcessInfo.processInfo.arguments.contains("--device-data-tour") {
                    deviceData = StaticDeviceData.fictional
                }
                if arguments.contains("--plan-limit-tour") || arguments.contains("--plan-access-tour") {
                    // Synthetic pause for visual checks. No account or request exists.
                    state.planPause = arguments.contains("--plan-access-tour") ? .ineligible : .limit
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
        let disk = localArchive ?? Archive(file: folder.appending(path: "workspace.json"))
        archive = disk
        do {
            #if DEBUG
                if testingDrafts, arguments.contains("--perf-500-archive"),
                    !FileManager.default.fileExists(atPath: folder.appending(path: "workspace.json").path)
                {
                    try disk.save(.performanceExample)
                }
            #endif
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
        proactive.scheduler.markExistingWorkSeen(in: state)
        #if DEBUG && targetEnvironment(simulator)
            if !testServerMode && StreamFixture.enabled {
                accountStatus = .enabled("Synthetic stream test")
                models = [Model(slug: "synthetic-model", displayName: "Synthetic model", visibility: "list")]
            }
        #endif
        onContinuedProcessingExpiring = { [weak self] generation in
            Task { [weak self] in
                _ = await self?.handleContinuedProcessingExpiration(runID: generation)
            }
        }
        Task { await refreshMicrosoft() }
        Task { await refreshGoogle() }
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
            ready: check,
            bound: { [weak self] in
                gate.isOpen && self?.state.channels.first { $0.id == channel }?.microsoft == account
            },
            record: { [weak self] receipt, _ in
                guard let self else { throw CancellationError() }
                guard self.state.update(worker.id, generation: worker.generation, { $0.recordRead(receipt) })
                else { throw CancellationError() }
                guard self.save() else {
                    throw Problem("Couldn’t save the read receipt. No follow-up request was sent.")
                }
                self.continuedRuns[worker.id]?.advance(.tool)
            })
    }

    // Google Calendar. Tokens stay in Keychain. The workspace keeps only
    // which local account identifier a channel may read.
    let google: GoogleAccounts
    @Published private(set) var googleAccounts = [GoogleAccount]()
    @Published private(set) var googleBusy = false
    private struct GoogleGate {
        let account: UUID
        let channel: UUID
        /// Gmail and Calendar are bound apart, so each read ends with its own binding.
        var mail = false
        /// Held by the request’s connector, so it ends with the request.
        weak var gate: ConnectorGate?
    }
    private var googleGates = [GoogleGate]()
    var googleConfigured: Bool { google.client != nil }
    var googleTestServer: Bool { google.testServer != nil }

    /// The connected account this channel is bound to, if any.
    func googleAccount(for channel: Channel) -> GoogleAccount? {
        googleAccounts.first { $0.id == channel.google && $0.connected && $0.calendar }
    }

    /// True while the draft names Google Calendar and this channel reads
    /// no Google account. False for ordinary chat.
    var googleOffer: Bool {
        googleConfigured && !tour && state.owner != nil && channel.googleDeclined != true
            && googleAccount(for: channel) == nil && GoogleOffer.matches(channel.draft)
    }

    func declineGoogleOffer() { channel.googleDeclined = true }

    func refreshGoogle() async {
        let owner = state.owner
        let saved = (try? await google.accounts(owner: owner)) ?? []
        guard state.owner == owner else { return }
        googleAccounts = saved
    }

    /// Signs in through `open`, the system browser sheet, and binds a new
    /// account to `channel`. Returns what to tell the person on failure.
    func connectGoogle(
        reconnecting: UUID? = nil, channel: UUID?, mail: Bool? = nil,
        open: (URL, String) async throws -> String
    ) async -> String? {
        guard !googleBusy else { return nil }
        googleBusy = true
        defer { googleBusy = false }
        // Sign-ins belong to one ChatGPT workspace. Without one there is nowhere to keep them.
        guard let owner = state.owner else { return GoogleFailure.unavailable.localizedDescription }
        do {
            let attempt = try await google.begin(reconnecting: reconnecting, owner: owner, mail: mail)
            let callback: String
            do { callback = try await open(attempt.url, attempt.client.scheme) } catch {
                await google.abandon(attempt)
                throw GoogleFailure.denied
            }
            let account = try await google.finish(attempt, callback: callback, owner: owner)
            await refreshGoogle()
            if let channel, state.owner == owner {
                if mail == true {
                    bindGmail(account.id, to: channel)
                } else {
                    bindGoogle(account.id, to: channel)
                }
            }
            return nil
        } catch {
            await refreshGoogle()
            return (error as? GoogleFailure)?.localizedDescription
                ?? GoogleFailure.unavailable.localizedDescription
        }
    }

    /// Chooses which account this channel reads. Nil turns reads off here.
    func bindGoogle(_ account: UUID?, to channel: UUID) {
        guard let index = state.channels.firstIndex(where: { $0.id == channel }),
            account == nil || googleAccounts.contains(where: { $0.id == account })
        else { return }
        closeGoogleGates { $0.channel == channel && $0.account != account && !$0.mail }
        state.channels[index].google = account
        if account != nil { state.channels[index].googleDeclined = nil }
        save()
    }

    /// Stops reads in progress, unbinds every channel, erases the sign-in
    /// from Keychain and then asks Google to revoke it.
    func disconnectGoogle(_ account: UUID) async -> String? {
        closeGoogleGates { $0.account == account }
        for index in state.channels.indices {
            if state.channels[index].google == account { state.channels[index].google = nil }
            if state.channels[index].gmail == account { state.channels[index].gmail = nil }
        }
        save()
        var failure: String?
        do {
            if try await !google.disconnect(account) {
                failure =
                    "Removed from this iPhone. Google didn’t confirm that access ended, so remove Blot in your Google Account."
            }
        } catch {
            failure = "Couldn’t remove the sign-in from Keychain. Try again."
        }
        await refreshGoogle()
        return failure
    }

    private func closeGoogleGates(where match: (GoogleGate) -> Bool) {
        for entry in googleGates where match(entry) { entry.gate?.close() }
        googleGates.removeAll { $0.gate?.isOpen != true }
    }

    /// The reads one request may use: only the account bound to its channel.
    private func googleToolbox(
        for worker: Worker, in channel: UUID, check: @escaping @MainActor () throws -> Void
    ) async -> ConnectorToolbox? {
        guard let account = state.channels.first(where: { $0.id == channel })?.google,
            let saved = try? await google.account(account, owner: state.owner), saved.connected,
            saved.calendar
        else { return nil }
        let gate = ConnectorGate()
        googleGates.removeAll { $0.gate == nil }
        googleGates.append(GoogleGate(account: account, channel: channel, gate: gate))
        let zone = TimeZone.current
        let connector = Connector(
            entry: .google,
            server: GoogleCalendar(
                account: account, accounts: google, send: google.calendar, zone: zone,
                allowed: { gate.isOpen }),
            allowed: { gate.isOpen })
        return await ConnectorToolbox.google(
            connector, today: ConnectorToolbox.today(Date(), in: zone), zone: zone.identifier,
            ready: { [weak self] in
                guard let self else { throw CancellationError() }
                guard !self.away else {
                    throw Problem(
                        "ChatGPT requested Google Calendar while Blot was in the background. Nothing was read. Keep Blot open if you retry.",
                        recovery: .toolNeedsForeground)
                }
                try check()
            },
            bound: { [weak self] in
                gate.isOpen && self?.state.channels.first { $0.id == channel }?.google == account
            },
            record: { [weak self] receipt, _ in
                guard let self else { throw CancellationError() }
                guard self.state.update(worker.id, generation: worker.generation, { $0.recordRead(receipt) })
                else { throw CancellationError() }
                guard self.save() else {
                    throw Problem("Couldn’t save the read receipt. No follow-up request was sent.")
                }
                self.continuedRuns[worker.id]?.advance(.tool)
            })
    }

    // Gmail, only in a build whose own Google client turned it on. It
    // shares the Google sign-in and is bound to a channel on its own.
    var gmailConfigured: Bool { google.client?.mail == true }

    /// The connected account whose Gmail this channel may read, if any.
    func gmailAccount(for channel: Channel) -> GoogleAccount? {
        guard gmailConfigured else { return nil }
        return googleAccounts.first { $0.id == channel.gmail && $0.connected && $0.mail }
    }

    /// True while the draft names Gmail and this channel reads none.
    var gmailOffer: Bool {
        gmailConfigured && !tour && state.owner != nil && channel.gmailDeclined != true
            && gmailAccount(for: channel) == nil && GmailOffer.matches(channel.draft)
    }

    func declineGmailOffer() { channel.gmailDeclined = true }

    /// Chooses whose Gmail this channel reads. Nil turns Gmail off here.
    func bindGmail(_ account: UUID?, to channel: UUID) {
        guard let index = state.channels.firstIndex(where: { $0.id == channel }),
            account == nil || googleAccounts.contains(where: { $0.id == account && $0.mail })
        else { return }
        closeGoogleGates { $0.channel == channel && $0.account != account && $0.mail }
        state.channels[index].gmail = account
        if account != nil { state.channels[index].gmailDeclined = nil }
        save()
    }

    /// The Gmail reads one request may use: only the account bound to its channel.
    private func gmailToolbox(
        for worker: Worker, in channel: UUID, check: @escaping @MainActor () throws -> Void
    ) async -> ConnectorToolbox? {
        guard gmailConfigured, let account = state.channels.first(where: { $0.id == channel })?.gmail,
            let saved = try? await google.account(account, owner: state.owner), saved.connected, saved.mail
        else { return nil }
        let gate = ConnectorGate()
        googleGates.removeAll { $0.gate == nil }
        googleGates.append(GoogleGate(account: account, channel: channel, mail: true, gate: gate))
        let connector = Connector(
            entry: .gmail,
            server: Gmail(
                account: account, accounts: google, send: google.calendar, allowed: { gate.isOpen }),
            allowed: { gate.isOpen })
        return await ConnectorToolbox.gmail(
            connector,
            ready: { [weak self] in
                guard let self else { throw CancellationError() }
                guard !self.away else {
                    throw Problem(
                        "ChatGPT requested Gmail while Blot was in the background. Nothing was read. Keep Blot open if you retry.",
                        recovery: .toolNeedsForeground)
                }
                try check()
            },
            bound: { [weak self] in
                gate.isOpen && self?.state.channels.first { $0.id == channel }?.gmail == account
            },
            record: { [weak self] receipt, _ in
                guard let self else { throw CancellationError() }
                self.continuedRuns[worker.id]?.advance(.tool)
                guard self.state.update(worker.id, generation: worker.generation, { $0.recordRead(receipt) })
                else { throw CancellationError() }
                guard self.save() else {
                    throw Problem("Couldn’t save the read receipt. No follow-up request was sent.")
                }
            })
    }

    func resolvedSelectedIndex() -> Int {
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
            editingDraft = true
            state.channels[i].draft = newValue
            editingDraft = false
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

    func scheduleSave() {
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
                    let changedWhileWriting = self.dirty
                    if !success && self.checkpoint == revision {
                        self.dirty = true
                        self.issue = "Changes couldn’t be saved. Check available storage."
                    }
                    if changedWhileWriting { self.scheduleSave() }
                }
            }
        }
    }

    @discardableResult func save() -> Bool { checkpointState(state) }
    func saveSoon() { scheduleSave() }

    /// Replaced before first use by the app and by tests.
    var computerServices: ComputerCenter.Services?
    private(set) lazy var computers: ComputerCenter? = computerServices.map {
        ComputerCenter(store: self, services: $0)
    }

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

    func checkpointState(_ candidate: Workspace) -> Bool {
        checkpoint &+= 1
        dirty = false
        pendingSave?.cancel()
        pendingSave = nil
        guard !locked else { return false }
        do {
            try archive?.save(candidate)
            scheduleProactiveReconcile()
            return true
        } catch {
            dirty = true
            issue = "Changes couldn’t be saved. Check available storage."
            return false
        }
    }

    /// The fictional tour shows the routine proposal without scheduling anything.
    var tourRoutine: RecurringRevisit? {
        guard tour, let latest = channel.turns.last(where: { !$0.isComposerProposal }) else { return nil }
        let sample = Revisit(owner: state.owner, channel: channel.id, name: channel.name, turn: latest)
        return RecurringRevisit(sample: sample, draft: channel.draft)
    }

    var dueAlertSession = UUID()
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

    var reading: WorkerRoute?
    var reviewingUpdates: UUID?

    // The account picker finishes authorization before SwiftUI presents the new store.
    // Consume this once, on the first load of that workspace. Never persist it.
    var activationOwner: UUID?

    func availableModel(in channel: Channel) -> Model? {
        guard let slug = channel.selectedModel else { return models.first }
        return models.first { $0.slug == slug }
    }

    func reviewModel(in channel: Channel) -> ModelReview {
        ModelReview(selected: channel.selectedModel, catalog: channel.selectedModel == nil ? models : [])
    }

    private func continues(_ worker: Worker) -> Bool {
        continuedRuns[worker.id]?.request.runID == worker.generation
    }

    private func startContinuedRun(_ worker: Worker, in channel: UUID) {
        guard !away, !locked, !suspended, !identityMismatch, !tour, !sourceTour, !worker.isWebSearch,
            label != nil
        else { return }
        #if DEBUG && targetEnvironment(simulator)
            let verify = StreamFixture.verifiesContinuedProcessing
        #else
            let verify = false
        #endif
        guard verify || (!testingDrafts && !testServerMode) else { return }
        let request = ContinuedProcessingRequest(bundleID: continuedBundleID, runID: worker.generation)
        let run = ContinuedProcessingRun(request: request) { [weak self] in
            self?.expireContinuedRun(worker, in: channel)
        }
        if submitContinuedRun(run) { continuedRuns[worker.id] = run }
    }

    private func expireContinuedRun(_ worker: Worker, in channel: UUID) {
        guard continues(worker) else { return }
        continuedRuns[worker.id] = nil
        jobs.removeValue(forKey: worker.id)?.cancel()
        guard let i = state.channels.firstIndex(where: { $0.id == channel }),
            state.channels[i].workers.contains(where: {
                $0.generation == worker.generation && $0.phase == .running
            })
        else { return }
        state.channels[i].pauseRunning(worker: worker.id, background: away ? Date() : nil)
        if save() { onContinuedProcessingExpiring?(worker.generation) }
    }

    private func continuedNotice(_ worker: Worker, in channel: UUID) -> ResultAlert.Notice? {
        guard away, !locked, !identityMismatch,
            let origin = state.channels.first(where: { $0.id == channel }),
            origin.muteResults != true, origin.archived != true,
            let turn = origin.liveTurns.first(where: {
                $0.workers.contains { $0.generation == worker.generation }
            }),
            let result = turn.workers.first(where: { $0.generation == worker.generation }),
            [.finished, .partial, .blocked].contains(result.phase)
        else { return nil }
        let needsReview = result.phase != .finished
        let alerts = origin.alerts ?? .inBlotOnly
        guard alerts.allows(kind: needsReview ? .needsYou : .resultReady),
            !quietHours.isQuiet(at: proactive.now())
        else { return nil }
        return .init(turn: turn.id, attempt: worker.generation, needsReview: needsReview)
    }

    func enterBackground() {
        away = true
        let allowed = suspended || identityMismatch || locked ? [] : Set(continuedRuns.keys)
        if !pauseExcept(allowed), !allowed.isEmpty { interrupt() }
    }

    func enterForeground() {
        guard away else { return }
        away = false
        save()
    }

    @discardableResult func interrupt() -> Bool { pauseExcept([]) }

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
        let saved = save()
        for id in Array(continuedRuns.keys) where !allowed.contains(id) {
            continuedRuns.removeValue(forKey: id)?.finish(false)
        }
        return saved
    }

    func stop(_ worker: Worker) {
        stopReceiving([worker])
    }

    func setAlwaysKeepGoing(_ enabled: Bool) {
        let next: Bool? = enabled ? true : nil
        guard state.alwaysKeepGoing != next else { return }
        state.alwaysKeepGoing = next
        save()
    }

    func stopWorkerForHandoff(_ workerID: UUID) {
        cancelAttemptOptions(for: [workerID])
        jobs.removeValue(forKey: workerID)?.cancel()
    }

    func isWorkerStopped(_ workerID: UUID, generation: UUID? = nil) -> Bool {
        for channel in state.channels {
            for turn in channel.turns {
                if let worker = turn.workers.first(where: { $0.id == workerID }) {
                    if let generation, worker.generation != generation { return true }
                    return worker.phase == .stopped
                }
            }
        }
        return false
    }

    func markWorkerHandedOff(_ workerID: UUID, generation: UUID? = nil, taskID: UUID) {
        for c in state.channels.indices {
            for t in state.channels[c].turns.indices {
                if let w = state.channels[c].turns[t].workers.firstIndex(where: { $0.id == workerID }) {
                    if let generation, state.channels[c].turns[t].workers[w].generation != generation {
                        return
                    }
                    state.channels[c].turns[t].workers[w].handoffTask = taskID
                    state.channels[c].turns[t].workers[w].phase = .stopped
                    state.channels[c].turns[t].workers[w].note = "Handed off to OpenAI."
                    save()
                    return
                }
            }
        }
    }

    func restoreWorkerPaused(
        _ workerID: UUID, generation: UUID? = nil, note: String, handoffTask: UUID? = nil
    ) {
        for c in state.channels.indices {
            for t in state.channels[c].turns.indices {
                if let w = state.channels[c].turns[t].workers.firstIndex(where: { $0.id == workerID }) {
                    if let generation, state.channels[c].turns[t].workers[w].generation != generation {
                        return
                    }
                    state.channels[c].turns[t].workers[w].phase = .paused
                    state.channels[c].turns[t].workers[w].note = note
                    if let handoffTask {
                        state.channels[c].turns[t].workers[w].handoffTask = handoffTask
                    }
                    save()
                    return
                }
            }
        }
    }

    func clearWorkerHandoff(for taskID: UUID) {
        for c in state.channels.indices {
            for t in state.channels[c].turns.indices {
                if let w = state.channels[c].turns[t].workers.firstIndex(where: { $0.handoffTask == taskID })
                {
                    state.channels[c].turns[t].workers[w].handoffTask = nil
                    save()
                    return
                }
            }
        }
    }

    /// Entry point wired to `onContinuedProcessingExpiring` when iOS is about to stop
    /// an unfinished task. Hands off to OpenAI only when "Always keep going" is on,
    /// an API key is saved, and there is no ChatGPT plan pause. With the switch off,
    /// leaves the default paused state untouched.
    @discardableResult
    func handleContinuedProcessingExpiration(runID: UUID) async -> Bool {
        var matchedChannel: UUID?
        var matchedWorker: Worker?
        for channel in state.channels {
            for turn in channel.turns {
                if let worker = turn.workers.first(where: { $0.generation == runID || $0.id == runID }) {
                    guard worker.phase == .running || worker.phase == .paused else { return false }
                    matchedChannel = channel.id
                    matchedWorker = worker
                    break
                }
                if turn.id == runID,
                    let worker = turn.workers.first(where: {
                        ($0.phase == .running || $0.phase == .paused) && $0.handoffTask == nil
                    })
                {
                    matchedChannel = channel.id
                    matchedWorker = worker
                    break
                }
            }
            if matchedWorker != nil { break }
        }
        guard let channelID = matchedChannel, let worker = matchedWorker else { return false }

        // Never fall back to the API key on ChatGPT plan limits or pauses, when the opt-in switch is off,
        // or when the worker relies on local attachments/passages/repos that wouldn't be sent.
        guard state.requestPause == nil, state.keepGoingAutomatically,
            worker.canHandOffToOpenAI(allowPaused: true), let computers, computers.hasSavedKey
        else {
            if worker.phase == .running {
                stopWorkerForHandoff(worker.id)
                restoreWorkerPaused(worker.id, note: "Paused when iOS ended background time.")
            }
            return false
        }
        return await computers.handoffWorker(worker.id, in: channelID, allowPaused: true)
    }

    func stop(_ scope: AssignmentStop) {
        guard let remaining = scope.remaining(in: channel) else {
            issue = "The active tasks changed. Check the request again. Nothing was stopped."
            return
        }
        guard !remaining.isEmpty else {
            issue = "No tasks can still be stopped for this request."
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
            let current = next.update(
                worker.id, generation: worker.generation, allowPaused: !keepVoiceContext
            ) {
                $0.phase = .stopped
                $0.note = $0.stoppedNotice
                $0.voiceInterruptedContext = keepVoiceContext ? true : nil
            }
            if current { cancelled.append(worker.id) }
        }
        guard !cancelled.isEmpty else { return }
        state = next
        cancelReceiving(cancelled)
        save()
    }

    private func cancelReceiving(_ cancelled: [UUID]) {
        cancelAttemptOptions(for: Set(cancelled))
        for id in cancelled {
            jobs.removeValue(forKey: id)?.cancel()
            computers?.stopHandoff(for: id)
        }
    }

    @Published var docsChecks = [UUID: Task<Void, Never>]()

    var docsPass: Task<Void, Never>?

    static var systemBackground: Bool {
        #if os(iOS)
            ReminderDelegate.inBackground
        #else
            false
        #endif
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
    func edit(_ route: WorkerRoute, _ worker: Worker, _ change: (inout Worker) -> Void) -> Bool {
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
            worker.generation == option.generation, worker.canStop
        else {
            issue = "That task can no longer be stopped as selected. Nothing was stopped."
            return
        }
        channel.draft = ""
        channel.address(nil)
        stop(worker)
    }

    var canRequest: Bool {
        canRequest(in: channel)
    }

    func canRequest(in channel: Channel) -> Bool {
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
    func preserveBeforeReview() -> Bool {
        guard save() else {
            scheduleSave()
            return false
        }
        return true
    }

    func submitReply(_ route: WorkerRoute, generation: UUID) {
        submitReply(route, generation: generation, directionScope: nil)
    }

    func submitReply(_ route: WorkerRoute, generation: UUID, directionScope: Channel?) {
        guard let current = route.resolve(in: channel), current.generation == generation else {
            issue = "This task changed. Review the latest answer before replying."
            return
        }
        if Channel.isStop(channel.reply(to: current.id)) {
            guard current.canStop else {
                issue = "That task can no longer be stopped."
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

    func checkMissing(_ kind: DeviceDataKind, for worker: Worker, at route: WorkerRoute) {
        guard !tour, !sourceTour, canRequest, pendingReview == nil, draftReview == nil, direction == nil,
            route.resolve(in: channel) == worker
        else { return }
        var next = channel
        guard let planned = next.checkMissing(kind, for: worker, in: route.turn) else {
            issue = "Finish your reply before checking " + kind.name + "."
            return
        }
        dispatch([planned], in: next)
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
            issue =
                "An earlier answer changed or is no longer shared. Use Edit a copy to choose answers again."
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
                    ? "No tasks can be stopped in this channel." : "That task can no longer be stopped."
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

    func sendDraft(review: DraftReview? = nil, choices: RequestChoices = .init()) {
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
            allowSecondTool: review != nil && choices.allowSecondTool,
            includeWriting: review == nil && channel.target == nil)
        if channel.turns.last?.id == assignment.id { acceptedTurn = assignment.id }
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

    func dispatch(
        _ workers: [Worker], in next: Channel, review: ReplyReview? = nil, draftScope: Channel? = nil,
        allowSecondTool: Bool = false, includeWriting: Bool = false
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
                worker, in: next, review: review, draftScope: draftScope,
                allowSecondTool: allowSecondTool, userInitiated: true, includeWriting: includeWriting)
        }
    }

    /// Declined channels never see the tool. An unanswered channel sees it
    /// so the first request can ask inline. Permission is read from the
    /// live channel before the fetch and again before the text is used.
    private func pageOpener(
        for worker: Worker, in channel: Channel, input: [[String: String]], history: [Worker],
        check: @escaping () throws -> Void
    ) -> (@MainActor (String, Date) async throws -> PageOutcome)? {
        guard channel.webPages != false else { return nil }
        // Only addresses the person wrote or attached. Retrieved evidence
        // such as GitHub titles is written by other people.
        // Text left out of this request does not count either.
        let written = Set(
            channel.context(for: worker, includingEvidence: false, history: history)
                .filter { $0["role"] == "user" }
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
                self.continuedRuns[worker.id]?.advance(.tool)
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
            try check()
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
        allowSecondTool: Bool = false, userInitiated: Bool = false, includeWriting: Bool = false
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
        if userInitiated { startContinuedRun(worker, in: next.id) }
        let catalog = models
        // Keep late output in local revision history. Only the text available
        // when the sheet opened may be included in the reviewed request.
        let scope = (review?.snapshot ?? draftScope ?? next).requestScope(for: worker)
        let requestWorker = review?.planned ?? worker
        // Freeze the prompt and any text already visible when Send was tapped.
        // A reviewed request uses only the history shown in its preview.
        let history = scope.automaticHistory(for: requestWorker, includeWriting: includeWriting)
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
                    ? []
                    : try state.input(
                        for: requestWorker, in: scope, reselected: review?.excerpts ?? [], history: history)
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
                    guard !self.away || (self.continues(worker) && !self.locked && !self.suspended)
                    else { throw Problem.interrupted }
                    if let reason = self.state.requestPause {
                        throw reason.problem
                    }
                    guard self.label != nil, !self.identityMismatch else { throw Problem.login }
                    if let review {
                        try review.validate(in: self.state)
                    } else if !worker.isWebSearch {
                        try self.state.checkContext(for: worker, from: scope, history: history)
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
                    for kind in sent.compactMap({ $0.data?.kind }) {
                        guard home?.archived != true, let allowed = home?.deviceData?.allowed(kind),
                            allowed == next.deviceData?.allowed(kind)
                        else {
                            throw Problem(
                                kind.name + " access changed. Blot stopped before sending more data.")
                        }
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
                let checks = DeviceCoverage(worker)
                let checkDate = Date()
                inference.deviceChecks = checks?.requested
                inference.mayRetryStream = { [weak self] in self?.away == false }
                let provider: any WebSearchProvider = inference
                if worker.isWebSearch {
                    #if DEBUG && targetEnvironment(simulator)
                        guard testServerMode || !StreamFixture.enabled else { throw Problem.invalid }
                    #endif
                    guard searchEnabled, worker.instructions.count == 1 else { throw Problem.invalid }
                    let result = try await provider.lookup(
                        model: selectedModel, question: worker.instructions[0])
                    try Task.checkCancellation()
                    change {
                        $0.webAnswer = result
                        $0.answer = result.plain
                        $0.note = "Web search · " + selectedModel
                        $0.phase = .finished
                    }
                } else {
                    let outlook = await self.microsoftToolbox(for: worker, in: next.id) { try check() }
                    let calendar = await self.googleToolbox(for: worker, in: next.id) { try check() }
                    let gmail = await self.gmailToolbox(for: worker, in: next.id) { try check() }
                    let google = calendar?.joined(gmail) ?? gmail
                    let connectors = outlook?.joined(google) ?? google
                    try Task.checkCancellation()
                    try await provider.stream(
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
                            self.continuedRuns[worker.id]?.advance(.response)
                            if !self.save() { self.scheduleSave() }
                            #if targetEnvironment(simulator)
                                SessionMilestone.verifyOverlap(
                                    started: worker, in: next.id, state: self.state)
                            #endif
                        },
                        performTool: { call, date in
                            try Task.checkCancellation()
                            try check()
                            let calculation = try call.calculate()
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
                            self.continuedRuns[worker.id]?.advance(.tool)
                            return calculation
                        },
                        openPage: self.pageOpener(
                            for: worker, in: next, input: input, history: history, check: { try check() }),
                        readData: { requested, date in
                            let query = try checks?.scoped(requested, now: checkDate) ?? requested
                            try Task.checkCancellation()
                            try check()
                            // Consent is checked here, outside the model, and again after the read.
                            @MainActor func allowed() -> [String]? {
                                guard let current = self.state.channels.first(where: { $0.id == next.id }),
                                    current.archived != true
                                else { return nil }
                                return current.deviceData?.allowed(query.kind)
                            }
                            guard let chosen = allowed(), chosen == next.deviceData?.allowed(query.kind)
                            else { throw PendingDeviceTool.data(query) }
                            guard !self.away else {
                                throw Problem(
                                    "ChatGPT requested " + query.kind.name
                                        + " while Blot was in the background. Nothing was read. Return to Blot to retry.",
                                    recovery: .toolNeedsForeground)
                            }
                            let reading: DeviceDataReading
                            do {
                                reading = try await DeviceDataReader.read(
                                    query, allowed: chosen, from: self.deviceData, now: date)
                            } catch is DeviceDataProblem {
                                if self.away, allowed() == chosen {
                                    throw Problem(
                                        "The device read couldn’t finish. Return to Blot to retry.",
                                        recovery: .toolNeedsForeground)
                                }
                                throw PendingDeviceTool.data(query)
                            }
                            try Task.checkCancellation()
                            guard allowed() == chosen else { throw PendingDeviceTool.data(query) }
                            guard !self.away else {
                                throw Problem(
                                    "Blot went to the background before the device result could be sent. Return to Blot to retry.",
                                    recovery: .toolNeedsForeground)
                            }
                            try check()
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
                            self.continuedRuns[worker.id]?.advance(.tool)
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
                        } else if let checks = DeviceCoverage($0), !checks.missing.isEmpty {
                            $0.phase = .partial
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
                    if recovery == .login || recovery == .consent { $0.lostAccess = "ChatGPT" }
                    if recovery == .pause(.limit) || recovery == .pause(.unavailable) {
                        $0.phase = .paused
                        $0.planPaused = true
                    }
                    if problem?.renewalDeadline != nil || problem?.renewalFailed == true {
                        if $0.currentReading?.followUpWithheld == true {
                            $0.note += " The tool result wasn’t sent with a follow-up."
                        } else if $0.requestWithheld == true {
                            $0.note += " Your request stayed on this iPhone."
                        } else {
                            $0.note += " No further request was sent."
                        }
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
                let continued = continuedRuns[worker.id]
                let index = state.channels.firstIndex(where: { $0.id == next.id })
                let result = index.flatMap { state.channels[$0].workers.first { $0.id == worker.id } }
                if continued != nil, away, let i = index, let result,
                    result.generation == worker.generation,
                    state.channels[i].muteResults != true || result.phase == .blocked
                        || result.phase == .paused
                {
                    state.channels[i].recordUpdate(worker.id)
                    state.channels[i].unread = state.selected != next.id
                }
                let saved = save()
                if saved { recordDecisionArrival(worker, in: next.id) }
                if let continued {
                    if saved, let notice = continuedNotice(worker, in: next.id) {
                        if await checkAlertAuthorization(), continued.isActive,
                            notice == continuedNotice(worker, in: next.id),
                            let origin = state.channels.first(where: { $0.id == next.id }),
                            claimExplicitResultAlert(in: origin, turnID: notice.turn)
                        {
                            do {
                                try await postResult(notice)
                            } catch {
                                issue = "Couldn’t deliver the alert. Check Channels for updates."
                            }
                        }
                    }
                    if continues(worker) { continuedRuns[worker.id] = nil }
                    continued.finish(
                        saved && result?.generation == worker.generation
                            && (result?.phase == .finished || result?.phase == .partial))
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
        static var personalExample: Workspace {
            let travelQuestion = "Find a quiet morning in Lisbon without a car."
            let travel = Worker(
                title: "Lisbon route", instructions: [travelQuestion, "Keep the walking under 20 minutes."],
                note: "Checking the tram route")
            let museumQuestion = "Which museum opens early on Saturday?"
            let museum = Worker(
                title: "Saturday opening hours", instructions: [museumQuestion], phase: .finished,
                answer: "Start at the Tile Museum at 10. Leave the afternoon open for a walk.",
                evidence: [
                    Evidence(
                        id: "museum-hours", title: "Tile Museum · opening hours",
                        url: URL(string: "https://museum.example/hours")!),
                    Evidence(
                        id: "museum-transit", title: "Lisbon transit · museum stop",
                        url: URL(string: "https://transit.example/tile-museum")!),
                ])
            var lisbon = Channel(name: "Lisbon trip")
            lisbon.turns = [
                Turn(prompt: museumQuestion, workers: [museum]),
                Turn(prompt: travelQuestion, workers: [travel]),
            ]
            lisbon.anchor = lisbon.turns.first?.id

            var home = Channel(name: "Home")
            home.savedItems = [
                BriefItem(
                    kind: .remit, text: "Keep me ahead of renewals and flag avoidable costs.", shared: true),
                BriefItem(
                    kind: .commitment, text: "Compare the bike-share renewal with pay-as-you-go",
                    due: Calendar.current.date(
                        byAdding: DateComponents(day: 7, hour: 9), to: Calendar.current.startOfDay(for: .now))
                ),
                BriefItem(kind: .decision, text: "Ask me before renewing anything.", shared: true),
            ]
            let boilerQuestion = "Is the boiler service booked? Put it on the Family calendar if it is."
            let boiler = Turn(
                prompt: boilerQuestion,
                workers: [
                    Worker(
                        title: "Email check", instructions: [boilerQuestion], phase: .finished,
                        answer: "Northside Heating confirmed Tuesday at 9:00. Someone needs to be home.")
                ])
            home.turns = [boiler]
            home.writes = [
                WriteProposal(
                    channel: home.id, origin: boiler.id, adapter: TourCalendarEvent().id,
                    identity: WriteProposal.Identity(account: UUID(), provider: "iCloud", login: "Demo"),
                    target: ["calendar": "Family", "when": "Tue 9:00–10:00 AM"],
                    content: [
                        "title": "Boiler service", "notes": "Northside Heating. Someone needs to be home.",
                    ])
            ]

            var family = Channel(name: "Family calendar")
            let familyQuestion = "What’s on Sunday?"
            family.turns = [
                Turn(
                    prompt: familyQuestion,
                    workers: [
                        Worker(
                            title: "Sunday plans", instructions: [familyQuestion], phase: .finished,
                            answer: "Board games after lunch.")
                    ])
            ]
            var health = Channel(name: "Health")
            let healthQuestion = "What’s my next small habit?"
            health.turns = [
                Turn(
                    prompt: healthQuestion,
                    workers: [
                        Worker(
                            title: "Afternoon reset", instructions: [healthQuestion], phase: .finished,
                            answer: "A short walk after lunch.")
                    ])
            ]
            home.visited = Date(timeIntervalSince1970: 3)
            family.visited = Date(timeIntervalSince1970: 2)
            health.visited = Date(timeIntervalSince1970: 1)
            var workspace = Workspace(home)
            workspace.channels += [lisbon, family, health]
            workspace.open(lisbon.id)
            return workspace
        }

        static var performanceExample: Workspace {
            let start = Date(timeIntervalSince1970: 1_767_000_000)
            var channel = Channel(name: "Performance fixture")
            channel.turns = (1...500).map { number in
                let date = start.addingTimeInterval(Double(number) * 60)
                let prompt = "Review change \(number) and summarize the rollout evidence."
                let workers = ["Release review", "Independent check"].map { title in
                    var worker = Worker(title: title, instructions: [prompt])
                    worker.phase = .finished
                    worker.updated = date
                    worker.answer = """
                        The checks for change \(number) passed. The simulated rollout matched the expected behavior,
                        and the release notes record the verification steps. Review the linked sources before deciding
                        whether to proceed.
                        """
                    worker.evidence = (1...3).map { source in
                        let key = "\(number)-\(source)"
                        return Evidence(
                            id: key, title: "Fixture verification record \(key)",
                            url: URL(string: "https://example.invalid/verification/\(key)")!, committed: date)
                    }
                    return worker
                }
                return Turn(date: date, prompt: prompt, workers: workers)
            }
            return Workspace(channel)
        }

        static var example: Workspace {
            if let voice = VoiceTour.workspace { return voice }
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
                let later = "What was the original survey plan?"
                let answer = (1...24).map { "Field note \($0): Check the tide before counting shorebirds." }
                    .joined(separator: "\n\n")
                result.channels[1].turns.append(
                    Turn(
                        prompt: later,
                        workers: [
                            Worker(title: later, instructions: [later], phase: .finished, answer: answer)
                        ]))
                return result
            }
            if ProcessInfo.processInfo.arguments.contains("--write-tour") { return .writeExample }
            if ProcessInfo.processInfo.arguments.contains("--handoff-tour") { return .handoffExample }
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
                    // Start with a burst, then leave idle frames for the
                    // tour to navigate and inspect results during the stream.
                    do {
                        try await Task.sleep(for: .milliseconds(line < 10 ? 350 : 1500))
                    } catch { return }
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
                    $0.lostAccess = "Analytics"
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
