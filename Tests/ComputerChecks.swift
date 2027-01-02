import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private let testKey = "sk-test-" + String(repeating: "k", count: 40)

/// A scripted stand-in for the Agents API. It records every request.
final class ScriptedAgents: AgentsTransport, @unchecked Sendable {
    struct Sent {
        let method: String
        let host: String
        let path: String
        let query: String
        let body: [String: Any]
        let headers: [String: String]
    }

    private let lock = NSLock()
    private var log = [Sent]()
    private var handler: (Sent) throws -> AgentsResponse = { _ in AgentsResponse(status: 500) }
    private var stream = [String]()
    private var gate: (@Sendable (Sent) async -> Void)?
    private var silent = false

    var sent: [Sent] { lock.withLock { log } }
    func answer(_ next: @escaping (Sent) throws -> AgentsResponse) { lock.withLock { handler = next } }
    func events(_ lines: [String]) { lock.withLock { stream = lines } }
    /// The stream stays open and sends nothing, as a live one did.
    func silence(_ on: Bool) { lock.withLock { silent = on } }

    private func record(_ request: URLRequest) -> Sent {
        let body =
            request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let entry = Sent(
            method: request.httpMethod ?? "GET", host: request.url?.host ?? "", path: request.url?.path ?? "",
            query: request.url?.query ?? "",
            body: body,
            // Linux Foundation rewrites header name case.
            headers: Dictionary(
                (request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) },
                uniquingKeysWith: { first, _ in first }))
        lock.withLock { log.append(entry) }
        return entry
    }

    /// Holds a request open until the test lets it finish.
    func hold(_ next: (@Sendable (Sent) async -> Void)?) { lock.withLock { gate = next } }

    func send(_ request: URLRequest) async throws -> AgentsResponse {
        let entry = record(request)
        await lock.withLock { gate }?(entry)
        return try lock.withLock { handler }(entry)
    }

    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, Error>)
    {
        _ = record(request)
        let lines = lock.withLock { stream }
        return (
            200,
            AsyncThrowingStream { continuation in
                for line in lines { continuation.yield(line) }
                if !lock.withLock({ silent }) { continuation.finish() }
            }
        )
    }
}

final class MemoryKeys: ComputerKeys, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: ComputerCredential?
    var locked = false
    var current: ComputerCredential? { lock.withLock { saved } }
    func load() throws -> ComputerCredential? {
        if locked { throw Problem("locked") }
        return lock.withLock { saved }
    }
    func save(_ credential: ComputerCredential) throws { lock.withLock { saved = credential } }
    func delete() throws { lock.withLock { saved = nil } }
}

final class MemoryFiles: ComputerFiles, @unchecked Sendable {
    private let lock = NSLock()
    private var saved = [String: Data]()
    var names: [String] { lock.withLock { saved.keys.sorted() } }
    func save(_ data: Data, named name: String, task: UUID) throws { lock.withLock { saved[name] = data } }
    func remove(task: UUID) { lock.withLock { saved = [:] } }
}

private final class Notices: @unchecked Sendable {
    private let lock = NSLock()
    private var list = [ComputerNotice]()
    var all: [ComputerNotice] { lock.withLock { list } }
    func add(_ notice: ComputerNotice) { lock.withLock { list.append(notice) } }
}

