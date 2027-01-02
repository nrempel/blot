import Foundation

/// Instructions the person saved in one channel so that a trigger can start them later.
/// Saving a routine never schedules or sends anything.
struct SavedRoutine: Codable, Identifiable, Equatable, Sendable {
    static let nameLimit = 64
    static let instructionLimit = 4000

    var id = UUID()
    var name: String
    var instructions: String
    /// Off until the person lets Shortcuts send these instructions without a tap.
    var shortcutsMaySend: Bool?

    init(id: UUID = UUID(), name: String, instructions: String, shortcutsMaySend: Bool = false) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.instructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        self.shortcutsMaySend = shortcutsMaySend ? true : nil
    }

    var valid: Bool {
        !name.isEmpty && name.count <= Self.nameLimit && !name.contains(where: \.isNewline)
            && !instructions.isEmpty && instructions.count <= Self.instructionLimit
    }
}

/// The five states a person sees. Only a finished answer is Ready.
enum RoutineStatus: String, Equatable, Sendable {
    case working = "Working"
    case needsYou = "Needs you"
    case paused = "Paused"
    case ready = "Ready"
    case stopped = "Stopped"
}

/// What happened when a trigger asked for a routine. The record holds no instructions,
/// answers or credentials, only what is needed to find the request it started.
struct RoutineRun: Codable, Identifiable, Equatable, Sendable {
    enum Trigger: String, Codable, Sendable {
        case shortcuts = "Shortcuts"
        case manual = "Run now"
    }
    enum Outcome: String, Codable, Sendable {
        /// The request was sent and `turn` is its place in the channel.
        case sent
        /// The instructions wait in the composer. Nothing was sent.
        case draft
        /// Nothing changed in the channel. Nothing was sent.
        case held
    }
    static let kept = 20

    var id = UUID()
    let routine: UUID
    let name: String
    let trigger: Trigger
    let date: Date
    let outcome: Outcome
    var turn: UUID?
    var reason: String?

    func status(in channel: Channel) -> RoutineStatus {
        guard outcome == .sent else { return .needsYou }
        guard let turn, let workers = channel.turns.first(where: { $0.id == turn })?.workers,
            !workers.isEmpty
        else { return .stopped }
        let phases = workers.map(\.phase)
        if phases.contains(.blocked) { return .needsYou }
        if phases.contains(.running) { return .working }
        if phases.contains(.paused) { return .paused }
        if phases.contains(.partial) { return .needsYou }
        if phases.allSatisfy({ $0 == .finished }), workers.allSatisfy({ !$0.answer.isEmpty }) {
            return .ready
        }
        return .stopped
    }

    func detail(in channel: Channel) -> String {
        switch outcome {
        case .draft, .held: return reason ?? "Nothing was sent."
        case .sent:
            guard let turn, channel.turns.contains(where: { $0.id == turn }) else {
                return "Its request is no longer in this channel."
            }
            switch status(in: channel) {
            case .working: return "Blot is working on it."
            case .needsYou: return "Open the request to see what it needs."
            case .paused: return "Paused. Open the request to continue."
            case .ready: return "The answer is in the channel."
            case .stopped: return "Stopped before an answer was finished."
            }
        }
    }

    /// One line for Shortcuts. Never claims more than the saved state shows.
    func dialog(in channel: Channel) -> String {
        switch outcome {
        case .sent: "Started \(name) in \(channel.name). Blot is working."
        case .draft, .held: "Needs you. " + (reason ?? "Nothing was sent.")
        }
    }

    var caption: String {
        switch trigger {
        case .shortcuts: "Started by Shortcuts · \(name)"
        case .manual: "Started from Saved requests · \(name)"
        }
    }
}

struct IntentRoutine: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let name: String
    let channelID: UUID
    let channel: String
}

extension IntentRouting {
    static func routines(in workspace: Workspace, matching query: String = "") -> [IntentRoutine] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = Dictionary(uniqueKeysWithValues: workspace.channels.map { ($0.id, $0) })
        return channels(in: workspace).flatMap { channel in
            (names[channel.id]?.routines ?? []).filter(\.valid).map {
                IntentRoutine(id: $0.id, name: $0.name, channelID: channel.id, channel: channel.name)
            }
        }.filter {
            term.isEmpty || $0.name.localizedCaseInsensitiveContains(term)
                || $0.channel.localizedCaseInsensitiveContains(term)
        }
    }
}

