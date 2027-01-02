import Foundation

extension Store {
    enum FollowUpAction { case prepare, complete }

    /// The sidebar can outlive the data it displayed. Commit the reviewed
    /// item and destination together, without moving any text between channels.
    func actOnFollowUp(
        _ row: AttentionItem, action: FollowUpAction, saving: DraftToSave? = nil, now: Date = .now
    ) throws {
        guard case .followUp(let id, let key, let due) = row.id,
            let item = row.followUp, item.id == key, item.due == due, item.kind == .commitment,
            !item.done, due <= FollowUpWindow.horizon(from: now),
            let index = state.channels.firstIndex(where: { $0.id == id }),
            state.channels[index].name == row.channel,
            let position = state.channels[index].brief.firstIndex(of: item)
        else { throw Problem("This follow-up changed. Check Needs you again.") }

        var next = state
        var successor: BriefItem?
        switch action {
        case .prepare:
            guard !readingFile, pendingReview == nil, draftReview == nil,
                saving == nil || canChangeDraft,
                next.channels[index].makeRoom(saving: saving, owner: state.owner),
                let draft = next.channels[index].preparation(for: [item])
            else { throw Problem("Finish the draft in " + row.channel + " first. Nothing changed.") }
            next.channels[index].installPreparation(draft, for: [item])
            next.open(id)
        case .complete:
            if item.recurrence == nil {
                next.channels[index].savedItems?[position].done = true
            } else {
                var completed = item
                completed.done = true
                guard next.channels[index].recordBrief(completed, now: now, successor: &successor) else {
                    throw Problem("Check the follow-up date and repeat settings.")
                }
            }
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save that change. Check available storage.")
        }
        state = next
        if action == .prepare { cancelFileSelection() }
        scheduleSuccessor(successor, in: id, replacing: item)
        #if os(iOS)
            if action == .complete && !usesFictionalIntentWorkspace && !sourceTour {
                ReminderDelegate.clear([item.reminderID])
            }
        #endif
    }

    func prepare(_ item: BriefItem, saving: DraftToSave? = nil) -> Bool {
        prepare([item], in: channel.id, saving: saving)
    }

