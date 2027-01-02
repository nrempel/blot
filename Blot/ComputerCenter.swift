import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

struct ComputerNotice: Equatable, Sendable {
    let task: UUID
    let state: ComputerTask.State
    /// Set for a scheduled job. One notice per job, so a repeat replaces the earlier one.
    var job: UUID?
    /// The alerts choice of the channel that holds the task.
    var alerts = ChannelAlerts.inBlotOnly

    var identifier: String { job.map { "schedule." + $0.uuidString } ?? "computer." + task.uuidString }

    /// Whether a notice that isn’t posted takes down the one before it. A task’s earlier alert no
    /// longer describes it. A job’s earlier alert is about an earlier run, which a quiet run doesn’t
    /// undo, unless only “needs you” alerts are posted and this run has finished.
    var clearsEarlierAlert: Bool { job == nil || (state == .ready && alerts == .whenItNeedsMe) }

    /// The shared fixed alert text, posted only when the channel's alerts
    /// choice allows it and never in quiet hours. No prompt, answer, site or
    /// account detail leaves the app.
    func notification(quietHours: QuietHours, at date: Date, calendar: Calendar = .current)
        -> ProactiveNotification?
    {
        ProactiveNotification.plan(
            kind: state != .ready ? .needsYou : job == nil ? .resultReady : .changeDetected,
            channelAlerts: alerts,
            quietHours: quietHours, at: date, assignmentID: task, calendar: calendar
        ).map {
            ProactiveNotification(
                identifier: identifier, title: $0.title, body: $0.body,
                interruptionLevel: $0.interruptionLevel)
        }
    }
}

/// A request waiting for the optional key or per-task consent. Nothing is sent
/// until the user connects and confirms.
struct ComputerSetup: Identifiable, Equatable {
    enum Mode: Equatable {
        case computer
        case repeatOnce
        case keepGoingNew
        case keepGoingHandoff(turn: UUID, worker: UUID)
        case replaceKey(task: UUID)
    }
    let id = UUID()
    var prompt: String
    let channel: UUID
    var mode: Mode = .computer
    var transcript: String? = nil
    var fromRetry = false

    var isKeepGoing: Bool {
        if case .keepGoingNew = mode { return true }
        if case .keepGoingHandoff = mode { return true }
        return false
    }
}

/// Owns hosted computer work for one local account. Chat never reads the
/// key and never runs through this path.
@MainActor final class ComputerCenter: ObservableObject {
    struct Services {
        var keys: any ComputerKeys
        var transport: any AgentsTransport
        var files: any ComputerFiles
        var configuration = ComputerConfiguration()
        /// Connected MCP accounts. Nil leaves background sign-ins off.
        var connections: OAuthConnections?
        /// Asks once for permission to post the two local notices.
        var permit: @Sendable () async -> Void = {}
        var notify: @Sendable (ComputerNotice) async -> Void = { _ in }
        var pause: @Sendable (Int) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
    }

    @Published private(set) var identity: KeyIdentity?
    @Published private(set) var connected = false
    @Published private(set) var checking = false
    @Published var setup: ComputerSetup?
    /// A finished result the person is turning into a scheduled job.
    @Published var scheduling: ScheduleDraft?
    private(set) var services: Services
    /// Weak: a request can still be in flight when its store goes away.
    private(set) weak var store: Store?
    private var key: String?
    private var loaded = false
    private var following = [UUID: Task<Void, Never>]()
    private var creating = [UUID: Task<Void, Never>]()
    private var handingOff = Set<UUID>()
    private var handoffTargets = [UUID: UUID]()
    private(set) var active = true
    /// Jobs being checked now, so two passes never adopt the same run twice.
    var checkingJobs = Set<UUID>()
    var startingRuns = Set<UUID>()
    /// How long Run now waits for a check already under way.
    var checkPatience = Duration.seconds(30)
    /// Schedules Blot made on OpenAI that this iPhone holds no job for.
    @Published var strays = [StraySchedule]()

    var testServer: Bool { services.configuration.testServer }
    var hasSavedKey: Bool {
        if !loaded { load() }
        return connected
    }

    init(store: Store, services: Services) {
        self.store = store
        self.services = services
        load()
    }

    func load() {
        guard !loaded else { return }
        // A locked Keychain is not a missing key. Try again next time.
        let found: ComputerCredential?
        do { found = try services.keys.load() } catch { return }
        loaded = true
        guard let saved = found else { return }
        key = saved.key
        identity = saved.identity
        connected = true
    }