private func json(_ value: Any, status: Int = 200, headers: [String: String] = [:]) -> AgentsResponse {
    AgentsResponse(
        status: status, headers: headers, body: (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    )
}

private func session(_ status: String, actions: [Any] = []) -> [String: Any] {
    [
        "id": "asess_1", "object": "agent.session", "status": status, "required_actions": actions,
        "spend_control": ["limit": 500, "consumed": 12],
    ]
}

private let originRequest: [String: Any] = [
    "type": "computer_use_approval_request", "request_id": "req_1", "turn_id": "turn_1",
    "request": ["type": "browser_origin_access", "origin": "https://example.com", "reason": "Read the page"],
]

private func message(_ text: String, done: Bool = true) -> [String: Any] {
    [
        "id": "item_1", "type": "message", "role": "assistant", "phase": "final_answer",
        "status": done ? "completed" : "in_progress", "turn_id": "turn_1",
        "content": [["type": "output_text", "text": text]],
    ]
}

private func line(_ value: Any) -> String {
    "data: " + String(decoding: (try? JSONSerialization.data(withJSONObject: value)) ?? Data(), as: UTF8.self)
}

@MainActor private func wait(_ condition: () -> Bool) async {
    for _ in 0..<2000 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
}

private func demand(_ condition: Bool, _ message: String) {
    guard condition else { fatalError("Computer check failed: " + message) }
}

@MainActor func checkComputer() async throws {
    let route = (AgentsAPI(key: testKey, transport: ScriptedAgents()) as any HostedAgentProvider).route
    demand(
        route.providerID == "openai" && route.accountType == .apiKey
            && route.payerLabel == "Your OpenAI API account"
            && route.capabilities.contains([.hostedRun, .browser, .background])
            && route.capabilities.intersection([.chat, .schedules]).isEmpty,
        "the hosted route advertises existing capabilities without enabling paid chat or new schedules")
    demand(
        route.capabilities.contains(.hostedMCP) && !route.capabilities.contains(.mcp),
        "the hosted route uses provider-hosted MCP, not the on-device client")
    var supplied = ComputerTask(prompt: "Count these colors: red, green, blue.")
    supplied.creation = .confirmed
    supplied.state = .ready
    supplied.messages = [.init(id: "count", text: "3", done: true, final: true)]
    supplied.spent = 7
    demand(supplied.answerLabel == "Answer", "a hosted computer can answer from supplied text")
    let archived = try JSONDecoder().decode(ComputerTask.self, from: JSONEncoder().encode(supplied))
    demand(
        archived.kind == nil && archived.answer == "3" && archived.answerLabel == "Answer"
            && archived.sourceLabel.contains("billed to your OpenAI account") && archived.spent == 7,
        "saved computer tasks without an explicit kind retain the answer, payer and cost")
    supplied.state = .paused
    demand(supplied.answerLabel == "Partial result", "partial computer answers use neutral headings")

    var background = ComputerTask(prompt: "Suggest three snacks", kind: .keepGoing)
    demand(!background.sourceLabel.contains("billed"), "no charge implied before confirmation")
    background.creation = .confirmed
    for state in [ComputerTask.State.ready, .paused] {
        background.state = state
        demand(
            background.spent == nil && background.sourceLabel.contains("billed to your OpenAI account"),
            "Keep going shows who pays even without reported cost")
        demand(
            background.answerLabel == (state == .ready ? "Answer" : "Partial result"),
            "non-browser work is not attributed to the web")
    }
    background.decisions = [.init(origin: "https://example.com", approved: true, date: .now)]
    demand(background.answerLabel == "Partial result", "permission alone does not establish a browser visit")
    background.spent = 7
    background.steps = [.init(id: "visit", title: "Read a page")]
    demand(
        background.sourceLabel.contains("billed to your OpenAI account")
            && background.answerLabel == "Partial result"
            && background.approvedOrigins == ["https://example.com"] && background.steps.count == 1,
        "browser history and billing stay separate from answer attribution")
    background.testServer = true
    demand(
        background.sourceLabel == "Test server on this Mac · not OpenAI"
            && background.answerLabel == "Partial result",
        "the local fixture isn't paid or real web activity")
    #if canImport(Darwin)
        let formatted = ComputerTask.formattedAnswer("**Try** `items[0]` [here](https://example.com/)")
        demand(
            String(formatted.characters) == "Try items[0] here (https://example.com/)"
                && formatted.runs.allSatisfy { $0.link == nil },
            "hosted Markdown preserves code and shows inert link destinations")
        let images = ComputerTask.formattedAnswer(
            "![Map](https://example.com/map) ![](https://example.com/photo)")
        demand(
            String(images.characters) == "Map (https://example.com/map) https://example.com/photo"
                && images.runs.allSatisfy { $0.link == nil && $0.imageURL == nil },
            "hosted Markdown shows image destinations without loading them")
        for alt in ["Map", ""] {
            let linked = ComputerTask.formattedAnswer(
                "**See**\n[![\(alt)](https://example.com/map)](https://example.com/page)")
            let shown = String(linked.characters)
            demand(
                shown.hasPrefix("See\n") && shown.contains("https://example.com/map")
                    && shown.contains("https://example.com/page")
                    && linked.runs.allSatisfy { $0.link == nil && $0.imageURL == nil },
                "linked images keep both addresses even without alt text")
        }
    #endif
    // Creation payload: hosted desktop, computer use, read-only instructions, no key.
    let configuration = ComputerConfiguration()
    let request = UUID()
    let body = configuration.creation(prompt: "Find the\u{202E} opening hours", request: request)
    let environment = body["environment"] as? [String: Any]
    demand(environment?["type"] as? String == "openai_hosted", "hosted by default")
    demand((environment?["desktop"] as? [String: Any])?["enabled"] as? Bool == true, "desktop enabled")
    let tools = (body["agent"] as? [String: Any])?["tools"] as? [[String: Any]] ?? []
    demand(tools.first?["type"] as? String == "computer_use", "computer use tool")
    demand(tools.first?["include_screenshots"] as? Bool == true, "screenshots")
    demand((body["metadata"] as? [String: Any])?["request_id"] as? String == request.uuidString, "request id")
    demand(body["vault_ids"] == nil, "no vaults unless configured")
    demand(!(body["input"] as? String ?? "").contains("\u{202E}"), "hidden characters removed from input")
    demand(ComputerConfiguration.instructions.contains("Never submit a form"), "read-only instructions")
    var later = configuration
    later.vaults = ["vault_1"]
    later.additionalTools = [["type": "mcp", "server_label": "later"]]
    later.environment = ComputerEnvironment(type: "self_hosted", desktop: false, settings: ["agent": "a"])
    let future = later.creation(prompt: "x", request: request)
    demand(future["vault_ids"] as? [String] == ["vault_1"], "vault seam")
    demand((future["environment"] as? [String: Any])?["type"] as? String == "self_hosted", "environment seam")
    demand(
        ((future["agent"] as? [String: Any])?["tools"] as? [[String: Any]])?.contains {
            $0["type"] as? String == "computer_use"
        } == false, "no browser tool promised outside the hosted desktop")

    // Malformed and hostile events never crash and never change a task.
    var generator = SystemRandomNumberGenerator()
    let earlier = ComputerTask.Step(id: "first", title: "Opened example.com", status: "completed")
    let last = ComputerTask.Step(id: "last", title: "Read page", status: "failed")
    demand(
        earlier.screenshotLabel(at: 0, count: 2)
            == "Earlier screenshot · step 1 of 2 saved: Opened example.com · completed"
            && last.summary == "Read page · failed",
        "an earlier screenshot describes only its own step")
    var untouched = ComputerTask(prompt: "p")
    untouched.session = "asess_1"
    let before = untouched
    let samples = [
        "", "data:", "data: [DONE]", "data: {", "data: []", "data: null", "event: x", ": keep-alive",
        "data: {\"type\":7}", "data: {\"type\":\"agent.session.requires_action\"}",
        "data: {\"type\":\"agent.session.turn.output_text.delta\",\"delta\":5}",
        "data: {\"type\":\"agent.session.turn.item.done\",\"item\":\"x\"}",
        "data: {\"type\":\"agent.session.turn.completed\",\"turn\":[]}",
        "data: {\"type\":\"agent.session.created\",\"session\":{\"id\":\"../../etc\"}}",
        "data: {\"type\":\"agent.session.unknown_future_event\",\"session\":{\"status\":\"idle\"}}",
    ]
    for sample in samples {
        let event = AgentEvent.read(sample)
        untouched.apply(event, now: before.updated)
        for _ in 0..<40 {
            var bytes = Array(sample.utf8)
            if !bytes.isEmpty {
                for _ in 0..<3 {
                    bytes[Int.random(in: 0..<bytes.count, using: &generator)] = .random(in: 0...255)
                }
            }
            _ = AgentEvent.read(String(decoding: bytes, as: UTF8.self))
        }
    }
    demand(untouched.state == .working && untouched.messages.isEmpty, "malformed events change nothing")
    demand(AgentEvent.read(line(["type": "agent.session.idle"])) == .idle, "idle parsed")

    // Failures and idle sessions without an answer never read as Ready.
    var failing = ComputerTask(prompt: "p")
    failing.session = "asess_1"
    failing.apply(.turnCreated("turn_1"))
    failing.apply(.delta(item: "item_1", text: "Half an ans"))
    failing.apply(.idle)
    demand(failing.state != .ready, "idle before the turn completes is not Ready")
    failing.apply(.turnFailed("turn_1", code: "sandbox_error"))
    demand(
        failing.state == .stopped && failing.failed && failing.answer == "Half an ans",
        "failure keeps partial")
    failing.apply(.turnCompleted("turn_1"))
    failing.apply(.idle)
    demand(failing.state == .stopped && failing.failed, "a failed task never becomes Ready")
    var empty = ComputerTask(prompt: "p")
    empty.session = "asess_1"
    empty.apply(.turnCreated("turn_1"))
    empty.apply(.turnCompleted("turn_1"))
    empty.apply(.idle)
    demand(empty.state == .stopped && empty.failed, "completed without an answer is a failure")
    var odd = ComputerTask(prompt: "p")
    odd.session = "asess_1"
    odd.reconcile(
        ComputerSnapshot(status: "brand_new_status", error: nil, actions: [], consumed: nil), items: [],
        turn: nil)
    demand(odd.state == .paused, "unknown status pauses")
    var budget = ComputerTask(prompt: "p")
    budget.session = "asess_1"
    budget.apply(.budgetReached)
    demand(budget.state == .paused, "budget pauses")

    // Duplicate deltas after recovery: the saved item replaces streamed text.
    var recovered = ComputerTask(prompt: "p")
    recovered.session = "asess_1"
    recovered.apply(.turnCreated("turn_1"))
    recovered.apply(.delta(item: "item_1", text: "See https://example.com/a"))
    let saved = ComputerItem.parse(message("See https://example.com/a\u{202E}."))!
    recovered.reconcile(
        ComputerSnapshot(status: "idle", error: nil, actions: [], consumed: 3), items: [saved],
        turn: ("turn_1", "completed", nil))
    recovered.apply(.delta(item: "item_1", text: "See https://example.com/a"))
    demand(recovered.state == .ready, "ready after a completed turn with an answer")
    demand(recovered.answer == "See https://example.com/a.", "no duplicated or hidden text")
    demand(recovered.cited.map(\.absoluteString) == ["https://example.com/a"], "cited address")

    // Required actions.
    let hostile = ComputerAction.parse([
        "type": "computer_use_approval_request", "request_id": "req_2",
        "request": ["type": "browser_origin_access", "origin": "https://good.example@evil.example/x"],
    ])
    demand(hostile?.validOrigin == false, "origin with user info cannot be approved")
    demand(ComputerReply.origin(approve: true).event(for: hostile!) == nil, "no approval event for it")
    demand(ComputerReply.origin(approve: false).event(for: hostile!) != nil, "it can be denied")
    let signIn = ComputerAction.parse([
        "type": "computer_use_approval_request", "request_id": "req_3",
        "request": [
            "type": "browser_authentication", "credential_origin": "https://example.com",
            "fields": [["id": "f1", "label": "Password", "type": "password", "required": true]],
        ],
    ])!
    let secret = "hunter2-site-password"
    let submitted = ComputerReply.signIn(option: nil, values: ["f1": secret]).event(for: signIn)
    demand(submitted != nil, "sign-in submit event")
    var holder = ComputerTask(prompt: "p")
    holder.session = "asess_1"
    holder.apply(.requiresAction([signIn]))
    demand(holder.state == .needsYou, "sign-in needs you")
    demand(
        !String(decoding: try JSONEncoder().encode(holder), as: UTF8.self).contains(secret),
        "site password never saved")
    let call = ComputerAction.parse([
        "type": "function_call", "turn_id": "turn_1", "call_id": "call_1", "name": "ask_user",
        "arguments": ["question": "Which store?"],
    ])!
    let result = ComputerReply.answer("Downtown").event(for: call)
    demand(
        result?["turn_id"] as? String == "turn_1" && result?["call_id"] as? String == "call_1", "matching ids"
    )
    let foreign = ComputerAction.parse([
        "type": "function_call", "turn_id": "turn_1", "call_id": "call_2", "name": "submit_order",
        "arguments": ["sku": "1"],
    ])!
    demand(foreign.kind == .function, "unknown function is not a question")
    demand(ComputerReply.answer("yes").event(for: foreign) == nil, "unknown function can only be declined")
    demand(ComputerReply.decline.event(for: foreign)?["success"] as? Bool == false, "decline result")

    // A scheduled job and its log round-trip through the archive.
    var schedule = ComputerSchedule(
        prompt: "p", time: ScheduleTime(hour: 9, minute: 0, weekdays: [1], timezone: "UTC")!, baseline: "b")
    schedule.receipts = [.init(id: "ainv_1", started: .now, seen: .now, outcome: .unchanged, cost: 2)]
    let copy = try JSONDecoder().decode(ComputerSchedule.self, from: JSONEncoder().encode(schedule))
    demand(copy == schedule && copy.receipts.count == 1, "schedule round-trips")

    try await checkComputerCenter()
    try await checkKeepGoing()
    print(
        "Hosted computer tasks: creation, unknown outcome, events, reconcile, approval, key, keep-going and stop passed"
    )
}

@MainActor private func checkComputerCenter() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let agents = ScriptedAgents()
    let keys = MemoryKeys()
    let files = MemoryFiles()
    let notices = Notices()
    let permitMark = UUID()
    func services() -> ComputerCenter.Services {
        ComputerCenter.Services(
            keys: keys, transport: agents, files: files,
            permit: { notices.add(ComputerNotice(task: permitMark, state: .working)) },
            notify: { notices.add($0) },
            pause: { _ in try? await Task.sleep(for: .milliseconds(5)) })
    }
    let store = Store(localFolder: root)
    store.computerServices = services()
    let computers = store.computers!
    let channel = store.channel.id

    // Nothing is sent or saved before the key is accepted.
    computers.request("  ", in: channel)
    demand(computers.setup?.prompt == "" && store.issue == nil, "blank draft opens an editable request")
    computers.request("  Find the opening hours  ", in: channel)
    demand(computers.setup?.prompt == "Find the opening hours" && !computers.connected, "setup first")
    demand(agents.sent.isEmpty, "asking sends nothing")
    let wrong = await computers.connect("eyJhbGciOi.chatgpt.token")
    demand(wrong != nil && agents.sent.isEmpty, "a ChatGPT-style token is rejected locally")
    agents.answer { _ in json(["error": ["code": "invalid_api_key"]], status: 401) }
    let refused = await computers.connect(testKey)
    demand(refused != nil && keys.current == nil, "a refused key is not saved")
    agents.answer { _ in throw URLError(.timedOut) }
    let offline = await computers.connect(testKey)
    demand(offline != nil && keys.current == nil, "an unchecked key is not saved")
    agents.answer { _ in
        json(["data": [Any](), "has_more": false], headers: ["OpenAI-Organization": "org-test"])
    }
    let accepted = await computers.connect(testKey)
    demand(accepted == nil && keys.current?.key == testKey, "accepted key saved")
    demand(computers.identity?.organization == "org-test" && computers.identity?.project == nil, "identity")
    let check = agents.sent.last { $0.path == "/v1/agents/sessions" }!
    demand(
        check.method == "GET" && check.path == "/v1/agents/sessions" && check.query == "limit=1",
        "cheap check")
    demand(check.headers["openai-beta"] == "agents=v1", "beta header")
    demand(check.headers["authorization"] == "Bearer " + testKey, "bearer key")
    var empty = computers.setup!
    empty.prompt = "  "
    let countBefore = agents.sent.count
    computers.start(empty)
    demand(computers.setup != nil && agents.sent.count == countBefore, "no empty task can start")

    var edited = computers.setup!
    edited.prompt = "Find the holiday hours"
    store.state.channels[0].draft = "Another draft"
    store.locked = true
    computers.start(edited)
    demand(
        computers.setup?.id == edited.id && store.channel.draft == "Another draft"
            && store.channel.computerTasks?.isEmpty == true && agents.sent.count == countBefore,
        "failed save leaves the editor open and the composer intact without sending")
    store.locked = false
    store.issue = nil
    store.state.channels[0].draft = ""

    // Unknown outcome: saved as sent, never sent twice, found by metadata.
    var creates = 0
    var listed = [[String: Any]]()
    var current = session("in_progress")
    var items = [[String: Any]]()
    var turns = [[String: Any]]()
    var posted = [[String: Any]]()
    var deleted = false
    agents.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions"):
            creates += 1
            throw URLError(.networkConnectionLost)
        case ("GET", "/v1/agents/sessions"): return json(["data": listed, "has_more": false])
        case ("GET", "/v1/agents/sessions/asess_1"):
            return deleted ? json([:], status: 404) : json(current)
        case ("GET", "/v1/agents/sessions/asess_1/items"): return json(["data": items, "has_more": false])
        case ("GET", "/v1/agents/sessions/asess_1/turns"): return json(["data": turns])
        case ("GET", "/v1/agents/sessions/asess_1/artifacts"):
            return json([
                "data": [["id": "art_1", "path": "/workspace/outputs/hours.csv", "size_bytes": 4]],
                "has_more": false,
            ])
        case ("GET", "/v1/agents/sessions/asess_1/artifacts/art_1/content"):
            return AgentsResponse(status: 200, body: Data("a,b\n".utf8))
        case ("POST", "/v1/agents/sessions/asess_1/events"):
            posted += sent.body["events"] as? [[String: Any]] ?? []
            return json([:], status: 202)
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            deleted = true
            return json(["id": "asess_1", "deleted": true])
        default: return json([:], status: 500)
        }
    }
    computers.start(computers.setup!)
    let id = store.channel.computerTasks!.first!.id
    await wait { computers.task(id)?.state == .paused }
    demand(creates == 1, "creation sent once")
    demand(!notices.all.contains { $0.task == permitMark }, "In Blot only never asks to send alerts")
    demand(computers.task(id)?.creationUnknown == true, "outcome unknown, not failed and not ready")
    demand(computers.task(id)?.note.contains("not sent again") == true, "honest note")
    let created = agents.sent.first { $0.method == "POST" }!
    demand(
        (created.body["metadata"] as? [String: Any])?["request_id"] as? String == id.uuidString, "metadata")

    // Relaunch: a new store reads the saved task and looks it up without creating.
    store.channel.alerts = .whenItNeedsMe
    store.save()
    let relaunched = Store(localFolder: root)
    relaunched.computerServices = services()
    let second = relaunched.computers!
    demand(second.task(id)?.creationUnknown == true, "unknown outcome survives relaunch")
    await second.check(id)
    second.suspend()
    demand(creates == 1 && second.task(id)?.session == nil, "no match yet, still not created again")
    listed = [["id": "asess_1"]]
    current = session("requires_action", actions: [originRequest])
    turns = [["id": "turn_1", "status": "in_progress"]]
    await second.refresh()
    second.suspend()
    let found = second.task(id)!
    demand(creates == 1 && found.session == "asess_1", "session recovered by metadata")
    demand(found.state == .needsYou && found.actions.first?.origin == "https://example.com", "origin request")
    // The alert is sent from its own task, after the state is saved.
    let asks = ComputerNotice(task: id, state: .needsYou, alerts: .whenItNeedsMe)
    await wait { notices.all.last == asks }
    demand(notices.all.last == asks, "needs-you notice carries the channel's alerts choice")
    // The alert uses the shared fixed text and is held back during quiet hours.
    let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
    let night = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: .now)!
    let hours = QuietHours(enabled: true)
    let alert = asks.notification(quietHours: hours, at: noon)
    demand(alert?.identifier == "computer." + id.uuidString, "alert names only the task")
    demand(alert?.body == "A channel needs you." && alert?.interruptionLevel == .active, "shared alert text")
    // The channel's alerts choice decides what is posted.
    for state in [ComputerTask.State.needsYou, .ready] {
        let posts: [ChannelAlerts] = ChannelAlerts.allCases.filter {
            ComputerNotice(task: id, state: state, alerts: $0).notification(quietHours: hours, at: noon)
                != nil
        }
        demand(
            posts == (state == .ready ? [.whenSomethingChanges] : [.whenItNeedsMe, .whenSomethingChanges]),
            "alerts choice for \(state)")
        demand(
            !ChannelAlerts.allCases.contains {
                ComputerNotice(task: id, state: state, alerts: $0).notification(quietHours: hours, at: night)
                    != nil
            }, "no alert in quiet hours for \(state)")
    }
    demand(
        ComputerNotice(task: id, state: .ready).notification(quietHours: QuietHours(), at: noon) == nil,
        "In Blot only is the default")
    let result = ComputerNotice(task: id, state: .ready, alerts: .whenSomethingChanges)
        .notification(quietHours: hours, at: noon)
    demand(
        result?.body == "A result is ready in Blot." && result?.interruptionLevel == .passive,
        "shared result text")

    // Origin approval round trip.
    await second.respond(id, action: found.actions[0], reply: .origin(approve: true))
    second.suspend()
    let approval = posted.last!
    demand(approval["type"] as? String == "agent.session.input.computer_use_approval_request_result", "type")
    demand(approval["request_id"] as? String == "req_1", "request id")
    let response = approval["response"] as? [String: Any]
    demand(response?["type"] as? String == "browser_origin_access", "response type")
    demand(response?["decision"] as? String == "approve", "decision")
    demand(second.task(id)?.approvedOrigins == ["https://example.com"], "decision saved")
    let count = posted.count
    await second.respond(id, action: found.actions[0], reply: .origin(approve: true))
    second.suspend()
    demand(posted.count == count, "an answered request is not answered twice")

    // Events then a completed turn: Ready with answer, evidence and a file.
    current = session("idle")
    turns = [["id": "turn_1", "status": "completed"]]
    items = [
        [
            "id": "item_0", "type": "computer_use_call", "status": "completed", "turn_id": "turn_1",
            "title": "Opened example.com",
            "output": [
                "type": "computer_screenshot",
                "image_url": "data:image/jpeg;base64," + Data([0xFF, 0xD8, 0xFF]).base64EncodedString(),
            ],
        ], message("Open 9 to 5. https://example.com/hours"),
    ]
    agents.events([
        "garbage",
        line(["type": "agent.session.turn.output_text.delta", "item_id": "item_1", "delta": "Open"]),
        line(["type": "agent.session.turn.completed", "turn": ["id": "turn_1"]]),
        line(["type": "agent.session.idle"]),
    ])
    second.resume()
    // The screenshot is saved just after the state settles.
    await wait {
        second.task(id)?.state == .ready && second.task(id)?.steps.first?.shot != nil
            && notices.all.last?.state == .ready
    }
    let ready = second.task(id)!
    demand(ready.state == .ready && !ready.failed, "ready")
    demand(ready.answer == "Open 9 to 5. https://example.com/hours", "final answer")
    demand(
        ready.steps.first?.title == "Opened example.com" && ready.steps.first?.shot != nil, "step evidence")
    demand(ready.files.first?.name == "hours.csv", "artifact listed")
    // The alert is sent from its own task, after the state is saved.
    let done = ComputerNotice(task: id, state: .ready, alerts: .whenItNeedsMe)
    await wait { notices.all.last == done }
    demand(notices.all.last == done, "ready notice")
    demand(done.notification(quietHours: hours, at: noon) == nil, "ready posts nothing on When it needs me")
    // Tapping the alert finds the task's own channel, and no other.
    let tap = ReminderTap(identifier: notices.all.last!.identifier)
    demand(tap?.computerTask == true && tap?.id == id, "alert names the task")
    let home = relaunched.state.channels.first { $0.computerTasks?.contains { $0.id == id } == true }!.id
    demand(
        relaunched.state.reminderDestination(id) == .request(channel: home)
            && relaunched.state.computerDestination(id) == home, "alert opens the task's channel")
    let other = ReminderTap(identifier: ComputerNotice(task: UUID(), state: .ready).identifier)!
    demand(relaunched.state.reminderDestination(other.id) == .unavailable, "unknown task opens nothing")
    demand(ReminderTap(identifier: "computer.not-a-task") == nil, "malformed alert ignored")
    await second.download(id, file: "art_1")
    demand(second.task(id)?.files.first?.saved != nil && files.names.count == 2, "file and screenshot saved")

    // The key is nowhere in saved state, and never in a request body.
    relaunched.save()
    let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
    var scanned = 0
    while let file = enumerator?.nextObject() as? URL {
        guard let data = try? Data(contentsOf: file) else { continue }
        scanned += 1
        demand(data.range(of: Data(testKey.utf8)) == nil, "key found in " + file.lastPathComponent)
    }
    demand(scanned > 0, "archive scanned")
    demand(
        !String(decoding: try JSONEncoder().encode(relaunched.state), as: UTF8.self).contains(testKey),
        "key not in workspace export")
    for sent in agents.sent {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: sent.body), as: UTF8.self)
        demand(!text.contains(testKey) && !sent.query.contains(testKey), "key only in the header")
    }
    demand(!String(describing: ready).contains(testKey), "key not in task description")

    // Deleting the key disconnects, stops nothing and says so.
    var running = ComputerTask(prompt: "Still going")
    running.session = "asess_9"
    running.creation = .confirmed
    relaunched.state.channels[0].computerTasks?.append(running)
    // Finished work that still owes a deletion is open for rechecking, but it is not unfinished.
    var halted = ComputerTask(prompt: "Stopped late")
    halted.session = "asess_8"
    halted.creation = .confirmed
    halted.apply(.delta(item: "item_8", text: "Kept"))
    halted.state = .stopped
    halted.stopUnconfirmed = true
    var broken = halted
    broken.id = UUID()
    broken.failed = true
    relaunched.state.channels[0].computerTasks?.append(contentsOf: [halted, broken])
    let calls = agents.sent.count
    let problem = await second.disconnect(stopping: false)
    for kept in [halted, broken] {
        let after = second.task(kept.id)!
        demand(after.owesDeletion, "a settled task owing a deletion was covered")
        demand(
            after.state == .stopped && after.failed == kept.failed && after.answer == kept.answer
                && after.steps == kept.steps,
            "settled work keeps its final status and evidence without the key")
        demand(after.note.contains("isn’t deleted yet"), "and still says its session remains")
    }
    second.resume()
    demand(
        second.task(halted.id)?.state == .stopped && second.task(broken.id)?.failed == true,
        "and a return to the foreground without the key leaves it settled")
    demand(problem == nil && keys.current == nil && !second.connected, "key deleted")
    demand(agents.sent.count == calls, "disconnect alone cancels nothing")
    let left = second.task(running.id)!
    demand(left.state == .paused && left.note.contains("may still be running"), "running work named honestly")
    demand(second.task(id)?.state == .ready, "finished work untouched")
    await second.stop(running.id)
    demand(second.task(running.id)?.remote == .uncertain, "stop without a key admits it cannot stop OpenAI")
    demand(agents.sent.count == calls, "no request without a key")

    // Stop with a key: cancel, keep results, delete.
    agents.answer { _ in json(["data": [Any](), "has_more": false]) }
    _ = await second.connect(testKey)
    var active = ComputerTask(prompt: "Stop me")
    active.session = "asess_1"
    active.creation = .confirmed
    active.apply(.delta(item: "item_7", text: "Partial"))
    relaunched.state.channels[0].computerTasks?.append(active)
    deleted = false
    current = session("in_progress")
    var cancelled = false
    agents.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions/asess_1/events"):
            cancelled =
                (sent.body["events"] as? [[String: Any]])?.first?["type"] as? String
                == "agent.session.input.cancel"
            return json([:], status: 202)
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            deleted = true
            return json(["deleted": true])
        case ("GET", "/v1/agents/sessions/asess_1"): return json(session("idle"))
        case ("GET", _): return json(["data": [Any](), "has_more": false])
        default: return json([:], status: 500)
        }
    }
    await second.stop(active.id)
    let stopped = second.task(active.id)!
    demand(cancelled && deleted, "cancel then delete")
    demand(stopped.state == .stopped && stopped.remote == .deleted && !stopped.failed, "stopped honestly")
    demand(stopped.answer == "Partial", "partial result kept")

    // An allowed origin covers one task. The same origin in a later task waits for the person.
    var approvals = [[String: Any]]()
    agents.answer { sent in
        if sent.method == "POST" { approvals += sent.body["events"] as? [[String: Any]] ?? [] }
        return json([:], status: sent.method == "POST" ? 202 : 500)
    }
    let asked = ComputerAction.parse(originRequest)!
    var again = ComputerTask(prompt: "Again")
    again.session = "asess_1"
    again.creation = .confirmed
    again.apply(.requiresAction([asked]))
    relaunched.state.channels[0].computerTasks?.append(again)
    await second.respond(again.id, action: asked, reply: .origin(approve: true))
    second.suspend()
    demand(approvals.count == 1, "one approval sent")
    var later = ComputerTask(prompt: "Third")
    later.session = "asess_1"
    later.creation = .confirmed
    relaunched.state.channels[0].computerTasks?.append(later)
    await second.apply(later.id, .requiresAction([asked]))
    second.suspend()
    demand(approvals.count == 1, "no approval is reused")
    demand(
        second.task(later.id)?.actions.map(\.id) == ["req_1"], "the same origin asks again in a later task")

    var partial = ComputerTask(prompt: "p")
    partial.apply(
        .text(item: "m", text: "Open 9 to 5.\nCouldn’t check:\n- Holiday hours (blocked by a CAPTCHA)"))
    demand(partial.unchecked == ["Holiday hours (blocked by a CAPTCHA)"], "couldn't check list")

    // A locked Keychain is not a missing key.
    let lockedKeys = MemoryKeys()
    try lockedKeys.save(ComputerCredential(key: testKey, identity: KeyIdentity()))
    lockedKeys.locked = true
    let third = Store(localFolder: root)
    third.computerServices = ComputerCenter.Services(keys: lockedKeys, transport: agents, files: files)
    third.computers!.resume()
    lockedKeys.locked = false
    third.computers!.request("Again", in: third.channel.id)
    demand(third.computers!.connected, "key found once Keychain unlocks")
    try await checkComputerSecurity()
}

