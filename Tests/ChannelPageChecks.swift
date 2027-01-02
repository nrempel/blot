import Foundation

/// Portable checks for the channel page. See the ownership table in docs/design.md.
enum ChannelPageChecks {
    @MainActor static func run() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(localFolder: folder)
        let originalID = store.channel.id
        let deadline = Date().addingTimeInterval(3600)
        let original = [
            BriefItem(kind: .remit, text: "Private existing role"),
            BriefItem(kind: .remit, text: "Shared existing role", shared: true),
            BriefItem(kind: .decision, text: "Private decision"),
            BriefItem(kind: .procedure, text: "Shared procedure", shared: true),
            BriefItem(kind: .fact, text: "Private note"),
            BriefItem(kind: .commitment, text: "Later", shared: true, due: deadline.addingTimeInterval(3600)),
            BriefItem(kind: .commitment, text: "Soon", due: deadline),
            BriefItem(kind: .commitment, text: "Finished", shared: true, due: deadline, done: true),
        ]
        for item in original {
            assert(store.reviseBrief(in: originalID, replacing: nil, with: item))
        }
        let restored = Store(localFolder: folder)
        let entries = ChannelPageEntries(restored.channel)
        let displayed = entries.roles + entries.notes + entries.followUps + entries.completed
        assert(displayed.count == original.count)
        assert(
            Dictionary(uniqueKeysWithValues: displayed.map { ($0.id, $0.shared) })
                == Dictionary(uniqueKeysWithValues: original.map { ($0.id, $0.shared) }))
        assert(entries.followUps.map(\.text) == ["Soon", "Later"])
        assert(entries.completed.count == 1 && entries.completed[0].shared)

        let trip = ChannelPresets.derive(from: "  Plan a trip to Japan!  ")
        assert(trip.name == "Trip to Japan" && trip.icon == "airplane")
        let dinner = ChannelPresets.derive(from: "Please collect dinner recipes.")
        assert(dinner.name == "Collect dinner recipes" && dinner.icon == "fork.knife")
        let blank = ChannelPresets.derive(from: "   ... ")
        assert(blank.name.isEmpty && blank.icon == ChannelPresets.fallbackIcon)
        assert(ChannelPresets.derive(from: String(repeating: "a", count: 60)).name.count == 40)
        assert(ChannelPresets.derive(from: "Carpet samples").icon == ChannelPresets.fallbackIcon)
        assert(NewChannelDraft(responsibility: "??").title == "New channel")
        let older = try JSONDecoder().decode(Channel.self, from: JSONEncoder().encode(Channel(name: "Home")))
        assert(older.icon == nil && ChannelPresets.derive(from: older.name).icon == "house.fill")

        let draft = NewChannelDraft(responsibility: "  Track local bird sightings.  ")
        assert(draft.useInReplies && draft.title == "Track local bird sightings")
        assert(NewChannelDraft(name: "My channel", responsibility: draft.role).title == "My channel")
        assert(restored.createChannel(draft))
        let created = Store(localFolder: folder)
        let worker = Worker(title: "Review", instructions: ["What changed?"])
        let input = try created.state.input(for: worker, in: created.channel)
        assert(created.channel.id == draft.id && created.channel.sharedBrief.count == 1)
        assert(created.channel.icon == ChannelPresets.fallbackIcon)
        assert(!created.setChannelIcon("invalid.symbol", in: draft.id))
        assert(!created.setChannelIcon("leaf.fill", in: originalID))
        assert(created.setChannelIcon("leaf.fill", in: draft.id))
        assert(Store(localFolder: folder).channel.icon == "leaf.fill")
        assert(
            created.state.nextAvailableChannelName(draft.title.uppercased()) == draft.title.uppercased()
                + " 2")
        assert(created.state.nextAvailableChannelName("") == "")
        assert(input.first?["content"]?.contains(draft.role) == true)
        let old = created.state.channels.first { $0.id == originalID }!
        let previousInput = try created.state.input(for: worker, in: old)
        assert(previousInput.first?["content"]?.contains("Shared existing role") == true)
        assert(previousInput.first?["content"]?.contains("Private existing role") == false)
        assert(!created.createChannel(NewChannelDraft()))

        assert(created.setConnectionsDisabled(true, in: draft.id))
        assert(created.erase(.clear, in: draft.id))
        let clearedStore = Store(localFolder: folder)
        let cleared = clearedStore.channel
        assert(cleared.id == draft.id && cleared.name == draft.title && cleared.icon == "leaf.fill")
        assert(cleared.brief.isEmpty)
        assert(cleared.connectionsDisabled == true)
        assert(clearedStore.state.connectorChannel(draft.id) == nil)
        print("Clearing a channel preserves its saved connection pause")

        created.state.open(originalID)
        for item in displayed {
            var edited = item
            edited.text += " revised"
            assert(created.reviseBrief(in: originalID, replacing: item, with: edited))
            assert(!created.reviseBrief(in: originalID, replacing: item, with: nil))
            assert(created.reviseBrief(in: originalID, replacing: edited, with: nil))
        }
        let empty = Store(localFolder: folder)
        assert(empty.channel.id == originalID && empty.channel.brief.isEmpty)
        print("Channel page keeps saved sharing, uses newly written roles, and retains every brief group")
        print("Channel defaults, name collisions, invalid icon edits, and icon persistence passed")
    }
}
