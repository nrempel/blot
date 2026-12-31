import Foundation

@MainActor func checkBrief() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(localFolder: folder)
    let id = store.channel.id
    store.channel.draft = "Remember that the lease is private"
    let note = store.channel.capture!
    let draft = store.channel.draft
    assert(!store.reviseBrief(in: id, replacing: nil, with: note, consuming: "obsolete"))
    assert(store.reviseBrief(in: id, replacing: nil, with: note, consuming: draft))
    assert(store.channel.emptyComposer)
    let now = Date()
    let due = BriefItem(kind: .commitment, text: "Renew", shared: true, due: now.addingTimeInterval(86400))
    assert(store.reviseBrief(in: id, replacing: nil, with: due))
    assert(
        store.channel.attention(at: now) == due
            && store.channel.attention(at: now.addingTimeInterval(-1)) == nil)
    let snapshot = store.channel
    let worker = Worker(title: "Check", instructions: ["What next?"])
    let input = try store.state.input(for: worker, in: snapshot)
    assert(input.count == 2 && input.first!["content"]!.contains("Renew"))
    assert(!input.first!["content"]!.contains("private"))
    let other = Channel(name: "Design")
    let separate = try store.state.input(for: worker, in: other)
    assert(separate.count == 1)
    var completed = due
    completed.done = true
    assert(store.reviseBrief(in: id, replacing: due, with: completed))
    assert(!store.reviseBrief(in: id, replacing: due, with: nil))
    do {
        try store.state.checkContext(for: worker, from: snapshot)
        assertionFailure("Withdrawn context reused")
    } catch is Problem {}
    let reopened = Store(localFolder: folder)
    assert(
        reopened.channel.sharedBrief.isEmpty && reopened.channel.upcoming.isEmpty
            && reopened.channel.brief.count == 2)
    assert(reopened.reviseBrief(in: id, replacing: completed, with: due))
    assert(reopened.reviseBrief(in: id, replacing: note, with: nil))
    assert(reopened.erase(.clear, in: id) && reopened.channel.brief.isEmpty)
    print("Local capture, due window, opt-in context, withdrawal, completion and erasure passed")
}