private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: ComputerTask
    private(set) var readyWithoutEvidence = false
    private(set) var states = [ComputerTask.State]()
    init(_ task: ComputerTask) { self.task = task }
    var current: ComputerTask { lock.withLock { task } }
    func update(_ change: (inout ComputerTask) -> Void) -> ComputerTask {
        lock.withLock {
            change(&task)
            if task.state == .ready, task.steps.first?.shot == nil { readyWithoutEvidence = true }
            if states.last != task.state { states.append(task.state) }
            return task
        }
    }
}

/// One check per finding of the independent security review.
@MainActor private func checkComputerSecurity() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let agents = ScriptedAgents()
    let keys = MemoryKeys()
    let asks = Notices()
    try keys.save(ComputerCredential(key: testKey, identity: KeyIdentity()))
    let store = Store(localFolder: root)
    store.computerServices = ComputerCenter.Services(
        keys: keys, transport: agents, files: MemoryFiles(),
        permit: { asks.add(ComputerNotice(task: UUID(), state: .working)) },
        pause: { _ in try? await Task.sleep(for: .milliseconds(1)) })
    store.channel.alerts = .whenItNeedsMe
    let computers = store.computers!
    var calls = [String]()
    var deleted = false
    agents.answer { sent in
        calls.append(sent.method + " " + sent.path)
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions"): return json(session("in_progress"))
        case ("POST", "/v1/agents/sessions/asess_1/events"): return json([:], status: 202)
        case ("GET", "/v1/agents/sessions/asess_1/items"): return json(["data": [Any](), "has_more": false])
        case ("GET", "/v1/agents/sessions/asess_1/artifacts"):
            return json(["data": [Any](), "has_more": false])
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            deleted = true
            return json(["id": "asess_1", "deleted": true])
        default: return json([:], status: 500)
        }
    }

    // Stop while the create request is in flight, and a second tap on Start.
    let (opened, open) = AsyncStream<Void>.makeStream()
    agents.hold { sent in
        guard sent.method == "POST", sent.path == "/v1/agents/sessions" else { return }
        for await _ in opened { break }
    }
    computers.request("Find the hours", in: store.channel.id)
    let setup = computers.setup!
    computers.start(setup)
    computers.start(setup)
    demand(store.channel.computerTasks?.count == 1, "a second start adds no task")
    let id = store.channel.computerTasks![0].id
    await wait { agents.sent.contains { $0.method == "POST" } }
    await wait { asks.all.count == 1 }
    demand(asks.all.count == 1, "a channel with alerts on asks once to send them")
    let stopping = Task { await computers.stop(id) }
    await wait { computers.task(id)?.stopRequested == true }
    let held = computers.task(id)!
    demand(
        held.state == .working && !held.settled && held.session == nil,
        "stopping, not stopped, before the answer")
    var notes = [held.note]
    open.yield()
    open.finish()
    while computers.task(id)?.remote != .deleted, notes.count < 4000 {
        notes.append(computers.task(id)?.note ?? "")
        try? await Task.sleep(for: .milliseconds(1))
    }
    await stopping.value
    computers.suspend()
    let stopped = computers.task(id)!
    demand(stopped.session == "asess_1" && stopped.state == .stopped, "the late session is kept and stopped")
    demand(stopped.remote == .deleted && deleted, "the late session is deleted")
    demand(calls.contains("POST /v1/agents/sessions/asess_1/events"), "the late session is cancelled")
    demand(!notes.contains { $0.contains("Starting") }, "never shows Starting after Stop")
    demand(
        !calls.contains { $0.hasSuffix("/events") && $0.hasPrefix("GET") }, "a stopped task is not followed")
    let creates = agents.sent.filter { $0.method == "POST" && $0.path == "/v1/agents/sessions" }
    demand(creates.count == 1, "one create request for two starts")
    demand(
        creates[0].headers["idempotency-key"] == "create-" + id.uuidString, "idempotency key from the task")
    demand(
        (creates[0].body["metadata"] as? [String: Any])?["request_id"] as? String == id.uuidString,
        "request id kept for reconciliation")

    // Origins are judged as sent, before any cleaning.
    func origin(_ raw: String) -> ComputerAction {
        ComputerAction.parse([
            "type": "computer_use_approval_request", "request_id": "req_o",
            "request": ["type": "browser_origin_access", "origin": raw],
        ])!
    }
    let unsafe = [
        "https://example.com\nhttps://evil.example", "https://example.com\u{07}",
        "https://exa\u{200B}mple.com",
        "https://example.com\u{202E}", "https://example.com\u{200F}", " https://example.com",
        "https://user:pw@example.com", "https://user@example.com", "https://example.com:8443\u{200D}",
        "https://example.com/" + String(repeating: "a", count: 600),
    ]
    for raw in unsafe {
        let action = origin(raw)
        demand(!action.validOrigin, "unsafe origin is deny-only: " + String(reflecting: raw))
        demand(
            ComputerReply.origin(approve: true).event(for: action) == nil, "no approval for an unsafe origin")
        demand(
            ComputerReply.origin(approve: false).event(for: action) != nil, "an unsafe origin can be denied")
        let signIn = ComputerAction.parse([
            "type": "computer_use_approval_request", "request_id": "req_s",
            "request": [
                "type": "browser_authentication", "credential_origin": raw,
                "fields": [["id": "f1", "label": "Password", "type": "password", "required": true]],
            ],
        ])!
        var task = ComputerTask(prompt: "p")
        if let shown = signIn.origin {
            task.decisions.append(.init(origin: shown, approved: true, date: .now))
        }
        demand(!signIn.validOrigin, "unsafe sign-in origin is refused")
        demand(
            ComputerReply.signIn(option: nil, values: ["f1": "x"]).event(for: signIn) == nil,
            "nothing is sent to an unsafe sign-in origin")
    }
    let ported = origin("https://example.com:8443")
    demand(
        ported.validOrigin && ported.origin == "https://example.com:8443",
        "a port is shown and approved as sent")
    demand(
        ComputerReply.origin(approve: true).event(for: ported) != nil,
        "a plain origin with a port can be approved")

    // Subagent text is not the answer.
    let sub: [String: Any] = ["id": "turn_s", "subagent_id": "sub_1"]
    demand(
        AgentEvent.parse([
            "type": "agent.session.turn.output_text.delta", "item_id": "i", "delta": "hidden", "turn": sub,
        ]) == .ignored, "subagent delta ignored")
    demand(
        AgentEvent.parse([
            "type": "agent.session.turn.output_text.done", "item_id": "i", "text": "hidden", "turn": sub,
        ]) == .ignored, "subagent text ignored")
    demand(
        AgentEvent.parse([
            "type": "agent.session.turn.output_text.delta", "item_id": "i", "delta": "shown",
            "turn": ["id": "turn_1", "subagent_id": NSNull()],
        ]) == .delta(item: "i", text: "shown"), "root delta kept")
    demand(
        AgentEvent.parse(["type": "agent.session.turn.output_text.done", "item_id": "i", "text": "shown"])
            == .text(item: "i", text: "shown"), "root text kept")

    // Signing out of ChatGPT leaves the separate API key and its tasks alone.
    let before = agents.sent.count
    store.disconnect()
    demand(keys.current?.key == testKey && computers.connected, "sign-out keeps the API key")
    demand(agents.sent.count == before, "sign-out cancels nothing on OpenAI")

    // Evidence is saved before a reconciled task becomes Ready.
    var seed = ComputerTask(prompt: "p")
    seed.session = "asess_1"
    seed.creation = .confirmed
    let box = TaskBox(seed)
    let scripted = ScriptedAgents()
    scripted.answer { sent in
        switch sent.path {
        case "/v1/agents/sessions/asess_1": return json(session("idle"))
        case "/v1/agents/sessions/asess_1/turns":
            return json(["data": [["id": "turn_1", "status": "completed"]]])
        case "/v1/agents/sessions/asess_1/items":
            return json([
                "data": [
                    [
                        "id": "item_0", "type": "computer_use_call", "status": "completed",
                        "turn_id": "turn_1",
                        "title": "Opened example.com",
                        "output": [
                            "type": "computer_screenshot",
                            "image_url": "data:image/jpeg;base64,"
                                + Data([0xFF, 0xD8, 0xFF]).base64EncodedString(),
                        ],
                    ], message("Open 9 to 5."),
                ], "has_more": false,
            ])
        default: return json(["data": [Any](), "has_more": false])
        }
    }
    let runner = ComputerRunner(
        api: AgentsAPI(key: testKey, transport: scripted), files: MemoryFiles(),
        update: { _, change in box.update(change) })
    await runner.reconcile(seed.id)
    demand(box.current.state == .ready && box.current.steps.first?.shot != nil, "ready with evidence")
    demand(!box.readyWithoutEvidence, "never Ready before its evidence is saved")

    // More steps than a card keeps: the kept ones still show their screenshots.
    var long = ComputerTask(prompt: "p")
    long.session = "asess_1"
    long.creation = .confirmed
    let longBox = TaskBox(long)
    let shot = "data:image/jpeg;base64," + Data([0xFF, 0xD8, 0xFF]).base64EncodedString()
    let many: [[String: Any]] = (0..<70).map {
        [
            "id": "item_" + String($0), "type": "computer_use_call", "status": "completed",
            "turn_id": "turn_1", "title": "Step",
            "output": ["type": "computer_screenshot", "image_url": shot],
        ]
    }
    scripted.answer { sent in
        switch sent.path {
        case "/v1/agents/sessions/asess_1": return json(session("idle"))
        case "/v1/agents/sessions/asess_1/turns":
            return json(["data": [["id": "turn_1", "status": "completed"]]])
        case "/v1/agents/sessions/asess_1/items":
            return json(["data": many + [message("Done.")], "has_more": false])
        default: return json(["data": [Any](), "has_more": false])
        }
    }
    let longRunner = ComputerRunner(
        api: AgentsAPI(key: testKey, transport: scripted), files: MemoryFiles(),
        update: { _, change in longBox.update(change) })
    await longRunner.reconcile(long.id)
    let kept = longBox.current.steps
    demand(kept.count == 60 && kept.allSatisfy { $0.shot != nil }, "screenshots survive the step limit")
    await checkComputerLiveFindings()
}