    func runner() -> ComputerRunner<AgentsAPI>? {
        load()
        guard let key else { return nil }
        let api = AgentsAPI(configuration: services.configuration, key: key, transport: services.transport)
        return ComputerRunner(
            api: api, files: services.files,
            update: { [weak self] id, change in await self?.update(id, change) },
            pause: services.pause)
    }

    /// Vault work for connected servers. Nil in the tour and with the Debug
    /// test server, so a real sign-in never reaches either.
    func background() -> BackgroundAccess? {
        load()
        guard let connections = services.connections, !testServer, let store else { return nil }
        let api = key.map {
            AgentsAPI(configuration: services.configuration, key: $0, transport: services.transport)
        }
        return BackgroundAccess(
            connections: connections, api: api, organization: identity?.organization,
            project: identity?.project,
            scope: store.account.slot.key + " " + (store.state.owner?.uuidString ?? ""))
    }

    /// Connections a new task may be allowed to read from. Read again at
    /// each start, so one turned off since is never attached.
    func sources() async -> [ComputerConnection] {
        guard connected, let background = background() else { return [] }
        return ComputerConnection.list(await background.links().filter(background.owns))
    }

    func locate(_ id: UUID) -> (channel: Int, task: Int)? {
        guard let store else { return nil }
        for (c, channel) in store.state.channels.enumerated() {
            if let t = channel.computerTasks?.firstIndex(where: { $0.id == id }) { return (c, t) }
        }
        return nil
    }

    func task(_ id: UUID) -> ComputerTask? {
        guard let store else { return nil }
        return locate(id).flatMap { store.state.channels[$0.channel].computerTasks?[$0.task] }
    }

    func update(_ id: UUID, _ change: (inout ComputerTask) -> Void) -> ComputerTask? {
        guard let store else { return nil }
        guard let place = locate(id),
            var task = store.state.channels[place.channel].computerTasks?[place.task]
        else { return nil }
        let before = task
        change(&task)
        guard task != before else { return task }
        store.state.channels[place.channel].computerTasks?[place.task] = task
        if task.state != before.state || task.session != before.session || task.creation != before.creation
            || task.remote != before.remote || task.actions != before.actions
        {
            // Identifiers, decisions and outcomes reach disk before the next request.
            store.save()
        } else {
            store.saveSoon()
        }
        if task.schedule != nil {
            // A scheduled run alerts only through its job, and only for a change.
            if task.state != before.state || task.spent != before.spent { absorbRun(task) }
            return task
        }
        let waiting = !task.actions.isEmpty || task.state == .ready
        if task.state != before.state, waiting, task.state == .needsYou || task.state == .ready {
            if store.state.selected != store.state.channels[place.channel].id || store.wasInBackground {
                store.state.channels[place.channel].unread = true
            }
            let notice = ComputerNotice(
                task: id, state: task.state,
                alerts: store.channelAlerts(for: store.state.channels[place.channel].id))
            let notify = services.notify
            Task { await notify(notice) }
        }
        return task
    }

    /// Applies one event as if it had arrived from the stream.
    func apply(_ id: UUID, _ event: AgentEvent) async { _ = update(id) { $0.apply(event) } }

    /// The composer’s entry. Without a key this only opens the guided setup.
    func request(_ prompt: String, in channel: UUID) {
        guard store != nil else { return }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        load()
        setup = ComputerSetup(prompt: text, channel: channel)
    }

