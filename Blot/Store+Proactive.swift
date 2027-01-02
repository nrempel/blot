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
        if tour || sourceTour {
            state.channels[index].alerts = updated.isEnabled ? updated : nil
            return
        }
        let previous = state.channels[index].alerts ?? .inBlotOnly
        let owner = state.owner
        if updated.isEnabled && !previous.isEnabled {
            guard try await authorize() else {
                throw Problem("Allow notifications for Blot in Settings to receive alerts.")
            }
        }
        guard !locked, !identityMismatch, !away, !Task.isCancelled, owner == state.owner,
            let currentIndex = state.channels.firstIndex(where: { $0.id == channelID }),
            state.channels[currentIndex].archived != true
        else { throw Problem("This channel changed. Review alert settings again.") }
        var next = state
        next.channels[currentIndex].alerts = updated.isEnabled ? updated : nil
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your alert settings.")
        }
        state = next
        if (updated.alertsForNeedsMe && !previous.alertsForNeedsMe)
            || (updated.alertsForChanges && !previous.alertsForChanges)
        {
            proactive.scheduler.markExistingWorkSeen(in: state, channelID: channelID)
        }
        await reconcileProactiveUpdates()
    }

    func scheduleProactiveReconcile() {
        guard !tour, !sourceTour, !locked, !identityMismatch else { return }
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
        guard !tour, !sourceTour, !locked, !identityMismatch else { return }
        let owner = state.owner
        let channelIDs = Set(state.channels.map(\.id))
        let existingPending = await proactive.pending(owner, channelIDs)
        let manualReminders = await proactive.manualReminders()
        let plan = proactive.scheduler.evaluate(
            workspace: state, now: proactive.now(), inBackground: inBackground ?? away,
            suppressedTurns: suppressedTurns,
            suppressedReminders: manualReminders,
            existingPendingIdentifiers: existingPending)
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