    func prepare(_ items: [BriefItem], in id: UUID, saving: DraftToSave? = nil) -> Bool {
        guard state.selected == id, !readingFile, pendingReview == nil, saving == nil || canChangeDraft,
            let index = state.channels.firstIndex(where: { $0.id == id }),
            let text = channel.preparation(for: items)
        else { return false }
        var next = state
        guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else { return false }
        next.channels[index].installPreparation(text, for: items)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func resolveFollowUpDraft(_ review: FollowUpReview, choice: FollowUpReview.Choice) -> Bool {
        guard channel.followUpReview == review, pendingReview == nil, draftReview == nil,
            direction == nil, let index = state.channels.firstIndex(where: { $0.id == review.id })
        else { return false }
        var next = state
        switch choice {
        case .keep: next.channels[index].preparedFollowUps = nil
        case .replace:
            guard let replacement = review.replacement else { return false }
            next.channels[index].installPreparation(replacement, for: review.current)
        }
        next.channels[index].localProposalDraft = nil
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    // Persist uncertainty before presenting the system editor. A crash cannot
    // tell us whether Add was tapped. Never present a replacement on launch.
    func beginCalendarDraft(_ draft: CalendarDraft, now: Date = .now) -> Bool {
        guard !locked, !identityMismatch, !tour, !sourceTour, draft.channel == state.selected,
            draft.start > now, let index = state.channels.firstIndex(where: { $0.id == draft.channel }),
            let position = channel.brief.firstIndex(of: draft.item)
        else { return false }
        var next = state
        next.channels[index].savedItems?[position].calendarReceipt = CalendarReceipt(id: draft.id)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    enum CalendarOutcome { case added, canceled, found, absent }

    @discardableResult
    func resolveCalendarDraft(_ id: UUID, item: UUID, in channelID: UUID, as outcome: CalendarOutcome) -> Bool
    {
        guard !locked, !identityMismatch, !tour, !sourceTour,
            let index = state.channels.firstIndex(where: { $0.id == channelID }),
            let position = state.channels[index].brief.firstIndex(where: {
                $0.id == item && $0.calendarReceipt == CalendarReceipt(id: id)
            })
        else { return false }
        var next = state
        switch outcome {
        case .added: next.channels[index].savedItems?[position].calendarReceipt?.status = .added
        case .found: next.channels[index].savedItems?[position].calendarReceipt?.status = .found
        case .canceled, .absent: next.channels[index].savedItems?[position].calendarReceipt = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func saveCalendarBatch(_ batch: CalendarBatch, current: [CalendarMoment], now: Date = .now) throws {
        guard !tour, !sourceTour, !locked, batch.channel == state.selected,
            let index = state.channels.firstIndex(where: { $0.id == batch.channel })
        else { throw Problem("Choose events in the current channel again.") }
        let copies = try batch.copies(in: channel, current: current, now: now)
        var next = state
        next.channels[index].savedItems = copies + channel.brief
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save these events. Check available storage.")
        }
        state = next
    }

    func dismissFollowUp(_ source: UUID) {
        guard let index = channel.turns.firstIndex(where: { $0.id == source }) else { return }
        channel.turns[index].suggestedDate = nil
        save()
    }

    func stopSharingBrief(_ review: BriefSharingReview) -> Bool {
        guard !review.entries.isEmpty, state.selected == review.channelID,
            review == BriefSharingReview(channel, owner: state.owner),
            let index = state.channels.firstIndex(where: { $0.id == review.channelID })
        else { return false }
        var next = state
        var items = channel.brief
        for i in items.indices { items[i].shared = false }
        next.channels[index].savedItems = items
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func saveAnswerFollowUps(_ plan: AnswerFollowUps) throws {
        guard !locked, !tour, !sourceTour, !identityMismatch,
            let index = state.channels.firstIndex(where: { $0.id == state.selected })
        else { throw Problem("Check the active account and channel.") }
        let items = try plan.entries(in: state)
        var next = state
        for item in items.reversed() {
            guard next.channels[index].keep(item) else {
                throw Problem("Check the follow-ups and try again.")
            }
        }
        if let turn = next.channels[index].turns.firstIndex(where: { $0.id == plan.capture.route.turn }) {
            next.channels[index].turns[turn].suggestedDate = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save these follow-ups. Check available storage.")
        }
        state = next
    }

    func reviseBrief(
        in id: UUID, replacing old: BriefItem?, with value: BriefItem?, consuming draft: String? = nil,
        answer: AnswerCapture? = nil, now: Date = .now, excluding exchanges: [BriefExchange] = []
    ) -> Bool {
        guard state.selected == id, let index = state.channels.firstIndex(where: { $0.id == id }),
            let key = old?.id ?? value?.id, channel.brief.first(where: { $0.id == key }) == old
        else { return false }
        if let answer {
            guard old == nil, draft == nil, value?.answerCopy == true, value?.source == answer.route.turn,
                answer.available(in: channel)
            else { return false }
        } else if let value, value.answerCopy != old?.answerCopy {
            return false
        }
        var next = state
        if !exchanges.isEmpty {
            guard let old, !identityMismatch else { return false }
            let recent = channel.briefExchanges(for: old, owner: state.owner)
            guard exchanges.allSatisfy(recent.contains) else { return false }
            for exchange in exchanges {
                guard let turn = next.channels[index].turns.firstIndex(where: { $0.id == exchange.id }) else {
                    return false
                }
                next.channels[index].turns[turn].omitFromContext = true
            }
        }
        var successor: BriefItem?
        if let draft {
            guard channel.draft == draft, channel.draftRole != nil, value != nil else { return false }
            next.channels[index].draft = ""
        }
        if var value {
            guard value.calendarReceipt == old?.calendarReceipt else { return false }
            // Moving an imported start never moves the original event.
            value.calendarEnd = value.due == old?.due ? old?.calendarEnd : nil
            value.inheritReminder(from: old)
            guard value.id == key, next.channels[index].recordBrief(value, now: now, successor: &successor)
            else { return false }
            if let source = value.source,
                let turn = next.channels[index].turns.firstIndex(where: { $0.id == source })
            {
                next.channels[index].turns[turn].suggestedDate = nil
            }
        } else {
            next.channels[index].savedItems?.removeAll { $0.id == key }
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        scheduleSuccessor(successor, in: id, replacing: old)
        #if os(iOS)
            if !usesFictionalIntentWorkspace, !sourceTour, let old, old.due != nil,
                value?.done == true || value?.due != old.due
            {
                ReminderDelegate.clear([old.reminderID])
            }
        #endif
        return true
    }

    func createChannel(_ draft: NewChannelDraft) -> Bool {
        guard !identityMismatch, !locked, pendingReview == nil, state.availableName(draft.title),
            !state.channels.contains(where: { $0.id == draft.id })
        else { return false }
        var created = Channel(id: draft.id, name: draft.title, icon: draft.resolvedIcon)
        if !draft.role.isEmpty {
            guard created.keep(BriefItem(kind: .remit, text: draft.role, shared: draft.useInReplies))
            else { return false }
        }
        return insertChannel(created, into: state)
    }

    func setChannelIcon(_ icon: String, in id: UUID) -> Bool {
        guard !identityMismatch, !locked, state.selected == id,
            let icon = ChannelPresets.validatedIcon(icon),
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return false }
        var next = state
        next.channels[index].icon = icon
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    /// Move only the exact reviewed text, atomically with selecting the new channel.
    func createChannel(
        named name: String, moving draft: ChannelDraft? = nil, asRole: Bool = false, shared: Bool = false,
        copying transfer: BriefTransfer? = nil
    ) -> Bool {
        guard state.availableName(name), !locked, pendingReview == nil else { return false }
        var created = Channel(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        var next = state
        if let transfer {
            guard draft == nil, !asRole, !shared, !identityMismatch, !tour, !sourceTour,
                !readingFile, draftReview == nil, direction == nil
            else { return false }
            created.savedItems = transfer.entries.map {
                BriefItem(kind: $0.kind, text: $0.text, copiedBrief: true)
            }
        } else if let draft {
            guard !readingFile, channel.movableDraft == draft,
                let index = next.channels.firstIndex(where: { $0.id == draft.id })
            else { return false }
            if asRole {
                guard var role = channel.draftRole else { return false }
                role.shared = shared
                guard created.keep(role) else { return false }
            } else {
                created.draft = draft.text
            }
            next.channels[index].draft = ""
        } else if asRole || shared {
            return false
        }
        return insertChannel(created, into: next)
    }

    private func insertChannel(_ created: Channel, into workspace: Workspace) -> Bool {
        var next = workspace
        next.channels.append(created)
        next.open(created.id)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        cancelFileSelection()
        state = next
        return true
    }

    func moveConversation(_ preview: ConversationMove, selected: Set<UUID>, named name: String) throws {
        guard !tour, !sourceTour, !locked, !identityMismatch, !away, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil, state.availableName(name),
            let current = ConversationMove(state, startingAt: preview.id),
            current.origin == preview.origin, current.owner == preview.owner, current.name == preview.name,
            current.recent == preview.recent, current.muted == preview.muted,
            selected.contains(preview.id),
            let index = state.channels.firstIndex(where: { $0.id == preview.origin })
        else { throw Problem("The channel changed. Check the name and reopen the conversation.") }
        let moved = preview.turns.filter { selected.contains($0.id) }
        guard moved.count == selected.count, moved == current.turns.filter({ selected.contains($0.id) })
        else { throw Problem("A selected message changed or is now linked to other work. Review it again.") }

        var next = state
        var created = Channel(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            recentMessages: current.recent, muteResults: current.muted)
        created.turns = moved
        created.anchor = preview.id
        let workers = Set(moved.flatMap(\.workers).map(\.id))
        if let sample = channel.onReturn?.sample, selected.contains(sample.turn) {
            next.channels[index].onReturn?.sample = nil
        }
        next.channels[index].turns.removeAll { selected.contains($0.id) }
        next.channels[index].updates?.removeAll { workers.contains($0) }
        if let anchor = channel.anchor, selected.contains(anchor) { next.channels[index].anchor = nil }
        next.channels.append(created)
        next.open(created.id)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the new channel. Your messages are still here.")
        }
        reading = nil
        state = next
    }

    enum Erasure {
        case request(UUID)
        case clear
        case delete
    }

    /// Publish one durable snapshot before cancelling streams or removing reminders.
    /// On a storage failure the old channel, active jobs and drafts are still intact.
    func erase(_ scope: Erasure, in channelID: UUID) -> Bool {
        guard !tour, !locked, state.selected == channelID,
            let index = state.channels.firstIndex(where: { $0.id == channelID })
        else { return false }
        let original = state.channels[index]
        if case .request = scope {
        } else if let tasks = original.computerTasks {
            // Erasing the card would drop the only control for a session that may still bill.
            guard !tasks.contains(where: { !$0.settled || ($0.session != nil && $0.remote != .deleted) })
            else {
                issue = "Stop this channel’s computer tasks and delete them from OpenAI first."
                return false
            }
        }
        if case .request = scope {
        } else if original.computerSchedules?.isEmpty == false {
            // Erasing the job would drop the only control for a schedule that keeps billing.
            issue = "Delete this channel’s scheduled jobs first."
            return false
        }
        var next = state
        let removed: [Turn]
        switch scope {
        case .request(let id):
            guard let turn = original.turns.first(where: { $0.id == id }) else { return false }
            removed = [turn]
            next.channels[index].removeRequest(id)
        case .clear:
            removed = original.turns
            next.channels[index] = Channel(
                id: original.id, name: original.name, icon: original.icon,
                pinned: original.pinned, recentMessages: original.recentMessages, archived: original.archived,
                muteResults: original.muteResults)
        case .delete:
            guard index != 0 else { return false }
            removed = original.turns
            next.remove(channelID)
        }

        let deleted = Set(removed.map(\.id))
        var cancelled = Set(removed.flatMap(\.workers).map(\.id))
        // A draft reference must stay visibly invalid. Removing it silently
        // would allow an unrelated send without the user's chosen evidence.
        let dependents = next.channels.flatMap(\.liveTurns).flatMap(\.workers).filter { worker in
            worker.phase == .running
                && worker.references.contains {
                    $0.channel == channelID && deleted.contains($0.turn)
                }
        }
        for worker in dependents {
            next.update(worker.id, generation: worker.generation) {
                $0.phase = .stopped
                $0.note = "Source removed. " + $0.stoppedNotice
            }
            cancelled.insert(worker.id)
        }
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        direction = nil
        pendingReview = nil
        draftReview = nil
        cancelFileSelection()
        state = next
        #if os(iOS) && (DEBUG || targetEnvironment(simulator))
            if let job = original.snapshotJob, !next.channels.contains(where: { $0.snapshotJob == job }) {
                Task { await BrowserTickets.shared.forget(job) }
            }
        #endif
        if let watch = original.docsWatch, !next.channels.contains(where: { $0.docsWatch?.id == watch.id }) {
            docsChecks.removeValue(forKey: watch.id)?.cancel()
        }
        if let check = original.repositoryCheck,
            !next.channels.contains(where: { $0.repositoryCheck?.id == check.id })
        {
            repositoryJobs.removeValue(forKey: check.id)?.cancel()
            clearPublicChange(check.id)
        }
        for id in cancelled { failures[id] = nil }
        cancelAttemptOptions(for: Set(cancelled))
        for id in cancelled { jobs.removeValue(forKey: id)?.cancel() }
        #if os(iOS)
            let retained = Set(next.channels.first { $0.id == channelID }?.brief.map(\.reminderID) ?? [])
            ReminderDelegate.clear(
                Array(deleted) + original.brief.map(\.reminderID).filter { !retained.contains($0) },
                includingResults: true)
        #endif
        if case .request = scope {
        } else {
            for task in original.computerTasks ?? [] { computerServices?.files.remove(task: task.id) }
        }
        return true
    }

    func setContext(_ enabled: Bool, for turn: UUID? = nil) {
        var updated = state
        guard let index = updated.channels.firstIndex(where: { $0.id == state.selected }) else { return }
        if let turn {
            guard let position = updated.channels[index].turns.firstIndex(where: { $0.id == turn }) else {
                return
            }
            updated.channels[index].turns[position].omitFromContext = !enabled
        } else {
            updated.channels[index].recentMessages = enabled
        }
        guard checkpointState(updated) else {
            scheduleSave()
            return
        }
        state = updated
    }

    /// Recompute the suggestion just before committing. A new event, a
    /// changed title or a different profile invalidates the old preview.
    private func movePositions(_ moves: [DayPlan.Move], now: Date) throws -> [(Int, Int)] {
        let stale = Problem("The schedule changed. Review the new times again.")
        guard !locked, !tour, !sourceTour, !identityMismatch, !moves.isEmpty,
            Set(moves.map { $0.entry.id }).count == moves.count
        else { throw stale }
        let scope = moves.first?.channelOnly
        guard scope == nil || scope == state.selected else { throw stale }
        let available = DayPlan.available(in: state, at: now, only: scope)
        let suggestions = DayPlan.moves(among: available, owner: state.owner, at: now, only: scope)
        return try moves.map { move in
            guard suggestions.contains(move),
                let index = state.channels.firstIndex(where: { $0.id == move.entry.channel }),
                let position = state.channels[index].brief.firstIndex(of: move.entry.item)
            else { throw stale }
            return (index, position)
        }
    }

    @discardableResult func moveFollowUp(_ move: DayPlan.Move, now: Date = .now) throws -> BriefItem {
        try moveFollowUps([move], now: now)[0]
    }

    /// One checkpoint across all selected channels. A stale choice or failed
    /// write leaves every deadline and notification intact.
    @discardableResult func moveFollowUps(_ moves: [DayPlan.Move], now: Date = .now) throws -> [BriefItem] {
        let positions = try movePositions(moves, now: now)
        var next = state
        var updated = [BriefItem]()
        for (move, (index, position)) in zip(moves, positions) {
            var item = move.entry.item
            item.due = move.date
            item.inheritReminder(from: move.entry.item)
            next.channels[index].savedItems?[position] = item
            updated.append(item)
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the new schedule. Check available storage.")
        }
        state = next
        for move in moves { clearDueAlert(move.entry.item.reminderID) }
        return updated
    }

    enum MoveAlertResult { case scheduled, unconfirmed }

    /// Permission comes before the change. Only the newly saved deadline
    /// can receive an alert, including when its channel is not selected.
    func moveAndAlert(_ move: DayPlan.Move, now: () -> Date = { .now }) async throws -> MoveAlertResult {
        let session = dueAlertSession
        _ = try movePositions([move], now: now())
        guard try await authorizeDueAlert() else {
            throw Problem("Allow notifications in Settings or choose Move without alert.")
        }
        try Task.checkCancellation()
        guard session == dueAlertSession else { throw Problem("Check the active account and try again.") }
        let moved = try moveFollowUp(move, now: now())
        let schedule = ReminderSchedule(date: move.date, frequency: .once, zone: .current)
        do {
            try await installDueAlert(
                moved, in: move.entry.channel, owner: move.owner, session: session,
                schedule: schedule, add: addDueAlert, clear: clearDueAlert)
            return .scheduled
        } catch {
            // The deadline is durable. An uncertain delivery must never replay the move.
            return .unconfirmed
        }
    }

    var roleChange: RoleChange? {
        guard canChangeDraft, !testingDrafts, !loading else { return nil }
        return RoleChange(state)
    }

    func applyRole(
        _ change: RoleChange, replacing target: UUID?, text: String, shared: Bool,
        excluding exchanges: [BriefExchange] = []
    ) throws {
        let original = change.roles.first { $0.id == target }
        guard roleChange == change, change.roles.isEmpty ? target == nil : original != nil else {
            throw Problem("The channel or role changed. Review your draft again.")
        }
        let value = BriefItem(
            id: original?.id ?? UUID(), kind: .remit,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines), shared: shared)
        guard value.valid,
            reviseBrief(
                in: change.id, replacing: original, with: value, consuming: change.draft, excluding: exchanges
            )
        else {
            throw Problem("Couldn’t save the role. Check available storage and the 12-entry sharing limit.")
        }
    }

    func setSharing(_ enabled: Bool) {
        let origin = channel.id
        if enabled == (channel.sharingGrant != nil) { return }
        channel.sharingGrant = enabled ? UUID() : nil
        if !enabled {
            for target in state.channels where target.id != origin {
                for worker in target.workers
                where worker.phase == .running && worker.references.contains(where: { $0.channel == origin })
                {
                    stop(worker)
                }
            }
        }
        save()
    }

    func preferenceReview(_ route: WorkerRoute) -> PreferenceReview? {
        guard !locked, !sourceTour, !identityMismatch, state.selected == route.channel,
            channel.archived != true, let worker = route.resolve(in: channel),
            !worker.isolatesContext, worker.phase == .finished, !worker.answer.isEmpty,
            let correction = worker.latestCorrection,
            !correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return PreferenceReview(
            route: route, generation: worker.generation, owner: state.owner, identity: accountStatus.identity,
            name: channel.name, correction: correction, previous: channel.preference,
            source: channel.preferenceSource)
    }

    /// Apply the reviewed edit or restore the exact rule that it replaced.
    /// Revalidate the source and destination even when undoing an earlier edit.
    func changePreference(_ review: PreferenceReview, text: String, undo: Bool = false) throws {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !away, !value.isEmpty, value != review.previous,
            let current = preferenceReview(review.route),
            let index = state.channels.firstIndex(where: { $0.id == review.route.channel })
        else { throw Problem("Check the correction and reopen the channel.") }
        if !undo, WritingPreference.action(in: value) != nil { throw Problem(WritingPreference.rejected) }
        let expected = PreferenceReview(
            route: review.route, generation: review.generation, owner: review.owner,
            identity: review.identity, name: review.name, correction: review.correction,
            previous: value, source: review.route.turn)
        guard current == (undo ? expected : review),
            !undo || review.source == nil || channel.turns.contains(where: { $0.id == review.source })
        else { throw Problem("The correction or preference changed. Review it again.") }
        var next = state
        next.channels[index].setPreference(
            undo ? review.previous : value, from: undo ? review.source : review.route.turn)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the preference. Check available storage.")
        }
        state = next
    }
}
