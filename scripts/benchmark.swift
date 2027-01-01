import Foundation

#if !canImport(Combine)
    protocol ObservableObject: AnyObject {}
    @propertyWrapper struct Published<Value> {
        var wrappedValue: Value
    }
#endif

extension Inference {
    func lookup(model: String, question: String) async throws -> WebAnswer {
        throw Problem.invalid
    }
    func stream(
        model: String, input: [[String: String]], preference: String,
        started: @escaping @MainActor () -> Void,
        performTool: @escaping @MainActor (DeviceCall, Date) throws -> Calculation?,
        deliver: @escaping @MainActor (String) -> Void
    ) async throws {
        throw Problem.invalid
    }
}

actor Account: PlanGrant {
    nonisolated let slot: AccountSlot
    init(slot: AccountSlot = .primary) { self.slot = slot }
    func status() throws -> AccountStatus { .enabled("Benchmark") }
    func owner() throws -> UUID? { slot.id }
    func disconnect() throws {}
    func access() async throws -> String { "benchmark" }
}

@main
struct Benchmark {
    static func elapsedMS(_ start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
    }

    static func measure(_ block: () throws -> Void) rethrows -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        try block()
        return elapsedMS(start)
    }

    static func percentile(_ samples: [Double], _ p: Double) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sorted = samples.sorted()
        let index = min(sorted.count - 1, max(0, Int(Double(sorted.count - 1) * p)))
        return sorted[index]
    }

    static func format(_ value: Double) -> String {
        String(format: "%.2f ms", value)
    }

    @MainActor
    static func main() throws {
        var channelCount = 200
        var turnsPerChannel = 2500  // 2500 turns = 5,000 messages (user + assistant) per channel
        var args = Array(CommandLine.arguments.dropFirst())
        while !args.isEmpty {
            let flag = args.removeFirst()
            if flag == "--channels", let next = args.first, let value = Int(next), value > 0 {
                channelCount = value
                args.removeFirst()
            } else if flag == "--turns", let next = args.first, let value = Int(next), value > 0 {
                turnsPerChannel = value
                args.removeFirst()
            } else if flag == "--messages", let next = args.first, let value = Int(next), value >= 2 {
                turnsPerChannel = value / 2
                args.removeFirst()
            }
        }

        let totalTurns = channelCount * turnsPerChannel
        let totalMessages = totalTurns * 2
        print(
            "Workspace benchmark: \(channelCount) channels x \(turnsPerChannel) turns (\(turnsPerChannel * 2) messages/channel, \(totalMessages) messages total)"
        )

        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("blot-bench-\(UUID().uuidString)")
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }

        let answerBody = String(
            repeating: "Checked the recent commits and verified the test output. ", count: 4)
        var workspace = Workspace(Channel(name: "General"))
        var channels: [Channel] = []
        channels.reserveCapacity(channelCount)
        let baseDate = Date(timeIntervalSince1970: 1_767_000_000)

        let buildMS = measure {
            for c in 0..<channelCount {
                var ch = Channel(name: c == 0 ? "General" : "Channel \(c)")
                ch.visited = baseDate.addingTimeInterval(Double(c) * 60)
                ch.turns.reserveCapacity(turnsPerChannel)
                for t in 0..<turnsPerChannel {
                    let prompt = "Check status item \(t) in channel \(c)"
                    let turnDate = baseDate.addingTimeInterval(Double(t) * 30)
                    var worker = Worker(title: "Blot", instructions: [prompt])
                    worker.updated = turnDate
                    worker.phase = .finished
                    worker.answer = "\(answerBody)#\(c)-\(t)"
                    ch.turns.append(Turn(id: UUID(), date: turnDate, prompt: prompt, workers: [worker]))
                }
                channels.append(ch)
            }
            workspace.channels = channels
            workspace.selected = channels[0].id
        }
        print("Fixture build:              \(format(buildMS))")

        let file = root.appendingPathComponent("workspace.json")
        let initialArchive = Archive(file: file)
        let initialSaveMS = try measure {
            try initialArchive.save(workspace)
        }
        print("Initial archive save:       \(format(initialSaveMS))")

        let coldLoadMS = try measure {
            let fresh = Archive(file: file)
            let loaded = try fresh.load()
            precondition(loaded.channels.count == channelCount)
        }
        print("Cold launch (Archive.load): \(format(coldLoadMS))")

        var store: Store!
        let storeInitMS = measure {
            store = Store(localFolder: root)
        }
        precondition(store.historyAvailable && store.state.channels.count == channelCount)
        print("Cold launch (Store.init):   \(format(storeInitMS))")

        // Sidebar computation (as Channels.swift evaluates in body)
        var sidebarSamples: [Double] = []
        let now = Date()
        for _ in 0..<5 {
            sidebarSamples.append(
                measure {
                    let sidebar = store.state.sidebar(at: now)
                    let catchUp = store.state.catchUpCount
                    var previews = 0
                    for ch in store.state.channels {
                        if !ch.preview.isEmpty { previews += 1 }
                    }
                    precondition(previews == channelCount && catchUp >= 0 && sidebar.attention.count >= 0)
                })
        }
        let sidebarAvg = sidebarSamples.reduce(0, +) / Double(sidebarSamples.count)
        print(
            "Sidebar + 200 previews:     avg \(format(sidebarAvg)), p95 \(format(percentile(sidebarSamples, 0.95)))"
        )

        // Channel switching (20 switches across distinct channels)
        var switchSamples: [Double] = []
        let switchCount = min(20, channelCount)
        for i in 1...switchCount {
            let targetID = store.state.channels[(i * 7) % channelCount].id
            switchSamples.append(
                measure {
                    store.open(targetID)
                    _ = store.channel.turns.last?.id
                })
        }
        let switchAvg = switchSamples.reduce(0, +) / Double(switchSamples.count)
        print(
            "Channel switch (Store.open):avg \(format(switchAvg)), p95 \(format(percentile(switchSamples, 0.95)))"
        )

        // Scrolling (100 scroll-position anchor updates in a 2500-turn channel)
        let activeTurns = store.channel.turns
        var scrollSamples: [Double] = []
        let scrollSteps = min(100, activeTurns.count)
        for i in 0..<scrollSteps {
            let idx = (i * (activeTurns.count / max(1, scrollSteps))) % activeTurns.count
            let turnID = activeTurns[idx].id
            scrollSamples.append(
                measure {
                    store.setAnchor(turnID)
                })
        }
        let scrollAvg = scrollSamples.reduce(0, +) / Double(scrollSamples.count)
        print(
            "Scroll anchor update:       avg \(format(scrollAvg)), p95 \(format(percentile(scrollSamples, 0.95)))"
        )

        // Typing latency in composer (50 keystrokes + composer computed properties)
        let sampleText = "Could you summarize the latest release notes for iOS?"
        var typingSamples: [Double] = []
        store.channel.draft = ""
        for ch in sampleText {
            typingSamples.append(
                measure {
                    store.draft.append(ch)
                    let current = store.channel
                    _ = store.publicQuestion
                    _ = store.formatRequest()
                    _ = store.questionAdditions
                    _ = store.homeRequest
                    _ = store.roleChange
                    _ = store.weeklyStart()
                    _ = store.recurringRevisit
                    _ = current.timingProposal()
                    _ = current.requestsStop
                    _ = current.followUpReview
                    _ = current.capture
                    _ = current.movableDraft
                    _ = current.suggestedRepo
                    _ = current.recipient
                    _ = current.blocked
                    _ = store.canDirectDraft
                    _ = store.canReviewDraft
                    _ = store.draftToSave(in: current.id)
                })
        }
        let typingAvg = typingSamples.reduce(0, +) / Double(typingSamples.count)
        print(
            "Composer keystroke:         avg \(format(typingAvg)), p95 \(format(percentile(typingSamples, 0.95)))"
        )

        // Draft autosave checkpoint (5 saves after single-char draft change)
        var saveSamples: [Double] = []
        for i in 0..<5 {
            store.channel.draft = "Updated draft \(i)"
            saveSamples.append(
                measure {
                    let ok = store.save()
                    precondition(ok)
                })
        }
        let saveAvg = saveSamples.reduce(0, +) / Double(saveSamples.count)
        print(
            "Draft autosave checkpoint:  avg \(format(saveAvg)), p95 \(format(percentile(saveSamples, 0.95)))"
        )
    }
}