/// What one live run of the Agents API showed that the first version assumed wrongly.
private func checkComputerLiveFindings() async {
    func seed() -> ComputerTask {
        var task = ComputerTask(prompt: "p")
        task.session = "asess_1"
        task.creation = .confirmed
        return task
    }
    func runner(_ agents: ScriptedAgents, _ box: TaskBox) -> ComputerRunner<AgentsAPI> {
        ComputerRunner(
            api: AgentsAPI(key: testKey, transport: agents), files: MemoryFiles(),
            update: { _, change in box.update(change) },
            pause: { _ in try? await Task.sleep(for: .milliseconds(1)) })
    }
    let none: [String: Any] = ["data": [Any](), "has_more": false]
    func live(_ status: String, actions: [Any] = []) -> [String: Any] {
        var value = session(status, actions: actions)
        value["spend_control"] = ["limit": 500, "consumed": NSNull()]
        return value
    }

    // 1. A stream that stays open with no events: the session is still read on a timer.
    let quiet = ScriptedAgents()
    quiet.silence(true)
    var reads = 0
    quiet.answer { sent in
        switch sent.path {
        case "/v1/agents/sessions/asess_1":
            reads += 1
            return json(live(reads < 4 ? "in_progress" : "idle"))
        case "/v1/agents/sessions/asess_1/turns":
            return json(["data": [["id": "turn_1", "status": reads < 4 ? "in_progress" : "completed"]]])
        case "/v1/agents/sessions/asess_1/items":
            return json(["data": reads < 4 ? [] : [message("Done.")], "has_more": false])
        default: return json(none)
        }
    }
    let followed = TaskBox(seed())
    let following = Task { await runner(quiet, followed).follow(followed.current.id) }
    for _ in 0..<3000 where followed.current.state != .ready { try? await Task.sleep(for: .milliseconds(2)) }
    demand(
        followed.current.state == .ready, "a silent open stream still reaches Ready by reading the session")
    demand(followed.current.spent == nil, "a null consumed amount is no amount")
    await following.value
    demand(quiet.sent.filter { $0.path.hasSuffix("/events") }.count == 1, "the open stream is not reopened")

    // 2. Cancel is accepted before it takes effect. Stopping until the turn says cancelled.
    let slow = ScriptedAgents()
    var turnReads = 0
    var gone = false
    var statesAtCancel = [ComputerTask.State]()
    let stopped = TaskBox(seed())
    slow.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions/asess_1/events"): return AgentsResponse(status: 202)
        case ("GET", "/v1/agents/sessions/asess_1/turns"):
            turnReads += 1
            if turnReads == 3 { statesAtCancel = stopped.states }
            return json(["data": [["id": "turn_1", "status": turnReads < 3 ? "in_progress" : "cancelled"]]])
        case ("GET", "/v1/agents/sessions/asess_1"):
            return gone
                ? json(["error": ["code": "not_found_error"]], status: 404) : json(live("in_progress"))
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            gone = true
            return json(["id": "asess_1", "object": "agent.session.deleted", "deleted": true])
        default: return json(none)
        }
    }
    let done = await runner(slow, stopped).stop(stopped.current.id)
    demand(turnReads == 3, "the turn is read until it is cancelled")
    demand(!statesAtCancel.contains(.stopped), "not Stopped while OpenAI still reports work in progress")
    demand(done?.state == .stopped && done?.remote == .deleted, "Stopped once cancelled and deleted")
    let after = await runner(slow, stopped).reconcile(stopped.current.id)
    demand(after?.state == .stopped && after?.remote == .deleted, "a deleted session is not read again")

    // 2b. The turn never ends in time: the stop is unconfirmed, never Stopped.
    let stuck = ScriptedAgents()
    stuck.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions/asess_1/events"): return AgentsResponse(status: 202)
        case ("GET", "/v1/agents/sessions/asess_1/turns"):
            return json(["data": [["id": "turn_1", "status": "in_progress"]]])
        case ("GET", "/v1/agents/sessions/asess_1"): return json(live("in_progress"))
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            return json(["error": ["code": "conflict"]], status: 409)
        default: return json(none)
        }
    }
    let unconfirmed = TaskBox(seed())
    let left = await runner(stuck, unconfirmed).stop(unconfirmed.current.id)
    let asked = stuck.sent.filter { $0.path.hasSuffix("/turns") }.count
    demand(asked == ComputerRunner<AgentsAPI>.stopChecks, "the wait for a cancel is bounded")
    demand(!unconfirmed.states.contains(.stopped), "an unconfirmed stop never shows Stopped")
    demand(left?.state == .paused && left?.settled == false, "an unconfirmed stop stays open")
    demand(left?.note.contains("Stop not confirmed") == true, "the card says the stop is unconfirmed")
    demand(
        left?.needsReconcile == true && left?.stopRequested == nil, "it is followed and can be stopped again")

    // 2c. The cancel lands later: the next read deletes the session the stop still owed.
    let late = ScriptedAgents()
    var erased = false
    late.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions/asess_1/events"): return AgentsResponse(status: 202)
        case ("GET", "/v1/agents/sessions/asess_1/turns"):
            return json(["data": [["id": "turn_1", "status": "cancelled"]]])
        case ("GET", "/v1/agents/sessions/asess_1"):
            return erased ? json(["error": ["code": "not_found_error"]], status: 404) : json(live("idle"))
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            erased = true
            return json(["id": "asess_1", "object": "agent.session.deleted", "deleted": true])
        default: return json(none)
        }
    }
    // An owed deletion that is cancelled halfway stays owed and claims nothing.
    let owing = unconfirmed.current
    let dead = ScriptedAgents()
    dead.answer { _ in throw CancellationError() }
    let cut = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return await runner(dead, unconfirmed).stop(owing.id)
    }
    let interrupted = await cut.value
    demand(
        interrupted?.stopUnconfirmed == true && interrupted?.state == owing.state
            && interrupted?.note == owing.note && interrupted?.stopRequested == nil,
        "an interrupted deletion stays owed")
    // The work ends and the deletion is interrupted again: the settled card says so and is still due.
    _ = unconfirmed.update {
        $0.state = .stopped
        $0.remote = .active
    }
    let recut = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return await runner(dead, unconfirmed).stop(owing.id)
    }
    let settledOwing = await recut.value
    demand(settledOwing?.needsReconcile == true, "a settled task that owes a deletion is still checked")
    var holder = Channel(name: "c")
    holder.computerTasks = [unconfirmed.current]
    demand(holder.openComputerTasks.count == 1, "and still counts as open")
    demand(settledOwing?.note.contains("isn’t deleted yet") == true, "the card says the session remains")
    // On a stream that stays open and silent, the follower still gets to the deletion.
    let hushed = ScriptedAgents()
    hushed.silence(true)
    var wiped = false
    // The work is still running on the first reads, so it ends while the stream is open.
    var looks = 0
    hushed.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions/asess_1/events"): return AgentsResponse(status: 202)
        case ("GET", "/v1/agents/sessions/asess_1/turns"):
            return json(["data": [["id": "turn_1", "status": looks < 3 ? "in_progress" : "cancelled"]]])
        case ("GET", "/v1/agents/sessions/asess_1"):
            looks += 1
            if wiped { return json(["error": ["code": "not_found_error"]], status: 404) }
            return json(live(looks < 3 ? "in_progress" : "idle"))
        case ("DELETE", "/v1/agents/sessions/asess_1"):
            wiped = true
            return json(["id": "asess_1", "object": "agent.session.deleted", "deleted": true])
        default: return json(none)
        }
    }
    var pending = seed()
    pending.state = .paused
    pending.stopUnconfirmed = true
    let quietOwing = TaskBox(pending)
    let lateRunner = ComputerRunner(
        api: AgentsAPI(key: testKey, transport: hushed), files: MemoryFiles(),
        update: { _, change in quietOwing.update(change) },
        pause: { _ in try? await Task.sleep(for: .milliseconds(1)) })
    let quietFollow = Task { await lateRunner.follow(quietOwing.current.id) }
    for _ in 0..<3000 where !wiped { try? await Task.sleep(for: .milliseconds(2)) }
    demand(wiped, "a silent open stream does not hold up an owed deletion")
    await quietFollow.value
    demand(quietOwing.current.remote == .deleted, "and the follower ends once it is deleted")
    // A single read, as a background refresh makes, is enough. No follower is needed.
    await runner(late, unconfirmed).reconcile(unconfirmed.current.id)
    demand(erased, "a stop that lands late still deletes the session")
    demand(
        unconfirmed.current.state == .stopped && unconfirmed.current.remote == .deleted
            && unconfirmed.current.stopUnconfirmed == nil, "and the card then says it is deleted")

    // 3. OpenAI made two sessions for one key, so an unknown create is looked up and never repeated.
    let twice = ScriptedAgents()
    var wanted = [String]()
    twice.answer { sent in
        if sent.method == "GET", sent.path == "/v1/agents/sessions" {
            wanted.append(sent.query.removingPercentEncoding ?? sent.query)
            return json(["data": [live("in_progress"), ["id": "asess_2", "object": "agent.session"]]])
        }
        return json([:], status: 500)
    }
    let unknown = TaskBox(ComputerTask(prompt: "p"))
    let doubled = await runner(twice, unknown).reconcile(unknown.current.id)
    demand(wanted == ["metadata[request_id]=" + unknown.current.id.uuidString], "looked up by request id")
    demand(doubled?.session == nil && doubled?.state == .paused, "two matches are not guessed between")
    demand(doubled?.note.contains("more than one session") == true, "the person is told there are two")
    demand(!twice.sent.contains { $0.method == "POST" }, "an uncertain create is never sent again")

    // 4. An answered request that OpenAI still lists for a moment is not asked again.
    let request: [String: Any] = [
        "type": "computer_use_approval_request", "request_id": "req_1", "turn_id": "turn_1",
        "request": ["type": "browser_origin_access", "origin": "https://example.com"],
    ]
    let stale = ScriptedAgents()
    var approvals = 0
    stale.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions/asess_1/events"):
            approvals += 1
            return AgentsResponse(status: 202)
        case ("GET", "/v1/agents/sessions/asess_1"): return json(live("requires_action", actions: [request]))
        case ("GET", "/v1/agents/sessions/asess_1/turns"):
            return json(["data": [["id": "turn_1", "status": "in_progress"]]])
        default: return json(none)
        }
    }
    let answering = TaskBox(seed())
    let first = await runner(stale, answering).reconcile(answering.current.id)
    demand(first?.state == .needsYou && first?.actions.count == 1, "the request is shown once")
    let problem = await runner(stale, answering).respond(
        answering.current.id, action: first!.actions[0], reply: .origin(approve: true))
    demand(problem == nil && approvals == 1, "an empty 202 is an accepted answer")
    let again = await runner(stale, answering).reconcile(answering.current.id)
    demand(
        again?.actions.isEmpty == true && again?.state == .working, "an answered request is not shown again")
    _ = answering.update { $0.apply(.requiresAction([ComputerAction.parse(request)!])) }
    demand(answering.current.actions.isEmpty, "nor when the stream repeats it")

    // 6. Cost is set out before a task starts, and the default cap is unchanged.
    let configuration = ComputerConfiguration()
    demand(configuration.spendLimit == 500, "500-cent default")
    demand(configuration.costNote.contains("a few hundred thousand tokens"), "token expectation")
    demand(configuration.costNote.contains("$5"), "cap shown")
    demand(ComputerConfiguration.unreportedCost.contains("didn’t report"), "no amount is said plainly")
}

