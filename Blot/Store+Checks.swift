import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension Store {
    func revisit(_ id: UUID, choice: Revisit.Choice? = nil) -> Revisit? {
        guard !tour, !sourceTour, !locked, !identityMismatch,
            let turn = (channel.turns.last?.id == id ? channel.turns.last : nil)
                ?? channel.turns.first(where: { $0.id == id }),
            !turn.workers.contains(where: { $0.phase == .running }), turn.needsDecision == nil
        else { return nil }
        let review = Revisit(
            choice: choice, owner: state.owner, channel: channel.id, name: channel.name, turn: turn)
        return review.options.isEmpty ? nil : review
    }

    /// Resolve an opaque reminder against local history. Never fall back
    /// to newer instructions when a specific version was requested.
    func reminderReview(_ id: UUID, version: String?) -> Revisit? {
        guard let version else { return revisit(id) }
        guard let generation = UUID(uuidString: version),
            let turn = channel.turns.first(where: { $0.id == id })
        else { return nil }
        let key = SavedAnswer.Key.generation(generation)
        let matches = turn.workers.flatMap { worker in
            worker.savedAnswers.filter { $0.id == key }.map { _ in worker.id }
        }
        guard matches.count == 1, let worker = matches.first else { return nil }
        let route = WorkerRoute(channel: channel.id, turn: id, worker: worker)
        return revisit(id, choice: .init(route: route, version: key))
    }

    var recurringRevisit: RecurringRevisit? {
        guard canChangeDraft, RecurringRevisit.mightMatch(channel.draft),
            channel.archived != true, channel.target == nil, channel.reference == nil,
            channel.additionalReferences?.isEmpty != false, channel.passage == nil,
            !channel.includeSource, channel.parallelReview != true, channel.preparedFollowUps == nil,
            let latest = channel.turns.last(where: { !$0.isComposerProposal }),
            let sample = revisit(latest.id)
        else { return nil }
        return RecurringRevisit(sample: sample, draft: channel.draft)
    }

    // Scheduling belongs to iOS. Only consume the reviewed phrase after the
    // notification center has accepted the request, never on cancellation.
    func finishRevisitReminder(_ proposal: RecurringRevisit) {
        guard recurringRevisit == proposal,
            let index = state.channels.firstIndex(where: { $0.id == proposal.sample.channel })
        else { return }
        var next = state
        next.channels[index].draft = ""
        if checkpointState(next) {
            state = next
        } else {
            issue = "The reminder is set. Your draft couldn’t be cleared."
        }
    }

    var canRevisit: Bool {
        channel.emptyComposer && channel.preparedFollowUps == nil && !readingFile && fileSelection == nil
            && pendingReview == nil && draftReview == nil && direction == nil
    }

    func prepareAgain(
        _ review: Revisit, worker: Worker, text: String, saving: DraftToSave? = nil,
        includeSample: Bool = false
    ) throws {
        guard channel.archived != true, revisit(review.id, choice: review.choice) == review,
            review.options.contains(worker),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let index = state.channels.firstIndex(where: { $0.id == review.channel })
        else { throw Problem("This request changed. Review it again.") }
        var next = state
        guard canChangeDraft, next.channels[index].makeRoom(saving: saving, owner: state.owner)
        else { throw Problem("Check the current draft first. It’s still here.") }
        if includeSample {
            guard let link = review.sampleLink, link.worker == worker.id,
                state.reviewed(link, in: review.channel) != nil
            else { throw Problem("Review the saved version again before adding it.") }
            next.channels[index].references = [link]
        }
        next.channels[index].draft = text
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the draft. Check available storage.")
        }
        state = next
    }

    func markCommitsReviewed(_ reviewed: SourceDestination, selected: Set<String>, now: Date = .now) throws {
        guard !tour, !sourceTour, !locked, !away, !identityMismatch, channel.archived != true,
            reviewed == SourceDestination(channel, owner: state.owner),
            let check = reviewed.check, let rows = reviewed.reviewableCommits(at: now),
            Set(rows.map(\.id)) == selected,
            let index = state.channels.firstIndex(where: { $0.id == reviewed.channel })
        else { throw Problem("Open the latest complete commit list in this channel and select all commits.") }
        var next = state
        let record = CommitCheck(
            id: check.id, repo: check.repo, window: check.window,
            result: .reviewed, date: now, commits: rows)
        next.channels[index].commitChecks = [record] + (channel.commitChecks ?? [])
        if channel.repo == nil { next.channels[index].repo = check.repo }
        next.channels[index].repositoryCheck = nil
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your review. The commit list is still here.")
        }
        state = next
        clearPublicChange(check.id)
    }

    func keepCheck(
        _ history: PublicHistory, from previous: Channel.ReviewContinuation,
        response: PublicHistory.Result?, in id: UUID, owner: UUID?, now: Date = .now
    ) throws {
        guard !tour, !sourceTour, !locked, !identityMismatch, state.owner == owner, channel.id == id,
            let index = state.channels.firstIndex(where: { $0.id == id }),
            let result = channel.commitCheckResult(history, from: previous, response: response, now: now)
        else { throw Problem("Check the source and dates again.") }
        var next = state
        let check = CommitCheck(
            id: UUID(), repo: history.repo, window: history.window, result: result, date: now)
        next.channels[index].commitChecks = [check] + (channel.commitChecks ?? [])
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this check. The previous dates still apply.")
        }
        state = next
    }

    func scheduleSuccessor(_ item: BriefItem?, in id: UUID) {
        guard let item, item.alertOnRepeat == true, item.recurrence != nil,
            !tour, !sourceTour, !testingDrafts, !identityMismatch
        else { return }
        let owner = state.owner
        let session = dueAlertSession
        Task {
            guard session == dueAlertSession else { return }
            do {
                try await scheduleDueAlert(
                    item, in: id, owner: owner, authorize: authorizeDueAlert,
                    add: addDueAlert, clear: clearDueAlert, successor: true)
            } catch {
                guard session == dueAlertSession, state.owner == owner,
                    state.channels.first(where: { $0.id == id })?.upcoming.contains(item) == true
                else { return }
                issue =
                    "The next follow-up was saved without an alert. Check notification settings and set one in the brief."
            }
        }
    }

    /// A saved follow-up survives denied permission. Never schedule for a
    /// replacement entry, even if it has the same deadline.
    func scheduleDueAlert(
        _ item: BriefItem, in id: UUID, owner: UUID?,
        authorize: () async throws -> Bool, add: (UUID, ReminderSchedule) async throws -> Void,
        clear: (UUID) -> Void, now: () -> Date = { .now }, successor: Bool = false
    ) async throws {
        let changed = Problem("The follow-up changed. Check the channel brief.")
        let session = dueAlertSession
        func current() -> Bool {
            session == dueAlertSession && !locked && !identityMismatch && !tour && !sourceTour
                && state.owner == owner
                && (channel.id == id || (successor && item.alertOnRepeat == true && item.recurrence != nil))
                && state.channels.first(where: { $0.id == id })?.upcoming.contains(item) == true
        }
        guard item.kind == .commitment, let due = item.due, current() else { throw changed }
        let schedule = ReminderSchedule(date: due, frequency: .once, zone: .current)
        let late = Problem("Choose a future minute in the brief.")
        guard let minute = schedule.components.date, minute > now() else { throw late }
        guard try await authorize() else {
            throw Problem("Allow notifications for Blot in Settings, then set an alert from the brief.")
        }
        guard current() else { throw changed }
        guard minute > now() else { throw late }
        try await installDueAlert(
            item, in: id, owner: owner, session: session, schedule: schedule, add: add, clear: clear)
    }

    func installDueAlert(
        _ item: BriefItem, in id: UUID, owner: UUID?, session: UUID, schedule: ReminderSchedule,
        add: (UUID, ReminderSchedule) async throws -> Void, clear: (UUID) -> Void
    ) async throws {
        try await add(item.reminderID, schedule)
        guard session == dueAlertSession, state.owner == owner,
            state.channels.first(where: { $0.id == id })?.upcoming.contains(item) == true
        else {
            clear(item.reminderID)
            throw Problem("The follow-up changed. Check the channel brief.")
        }
        scheduleProactiveReconcile()
    }

    func weeklyStart(now: Date = .now, calendar: Calendar = .current) -> WeeklyStart? {
        guard canChangeDraft, !testingDrafts, !away, !loading, channel.onReturn == nil,
            channel.repo != nil, !channel.draft.isEmpty
        else { return nil }
        return WeeklyStart(
            channel, owner: state.owner, sample: recurringRevisit, now: now, calendar: calendar)
    }

    func startWeekly(_ proposal: WeeklyStart, now: Date = .now, calendar: Calendar = .current) throws {
        guard weeklyStart(now: now, calendar: calendar) == proposal,
            let index = state.channels.firstIndex(where: { $0.id == proposal.id })
        else { throw Problem("The source, draft or time changed. Review the schedule again.") }
        var next = state
        next.channels[index].onReturn = ReturnCheck(
            repo: proposal.repo, owner: state.owner, weekly: proposal.weekly,
            sample: ReturnCheck.Sample(proposal.sample))
        next.channels[index].draft = ""
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the schedule. Your message is still here.")
        }
        state = next
    }

    func setCheckOnReturn(_ enabled: Bool, repo: String, in id: UUID, now: Date = .now) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch,
            channel.id == id, channel.repo == repo,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return }
        var next = state
        var stop: UUID?
        if enabled {
            guard channel.onReturn == nil, channel.archived != true,
                channel.nextReview(for: repo, now: now) != nil
            else { return }
            next.channels[index].onReturn = ReturnCheck(repo: repo, owner: state.owner)
        } else {
            guard let permission = channel.onReturn else { return }
            next.channels[index].onReturn = nil
            if let check = channel.repositoryCheck, check.permission == permission.id, check.active {
                stop = check.id
                next.channels[index].repositoryCheck = nil
            }
        }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        if !enabled { clearPublicChange(channel.repositoryCheck?.id) }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    func setWorkspaceReturn(_ enabled: Bool, permission: ReturnCheck, in id: UUID) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch,
            channel.id == id, channel.onReturn == permission, channel.archived != true,
            permission.repo == channel.repo, permission.owner == state.owner,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return }
        var next = state
        next.channels[index].onReturn?.onAppReturn = enabled ? true : nil
        if !enabled {
            next.channels[index].onReturn?.background = nil
            next.channels[index].onReturn?.alert = nil
        }
        var stop: UUID?
        if !enabled, let check = channel.repositoryCheck, check.active, check.permission == permission.id {
            stop = check.id
            next.channels[index].repositoryCheck = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        if !enabled { clearPublicChange(channel.repositoryCheck?.id) }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    func applyTiming(
        _ proposal: CheckTiming, now: Date = .now, calendar: Calendar = .current,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        let permission = proposal.permission
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away,
            channel.id == proposal.channel, channel.onReturn == permission, channel.archived != true,
            permission.repo == channel.repo, permission.owner == state.owner,
            proposal.draft == nil || channel.timingProposal(now: now, calendar: calendar) == proposal,
            let index = state.channels.firstIndex(where: { $0.id == proposal.channel })
        else { throw Problem("The check changed. Review its timing again.") }
        var next = state
        switch proposal.action {
        case .frequency(let weekly):
            guard channel.repositoryCheck?.active != true else {
                throw Problem("Finish the current check before changing its schedule.")
            }
            if let weekly {
                guard let zone = TimeZone(identifier: weekly.zone),
                    WeeklyCheck(
                        weekday: weekly.weekday, hour: weekly.hour, minute: weekly.minute,
                        zone: zone, after: now) == weekly
                else {
                    throw Problem("That time has passed. Review the next check.")
                }
            }
            next.channels[index].onReturn?.weekly = weekly
        case .once(let previous):
            guard canChangeDraft, let command = proposal.draft else { throw Problem.invalid }
            let source = try previous.history(permission.repo, now: now)
            try startRepositoryCheck(
                source, in: proposal.channel, automatic: nil,
                command: command, read: read)
            return
        case .pause(let date):
            guard date > now else { throw Problem("Choose a future date.") }
            next.channels[index].onReturn?.pausedUntil = date
        case .resume:
            guard let until = permission.pausedUntil, until > now else {
                throw Problem("The pause has ended.")
            }
            next.channels[index].onReturn?.pausedUntil = nil
        case .stop: next.channels[index].onReturn = nil
        }
        var stop: UUID?
        if proposal.action != .resume, let check = channel.repositoryCheck,
            check.active, check.permission == permission.id
        {
            stop = check.id
            next.channels[index].repositoryCheck = nil
        }
        if proposal.draft != nil { next.channels[index].draft = "" }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this change. Check your storage and try again.")
        }
        if proposal.action == .stop { clearPublicChange(channel.repositoryCheck?.id) }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    func setBackgroundCheck(_ enabled: Bool, permission: ReturnCheck, in id: UUID) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch,
            channel.id == id, channel.onReturn == permission, permission.onAppReturn == true,
            permission.owner == state.owner, permission.repo == channel.repo, channel.archived != true,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { return }
        var next = state
        next.channels[index].onReturn?.background = enabled ? true : nil
        var stop: UUID?
        if !enabled, permission.lastInBackground == true, let check = channel.repositoryCheck,
            check.active, check.permission == permission.id
        {
            stop = check.id
            next.channels[index].repositoryCheck = nil
        }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
        if let stop { repositoryJobs.removeValue(forKey: stop)?.cancel() }
    }

    // A system wake grants time, never permission. Recheck the active workspace
    // and choose at most one due source, giving the oldest attempt priority.
    private func refreshCandidate(at now: Date) -> Channel? {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch else { return nil }
        return state.channels.filter { origin in
            guard let permission = origin.onReturn, permission.background == true,
                permission.onAppReturn == true, permission.owner == state.owner,
                permission.repo == origin.repo, origin.archived != true, origin.repositoryCheck == nil,
                origin.target == nil, !origin.includeSource, origin.parallelReview != true,
                // A bound channel is never read anonymously. Skip it so the others keep their turn.
                !usesPrivateGitHub(origin.id)
            else { return false }
            return origin.nextReview(for: permission.repo, now: now) != nil
        }.min { ($0.onReturn?.next ?? .distantPast) < ($1.onReturn?.next ?? .distantPast) }
    }

    func nextPublicRefresh(at now: Date = .now) -> Date? {
        guard let candidate = refreshCandidate(at: now) else { return nil }
        return max(now.addingTimeInterval(900), candidate.onReturn?.next ?? now, publicHistoryRetryAt ?? now)
    }

    func cancelPublicRefresh() {
        for channel in state.channels {
            guard let check = channel.repositoryCheck, check.active, let permission = channel.onReturn,
                check.permission == permission.id, permission.lastInBackground == true
            else { continue }
            repositoryJobs[check.id]?.cancel()
        }
    }

    func refreshPublicHistory(
        now: Date = .now, available: @MainActor () -> Bool,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) async {
        guard !testServerMode, !Task.isCancelled, available(),
            publicHistoryRetryAt.map({ $0 <= now }) ?? true, let candidate = refreshCandidate(at: now),
            let permission = candidate.onReturn, permission.next.map({ $0 <= now }) ?? true
        else { return }
        let owner: UUID?
        do { owner = try await account.owner() } catch { return }
        guard !Task.isCancelled, available(), owner == state.owner, responseWindow == nil,
            repositoryJobs.isEmpty,
            let origin = refreshCandidate(at: now), origin.id == candidate.id, origin.onReturn == permission,
            let task = beginReturnCheck(origin, now: now, background: true, read: read)
        else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    enum DocsAction {
        case start(Passage, onAppReturn: Bool = false)
        case accept, attach, stop
    }

    func changeDocsWatch(
        _ action: DocsAction, channel id: UUID, owner: UUID?,
        expected: DocsWatch?, now: Date = .now
    ) throws {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away,
            state.owner == owner, state.selected == id, channel.docsWatch == expected,
            let index = state.channels.firstIndex(where: { $0.id == id && $0.archived != true })
        else { throw Problem("Reopen this check in its original channel.") }
        var next = state
        switch action {
        case .start(let file, let onAppReturn):
            guard expected == nil, var watch = DocsWatch(file, channel: id, owner: owner, now: now)
            else { throw Problem("Choose one public excerpt to check.") }
            watch.onAppReturn = onAppReturn ? true : nil
            next.channels[index].docsWatch = watch
        case .stop:
            guard expected != nil else { throw Problem.invalid }
            next.channels[index].docsWatch = nil
        case .accept, .attach:
            guard let expected, expected.owner == owner, expected.channel == id,
                let incoming = expected.pending
            else { throw Problem.invalid }
            if case .attach = action {
                guard canChangeDraft, channel.acceptsShare else {
                    throw Problem("Finish the current reply or attachment first.")
                }
                next.channels[index].passage = incoming
            } else {
                next.channels[index].docsWatch?.baseline = incoming
                next.channels[index].docsWatch?.outcome = .saved
            }
        }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the check. Nothing changed.")
        }
        state = next
        if case .stop = action, let expected { docsChecks.removeValue(forKey: expected.id)?.cancel() }
    }

    @discardableResult func checkDocsOnReturn(
        now: Date = .now, includingOtherChannels: Bool = false,
        fetch: @escaping (Passage) async throws -> Documentation.Review = {
            try await Documentation().refresh($0)
        }
    ) -> Task<Void, Never>? {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away else { return nil }
        let first = beginDocsCheck(channel, now: now, fetch: fetch)
        guard includingOtherChannels, docsPass == nil else { return first }
        // Queue only grant IDs. Resolve the current permission again before each read.
        let queue = state.channels.compactMap { entry -> (UUID, UUID)? in
            guard entry.id != state.selected, entry.archived != true, let watch = entry.docsWatch,
                watch.onAppReturn == true, watch.owner == state.owner, watch.pending == nil,
                watch.next <= now
            else { return nil }
            return (entry.id, watch.id)
        }
        guard !queue.isEmpty else { return first }
        let selected = channel.docsWatch?.id
        let pass = Task {
            defer { if !Task.isCancelled { docsPass = nil } }
            if let first {
                await first.value
                if state.channels.contains(where: {
                    $0.docsWatch?.id == selected && $0.docsWatch?.outcome == .failed
                }) {
                    return
                }
            }
            for (id, grant) in queue {
                guard !Task.isCancelled, !away else { return }
                guard let current = state.channels.first(where: { $0.id == id }),
                    current.docsWatch?.id == grant, current.docsWatch?.onAppReturn == true,
                    let read = beginDocsCheck(current, now: now, fetch: fetch)
                else { continue }
                await read.value
                if state.channels.contains(where: {
                    $0.docsWatch?.id == grant && $0.docsWatch?.outcome == .failed
                }) {
                    return
                }
            }
        }
        docsPass = pass
        return pass
    }

    private func beginDocsCheck(
        _ channel: Channel, now: Date, fetch: @escaping (Passage) async throws -> Documentation.Review
    ) -> Task<Void, Never>? {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away,
            var watch = channel.docsWatch, watch.channel == channel.id, channel.archived != true,
            watch.owner == state.owner, watch.baseline.documentation?.link != nil,
            watch.pending == nil, watch.next <= now, docsChecks[watch.id] == nil,
            let index = state.channels.firstIndex(where: { $0.id == watch.channel })
        else { return nil }
        // Reserve the attempt before contacting Docs. A killed process must
        // never report a match or silently retry when the app reopens.
        watch.attempted = now
        watch.outcome = .failed
        var next = state
        next.channels[index].docsWatch = watch
        guard checkpointState(next) else {
            scheduleSave()
            return nil
        }
        state = next
        let attempt = watch
        let task = Task { [weak self] in
            defer { if !Task.isCancelled { self?.docsChecks[attempt.id] = nil } }
            guard !Task.isCancelled,
                let review = try? await fetch(attempt.baseline),
                let result = try? attempt.compare(review), !Task.isCancelled,
                let self, !self.away, !self.locked, !self.identityMismatch,
                self.state.owner == attempt.owner,
                let position = self.state.channels.firstIndex(where: {
                    $0.id == attempt.channel && $0.archived != true && $0.docsWatch == attempt
                })
            else { return }
            var committed = self.state
            committed.channels[position].docsWatch?.outcome = result
            guard self.checkpointState(committed) else {
                self.scheduleSave()
                return
            }
            self.state = committed
        }
        docsChecks[attempt.id] = task
        return task
    }

    /// Ordinary navigation can only check the channel just opened. On a
    /// foreground return, serialize additional approved GitHub reads.
    func checkOnReturn(
        now: Date = .now, includingOtherChannels: Bool = false,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) {
        guard !locked, !tour, !sourceTour, !testingDrafts, !identityMismatch, !away else { return }
        checkDocsOnReturn(now: now, includingOtherChannels: includingOtherChannels)
        let others =
            includingOtherChannels && returnPass == nil
            ? state.channels.filter { $0.id != state.selected && $0.onReturn?.onAppReturn == true }
                .compactMap { entry in entry.onReturn.map { (entry.id, $0.id) } }
            : []
        var halt = false
        let checked: PublicHistory.Read = { request in
            do {
                let (data, response) = try await read(request)
                if let http = response as? HTTPURLResponse, PublicHistory.RateLimit(http) != nil {
                    halt = true
                }
                return (data, response)
            } catch {
                if !Task.isCancelled { halt = true }
                throw error
            }
        }
        let first = beginReturnCheck(channel, now: now, read: checked)
        guard !others.isEmpty else { return }
        returnPass = Task {
            defer { if !Task.isCancelled { returnPass = nil } }
            await first?.value
            for (id, permission) in others {
                guard !Task.isCancelled, !halt, !away else { return }
                guard let origin = state.channels.first(where: { $0.id == id }),
                    origin.onReturn?.id == permission, origin.onReturn?.onAppReturn == true
                else { continue }
                await beginReturnCheck(origin, now: now, read: checked)?.value
            }
        }
    }

    private func beginReturnCheck(
        _ origin: Channel, now: Date, background: Bool = false, read: @escaping PublicHistory.Read
    )
        -> Task<Void, Never>?
    {
        guard publicHistoryRetryAt.map({ $0 <= now }) ?? true,
            let permission = origin.onReturn, permission.owner == state.owner,
            permission.repo == origin.repo, permission.next.map({ $0 <= now }) ?? true,
            let previous = origin.nextReview(for: permission.repo, now: now, watching: permission.alert),
            let source = try? previous.history(permission.repo, now: now),
            source.window.end > previous.through
        else { return nil }
        do {
            try startRepositoryCheck(
                source, in: origin.id, automatic: (permission, previous, now, background), read: read)
            guard let check = state.channels.first(where: { $0.id == origin.id })?.repositoryCheck
            else { return nil }
            return repositoryJobs[check.id]
        } catch { return nil }
    }

    var questionAdditions: [QuestionAddition] {
        guard canChangeDraft, channel.archived != true, channel.suggestsRevision,
            let draft = channel.draftToSave(owner: state.owner), draft.followUps == nil
        else { return [] }
        var choices = [QuestionAddition]()
        if let check = channel.repositoryCheck, check.permission == nil,
            check.active || check.stage == .ready,
            let id = check.questionID, let saved = channel.savedDrafts?.first(where: { $0.id == id }),
            saved.followUps == nil
        {
            choices.append(.init(id: .history(check.id, check.repo), original: saved, draft: draft))
        }
        if let job = channel.snapshotJob, job.channel == channel.id, job.owner == state.owner,
            channel.snapshotStopPending == nil, let saved = channel.snapshotQuestion,
            saved.followUps == nil
        {
            choices.append(.init(id: .page(job.id, job.address), original: saved, draft: draft))
        }
        return choices
    }

    func addToQuestion(_ addition: QuestionAddition) throws {
        guard questionAdditions.contains(addition),
            let index = state.channels.firstIndex(where: { $0.id == addition.draft.channel }),
            let position = channel.savedDrafts?.firstIndex(of: addition.original)
        else { throw Problem("The check or draft changed. Review the question again.") }
        var next = state
        next.channels[index].savedDrafts?[position] = SavedDraft(
            id: addition.original.id, text: addition.combined)
        next.channels[index].draft = ""
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the question. Both drafts are unchanged.")
        }
        state = next
    }

    var publicQuestion: PublicQuestion? {
        guard canChangeDraft, !testingDrafts else { return nil }
        return PublicQuestion(channel, owner: state.owner)
    }

    func checkChanges(
        _ proposal: PublicQuestion,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard canChangeDraft, channel.repo == proposal.source.repo, channel.name == proposal.channelName,
            draftToSave(in: channel.id) == proposal.question
        else { throw Problem("The channel or question changed. Review the source again.") }
        if let prior = proposal.prior,
            channel.nextReview(for: proposal.source.repo, now: .now) != prior
        {
            throw Problem("The reviewed dates changed. Check the new window before continuing.")
        }
        try startRepositoryCheck(
            proposal.source, in: proposal.question.channel, automatic: nil,
            question: proposal.question, comparePrior: proposal.prior != nil, read: read)
    }

    /// The only authority granted here is a public, bounded read. Never attach to a
    /// moving draft, follow provider-supplied links or send evidence on completion.
    func checkRepository(
        _ source: PublicHistory, in destination: UUID, saving question: DraftToSave? = nil,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        try startRepositoryCheck(source, in: destination, automatic: nil, question: question, read: read)
    }

    /// A manual recovery repeats the original commit read only. It cannot
    /// expand the time window or authorize linked pull request lookups.
    func repeatCommitRead(
        _ check: RepositoryCheck, in destination: UUID,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard check.canRepeatWindow else { throw Problem("Review the existing results first.") }
        let source = try PublicHistory(check.repo, since: check.window.start, until: check.window.end)
        try startRepositoryCheck(source, in: destination, automatic: nil, replacing: check, read: read)
    }

    func resumeCommitPage(
        _ review: SourceDestination,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard !sourceTour, review == SourceDestination(channel, owner: state.owner),
            let check = review.check, check.canResumeCommits
        else { throw Problem("The saved commits changed. Review the check again.") }
        let source = try PublicHistory(check.repo, since: check.window.start, until: check.window.end)
        try startRepositoryCheck(
            source, in: review.channel, automatic: nil, replacing: check, resumePage: true, read: read)
    }

    func resumePullChecks(
        _ review: SourceDestination,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard !sourceTour, review == SourceDestination(channel, owner: state.owner),
            let check = review.check, !check.unfinishedPulls.isEmpty
        else { throw Problem("This check changed. Review the remaining commits again.") }
        let source = try PublicHistory(check.repo, since: check.window.start, until: check.window.end)
        try startRepositoryCheck(
            source, in: review.channel, automatic: nil, replacing: check, resumeLinks: true, read: read)
    }

    func reviewAndContinue(
        _ selection: SourceSelection, to reviewed: SourceDestination,
        read: @escaping PublicHistory.Read = { try await NoRedirect.session.data(for: $0) }
    ) throws {
        guard !sourceTour, reviewed == SourceDestination(channel, owner: state.owner),
            let check = reviewed.check, let (record, remaining) = reviewed.splitReview(selection, now: .now)
        else { throw Problem("Review the complete earlier period in its original channel.") }
        try startRepositoryCheck(
            remaining, in: reviewed.channel, automatic: nil,
            replacing: check, reviewedPrefix: record, read: read)
    }

    private func startRepositoryCheck(
        _ source: PublicHistory, in destination: UUID,
        automatic: (
            permission: ReturnCheck, prior: Channel.ReviewContinuation, date: Date, background: Bool
        )?,
        replacing: RepositoryCheck? = nil,
        resumeLinks: Bool = false, resumePage: Bool = false,
        reviewedPrefix: CommitCheck? = nil,
        command: String? = nil,
        question: DraftToSave? = nil, comparePrior: Bool = false,
        read: @escaping PublicHistory.Read
    ) throws {
        let background = automatic?.background == true
        // These reads are anonymous. A channel bound to a GitHub account never falls back to them.
        if let refusal = anonymousCheckRefusal(in: destination) { throw Problem(refusal) }
        guard !locked, !tour, !testingDrafts, !identityMismatch, !away || background,
            !background || automatic?.permission.background == true,
            let index = state.channels.firstIndex(where: { $0.id == destination }),
            channel.id == destination || automatic?.permission.onAppReturn == true,
            state.channels[index].archived != true, state.channels[index].repositoryCheck == replacing,
            state.channels[index].target == nil, !state.channels[index].includeSource,
            state.channels[index].parallelReview != true
        else { throw Problem("Review this check in its original channel.") }
        var check = RepositoryCheck(id: UUID(), repo: source.repo, window: source.window, range: source.range)
        var next = state
        check.questionID = replacing?.questionID
        check.remainingDates = replacing?.remainingDates
        if resumePage || resumeLinks { check.review = replacing?.review }
        if resumePage {
            guard let replacing, replacing.canResumeCommits, replacing.repo == source.repo,
                replacing.window == source.window, !resumeLinks, automatic == nil, command == nil,
                reviewedPrefix == nil, question == nil
            else { throw Problem.invalid }
            check.rows = replacing.rows
            check.incomplete = true
            check.missingSecondPage = true
        }
        if resumeLinks {
            guard let replacing, let rows = replacing.rows, !replacing.unfinishedPulls.isEmpty,
                replacing.repo == source.repo, replacing.window == source.window,
                automatic == nil, command == nil, reviewedPrefix == nil, question == nil
            else { throw Problem.invalid }
            check.rows = rows
            check.stage = .linking
        }
        if let reviewedPrefix {
            check.remainingDates = true
            next.channels[index].commitChecks = [reviewedPrefix] + (next.channels[index].commitChecks ?? [])
            if next.channels[index].repo == nil { next.channels[index].repo = source.repo }
        }
        if let command {
            guard next.channels[index].draft == command else { throw Problem.invalid }
            next.channels[index].draft = ""
        }
        if let question {
            guard automatic == nil, replacing == nil, canChangeDraft,
                next.channels[index].makeRoom(saving: question, owner: state.owner),
                let saved = next.channels[index].savedDrafts?.first
            else { throw Problem("The question changed. Review it before starting the check.") }
            check.questionID = saved.id
        }
        if let automatic {
            check.permission = automatic.permission.id
            check.alertID = automatic.permission.alert?.id
            next.channels[index].onReturn?.attempted = automatic.date
            next.channels[index].onReturn?.pausedUntil = nil
            next.channels[index].onReturn?.lastInBackground = background ? true : nil
        }
        next.channels[index].repositoryCheck = check
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the check. Nothing was started.")
        }
        state = next
        clearPublicChange(replacing?.id)
        let owner = state.owner
        let id = check.id
        repositoryJobs[id] = Task {
            defer { repositoryJobs[id] = nil }
            let checked = publicGitHubTransport(using: read)
            @MainActor func update() -> Bool {
                guard !Task.isCancelled, !locked, !away || background, !identityMismatch,
                    owner == state.owner,
                    let i = state.channels.firstIndex(where: { $0.id == destination }),
                    state.channels[i].repositoryCheck?.id == id, state.channels[i].archived != true
                else { return false }
                if let automatic {
                    let channel = state.channels[i]
                    guard channel.onReturn?.id == automatic.permission.id, channel.repo == source.repo
                    else { return false }
                    let result = check.rows.map {
                        PublicHistory.Result(rows: $0, incomplete: check.incomplete)
                    }
                    if let outcome = channel.commitCheckResult(
                        source, from: automatic.prior, response: result, now: automatic.date,
                        watching: automatic.permission.alert)
                    {
                        let entry = CommitCheck(
                            id: id, repo: source.repo, window: source.window,
                            result: outcome, date: automatic.date,
                            commits: outcome == .filtered ? check.rows : nil,
                            filterID: outcome == .filtered ? check.alertID : nil)
                        var saved = state
                        saved.channels[i].commitChecks = [entry] + (channel.commitChecks ?? [])
                        if outcome == .unchanged || outcome == .filtered {
                            saved.channels[i].repositoryCheck = nil
                            guard checkpointState(saved) else { return false }
                            state = saved
                            return true
                        }
                        state.channels[i].commitChecks = saved.channels[i].commitChecks
                    }
                }
                state.channels[i].repositoryCheck = check
                if !check.active && (state.selected != destination || (background && away)) {
                    state.channels[i].unread = true
                }
                if !save() {
                    if check.active { state.channels[i].repositoryCheck?.stage = .paused }
                    scheduleSave()
                    return false
                }
                return true
            }
            defer {
                if let i = state.channels.firstIndex(where: { $0.id == destination }),
                    state.channels[i].repositoryCheck?.id == id,
                    state.channels[i].repositoryCheck?.active == true
                {
                    state.channels[i].repositoryCheck?.stage = .paused
                    save()
                }
            }
            do {
                guard !Task.isCancelled, !identityMismatch, !away || background, state.owner == owner,
                    state.channels.contains(where: {
                        $0.id == destination && $0.repositoryCheck?.id == id && $0.archived != true
                    })
                else { return }
                let checkLinks = resumeLinks || (automatic == nil && replacing == nil && command == nil)
                var limit: PublicHistory.RateLimit?
                if !resumeLinks {
                    let result = try await source.readPages(after: check.rows ?? [], using: checked) { rows in
                        guard automatic == nil else { return true }
                        check.rows = rows
                        check.incomplete = true
                        check.missingSecondPage = true
                        return update()
                    }
                    check.rows = result.rows
                    check.incomplete = result.incomplete
                    check.missingSecondPage = automatic == nil && result.missingSecondPage ? true : nil
                    limit = result.rateLimit
                    if result.incomplete { check.message = limit?.message }
                    if (!checkLinks && !resumePage) || comparePrior {
                        guard let origin = state.channels.first(where: { $0.id == destination }) else {
                            return
                        }
                        check.rows = origin.comparingCommits(
                            result.rows, for: source.repo, now: automatic?.date ?? .now)
                    }
                }
                // A partial commit read can be caused by rate limiting. Stop there.
                if checkLinks, !check.incomplete, let rows = check.rows {
                    let batch = PullLookup(repo: source.repo, selected: Array(rows.prefix(5)))
                    let pending = resumeLinks ? Set(replacing?.unfinishedPulls.map(\.id) ?? []) : nil
                    for commit in batch.commits {
                        guard pending?.contains(commit.id) ?? true else { continue }
                        if let limit {
                            check.message = limit.message
                            break
                        }
                        guard let index = rows.firstIndex(of: commit) else { continue }
                        check.stage = .linking
                        guard update() else { return }
                        do {
                            let result = try await source.linkedPulls(
                                for: commit, cache: .shared, using: checked)
                            check.rows?[index].pulls = result.review
                            limit = result.rateLimit
                        } catch {
                            try Task.checkCancellation()
                            check.rows?[index].pulls = PullReview(items: [], limited: true, unavailable: true)
                            check.message = (error as? PublicHistory.RateLimit)?.message
                            break
                        }
                    }
                }
                check.stage = .ready
            } catch {
                guard !Task.isCancelled else { return }
                check.stage = .failed
                check.message = (error as? Problem)?.message ?? "Check your connection or paste the changes."
            }
            guard update(), let automatic, let rule = automatic.permission.alert,
                let origin = state.channels.first(where: { $0.id == destination }),
                let notice = origin.publicNotice(owner: state.owner), notice.check == id,
                notice.rule == rule.id,
                state.selected != destination || away || (background && Self.systemBackground)
            else { return }
            // The person may have muted the channel or opened the review while
            // notification settings were being read. Never retry a delivery.
            let allowed = await checkAlertAuthorization()
            @MainActor func pending() -> Bool {
                !Task.isCancelled && !identityMismatch && state.owner == owner
                    && state.channels.first(where: { $0.id == destination })?.publicNotice(owner: owner)
                        == notice
            }
            guard pending(), state.selected != destination || away || (background && Self.systemBackground)
            else { return }
            guard allowed else {
                issue = "Change alerts are unavailable. Check notification settings for Blot."
                return
            }
            do {
                try await postPublicChange(notice)
                if !pending() { clearPublicChange(id) }
            } catch {
                if pending() { issue = "Couldn’t deliver a change alert. The review is saved in Channels." }
            }
        }
    }

    func saveCommitReview(_ rows: [Evidence], selected: Set<String>, to reviewed: SourceDestination) throws {
        guard canChangeDraft, !away, channel.archived != true, channel.selection == nil,
            reviewed == SourceDestination(channel, owner: state.owner), let check = reviewed.check,
            let index = state.channels.firstIndex(where: { $0.id == reviewed.channel })
        else { throw Problem("The draft or check changed. Open the latest review in this channel.") }
        var next = state
        next.channels[index].repositoryCheck = try check.savingReview(rows, selected: selected)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your choices. Keep the review open and try again.")
        }
        state = next
    }

    func endRepositoryCheck(_ id: UUID, discard: Bool = false) {
        guard let check = channel.repositoryCheck, check.id == id else { return }
        repositoryJobs.removeValue(forKey: id)?.cancel()
        clearPublicChange(id)
        if discard || check.rows == nil {
            channel.repositoryCheck = nil
        } else {
            channel.repositoryCheck?.stage = .paused
        }
        save()
    }
}
