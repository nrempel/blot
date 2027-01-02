import Foundation

extension Store {
    func setChannelAlerts(
        _ updated: ChannelAlerts, in channelID: UUID, muted: Bool = false,
        authorize: () async throws -> Bool
    ) async throws {
        let gone = Problem("This channel changed. Go back and open Alerts again.")
        let refused = Problem("Couldn't save. Try again.")
        func openChannel() -> Channel? {
            state.channels.first { $0.id == channelID && $0.archived != true }
        }
        guard let original = openChannel() else { throw gone }
        guard !locked, !identityMismatch, !away, !Task.isCancelled else { throw refused }
        let previous = channelAlerts(for: channelID)
        let owner = state.owner
        if !tour, !sourceTour, updated.isEnabled, !previous.isEnabled || original.muteResults == true {
            guard let allowed = try? await authorize() else { throw refused }
            guard allowed else {
                throw Problem("Allow notifications for Blot in Settings to receive alerts.")
            }
        }
        guard owner == state.owner, let current = openChannel(),
            current.alerts == original.alerts, current.muteResults == original.muteResults
        else { throw gone }
        guard !Task.isCancelled, setChannelAlerts(updated, for: channelID, muted: muted) else {
            throw refused
        }
        await flushProactiveReconcile()
    }

    func scheduleProactiveReconcile() {
        guard !usesFictionalIntentWorkspace, !sourceTour, !locked, !identityMismatch else { return }
        proactive.reconcile?.cancel()
        proactive.reconcile = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self else { return }
            await self.reconcileProactiveUpdates(inBackground: self.away)
        }
    }

    func flushProactiveReconcile() async {
        await proactive.reconcile?.value
    }

    func reconcileProactiveUpdates(
        inBackground: Bool? = nil, suppressedTurns: Set<UUID> = []
    ) async {
        guard !usesFictionalIntentWorkspace, !sourceTour, !locked, !identityMismatch else { return }
        let owner = state.owner
        let channelIDs = Set(state.channels.map(\.id))
        let existingPending = await proactive.pending(owner, channelIDs)
        let manualReminders = await proactive.manualReminders()
        let plan = proactive.scheduler.evaluate(
            workspace: state, now: proactive.now(), inBackground: inBackground ?? away,
            suppressedTurns: suppressedTurns,
            suppressedReminders: manualReminders,
            existingPendingIdentifiers: existingPending, quietHours: quietHours)
        if !plan.cancel.isEmpty { proactive.cancel(plan.cancel) }
        guard !plan.schedule.isEmpty else { return }
        guard await proactive.authorized() else { return }
        for notice in plan.schedule {
            do {
                try await proactive.post(notice, owner)
            } catch {
                issue = "Couldn’t schedule a proactive update. Check notification settings."
            }
        }
    }
}