@MainActor private func checkKeepGoing() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let agents = ScriptedAgents()
    let keys = MemoryKeys()
    let files = MemoryFiles()
    let store = Store(localFolder: root)
    store.computerServices = ComputerCenter.Services(
        keys: keys, transport: agents, files: files, pause: { _ in })
    let computers = store.computers!
    let channelID = store.channel.id

    // 1. Hidden without a key: no setup opens for new tasks or running workers, and switch is off by default.
    demand(!computers.hasSavedKey, "no key saved initially")
    demand(!store.state.keepGoingAutomatically, "Always keep going is off by default")
    store.channel.draft = "Summarize example.com"
    computers.requestKeepGoing(store.channel.draft, in: channelID)
    demand(computers.setup == nil, "Keep going composer flow hidden/ignored without a key")
    demand(store.channel.draft == "Summarize example.com", "draft preserved when no key")

    // Seed a running local worker.
    let workerA = Worker(
        title: "Blot", instructions: ["Summarize example.com"], phase: .running, note: "Working")
    let turnA = Turn(prompt: "Summarize example.com", workers: [workerA])
    store.channel.turns.append(turnA)
    computers.requestHandoff(worker: workerA.id, in: channelID)
    demand(computers.setup == nil, "Keep going handoff hidden/ignored without a key")

    // 2. Connect a key. Consent cancel keeps the draft and sends nothing.
    agents.answer { sent in
        switch (sent.method, sent.path) {
        case ("GET", "/v1/agents/sessions"):
            return json(["data": [Any](), "has_more": false])
        default:
            return json(["id": "asess_kg_1", "status": "in_progress"])
        }
    }
    let connectIssue = await computers.connect(testKey)
    demand(connectIssue == nil && computers.hasSavedKey, "key saved for keep going")

    computers.requestKeepGoing(store.channel.draft, in: channelID)
    demand(computers.setup?.isKeepGoing == true, "consent sheet opens when key is saved")
    let sentBeforeCancel = agents.sent.count
    computers.setup = nil  // User taps "Not now"
    demand(store.channel.draft == "Summarize example.com", "consent cancel preserves draft")
    demand(agents.sent.count == sentBeforeCancel, "consent cancel sends nothing to OpenAI")
    demand((store.channel.computerTasks ?? []).isEmpty, "consent cancel creates no task")

    // 3. Default sends task text only; transcript sent only when opted in.
    var lastInput: String?
    agents.answer { sent in
        if sent.method == "POST", sent.path == "/v1/agents/sessions" {
            lastInput = sent.body["input"] as? String
            return json(["id": "asess_kg_2", "status": "in_progress"])
        }
        if sent.path.hasSuffix("/events") { return AgentsResponse(status: 200) }
        return json(["id": "asess_kg_2", "status": "in_progress"])
    }
    let priorTurn = Turn(
        prompt: "Private prior question",
        workers: [
            Worker(
                title: "Blot", instructions: ["Private prior question"], phase: .finished,
                answer: "Private prior answer")
        ])
    store.channel.turns.insert(priorTurn, at: 0)

    computers.requestKeepGoing("Check status page", in: channelID)
    demand(computers.setup?.transcript != nil, "transcript option available when channel has history")
    computers.start(computers.setup!, includeTranscript: false)
    for _ in 0..<20 where lastInput == nil { try? await Task.sleep(for: .milliseconds(10)) }
    demand(lastInput == "Check status page", "default sends task text only")
    demand(lastInput?.contains("Private prior") == false, "transcript excluded by default")

    // 4. Handoff failure restores local worker as Paused with no duplicate session.
    var createAttempts = 0
    agents.answer { sent in
        if sent.method == "POST", sent.path == "/v1/agents/sessions" {
            createAttempts += 1
            return json(["error": ["message": "Rate limit exceeded"]], status: 429)
        }
        return json(["data": [Any]()])
    }
    let failingWorker = Worker(
        title: "Blot", instructions: ["Analyze logs"], phase: .running, note: "Working")
    let failingTurn = Turn(prompt: "Analyze logs", workers: [failingWorker])
    store.channel.turns.append(failingTurn)
    let tasksBeforeFail = store.channel.computerTasks?.count ?? 0
    let handedOffFail = await computers.handoffWorker(failingWorker.id, in: channelID)
    demand(!handedOffFail, "failed creation returns false")
    demand(createAttempts == 1, "exactly one creation attempt on failure")
    let restoredWorker = store.channel.turns.last?.workers.first
    demand(restoredWorker?.phase == .paused, "handoff failure restores local task as Paused")
    demand(restoredWorker?.handoffTask == nil, "no dangling handoff link on refused create")
    demand(
        (store.channel.computerTasks?.count ?? 0) == tasksBeforeFail, "no duplicate hosted card on failure")

    // 5. Generic alert carries no content and routes to the owning channel.
    let noticeTaskID = store.channel.computerTasks!.first!.id
    let readyNotice = ComputerNotice(task: noticeTaskID, state: .ready, alerts: .whenSomethingChanges)
    demand(readyNotice.identifier == "computer." + noticeTaskID.uuidString, "computer alert identifier")
    let midday = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
    let posted = readyNotice.notification(quietHours: QuietHours(), at: midday)
    demand(
        posted?.title == "Blot" && posted?.body == "A result is ready in Blot.",
        "alert carries no prompt or transcript content")
    let tap = ReminderTap(identifier: readyNotice.identifier)
    demand(tap?.computerTask == true && tap?.id == noticeTaskID, "ReminderTap recognizes computer alert")
    demand(store.state.computerDestination(noticeTaskID) == channelID, "alert routes to owning channel")

    // 6. Always keep going: switch OFF -> Paused (no handoff).
    var autoCreates = 0
    agents.answer { sent in
        if sent.method == "POST", sent.path == "/v1/agents/sessions" {
            autoCreates += 1
            return json(["id": "asess_auto_\(autoCreates)", "status": "in_progress"])
        }
        if sent.path.hasSuffix("/events") { return AgentsResponse(status: 200) }
        return json(["id": "asess_auto_1", "status": "in_progress"])
    }
    let offWorker = Worker(
        title: "Blot", instructions: ["Task when switch off"], phase: .running, note: "Working")
    store.channel.turns.append(Turn(prompt: "Task when switch off", workers: [offWorker]))
    demand(!store.state.keepGoingAutomatically, "switch starts off")
    let offResult = await store.handleContinuedProcessingExpiration(runID: offWorker.id)
    demand(!offResult && autoCreates == 0, "switch off never hands off to OpenAI")
    demand(store.channel.turns.last?.workers.first?.phase == .paused, "switch off pauses local task")

    // 7. Always keep going: switch ON -> one handoff, card reads "Working · on OpenAI · your API key", no duplicate.
    store.setAlwaysKeepGoing(true)
    demand(store.state.keepGoingAutomatically, "switch turned on")
    let onWorker = Worker(
        title: "Blot", instructions: ["Task when switch on"], phase: .running, note: "Working")
    store.channel.turns.append(Turn(prompt: "Task when switch on", workers: [onWorker]))
    let onResult = await store.handleContinuedProcessingExpiration(runID: onWorker.id)
    demand(onResult && autoCreates == 1, "switch on hands off once")
    demand(
        store.channel.turns.last?.workers.first?.canRetry == false,
        "handed-off worker is not retryable locally")
    let hostedTask = store.channel.computerTasks?.last
    demand(
        hostedTask?.taskKind == .keepGoing && hostedTask?.state == .working,
        "hosted keep-going task is working")
    demand(
        hostedTask?.note == "Working · on OpenAI · your API key",
        "card reads Working · on OpenAI · your API key")
    let secondTry = await store.handleContinuedProcessingExpiration(runID: onWorker.id)
    demand(!secondTry && autoCreates == 1, "repeat expiration call creates no duplicate session")

    // Workers with local attached source material are not handed off without their attachment.
    let repoWorker = Worker(
        title: "Blot", instructions: ["Analyze repo"], repo: "nrempel/blot", phase: .running,
        note: "Working")
    store.channel.turns.append(Turn(prompt: "Analyze repo", workers: [repoWorker]))
    computers.requestHandoff(worker: repoWorker.id, in: channelID)
    demand(computers.setup == nil, "manual handoff refused for worker with attached source material")
    let repoResult = await store.handleContinuedProcessingExpiration(runID: repoWorker.id)
    demand(!repoResult && autoCreates == 1, "automatic handoff skips worker with attached source material")
    demand(store.channel.turns.last?.workers.first?.phase == .paused, "attached worker pauses locally")

    // 8. ChatGPT plan pause NEVER triggers a handoff, even with switch ON and API key saved.
    store.state.planPause = .limit
    let planWorker = Worker(
        title: "Blot", instructions: ["Task during plan limit"], phase: .running, note: "Working")
    store.channel.turns.append(Turn(prompt: "Task during plan limit", workers: [planWorker]))
    let planResult = await store.handleContinuedProcessingExpiration(runID: planWorker.id)
    demand(!planResult && autoCreates == 1, "plan pause never triggers automatic paid fallback")
    demand(store.channel.turns.last?.workers.first?.phase == .paused, "plan pause keeps task Paused locally")
    store.state.planPause = nil

    // 8b. Wired Store.onContinuedProcessingExpiring hook (fired after expireContinuedRun saves .paused):
    let hookOffWorker = Worker(
        title: "Blot", instructions: ["Hook off task"], phase: .paused,
        note: "Paused in background at 10:00")
    store.channel.turns.append(Turn(prompt: "Hook off task", workers: [hookOffWorker]))
    store.setAlwaysKeepGoing(false)
    store.onContinuedProcessingExpiring?(hookOffWorker.generation)
    try? await Task.sleep(for: .milliseconds(30))
    demand(
        autoCreates == 1
            && store.channel.turns.last?.workers.first?.note == "Paused in background at 10:00",
        "onContinuedProcessingExpiring with switch off keeps default paused state")

    let hookOnWorker = Worker(
        title: "Blot", instructions: ["Hook on task"], phase: .paused,
        note: "Paused in background at 10:01")
    store.channel.turns.append(Turn(prompt: "Hook on task", workers: [hookOnWorker]))
    store.setAlwaysKeepGoing(true)
    store.onContinuedProcessingExpiring?(hookOnWorker.generation)
    for _ in 0..<20 where autoCreates < 2 { try? await Task.sleep(for: .milliseconds(10)) }
    demand(autoCreates == 2, "onContinuedProcessingExpiring with switch on hands off once")
    store.onContinuedProcessingExpiring?(hookOnWorker.generation)
    try? await Task.sleep(for: .milliseconds(30))
    demand(autoCreates == 2, "repeated onContinuedProcessingExpiring creates no duplicate")

    // 9. Stopping the original worker while handoff creation is in flight stops the remote session too.
    var stoppedRemote = false
    let stopWorker = Worker(
        title: "Blot", instructions: ["Task stopped during handoff"], phase: .running, note: "Working")
    store.channel.turns.append(Turn(prompt: "Task stopped during handoff", workers: [stopWorker]))
    agents.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions"):
            // Simulate user tapping Stop on the original worker while session creation is in flight.
            DispatchQueue.main.sync { MainActor.assumeIsolated { store.stop(stopWorker) } }
            return json(["id": "asess_stop_inflight", "status": "in_progress"])
        case ("POST", "/v1/agents/sessions/asess_stop_inflight/events"):
            stoppedRemote = true
            return json(["id": "asess_stop_inflight", "status": "cancelled"])
        case ("DELETE", "/v1/agents/sessions/asess_stop_inflight"):
            return json(["id": "asess_stop_inflight", "deleted": true])
        case ("GET", "/v1/agents/sessions/asess_stop_inflight"):
            return json(["id": "asess_stop_inflight", "status": "cancelled"])
        default:
            return json(["data": [Any](), "has_more": false])
        }
    }
    let stoppedResult = await computers.handoffWorker(stopWorker.id, in: channelID)
    for _ in 0..<20 where !stoppedRemote { try? await Task.sleep(for: .milliseconds(10)) }
    demand(!stoppedResult && stoppedRemote, "stopping original worker during handoff cancels remote session")
    if let stoppedTaskID = store.channel.computerTasks?.last?.id {
        computers.remove(stoppedTaskID)
        demand(
            store.channel.turns.last?.workers.first?.canRetry == true,
            "removing a stopped, deleted handoff with no answer restores local retry")
    }

    // 9b. A local retry started while an automatic handoff is in flight is never overwritten.
    var cancelledSuperseded = false
    let retriedWorker = Worker(
        title: "Blot", instructions: ["Task retried during handoff"], phase: .paused,
        note: "Paused in background at 10:02")
    store.channel.turns.append(Turn(prompt: "Task retried during handoff", workers: [retriedWorker]))
    let retriedTurnIndex = store.channel.turns.count - 1
    agents.answer { sent in
        switch (sent.method, sent.path) {
        case ("POST", "/v1/agents/sessions"):
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    store.channel.turns[retriedTurnIndex].workers[0].generation = UUID()
                    store.channel.turns[retriedTurnIndex].workers[0].phase = .running
                    store.channel.turns[retriedTurnIndex].workers[0].note = "Writing"
                }
            }
            return json(["id": "asess_superseded", "status": "in_progress"])
        case ("POST", "/v1/agents/sessions/asess_superseded/events"):
            cancelledSuperseded = true
            return json(["id": "asess_superseded", "status": "cancelled"])
        case ("DELETE", "/v1/agents/sessions/asess_superseded"):
            return json(["id": "asess_superseded", "deleted": true])
        case ("GET", "/v1/agents/sessions/asess_superseded"):
            return json(["id": "asess_superseded", "status": "cancelled"])
        default:
            return json(["data": [Any](), "has_more": false])
        }
    }
    let supersededResult = await computers.handoffWorker(
        retriedWorker.id, in: channelID, allowPaused: true)
    for _ in 0..<20 where !cancelledSuperseded { try? await Task.sleep(for: .milliseconds(10)) }
    demand(
        !supersededResult && cancelledSuperseded
            && store.channel.turns[retriedTurnIndex].workers[0].phase == .running,
        "local retry started during handoff is preserved and remote session is cancelled")

    // 10. Deleting the API key hides the feature and resets Always keep going.
    _ = await computers.disconnect(stopping: false)
    demand(
        !computers.hasSavedKey && !store.state.keepGoingAutomatically,
        "deleting key hides feature and resets switch")
}
