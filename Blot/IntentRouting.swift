import Foundation

struct IntentChannel: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let name: String
    let pinned: Bool
    let visited: Date
}

struct SpotlightChannelDonation: Equatable, Sendable {
    static let domain = "blot.channels"
    private static let prefix = "blot.channel."

    let channelID: UUID
    let title: String
    let contentDescription = "Blot channel"
    var identifier: String { Self.prefix + channelID.uuidString }
    var domainIdentifier: String { Self.domain }

    static func channelID(from identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
    }
}

enum IntentRoute: Equatable, Sendable {
    case openChannel(UUID)
    case askChannel(channelID: UUID, prompt: String)
    case whatNeedsMe
    case proactive(ReminderTap)
    case runRoutine(channelID: UUID, routineID: UUID)
    case newTask

    /// A new task takes over the screen: an open voice conversation ends and the composer gets focus.
    /// The other routes leave voice paused in its own channel.
    var startsComposing: Bool { self == .newTask }
}

enum IntentRouting {
    static func channels(in workspace: Workspace) -> [IntentChannel] {
        workspace.channels.filter { $0.archived != true }.sorted { left, right in
            if left.pinned != right.pinned { return left.pinned }
            return left.visited > right.visited
        }.map { IntentChannel(id: $0.id, name: $0.name, pinned: $0.pinned, visited: $0.visited) }
    }

    static func resolveChannel(id: UUID?, name: String?, in workspace: Workspace) -> IntentChannel? {
        let available = channels(in: workspace)
        if let id, let exact = available.first(where: { $0.id == id }) { return exact }
        guard let term = name?.trimmingCharacters(in: .whitespacesAndNewlines), !term.isEmpty else {
            return nil
        }
        return available.first { $0.name.localizedCaseInsensitiveCompare(term) == .orderedSame }
            ?? available.first {
                $0.name.range(of: term, options: [.caseInsensitive, .anchored], locale: .current) != nil
            }
            ?? available.first { $0.name.localizedCaseInsensitiveContains(term) }
    }

    /// A new task starts where the person last was. It never picks a different channel for them.
    static func newTaskChannel(in workspace: Workspace) -> IntentChannel? {
        resolveChannel(id: workspace.selected, name: nil, in: workspace)
    }

    static func suggestedChannels(in workspace: Workspace, matching query: String = "") -> [IntentChannel] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = channels(in: workspace)
        guard !term.isEmpty else { return available }
        let matches = available.filter { $0.name.localizedCaseInsensitiveContains(term) }
        guard let best = resolveChannel(id: nil, name: term, in: workspace) else { return matches }
        return [best] + matches.filter { $0.id != best.id }
    }

    static func spotlightDonations(for workspace: Workspace, allowed: Bool) -> [SpotlightChannelDonation] {
        guard allowed else { return [] }
        return workspace.channels.filter { $0.archived != true }
            .map { SpotlightChannelDonation(channelID: $0.id, title: $0.name) }
    }

    static func needsMeSummary(for workspace: Workspace, at now: Date = .now) -> String {
        let attention = Attention(workspace, at: now)
        let pending = attention.needsYou.count
        let ready = attention.sinceYouLeft.count
        let needs = pending == 1 ? "1 item needs you" : "\(pending) items need you"
        if attention.isEmpty { return "Nothing needs you right now." }
        if ready == 0 { return needs + "." }
        if pending == 0 {
            return ready == 1 ? "1 item is ready for review." : "\(ready) items are ready for review."
        }
        return needs + (ready == 1 ? " and 1 is ready for review." : " and \(ready) are ready for review.")
    }

    @MainActor static func apply(
        _ route: IntentRoute, to store: Store, includingArchived: Bool = false
    ) -> Bool {
        guard store.historyAvailable, !store.identityMismatch else { return false }
        switch route {
        case .openChannel(let id):
            guard
                store.state.channels.contains(where: {
                    $0.id == id && (includingArchived || $0.archived != true)
                })
            else { return false }
            store.open(id)
            return true
        case .askChannel(let id, let prompt):
            guard var channel = store.state.channels.first(where: { $0.id == id && $0.archived != true })
            else { return false }
            let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return apply(.openChannel(id), to: store) }

            channel.address(nil)
            let owner = store.state.owner
            if channel.draft == text {
                guard channel.preparedFollowUps == nil, channel.draftToSave(owner: owner) != nil else {
                    return false
                }
                return store.openSettingIntentDraft(channel)
            }
            if channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                channel.preparedFollowUps == nil
            {
                channel.draft = ""
            }
            guard channel.makeRoom(saving: channel.draftToSave(owner: owner), owner: owner) else {
                return false
            }
            channel.draft = text
            return store.openSettingIntentDraft(channel)
        case .whatNeedsMe:
            return true
        case .proactive(let tap):
            _ = applyProactive(tap, to: store)
            return true
        case .runRoutine(let channelID, let routineID):
            return store.startRoutine(routineID, in: channelID, trigger: .shortcuts) != nil
        case .newTask:
            return newTaskChannel(in: store.state) != nil
        }
    }

    @MainActor static func applyProactive(_ tap: ReminderTap, to store: Store) -> ProactiveRoute {
        let routed = store.state.proactiveRoute(for: tap)
        let route: ProactiveRoute
        if case .resolved = routed, tap.proactiveKind == .needsDecision {
            route = store.resolveDeepLink("assignment.\(tap.id)", kind: .needsYou)
        } else {
            route = routed
        }
        switch route {
        case .workerThread(let workerRoute):
            store.open(workerRoute.channel)
            store.channel.anchor = workerRoute.turn
        case .open(.assignment(let channelID, let turnID)):
            store.open(channelID)
            store.channel.anchor = turnID
        case .open(.followUp(let channelID, _)), .open(.routine(let channelID, _)),
            .open(.channel(let channelID)), .open(.check(let channelID, _)):
            store.open(channelID)
        case .resolved(_, let detail):
            store.issue = detail
        case .unavailable:
            store.issue = "That item isn’t available in this workspace. Check the selected ChatGPT account."
        }
        return route
    }
}
