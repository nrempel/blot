import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private let testKey = "sk-test-" + String(repeating: "k", count: 40)

/// A scripted stand-in for the Agents API. It records every request.
private final class ScriptedAgents: AgentsTransport, @unchecked Sendable {
    struct Sent {
        let method: String
        let path: String
        let query: String
        let body: [String: Any]
        let headers: [String: String]
    }

    private let lock = NSLock()
    private var log = [Sent]()
    private var handler: (Sent) throws -> AgentsResponse = { _ in AgentsResponse(status: 500) }
    private var stream = [String]()

    var sent: [Sent] { lock.withLock { log } }
    func answer(_ next: @escaping (Sent) throws -> AgentsResponse) { lock.withLock { handler = next } }
    func events(_ lines: [String]) { lock.withLock { stream = lines } }

    private func record(_ request: URLRequest) -> Sent {
        let body =
            request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let entry = Sent(
            method: request.httpMethod ?? "GET", path: request.url?.path ?? "",
            query: request.url?.query ?? "",
            body: body,
            // Linux Foundation rewrites header name case.
            headers: Dictionary(
                (request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) },
                uniquingKeysWith: { first, _ in first }))
        lock.withLock { log.append(entry) }
        return entry
    }

    func send(_ request: URLRequest) async throws -> AgentsResponse {
        let entry = record(request)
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
                continuation.finish()
            }
        )
    }
}

private final class MemoryKeys: ComputerKeys, @unchecked Sendable {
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

private final class MemoryFiles: ComputerFiles, @unchecked Sendable {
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

    // The future schedule shape holds many runs and round-trips.
    var schedule = ComputerSchedule(prompt: "p", timing: .periodic(expression: "0 9 * * 1", timezone: "UTC"))
    schedule.runs = [UUID(), UUID()]
    let copy = try JSONDecoder().decode(ComputerSchedule.self, from: JSONEncoder().encode(schedule))
    demand(copy == schedule && copy.runs.count == 2, "schedule seam round-trips")

    try await checkComputerCenter()
    print(
        "Hosted computer tasks: creation, unknown outcome, events, reconcile, approval, key and stop passed")
}

@MainActor private func checkComputerCenter() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let agents = ScriptedAgents()
    let keys = MemoryKeys()
    let files = MemoryFiles()
    let notices = Notices()
    func services() -> ComputerCenter.Services {
        ComputerCenter.Services(
            keys: keys, transport: agents, files: files, notify: { notices.add($0) },
            pause: { _ in try? await Task.sleep(for: .milliseconds(5)) })
    }
    let store = Store(localFolder: root)
    store.computerServices = services()
    let computers = store.computers!
    let channel = store.channel.id

    // Nothing is sent or saved before the key is accepted.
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
    let check = agents.sent.last!
    demand(
        check.method == "GET" && check.path == "/v1/agents/sessions" && check.query == "limit=1",
        "cheap check")
    demand(check.headers["openai-beta"] == "agents=v1", "beta header")
    demand(check.headers["authorization"] == "Bearer " + testKey, "bearer key")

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
    demand(computers.task(id)?.creationUnknown == true, "outcome unknown, not failed and not ready")
    demand(computers.task(id)?.note.contains("not sent again") == true, "honest note")
    let created = agents.sent.first { $0.method == "POST" }!
    demand(
        (created.body["metadata"] as? [String: Any])?["request_id"] as? String == id.uuidString, "metadata")

    // Relaunch: a new store reads the saved task and looks it up without creating.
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
    demand(notices.all.last == ComputerNotice(task: id, state: .needsYou), "needs-you notice")
    demand(!notices.all.last!.message.contains("example.com"), "notice carries no site")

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
    await wait { second.task(id)?.state == .ready }
    let ready = second.task(id)!
    demand(ready.state == .ready && !ready.failed, "ready")
    demand(ready.answer == "Open 9 to 5. https://example.com/hours", "final answer")
    demand(
        ready.steps.first?.title == "Opened example.com" && ready.steps.first?.shot != nil, "step evidence")
    demand(ready.files.first?.name == "hours.csv", "artifact listed")
    demand(notices.all.last == ComputerNotice(task: id, state: .ready), "ready notice")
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
    let calls = agents.sent.count
    let problem = await second.disconnect(stopping: false)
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

    // “Allow in this channel” answers the same origin for a later task, and only that origin.
    var again = ComputerTask(prompt: "Again")
    again.session = "asess_1"
    again.creation = .confirmed
    relaunched.state.channels[0].computerTasks?.append(again)
    var approvals = [[String: Any]]()
    agents.answer { sent in
        if sent.method == "POST" { approvals += sent.body["events"] as? [[String: Any]] ?? [] }
        return json([:], status: sent.method == "POST" ? 202 : 500)
    }
    let asked = ComputerAction.parse(originRequest)!
    let other = ComputerAction.parse([
        "type": "computer_use_approval_request", "request_id": "req_9",
        "request": ["type": "browser_origin_access", "origin": "https://other.example"],
    ])!
    relaunched.state.channels[0].computerTasks![relaunched.state.channels[0].computerTasks!.count - 1]
        .apply(.requiresAction([asked]))
    await second.respond(again.id, action: asked, reply: .origin(approve: true), remember: true)
    second.suspend()
    demand(relaunched.state.channels[0].computerOrigins == ["https://example.com"], "origin remembered")
    demand(approvals.count == 1, "one approval sent")
    var later = ComputerTask(prompt: "Third")
    later.session = "asess_1"
    later.creation = .confirmed
    relaunched.state.channels[0].computerTasks?.append(later)
    let quiet = notices.all.count
    await second.apply(later.id, .requiresAction([asked, other]))
    await wait { approvals.count == 2 }
    second.suspend()
    demand(
        approvals.count == 2 && approvals.last?["request_id"] as? String == "req_1",
        "remembered origin answered")
    demand(second.task(later.id)?.actions.map(\.id) == ["req_9"], "a new origin still waits for the person")
    demand(notices.all.count == quiet + 1, "the person is told about the new origin")
    second.forget(origin: "https://example.com", in: relaunched.state.channels[0].id)
    demand(relaunched.state.channels[0].computerOrigins == nil, "forgotten")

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
}