    /// Opt-in per-task handoff for a new task. Hidden and ignored without a saved API key.
    func requestKeepGoing(_ prompt: String, in channel: UUID) {
        guard let store, hasSavedKey else { return }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            store.issue = "Write a task first."
            return
        }
        setup = ComputerSetup(
            prompt: text, channel: channel, mode: .keepGoingNew,
            transcript: channelTranscript(for: channel))
    }

    /// Opens a retry sheet for a failed hosted run without touching an unsent channel draft,
    /// preserving Keep Going transcript context when applicable.
    func retryTask(_ task: ComputerTask, in channel: UUID) {
        guard store != nil else { return }
        let text = task.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        load()
        if task.taskKind == .keepGoing {
            guard hasSavedKey else { return }
            setup = ComputerSetup(
                prompt: text, channel: channel, mode: .keepGoingNew,
                transcript: channelTranscript(for: channel, partialAnswer: task.answer),
                fromRetry: true)
        } else {
            setup = ComputerSetup(prompt: text, channel: channel, fromRetry: true)
        }
    }

    /// Opens the API key replacement flow for a paused hosted run and re-checks it after saving.
    func reconnectKey(for taskID: UUID, in channel: UUID) {
        guard store != nil else { return }
        load()
        setup = ComputerSetup(prompt: "", channel: channel, mode: .replaceKey(task: taskID))
    }

    /// Opt-in per-task handoff for a running local worker. Hidden and ignored without a saved API key.
    func requestHandoff(worker workerID: UUID, in channel: UUID) {
        guard let store, hasSavedKey else { return }
        guard let channelItem = store.state.channels.first(where: { $0.id == channel }) else { return }
        for turn in channelItem.turns {
            if let worker = turn.workers.first(where: { $0.id == workerID }),
                worker.canHandOffToOpenAI
            {
                let prompt = worker.instructions.joined(separator: "\n\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let taskText = prompt.isEmpty ? turn.prompt : prompt
                guard !taskText.isEmpty else { return }
                setup = ComputerSetup(
                    prompt: taskText, channel: channel,
                    mode: .keepGoingHandoff(turn: turn.id, worker: worker.id),
                    transcript: channelTranscript(for: channel, partialAnswer: worker.answer))
                return
            }
        }
    }

    private func channelTranscript(for channelID: UUID, partialAnswer: String? = nil) -> String? {
        guard let store, let channel = store.state.channels.first(where: { $0.id == channelID }) else {
            return nil
        }
        var lines = [String]()
        for turn in channel.turns.suffix(8) {
            let ask = turn.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ask.isEmpty { lines.append("User: " + ask) }
            for worker in turn.workers {
                let reply = worker.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !reply.isEmpty { lines.append("Assistant: " + reply) }
            }
        }
        if let partial = partialAnswer?.trimmingCharacters(in: .whitespacesAndNewlines), !partial.isEmpty,
            lines.last != "Assistant: " + partial
        {
            lines.append("Partial progress: " + partial)
        }
        guard !lines.isEmpty else { return nil }
        return String(lines.joined(separator: "\n\n").prefix(6000))
    }

    private func combinedInput(prompt: String, transcript: String?) -> String? {
        guard let transcript, !transcript.isEmpty else { return nil }
        return "Transcript so far:\n\n\(transcript)\n\nTask:\n\(prompt)"
    }

    /// One cheap authenticated read. The key is saved only after OpenAI accepts it.
    func connect(_ entered: String) async -> String? {
        let candidate = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AgentsAPI.plausibleKey(candidate) else {
            return
                "That doesn’t look like an OpenAI API key. Keys start with sk-. Never paste a ChatGPT password or token."
        }
        checking = true
        defer { checking = false }
        let api: any HostedAgentProvider = AgentsAPI(
            configuration: services.configuration, key: candidate, transport: services.transport)
        do {
            let found = try await api.validate()
            try services.keys.save(ComputerCredential(key: candidate, identity: found))
            key = candidate
            identity = found
            connected = true
            loaded = true
            let stale = following
            following.removeAll()
            for active in stale.values { active.cancel() }
            for active in stale.values { await active.value }
            if key == candidate {
                for id in stale.keys where task(id)?.needsReconcile == true { follow(id) }
            }
            await findStrays()
            return nil
        } catch let failure as ComputerFailure {
            return failure == .unknown
                ? "Couldn’t reach OpenAI to check the key. Nothing was saved." : failure.message
        } catch {
            return "Couldn’t save the key to Keychain. Nothing was saved."
        }
    }

    var openTasks: [ComputerTask] { store?.state.channels.flatMap(\.openComputerTasks) ?? [] }

    /// Deleting the key only disconnects. Running sessions are named first
    /// and stopped only when the user chooses that.
    func disconnect(stopping: Bool) async -> String? {
        if stopping {
            // A schedule left on OpenAI keeps starting paid runs. Deleting it first
            // also turns its accepted runs into tasks, which are stopped below.
            for job in jobs { await deleteJob(job.id) }
            if !jobs.isEmpty {
                return
                    "OpenAI didn’t confirm every scheduled job was deleted, so the key was kept. Try again, or delete the key only."
            }
            let ids = openTasks.map(\.id)
            for id in ids { await stop(id) }
            // Without the key the person could not retry an unconfirmed stop.
            if ids.contains(where: { task($0)?.remote == .uncertain }) {
                return
                    "OpenAI didn’t confirm every stop, so the key was kept. Stop again, or delete the key only."
            }
        }
        // Without the key nothing could take a sign-in back out of OpenAI’s vault.
        if let background = background(), await background.removeAll() > 0 {
            return
                "OpenAI didn’t confirm removing every background sign-in, so the key was kept. Try again, or open Settings → Connections → Advanced to see what is left."
        }
        do { try services.keys.delete() } catch {
            return "Couldn’t delete the key from Keychain. Unlock the iPhone and try again."
        }
        for job in following.values { job.cancel() }
        following = [:]
        key = nil
        identity = nil
        connected = false
        strays = []
        loaded = true
        store?.setAlwaysKeepGoing(false)
        for task in openTasks {
            _ = update(task.id) {
                // Finished work keeps its final status and evidence. Only its owed deletion is named.
                if $0.settled {
                    $0.note =
                        "Stopped. OpenAI’s session isn’t deleted yet, and the API key was deleted from this iPhone. Connect the key again to delete it, or check your API account."
                    return
                }
                $0.state = .paused
                $0.actions = []
                $0.note =
                    $0.session == nil
                    ? "Paused. The API key was deleted from this iPhone."
                    : "Paused. The API key was deleted from this iPhone. OpenAI’s session may still be running on your account."
            }
        }
        for job in jobs where job.automation != nil { updateJob(job.id) { $0.hold = .key } }
        return nil
    }

    /// Starts with the connected servers the person switched on for this
    /// task, checked again now.
    func start(_ pending: ComputerSetup, reading accounts: Set<UUID>) async {
        let chosen = accounts.isEmpty ? [] : await sources().filter { accounts.contains($0.account) }
        guard chosen.count == accounts.count else {
            store?.issue = "A connected server is no longer available to background jobs. Nothing was sent."
            return
        }
        start(pending, connections: chosen)
    }

    /// Saves the task as sent, then sends it once.
    func start(
        _ pending: ComputerSetup, includeTranscript: Bool = false, connections: [ComputerConnection] = []
    ) {
        guard let store else { return }
        // A second tap on the same sheet must not start a second session.
        guard setup?.id == pending.id, !pending.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        let sentTranscript = pending.isKeepGoing && includeTranscript && pending.transcript != nil
        let input =
            sentTranscript ? combinedInput(prompt: pending.prompt, transcript: pending.transcript) : nil
        if case .keepGoingHandoff(_, let workerID) = pending.mode {
            setup = nil
            Task { [weak self] in
                _ = await self?.handoffWorker(
                    workerID, in: pending.channel, prompt: pending.prompt, input: input,
                    sentTranscript: sentTranscript)
            }
            return
        }
        guard let runner = runner(), !store.usesFictionalIntentWorkspace || testServer,
            let index = store.state.channels.firstIndex(where: { $0.id == pending.channel })
        else { return }
        var made = ComputerTask(
            prompt: pending.prompt, environment: services.configuration.environment,
            testServer: testServer, kind: pending.isKeepGoing ? .keepGoing : .computer,
            sentTranscript: sentTranscript)
        if !connections.isEmpty { made.connections = connections }
        let task = made
        store.state.channels[index].computerTasks = (store.state.channels[index].computerTasks ?? []) + [task]
        let draft = store.state.channels[index].draft
        if pending.mode != .repeatOnce && !pending.fromRetry && draft == pending.prompt {
            store.state.channels[index].draft = ""
        }
        guard store.save() else {
            // Without a saved record a relaunch could not find the session again.
            store.state.channels[index].computerTasks?.removeAll { $0.id == task.id }
            store.state.channels[index].draft = draft
            store.issue = "Couldn’t save the task, so nothing was sent to OpenAI."
            return
        }
        // Dismiss only after saving: the editor may contain changes not in the composer.
        setup = nil
        if store.channelAlerts(for: pending.channel) != .inBlotOnly {
            let permit = services.permit
            Task { await permit() }
        }
        let id = task.id
        let create = Task { _ = await runner.create(id, input: input) }
        creating[id] = create
        following[id] = Task { [weak self] in
            await create.value
            self?.creating[id] = nil
            if self?.task(id)?.stopRequested != true { await runner.follow(id) }
            self?.following[id] = nil
        }
    }

    /// Stops a running local worker first, waits for confirmed hosted session creation,
    /// then marks the hosted task active. Restores the local worker as Paused on failure
    /// without creating a duplicate remote run.
    @discardableResult
    func handoffWorker(
        _ workerID: UUID, in channelID: UUID, prompt: String? = nil, input: String? = nil,
        sentTranscript: Bool = false, allowPaused: Bool = false
    ) async -> Bool {
        guard let store, let runner = runner(), !store.usesFictionalIntentWorkspace || testServer else {
            return false
        }
        // Never automatically or manually fall back on a ChatGPT plan pause or limit.
        guard store.state.requestPause == nil else { return false }
        guard !handingOff.contains(workerID) else { return false }
        guard let channelIndex = store.state.channels.firstIndex(where: { $0.id == channelID }) else {
            return false
        }
        var foundTurn: UUID?
        var foundGeneration: UUID?
        var foundPrompt: String?
        for turn in store.state.channels[channelIndex].turns {
            if let worker = turn.workers.first(where: { $0.id == workerID }),
                worker.canHandOffToOpenAI(allowPaused: allowPaused)
            {
                foundTurn = turn.id
                foundGeneration = worker.generation
                let joined = worker.instructions.joined(separator: "\n\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                foundPrompt = prompt ?? (joined.isEmpty ? turn.prompt : joined)
                break
            }
        }
        guard let turnID = foundTurn, let workerGeneration = foundGeneration,
            let taskPrompt = foundPrompt, !taskPrompt.isEmpty
        else { return false }
        handingOff.insert(workerID)
        defer { handingOff.remove(workerID) }

        // 1. Stop the local stream first.
        store.stopWorkerForHandoff(workerID)

        // 2. Persist the hosted task before sending, then wait for confirmed creation.
        let task = ComputerTask(
            prompt: taskPrompt, environment: services.configuration.environment, testServer: testServer,
            kind: .keepGoing, handoffTurn: turnID, sentTranscript: sentTranscript)
        guard let currentChannelIndex = store.state.channels.firstIndex(where: { $0.id == channelID }) else {
            store.restoreWorkerPaused(workerID, note: "Paused. Couldn’t hand off to OpenAI.")
            return false
        }
        store.state.channels[currentChannelIndex].computerTasks =
            (store.state.channels[currentChannelIndex].computerTasks ?? []) + [task]
        guard store.save() else {
            store.state.channels[currentChannelIndex].computerTasks?.removeAll { $0.id == task.id }
            store.restoreWorkerPaused(
                workerID, note: "Paused. Couldn’t save the handoff, so nothing was sent to OpenAI.")
            return false
        }

        let id = task.id
        handoffTargets[workerID] = id
        defer { handoffTargets[workerID] = nil }
        let create = Task { await runner.create(id, input: input) }
        creating[id] = Task { _ = await create.value }
        let created = await create.value
        creating[id] = nil

        // If the user stopped or retried the original worker while creation was in flight, stop the hosted session too.
        let workerSuperseded = store.isWorkerStopped(workerID, generation: workerGeneration)
        if workerSuperseded || self.task(id)?.stopRequested == true {
            if let created, created.creation == .confirmed, created.session != nil,
                self.task(id)?.settled != true
            {
                await stop(id)
            }
            return false
        }

        // 3. Confirmed creation -> mark handed off and follow. Otherwise restore local task as Paused.
        if let created, created.creation == .confirmed, created.session != nil {
            store.markWorkerHandedOff(workerID, generation: workerGeneration, taskID: id)
            let permit = services.permit
            Task { await permit() }
            if self.task(id)?.stopRequested != true { follow(id) }
            return true
        }

        if created == nil || created?.creation == .refused {
            if let place = locate(id) {
                store.state.channels[place.channel].computerTasks?.remove(at: place.task)
                if store.state.channels[place.channel].computerTasks?.isEmpty == true {
                    store.state.channels[place.channel].computerTasks = nil
                }
            }
            store.restoreWorkerPaused(
                workerID, generation: workerGeneration, note: "Paused. Couldn’t hand off to OpenAI.")
        } else {
            // Creation outcome is unknown: keep the record for reconciliation and block duplicate handoff.
            store.restoreWorkerPaused(
                workerID, generation: workerGeneration,
                note: "Paused. OpenAI didn’t confirm the handoff yet.", handoffTask: id)
        }
        return false
    }

    func follow(_ id: UUID) {
        guard active, following[id] == nil, let runner = runner() else { return }
        following[id] = Task { [weak self] in
            await runner.follow(id)
            self?.following[id] = nil
        }
    }

    /// Launch and return to the foreground. A task saved as sent without a
    /// session is looked up, never created again.
    func resume() {
        active = true
        load()
        for task in openTasks where task.needsReconcile {
            if key == nil {
                _ = update(task.id) {
                    if $0.state == .working || $0.state == .needsYou {
                        $0.state = .paused
                        $0.actions = []
                        $0.note = "Paused. Connect your API key again to check this task."
                    }
                }
            } else if task.stopRequested == true {
                // Stop was asked for before the session was known. Finish it instead of following.
                let id = task.id
                Task { [weak self] in await self?.stop(id) }
            } else {
                follow(task.id)
            }
        }
        Task { await checkJobs() }
    }

    func suspend() {
        active = false
        for job in following.values { job.cancel() }
        following = [:]
    }

    /// One bounded pass for Background App Refresh. No stream stays open.
    func refresh() async {
        guard let runner = runner() else { return }
        for task in openTasks where task.needsReconcile && following[task.id] == nil {
            guard !Task.isCancelled else { return }
            await runner.reconcile(task.id)
        }
        // After the tasks, so a run that just settled is logged in the same pass.
        await checkJobs()
    }

    var needsRefresh: Bool { !openTasks.filter(\.needsReconcile).isEmpty }

    func check(_ id: UUID) async {
        guard let runner = runner() else { return }
        if following[id] == nil {
            await runner.reconcile(id)
            if task(id)?.needsReconcile == true { follow(id) }
        }
    }

    func respond(_ id: UUID, action: ComputerAction, reply: ComputerReply) async {
        guard let store else { return }
        guard let runner = runner() else {
            store.issue = "Connect your API key to answer this request."
            return
        }
        if let problem = await runner.respond(id, action: action, reply: reply) { store.issue = problem }
        if task(id)?.needsReconcile == true { follow(id) }
    }

    func stopHandoff(for workerID: UUID) {
        guard let taskID = handoffTargets[workerID] else { return }
        _ = update(taskID) {
            $0.stopRequested = true
            $0.actions = []
            $0.note = "Stopping. Waiting for OpenAI to answer the start request."
        }
        Task { [weak self] in await self?.stop(taskID) }
    }

    func stop(_ id: UUID) async {
        if let create = creating[id] {
            // The session may be about to exist. Wait for the answer, then cancel it.
            _ = update(id) {
                $0.stopRequested = true
                $0.actions = []
                $0.note = "Stopping. Waiting for OpenAI to answer the start request."
            }
            await create.value
        }
        following[id]?.cancel()
        following[id] = nil
        guard let runner = runner() else {
            _ = update(id) {
                $0.stopRequested = true
                $0.actions = []
                $0.state = .stopped
                $0.failed = false
                $0.remote = $0.session == nil && $0.creation != .sent ? $0.remote : .uncertain
                $0.note =
                    "Stopped on this iPhone. Without the API key Blot can’t stop OpenAI’s session. Check your API account."
            }
            return
        }
        await runner.stop(id)
        // An unconfirmed stop leaves the task open, so keep watching it.
        if task(id)?.needsReconcile == true { follow(id) }
    }

    func download(_ id: UUID, file: String) async {
        guard let store else { return }
        guard let runner = runner() else { return }
        if await runner.download(id, only: file) > 0 {
            store.issue = "Couldn’t save that file. It may be larger than 25 MB or no longer on OpenAI."
        }
    }

    /// Only a task with nothing left on OpenAI, or one the user has been
    /// told may remain there, leaves the channel.
    func remove(_ id: UUID) {
        guard let store else { return }
        guard let place = locate(id), let task = task(id), task.settled else { return }
        store.state.channels[place.channel].computerTasks?.remove(at: place.task)
        if store.state.channels[place.channel].computerTasks?.isEmpty == true {
            store.state.channels[place.channel].computerTasks = nil
        }
        if task.answer.isEmpty && (task.remote == .deleted || (task.session == nil && task.creation != .sent))
        {
            store.clearWorkerHandoff(for: id)
        }
        store.save()
        services.files.remove(task: id)
    }
}
