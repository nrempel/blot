import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@MainActor func checkSnapshotReceipt() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(localFolder: root)
    store.state.owner = UUID()
    store.channel.draft = "Original"
    let job = SnapshotJob(
        id: UUID(), address: BrowserSource.pages[0], channel: store.channel.id, owner: store.state.owner)
    func receipt(_ status: String, id: UUID? = nil, address: String? = nil) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "id": (id ?? job.id).uuidString, "url": address ?? job.address, "status": status,
            "fetched": "2026-12-01T01:02:03.000000+00:00", "finished": "2026-12-01T01:02:04.000000Z",
            "untrustedPage": ["text": "Evidence", "truncated": false, "title": "Source"],
        ])
    }
    try store.reserveSnapshot(job)
    let reopened = Store(localFolder: root)
    assert(reopened.channel.snapshotJob == job && reopened.channel.passage == nil)
    rejects { try reopened.reserveSnapshot(job) }
    for (status, code, outcome) in [
        ("accepted", 202, SnapshotJob.Outcome.accepted), ("running", 200, .running),
        ("interrupted", 200, .interrupted), ("source-unavailable", 200, .unavailable),
    ] {
        let result = try job.outcome(receipt(status), status: code)
        assert(result == outcome)
        rejects { try reopened.attachSnapshot(job, reviewed: receipt(status)) }
    }
    let data = try receipt("finished")
    rejects { _ = try job.outcome(data, status: 503) }
    rejects { try reopened.attachSnapshot(job, reviewed: receipt("finished", id: UUID())) }
    rejects {
        try reopened.attachSnapshot(job, reviewed: receipt("finished", address: BrowserSource.pages[1]))
    }
    let stopped = try receipt("interrupted")
    for (response, code) in [
        (stopped, 404), (stopped, 503), (data, 200), (try receipt("accepted"), 202),
        (try receipt("running"), 200), (try receipt("interrupted", id: UUID()), 200),
    ] {
        rejects { try reopened.clearFailedSnapshot(job, response: response, status: code) }
    }
    reopened.state.owner = UUID()
    rejects { try reopened.clearFailedSnapshot(job, response: stopped, status: 200) }
    rejects { try reopened.attachSnapshot(job, reviewed: data) }
    reopened.state.owner = job.owner
    assert(reopened.createChannel(named: "Other"))
    rejects { try reopened.attachSnapshot(job, reviewed: data) }
    rejects { try reopened.clearFailedSnapshot(job, response: stopped, status: 200) }
    reopened.open(job.channel)
    reopened.channel.passage = try Passage(name: "draft.txt", bytes: Data("Private".utf8))
    rejects { try reopened.attachSnapshot(job, reviewed: data) }
    assert(reopened.channel.passage?.text == "Private" && reopened.channel.snapshotJob == job)
    for terminal in [stopped, try receipt("source-unavailable")] {
        try reopened.clearFailedSnapshot(job, response: terminal, status: 200)
        let saved = Store(localFolder: root)
        assert(saved.channel.snapshotJob == nil && saved.channel.passage?.text == "Private")
        assert(saved.channel.draft == "Original")
        rejects { try reopened.clearFailedSnapshot(job, response: terminal, status: 200) }
        try reopened.reserveSnapshot(job)
    }
    reopened.channel.passage = nil
    try reopened.attachSnapshot(job, reviewed: data)
    rejects { try reopened.attachSnapshot(job, reviewed: data) }
    let restored = Store(localFolder: root)
    assert(restored.channel.draft == "Original" && restored.channel.turns.isEmpty)
    assert(restored.channel.passage?.text == "Evidence" && restored.channel.snapshotJob == nil)
    print("Receipt recovery, account and channel checks, duplicate delivery and occupied attachment passed")
}

/// Developer integration only. The short-lived secret arrives on a private
/// pipe and never becomes part of the persisted job or a process argument.
@MainActor func runLoopbackCheck(_ action: String, folder: URL) async throws {
    struct Grant: Decodable {
        let id: UUID
        let url, secret: String
        let port: UInt16
    }
    let grant = try JSONDecoder().decode(Grant.self, from: FileHandle.standardInput.readDataToEndOfFile())
    let store = Store(localFolder: folder)
    let job = SnapshotJob(
        id: grant.id, address: grant.url, channel: store.channel.id, owner: store.state.owner)
    let endpoint = URL(
        string: "http://127.0.0.1:\(grant.port)/v1/snapshots/" + job.id.uuidString.lowercased())!
    var request = URLRequest(url: endpoint, timeoutInterval: 60)
    request.setValue("Bearer " + grant.secret, forHTTPHeaderField: "Authorization")
    if action == "submit" {
        store.channel.draft = "Review before sending"
        try store.reserveSnapshot(job)
        request.httpMethod = "PUT"
        request.httpBody = Data(job.address.utf8)
    } else {
        guard store.channel.snapshotJob == job, ["status", "stop", "attach"].contains(action) else {
            throw Problem.invalid
        }
    }
    if action == "stop" { request.httpMethod = "DELETE" }
    let (data, response) = try await NoRedirect.session.data(for: request)
    guard let http = response as? HTTPURLResponse, http.mimeType == "application/json" else {
        throw Problem.invalid
    }
    switch try job.outcome(data, status: http.statusCode) {
    case .accepted where action == "submit": print("accepted")
    case .running where action == "status": print("running")
    case .interrupted, .unavailable:
        try store.clearFailedSnapshot(job, response: data, status: http.statusCode)
        let restored = Store(localFolder: folder)
        assert(restored.channel.snapshotJob == nil && restored.channel.passage == nil)
        assert(restored.channel.turns.isEmpty && restored.channel.draft == "Review before sending")
        print("ended")
    case .ready(let file) where action == "status" || action == "stop":
        assert(store.channel.passage == nil)
        print("ready", file.source!.address)
    case .ready(let file) where action == "attach":
        try store.attachSnapshot(job, reviewed: data)
        let restored = Store(localFolder: folder)
        assert(restored.channel.passage == file && restored.channel.draft == "Review before sending")
        assert(restored.channel.turns.isEmpty && restored.channel.snapshotJob == nil)
        print("attached", file.source!.address)
    default: throw Problem.invalid
    }
}