extension Channel {
    mutating func record(_ run: RoutineRun) {
        routineRuns = Array(((routineRuns ?? []) + [run]).suffix(RoutineRun.kept))
    }

    /// The composer holds only text, so a routine would send nothing the person did not save in it.
    var carriesOnlyText: Bool {
        passage == nil && !includeSource && reference == nil && additionalReferences?.isEmpty != false
            && parallelReview != true
    }
}

@MainActor extension Store {
    /// Save, replace or remove one routine. Nothing is sent or scheduled.
    func editRoutine(_ value: SavedRoutine?, replacing previous: UUID?, in channelID: UUID) throws {
        guard historyAvailable, !identityMismatch,
            let index = state.channels.firstIndex(where: { $0.id == channelID && $0.archived != true })
        else { throw Problem("Reopen the channel to change its saved requests.") }
        var list = state.channels[index].routines ?? []
        if let previous {
            guard let position = list.firstIndex(where: { $0.id == previous }) else {
                throw Problem("This saved request changed. Open it again.")
            }
            list.remove(at: position)
            if let value {
                guard value.id == previous else {
                    throw Problem("This saved request changed. Open it again.")
                }
                list.insert(value, at: position)
            }
        } else if let value {
            list.append(value)
        }
        if let value {
            guard value.valid else { throw Problem("Enter a short name and a request.") }
            guard
                !list.contains(where: {
                    $0.id != value.id && $0.name.localizedCaseInsensitiveCompare(value.name) == .orderedSame
                })
            else { throw Problem("Another saved request in this channel has that name.") }
        }
        let before = state
        state.channels[index].routines = list.isEmpty ? nil : list
        guard save() else {
            state = before
            throw Problem("Couldn’t save the request. Check available storage.")
        }
    }

    /// Start a saved routine in its own channel and keep a record of what happened.
    /// Returns nil, changing nothing, when the routine or its channel is unavailable.
    @discardableResult
    func startRoutine(_ id: UUID, in channelID: UUID, trigger: RoutineRun.Trigger, now: Date = .now)
        -> RoutineRun?
    {
        guard historyAvailable, !identityMismatch,
            let home = state.channels.first(where: { $0.id == channelID && $0.archived != true }),
            let routine = home.routines?.first(where: { $0.id == id }), routine.valid
        else { return nil }
        func finish(_ outcome: RoutineRun.Outcome, turn: UUID? = nil, _ reason: String? = nil) -> RoutineRun {
            var run = RoutineRun(
                routine: id, name: routine.name, trigger: trigger, date: now, outcome: outcome)
            run.turn = turn
            run.reason = reason
            var stored = true
            if let index = state.channels.firstIndex(where: { $0.id == channelID }) {
                state.channels[index].record(run)
                stored = save()
            }
            if !stored {
                issue = "Couldn’t save the record of this run. Check available storage."
            } else if let reason, outcome != .sent {
                issue = reason
            }
            return run
        }
        let name = routine.name
        guard home.carriesOnlyText else {
            open(channelID)
            return finish(
                .held,
                "\(name) wasn’t sent. The composer in \(home.name) has an attachment or a selected answer."
            )
        }
        guard IntentRouting.apply(.askChannel(channelID: channelID, prompt: routine.instructions), to: self),
            state.selected == channelID, channel.draft == routine.instructions, channel.target == nil
        else {
            return finish(
                .held, "\(name) wasn’t sent. Finish what is open in \(home.name), then run it again.")
        }
        let waiting = "\(name) is in the composer in \(home.name). "
        if trigger == .shortcuts, routine.shortcutsMaySend != true {
            return finish(.draft, waiting + "Review it and send it. Nothing was sent.")
        }
        guard !channel.requestsStop else {
            return finish(
                .draft, waiting + "It reads as a stop command, so Blot didn’t send it. Nothing was stopped.")
        }
        guard canRequest else {
            let next =
                label == nil ? "Sign in with ChatGPT, then send it." : "Send it when Blot can ask again."
            return finish(.draft, waiting + next + " Nothing was sent.")
        }
        let known = Set(channel.turns.map(\.id))
        submit()
        guard state.selected == channelID,
            let started = channel.turns.last(where: { !known.contains($0.id) }),
            started.prompt == routine.instructions, !started.workers.isEmpty
        else {
            return finish(.draft, waiting + "Review it and send it. Nothing was sent.")
        }
        return finish(.sent, turn: started.id)
    }
}
