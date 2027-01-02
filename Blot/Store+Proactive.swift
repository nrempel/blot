import Foundation

extension Store {
    func setChannelAlerts(
        _ updated: ChannelAlerts, in channelID: UUID,
        authorize: () async throws -> Bool
    ) async throws {
        guard !locked, !identityMismatch, !away, !Task.isCancelled,
            let index = state.channels.firstIndex(where: { $0.id == channelID }),
            state.channels[index].archived != true
        else { throw Problem("Review this channel’s alert settings again.") }
        let previous = channelAlerts(for: channelID)
        let owner = state.owner
        if !tour, !sourceTour, updated.isEnabled, !previous.isEnabled {
            guard try await authorize() else {
                throw Problem("Allow notifications for Blot in Settings to receive alerts.")
            }
        }
        guard !Task.isCancelled, owner == state.owner, setChannelAlerts(updated, for: channelID)
        else { throw Problem("This channel changed. Review alert settings again.") }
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
