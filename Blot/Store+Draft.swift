import Foundation

enum ComposerInstruction {
    enum Kind: String, Codable {
        case role, home, correction, format, weekly, reminder, timing, publicQuestion, followUp
    }

    case role(RoleChange)
    case home(HomeRequest)
    case correction([QuestionAddition])
    case format(FormatRequest)
    case weekly(WeeklyStart)
    case reminder(RecurringRevisit)
    case timing(Store.TimingOffer)
    case publicQuestion(PublicQuestion)
    case followUp(FollowUpReview)

    var kind: Kind {
        switch self {
        case .role: .role
        case .home: .home
        case .correction: .correction
        case .format: .format
        case .weekly: .weekly
        case .reminder: .reminder
        case .timing: .timing
        case .publicQuestion: .publicQuestion
        case .followUp: .followUp
        }
    }
}

extension Turn {
    static let composerProposalLabel = "On this iPhone"

    var isComposerProposal: Bool { omitFromContext == true && workers.isEmpty }
}

extension Store {
    struct ComposerSkips {
        var role: RoleChange?
        var home: HomeRequest?
        var separateQuestions: [QuestionAddition] = []
        var format: FormatRequest?
        var weekly: WeeklyStart?
        var publicQuestion = false
    }

    func composerInstruction(
        skips: ComposerSkips = .init(), matching kind: ComposerInstruction.Kind? = nil
    ) -> ComposerInstruction? {
        guard !channel.requestsStop else { return nil }
        if kind == nil || kind == .role, let role = roleChange, role != skips.role { return .role(role) }
        if kind == nil || kind == .home, let home = homeRequest, home != skips.home { return .home(home) }
        if kind == nil || kind == .correction {
            let additions = questionAdditions
            if !additions.isEmpty, additions != skips.separateQuestions { return .correction(additions) }
            if additions.isEmpty, channel.suggestsRevision, canDirectDraft { return .correction([]) }
        }
        if kind == nil || kind == .format, let format = formatRequest(), format != skips.format {
            return .format(format)
        }
        if kind == nil || kind == .weekly, let weekly = weeklyStart(), weekly != skips.weekly {
            return .weekly(weekly)
        }
        if kind == nil || kind == .reminder, let reminder = recurringRevisit ?? tourRoutine {
            return .reminder(reminder)
        }
        if kind == nil || kind == .timing, let timing = timingOffer(channel.timingProposal()) {
            return .timing(timing)
        }
        if kind == nil || kind == .publicQuestion,
            !skips.publicQuestion, !usesPrivateGitHub(channel.id), let question = publicQuestion
        {
            return .publicQuestion(question)
        }
        if kind == nil || kind == .followUp, let followUp = channel.followUpReview {
            return .followUp(followUp)
        }
        return nil
    }

    func sendFromComposer(skips: ComposerSkips = .init()) {
        guard !locked, !identityMismatch, !loading, !readingFile, !away, channel.archived != true,
            pendingReview == nil, draftReview == nil, direction == nil,
            !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        if channel.requestsStop {
            submit(keepingSeparate: questionAdditions)
        } else if let instruction = composerInstruction(skips: skips) {
            let index = resolvedSelectedIndex()
            var next = state
            let followUps: PreparedFollowUps?
            if case .followUp = instruction {
                followUps = channel.preparedFollowUps
            } else {
                followUps = nil
            }
            let turn = Turn(
                prompt: channel.draft, omitFromContext: true, proposalKind: instruction.kind,
                proposalFollowUps: followUps, workers: [])
            next.channels[index].turns.append(turn)
            next.channels[index].draft = ""
            if checkpointState(next) {
                state = next
                acceptedTurn = turn.id
            }
        } else if canRequest && !sourceTour {
            if channel.target == nil {
                sendDraft()
            } else {
                submit(keepingSeparate: questionAdditions)
            }
        }
    }

    func reopenComposerProposal(_ turn: Turn) -> ComposerInstruction? {
        guard canChangeDraft || tour, !locked, !identityMismatch, channel.archived != true,
            turn.isComposerProposal,
            channel.turns.contains(turn)
        else { return nil }
        guard channel.target == nil, draft.isEmpty || draft == turn.prompt else {
            issue = "Finish or set aside your current draft before opening this proposal."
            return nil
        }
        let previous = channel
        var reviewing = previous
        reviewing.draft = turn.prompt
        if previous.draft.isEmpty || previous.localProposalDraft?.text == turn.prompt {
            reviewing.localProposalDraft = .init(turn: turn.id, text: turn.prompt)
        }
        if let followUps = turn.proposalFollowUps {
            reviewing.preparedFollowUps = followUps
        }
        channel = reviewing
        guard let instruction = composerInstruction(matching: turn.proposalKind) else {
            if turn.proposalKind == .correction {
                issue = "This correction no longer matches a task. Your text is back in the draft."
            } else {
                channel = previous
                issue = "This proposal no longer matches the channel. Nothing was sent."
            }
            return nil
        }
        return instruction
    }

    var canChangeDraft: Bool {
        !tour && !sourceTour && !locked && !identityMismatch && !readingFile && fileSelection == nil
            && pendingReview == nil && draftReview == nil && direction == nil
    }

    func draftToSave(in id: UUID) -> DraftToSave? {
        guard canChangeDraft else { return nil }
        return state.channels.first { $0.id == id }?.draftToSave(owner: state.owner)
    }

    enum DraftAction {
        case save(DraftToSave)
        case open(SavedDraft, saving: DraftToSave?)
        case delete(SavedDraft)
    }

    func changeDraft(_ action: DraftAction, in id: UUID, owner: UUID?) throws {
        guard canChangeDraft, owner == state.owner, state.selected == id,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { throw Problem("Return to this channel and try again.") }
        var updated = state.channels[index]
        let stale = Problem("Your drafts changed. Review them again.")
        switch action {
        case .save(let expected):
            guard updated.makeRoom(saving: expected, owner: owner) else { throw stale }
        case .open(let item, let current):
            guard updated.openSavedDraft(item, saving: current, owner: owner) else { throw stale }
        case .delete(let item):
            guard updated.savedDrafts?.contains(item) == true else { throw stale }
            updated.savedDrafts?.removeAll { $0.id == item.id }
        }
        if updated.savedDrafts?.isEmpty == true { updated.savedDrafts = nil }
        var next = state
        next.channels[index] = updated
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save your drafts. Check available storage.")
        }
        state = next
    }

    func formatRequest(now: Date = .now, calendar: Calendar = .current) -> FormatRequest? {
        guard canChangeDraft, !testingDrafts else { return nil }
        return FormatRequest(channel, owner: state.owner, now: now, calendar: calendar)
    }

    func attachFormat(
        _ match: FormatRequest.Match, for request: FormatRequest,
        now: Date = .now, calendar: Calendar = .current
    ) throws {
        guard formatRequest(now: now, calendar: calendar) == request,
            request.matches(in: channel).contains(match),
            state.reviewed(match.sample.link, in: request.id) == match.sample,
            selectAnswer(match.sample.link, in: request.id, adding: true)
        else { throw Problem("The draft, day or answer changed. Review the example again.") }
    }

    /// Keep dispatch gated until the device has an authorized host. A client
    /// that loses the acknowledgement must reconcile the saved ID first.
    func reserveSnapshot(_ job: SnapshotJob, question: DraftToSave? = nil) throws {
        guard !locked, !tour, !identityMismatch, job.owner == state.owner, job.channel == state.selected,
            BrowserSource.supports(job.address), channel.snapshotJob == nil,
            channel.importedPage == nil,
            !state.channels.contains(where: { $0.snapshotJob?.id == job.id }),
            let index = state.channels.firstIndex(where: { $0.id == job.channel })
        else { throw Problem("Review this page and its destination again.") }
        var next = state
        next.channels[index].snapshotQuestionID = nil
        if let question {
            guard canChangeDraft, channel.archived != true,
                next.channels[index].makeRoom(saving: question, owner: state.owner),
                let saved = next.channels[index].savedDrafts?.first
            else { throw Problem("Review the question again before starting this read.") }
            next.channels[index].snapshotQuestionID = saved.id
        }
        next.channels[index].snapshotStopPending = nil
        next.channels[index].snapshotFailure = nil
        next.channels[index].snapshotJob = job
        next.channels[index].snapshotReservedAt = Date()
        next.channels[index].snapshotProgress = nil
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the job. Nothing was started.")
        }
        state = next
    }

    /// Hide controls before dispatch. A lost response can only be
    /// reconciled by checking this same job, never by replaying finish.
    func beginHandback(_ job: SnapshotJob, screen: BrowserScreen) throws {
        guard !locked, !tour, !identityMismatch, job.owner == state.owner,
            job.inspection == true, channel.id == job.channel, channel.snapshotJob == job,
            channel.snapshotStopPending == nil, let progress = channel.snapshotProgress,
            progress.screen == screen, screen.allows(.finish),
            let index = state.channels.firstIndex(where: { $0.id == job.channel })
        else { throw Problem("Check the current screen in its original channel.") }
        var next = state
        next.channels[index].snapshotProgress = SnapshotProgress(
            step: .handingBack(UUID(), screen), confirmed: progress.confirmed)
        try saveSnapshot(next)
    }

    /// Callbacks can arrive after switching channels, or out of order.
    /// Never replace a finished preview or move the selected channel.
    @discardableResult
    func recordSnapshot(_ job: SnapshotJob, response: Data, status: Int, handback: UUID? = nil) throws
        -> SnapshotJob.Outcome
    {
        guard !locked, !tour, !identityMismatch, job.owner == state.owner,
            let index = state.channels.firstIndex(where: { $0.id == job.channel && $0.snapshotJob == job })
        else { throw Problem("Check the original job and account.") }
        let outcome = try job.outcome(response, status: status)
        let previous = state.channels[index].snapshotProgress
        if let file = previous?.preview {
            guard outcome == .ready(file) else {
                throw Problem("The result changed. The saved page is still available.")
            }
            return outcome
        }
        var next = state
        next.channels[index].snapshotReservedAt = nil
        let step: SnapshotProgress.Step
        var priorScreen = previous?.screen
        if case .handingBack(_, let screen) = previous?.step { priorScreen = screen }
        switch outcome {
        case .accepted:
            if previous?.handback != nil || previous?.step == .handedBack { return .running }
            if let screen = previous?.screen { return .inspecting(screen) }
            if previous?.step == .running { return .running }
            step = .accepted
        case .scheduled, .waiterStopped:
            if previous?.step == .running { return .running }
            if status == 202 && previous?.step == .waiterStopped { return .waiterStopped }
            step = outcome == .scheduled ? .scheduled : .waiterStopped
        case .inspecting(let screen):
            guard previous?.handback == handback, previous?.step != .handedBack else { return .running }
            if let latest = priorScreen {
                if latest.revision > screen.revision {
                    return handback == nil ? .inspecting(latest) : .running
                }
                guard latest.expires == screen.expires, latest.revision != screen.revision || latest == screen
                else { throw Problem.invalid }
                if latest == screen && handback == nil { return outcome }
            }
            step = .inspecting(screen)
        case .running:
            // A status read may have started before the new screen arrived.
            if previous?.screen != nil || previous?.handback != handback { return .running }
            step = handback != nil || previous?.step == .handedBack ? .handedBack : .running
        case .ready(let file):
            next.channels[index].snapshotStopPending = nil
            step = .ready(file)
        case .interrupted, .unavailable, .missed:
            next.channels[index].snapshotStopPending = nil
            next.channels[index].snapshotFailure = SnapshotFailure(
                job: job,
                reason: outcome == .missed
                    ? .missed : (outcome == .interrupted ? .interrupted : .unavailable), confirmed: Date(),
                stopRequested: state.channels[index].snapshotStopPending == job.id,
                questionID: state.channels[index].snapshotQuestion?.id
            )
            // Only a confirmed terminal failure can free the reservation.
            next.channels[index].snapshotJob = nil
            next.channels[index].snapshotQuestionID = nil
            next.channels[index].snapshotProgress = nil
            try saveSnapshot(next)
            return outcome
        }
        var progress = SnapshotProgress(step: step, confirmed: Date())
        if step == .handedBack {
            progress.awaitingFrame = previous?.chosenScreen
        } else if case .ready(let file) = step, job.inspection == true {
            progress.nearbyText = previous?.matchingExcerpt(in: file)
        }
        next.channels[index].snapshotProgress = progress
        try saveSnapshot(next)
        return outcome
    }

    struct BrowserQuestionRecovery: Identifiable, Equatable {
        let notice: SnapshotFailure
        let question: SavedDraft
        let saving: DraftToSave?
        var id: UUID { notice.job.id }
    }

    func browserQuestionRecovery(_ notice: SnapshotFailure) -> BrowserQuestionRecovery? {
        guard canChangeDraft, channel.archived != true, channel.snapshotJob == nil,
            notice.job.channel == channel.id, notice.job.owner == state.owner,
            channel.snapshotFailure == notice, let id = notice.questionID,
            let question = channel.savedDrafts?.first(where: { $0.id == id })
        else { return nil }
        let saving = channel.draftToSave(owner: state.owner)
        guard
            saving != nil
                || (channel.emptyComposer && channel.preparedFollowUps == nil
                    && channel.additionalReferences?.isEmpty != false)
        else { return nil }
        return BrowserQuestionRecovery(notice: notice, question: question, saving: saving)
    }

    func restoreBrowserQuestion(_ review: BrowserQuestionRecovery) throws {
        var next = state
        guard browserQuestionRecovery(review.notice) == review,
            let index = next.channels.firstIndex(where: { $0.id == review.notice.job.channel }),
            next.channels[index].openSavedDraft(review.question, saving: review.saving, owner: state.owner)
        else { throw Problem("The browser notice or drafts changed. Review them again.") }
        next.channels[index].snapshotFailure = nil
        try saveSnapshot(next)
    }

    func dismissBrowserFailure(_ failure: SnapshotFailure) throws {
        guard !locked, !identityMismatch, failure.job.owner == state.owner,
            channel.id == failure.job.channel, channel.snapshotFailure == failure,
            let index = state.channels.firstIndex(where: { $0.id == failure.job.channel })
        else { throw Problem("Open the latest result in its original channel.") }
        var next = state
        next.channels[index].snapshotFailure = nil
        try saveSnapshot(next)
    }

    func saveSnapshot(_ next: Workspace) throws {
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the page update. Check available storage.")
        }
        state = next
    }

    enum SnapshotChoice: Equatable {
        case attach, discard
        case replaceLink(draft: String)
        case resume(SavedDraft, saving: DraftToSave?)
        case keep(replacing: Passage?)
    }

    func forgetComparison(_ saved: Passage, in id: UUID, owner: UUID?) throws {
        guard !locked, !identityMismatch, !tour, state.owner == owner,
            channel.id == id, channel.comparisonPage == saved,
            let index = state.channels.firstIndex(where: { $0.id == id })
        else { throw Problem("Reopen the saved page in its original channel.") }
        var next = state
        next.channels[index].comparisonPage = nil
        try saveSnapshot(next)
    }

    var pageReview: PageReview? { pageReview(in: channel) }

    func pageReview(in channel: Channel) -> PageReview? {
        guard !locked, !tour, !identityMismatch else { return nil }
        let job = channel.snapshotJob
        let candidate: Passage?
        if let job {
            guard job.channel == channel.id, job.owner == state.owner else { return nil }
            candidate = channel.snapshotProgress?.preview
        } else {
            candidate = channel.importedPage
        }
        guard let file = candidate, let source = file.source, source.link != nil,
            job == nil || job?.address == source.address
        else { return nil }
        var review = PageReview(id: channel.id, owner: state.owner, job: job, file: file)
        if job?.inspection == true, let text = channel.snapshotProgress?.nearbyText {
            review.nearby = Passage(nearby: text, source: source)
        }
        return review
    }

    var canAttachPage: Bool {
        channel.passage == nil && channel.target == nil && !readingFile && pendingReview == nil
            && draftReview == nil
    }

    func canReplaceLink(with review: PageReview) -> Bool {
        guard canChangeDraft, channel.archived != true, channel.target == nil,
            !channel.includeSource, channel.references.isEmpty, channel.parallelReview != true,
            channel.preparedFollowUps == nil, let link = channel.passage, link.sharedKind == .link,
            let source = review.file.source, source.address == link.text
        else { return false }
        return pageReview == review
    }

    func preparePageQuestion(
        _ question: PageQuestion, resuming original: SavedDraft? = nil, saving: DraftToSave? = nil
    ) throws {
        guard canChangeDraft, channel.archived != true, pageReview == question.review,
            channel.comparisonPage == question.saved,
            let index = state.channels.firstIndex(where: { $0.id == question.review.id })
        else { throw Problem("The page or channel changed. Review both copies again.") }
        var next = state
        if let original {
            guard channel.snapshotQuestion == original,
                next.channels[index].openSavedDraft(original, saving: saving, owner: state.owner)
            else { throw Problem("Review the saved question and your current draft again.") }
            next.channels[index].snapshotQuestionID = nil
        } else {
            guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                throw Problem("Check the existing draft before preparing this question.")
            }
            next.channels[index].draft = PageQuestion.question
        }
        next.channels[index].passage = question.file
        // Both originals stay available until the user explicitly keeps or discards a copy.
        try saveSnapshot(next)
    }

    /// Use only the locally reviewed result. No new host request or automatic send.
    func finishSnapshot(_ review: PageReview, choice: SnapshotChoice, useNearby: Bool = false) throws {
        guard pageReview == review,
            let index = state.channels.firstIndex(where: { $0.id == review.id })
        else { throw Problem("Review the page in its original channel again.") }
        let attachment: Passage
        if useNearby {
            guard let excerpt = review.nearby else { throw Problem("Review the selected screen again.") }
            if case .keep = choice { throw Problem("Switch back to the page to keep it for comparison.") }
            attachment = excerpt
        } else {
            attachment = review.file
        }
        var next = state
        if case .resume(let question, let saving) = choice {
            guard canChangeDraft, canAttachPage, channel.archived != true,
                channel.snapshotQuestion == question,
                next.channels[index].openSavedDraft(question, saving: saving, owner: state.owner)
            else { throw Problem("Review your drafts again before adding this page.") }
            next.channels[index].passage = attachment
        } else if case .replaceLink(let draft) = choice {
            guard canReplaceLink(with: review), channel.draft == draft else {
                throw Problem("The link or draft changed. Review the page again.")
            }
            next.channels[index].passage = attachment
        } else if choice == .attach {
            guard canAttachPage
            else { throw Problem("Finish the current draft before adding this page.") }
            next.channels[index].passage = attachment
        } else if case .keep(let previous) = choice {
            guard channel.comparisonPage == previous else {
                throw Problem("Your saved page changed. Review it again before replacing it.")
            }
            next.channels[index].comparisonPage = review.file
        }
        next.channels[index].importedPage = nil
        next.channels[index].snapshotJob = nil
        next.channels[index].snapshotQuestionID = nil
        next.channels[index].snapshotProgress = nil
        try saveSnapshot(next)
        if choice == .attach { cancelFileSelection() }
    }

    func beginFileSelection() -> UUID? {
        guard !locked, !identityMismatch, channel.target == nil, channel.passage == nil, !readingFile else {
            return nil
        }
        let id = UUID()
        fileSelection = (id, channel.id, state.owner)
        return id
    }

    func cancelFileSelection(_ id: UUID? = nil) {
        guard id == nil || id == fileSelection?.id else { return }
        fileSelection = nil
        readingFile = false
    }

    func attachFile(_ id: UUID, read: () async throws -> Passage) async -> Bool {
        func current() -> Bool {
            guard let selection = fileSelection else { return false }
            return !locked && !identityMismatch && selection.id == id
                && selection.owner == state.owner && selection.channel == channel.id
        }
        guard !readingFile, current() else { return false }
        readingFile = true
        defer { cancelFileSelection(id) }
        do {
            let file = try await read()
            guard !Task.isCancelled, current(),
                channel.target == nil, channel.passage == nil
            else { return false }
            if file.source != nil {
                guard !tour, channel.importedPage == nil, channel.snapshotJob == nil,
                    let index = state.channels.firstIndex(where: { $0.id == state.selected })
                else { throw Problem("Review the existing page before importing another.") }
                var next = state
                next.channels[index].importedPage = file
                try saveSnapshot(next)
                return true
            }
            return setAttachment(file)
        } catch {
            if current() && !Task.isCancelled && !(error is CancellationError)
                && (error as? CocoaError)?.code != .userCancelled
            {
                issue = (error as? Problem)?.message ?? "Couldn’t read that file. Choose it again in Files."
            }
            return false
        }
    }

    func prepareComparison(_ pair: TextComparison, full: Bool, draft: String) throws {
        guard canChangeDraft, !away, channel.acceptsShare, channel.draft == draft,
            pair.available(in: channel, owner: state.owner),
            let index = state.channels.firstIndex(where: { $0.id == pair.channel })
        else { throw Problem("The drafts or sources changed. Review both texts again.") }
        var next = state
        next.channels[index].passage = try pair.attachment(full: full)
        if draft.isEmpty { next.channels[index].draft = TextComparison.question }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the comparison. Your draft is unchanged.")
        }
        state = next
    }

    func reuse(_ row: ChannelFile) -> Bool {
        guard !tour, canAttachPage, row.id.resolve(in: channel)?.passage == row.file else {
            return false
        }
        guard setAttachment(row.file) else { return false }
        cancelFileSelection()
        return true
    }

    func removeAttachment(_ file: Passage, from origin: UUID) -> Bool {
        guard channel.id == origin, channel.passage == file else { return false }
        return setAttachment(nil)
    }

    private func setAttachment(_ file: Passage?) -> Bool {
        guard !locked, !identityMismatch,
            let index = state.channels.firstIndex(where: { $0.id == state.selected })
        else { return false }
        var next = state
        next.channels[index].passage = file
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    func refreshShare(in inbox: ShareInbox? = .shared) {
        incoming = nil
        guard !locked, !testingDrafts, !testServerMode, !tour, !identityMismatch, let inbox,
            let home = state.channels.first?.id
        else { return }
        do {
            if inbox.active != home {
                guard save() else { return }
                try inbox.select(home)
            }
            guard let item = try inbox.pending(home) else { return }
            if item.id == state.lastShare { try inbox.remove(item) } else { incoming = item }
        } catch {
            issue = "Couldn’t read shared items. Reopen Blot to try again."
        }
    }

    func reviewShare(
        _ item: SharedItem, destination: Channel?, saving: DraftToSave? = nil, in inbox: ShareInbox? = .shared
    ) throws {
        guard let inbox, !locked, !testingDrafts, !tour, !identityMismatch,
            incoming == item, state.lastShare != item.id, state.channels.first?.id == item.workspace,
            inbox.active == item.workspace, try inbox.pending(item.workspace) == item
        else {
            throw Problem("This share is no longer available.")
        }
        if let destination {
            guard !readingFile, pendingReview == nil, draftReview == nil, direction == nil,
                let index = state.channels.firstIndex(where: {
                    $0.id == destination.id && $0.name == destination.name
                }),
                state.channels[index].accepts(item, owner: state.owner),
                state.channels[index].draft == destination.draft,
                fileSelection == nil
            else {
                throw Problem("The draft changed. Choose the channel again.")
            }
            var passage = try Passage(name: item.title, bytes: Data(item.text.utf8))
            passage.sharedKind = item.kind
            var next = state
            if let question = item.question, question != destination.draft {
                guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                    throw Problem("Review the existing draft before attaching this question.")
                }
                next.channels[index].draft = question
            } else if saving != nil {
                throw Problem("Review this share again.")
            }
            next.lastShare = item.id
            next.channels[index].passage = passage
            next.open(destination.id)
            guard checkpointState(next) else {
                throw Problem("Couldn’t save the draft. Your share is still here.")
            }
            state = next
            incoming = nil
            do { try inbox.remove(item) } catch {
                issue = "Draft saved. Reopen Blot to finish clearing the share."
            }
        } else {
            try inbox.remove(item)
            incoming = nil
        }
    }

    /// Attach only after explicit review. Restoring a question and saving the
    /// current draft are one transaction, even if a disk write fails.
    func attachSource(
        _ source: SourceSelection, to reviewed: SourceDestination, useQuestion: Bool,
        markAllReviewed: Bool = false
    ) throws {
        guard !locked, !identityMismatch, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil,
            channel.target == nil, channel.parallelReview != true,
            reviewed == SourceDestination(channel, owner: state.owner),
            reviewed.check?.active != true,
            let index = state.channels.firstIndex(where: { $0.id == reviewed.channel })
        else { throw Problem("The draft or check changed. Open the latest review in this channel.") }
        var next = state
        if markAllReviewed {
            guard !tour, !sourceTour, !away, channel.archived != true,
                let record = reviewed.reviewAlongside(source, at: .now)
            else { throw Problem("Review the complete list and your selection again.") }
            next.channels[index].commitChecks = [record] + (channel.commitChecks ?? [])
        }
        if useQuestion {
            guard canChangeDraft, reviewed.canRestoreQuestion, reviewed.check?.repo == source.repo
            else { throw Problem("Check the question and current attachments before continuing.") }
            let saving = channel.draftToSave(owner: state.owner)
            if let question = reviewed.question {
                guard next.channels[index].openSavedDraft(question, saving: saving, owner: state.owner)
                else { throw Problem("Check the saved question and current attachments before continuing.") }
            } else if let routine = reviewed.routine {
                guard let check = reviewed.check, source.window == check.window,
                    next.channels[index].makeRoom(saving: saving, owner: state.owner)
                else { throw Problem("Review the scheduled dates and current draft again.") }
                next.channels[index].draft = routine.text
                next.channels[index].preparedFollowUps = nil
            } else {
                throw Problem.invalid
            }
        }
        if let old = channel.repo, old != source.repo {
            guard !channel.workers.contains(where: { $0.repo != nil && $0.phase == .running }) else {
                throw Problem("Finish or stop the current repository task before switching sources.")
            }
            next.channels[index].onReturn = nil
        }
        next.channels[index].repositoryCheck = nil
        next.channels[index].repo = source.repo
        next.channels[index].selection = source
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the selection. Your drafts and check are unchanged.")
        }
        state = next
        clearPublicChange(reviewed.check?.id)
    }

    func detachSource() {
        if let check = channel.repositoryCheck { endRepositoryCheck(check.id, discard: true) }
        direction = nil
        pendingReview = nil
        draftReview = nil
        for worker in channel.workers where worker.repo != nil && worker.phase == .running { stop(worker) }
        channel.onReturn = nil
        channel.repo = nil
        channel.selection = nil
        save()
    }

    func answerPair(_ id: UUID) -> AnswerPair? {
        guard canChangeDraft, let turn = channel.turns.first(where: { $0.id == id }) else { return nil }
        return AnswerPair(turn, in: channel, owner: state.owner)
    }

    func prepareDecision(
        _ pair: AnswerPair, question: String, includeFile: Bool = false, endings: Set<UUID> = []
    ) throws {
        var next = state
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !includeFile || pair.originalFile != nil, answerPair(pair.id) == pair,
            let index = next.channels.firstIndex(where: { $0.id == pair.channel }),
            next.channels[index].makeRoom(saving: pair.saving, owner: state.owner)
        else { throw Problem("The answers or draft changed. Review both answers again.") }
        next.channels[index].references = try pair.selected(endings).map(\.link)
        next.channels[index].passage = includeFile ? pair.originalFile : nil
        next.channels[index].draft = question
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the new draft. Your answers and draft are unchanged.")
        }
        state = next
    }

    func selectAnswer(_ link: ResultLink, in destination: UUID, adding: Bool) -> Bool {
        guard destination == channel.id, channel.target == nil,
            let index = state.channels.firstIndex(where: { $0.id == destination })
        else { return false }
        var links = channel.references
        if adding {
            guard links.count < ResultLink.limit, !links.contains(where: { $0.id == link.id }),
                state.reviewed(link, in: destination) != nil
            else { return false }
            links.append(link)
        } else {
            guard let i = links.firstIndex(of: link) else { return false }
            links.remove(at: i)
        }
        var next = state
        next.channels[index].references = links
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        state = next
        return true
    }

    var canReviewDraft: Bool {
        !tour && !sourceTour && !readingFile && canRequest && channel.target == nil
            && !channel.needsFollowUpReview
            && !channel.requestsStop && !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && pendingReview == nil && draftReview == nil
    }

    func reviewDraft() {
        guard direction == nil, canReviewDraft, let label else { return }
        let sources = channel.references.compactMap { state.reviewed($0, in: channel.id) }
        guard channel.validReferences, sources.count == channel.references.count else {
            issue = "Check the selected answers before reviewing this draft."
            return
        }
        guard preserveBeforeReview() else { return }
        let snapshot = channel.passage?.timeOnlyPlan == true ? channel.withoutAutomaticContext : channel
        draftReview = DraftReview(
            snapshot: snapshot, account: label, owner: state.owner,
            model: reviewModel(in: channel), excerpts: sources)
    }

    func dismissDraftReview() { draftReview = nil }

    func confirmDraft(_ id: UUID, choices: RequestChoices) {
        guard let review = draftReview, review.id == id else { return }
        draftReview = nil
        guard canReviewDraft, review.matches(channel), label == review.account,
            state.owner == review.owner, reviewModel(in: channel) == review.model
        else {
            issue = "The draft or account changed. Review it again. Nothing was sent."
            return
        }
        sendDraft(review: review, choices: choices)
    }

    // Keep the route private until verified with an eligible account.
    var searchEnabled: Bool {
        #if targetEnvironment(simulator)
            return ProcessInfo.processInfo.arguments.contains("--verify-web-search")
        #elseif os(iOS)
            return false
        #else
            return true  // Portable test executable only
        #endif
    }

    var searchConsent: SearchConsent? {
        guard searchEnabled, canReviewDraft, direction == nil, let draft = channel.movableDraft,
            let label, channel.preparedFollowUps == nil
        else { return nil }
        return SearchConsent(
            draft: draft, account: label, owner: state.owner, model: reviewModel(in: channel))
    }

    func search(_ consent: SearchConsent) {
        guard let current = searchConsent, current.draft == consent.draft,
            current.account == consent.account, current.owner == consent.owner, current.model == consent.model
        else {
            issue = "The draft or account changed. Review your search again."
            return
        }
        var next = channel
        var worker = Worker(
            title: "Web search", instructions: [consent.draft.text], note: "Requesting web search")
        worker.webGeneration = worker.generation
        next.turns.append(Turn(prompt: consent.draft.text, omitFromContext: true, workers: [worker]))
        next.draft = ""
        dispatch([worker], in: next)
    }

    var canDirectDraft: Bool {
        canReviewDraft && direction == nil
            && channel.movableDraft != nil && channel.validReferences && channel.runningCount > 0
    }

    func chooseDirection(including questions: [QuestionAddition] = []) {
        guard questions.isEmpty || questions == questionAdditions else {
            issue = "The saved questions changed. Review the destinations again."
            return
        }
        guard canDirectDraft, let draft = channel.movableDraft, let label, preserveBeforeReview()
        else { return }
        let review = DraftReview(
            snapshot: channel, account: label, owner: state.owner, model: reviewModel(in: channel),
            excerpts: [])
        direction = DraftDirection(
            draft: draft, review: review, options: channel.runningTasks, questions: questions)
    }

    /// A local correction consumes the picker just like a worker reply. Never
    /// fall through to dispatch when a read ends or a saved question changes.
    func directToQuestion(_ id: UUID, addition: QuestionAddition) {
        guard let choice = direction, choice.id == id else { return }
        direction = nil
        guard choice.questions.contains(addition), choice.draft == channel.movableDraft else {
            issue = "The draft or destination changed. Nothing was sent."
            return
        }
        do { try addToQuestion(addition) } catch { issue = error.localizedDescription }
    }

    func cancelDirection() { direction = nil }

    /// A choice is one-use. Both dispatch and a local handoff must still
    /// refer to the draft, account and destination shown in the picker.
    private func takeDirection(_ id: UUID) -> DraftDirection? {
        guard let choice = direction, choice.id == id else { return nil }
        direction = nil
        guard canReviewDraft, choice.draft == channel.movableDraft, choice.review.owner == state.owner,
            choice.review.matches(channel),
            choice.review.snapshot.preparedFollowUps == channel.preparedFollowUps,
            choice.review.account == label, choice.review.model == reviewModel(in: channel)
        else {
            issue = "The draft or account changed. Check your message again. Nothing was sent."
            return nil
        }
        return choice
    }

    /// A finished attempt can receive an unsent draft only. A tap on the
    /// former Revise action must never turn into a different operation.
    func moveDraftToFinishedThread(_ id: UUID, task: RunningTask) -> WorkerRoute? {
        guard let choice = takeDirection(id) else { return nil }
        guard choice.options.contains(task), let route = task.finishedRoute(in: channel),
            channel.reply(to: task.worker).isEmpty
        else {
            issue = "The task or its draft changed. Your message is still here."
            return nil
        }
        return moveUnsentReply(choice.draft.text, to: route)
    }

    func combineDrafts(_ id: UUID, pair: ThreadDraftPair) -> WorkerRoute? {
        guard let choice = takeDirection(id) else { return nil }
        guard choice.options.contains(pair.task), let route = pair.destination(in: channel) else {
            issue = "The task or a draft changed. Nothing was combined."
            return nil
        }
        return moveUnsentReply(pair.combined, to: route)
    }

    private func moveUnsentReply(_ text: String, to route: WorkerRoute) -> WorkerRoute? {
        guard let index = state.channels.firstIndex(where: { $0.id == route.channel }) else { return nil }
        var next = state
        next.channels[index].setReply(text, for: route.worker)
        next.channels[index].draft = ""
        guard checkpointState(next) else {
            scheduleSave()
            return nil
        }
        state = next
        return route
    }

    func reviewNewAnswers(_ id: UUID) {
        guard let choice = takeDirection(id) else { return }
        guard choice.hasNewAnswers(in: channel) else {
            issue = "Those answers changed. Review your draft again. Nothing was sent."
            return
        }
        reviewDraft()
    }

    @discardableResult func directDraft(_ id: UUID, to task: RunningTask?) -> UUID? {
        guard let choice = takeDirection(id) else { return nil }
        guard let task else {
            if choice.questions.isEmpty {
                sendDraft(review: choice.review)
            } else {
                draftReview = choice.review
            }
            return nil
        }
        guard choice.options.contains(task), channel.runningTasks.contains(task) else {
            issue = "That task finished or changed. Your draft is still here. Open the task to reply."
            return nil
        }
        guard channel.reply(to: task.worker).isEmpty else {
            issue = "That task already has a draft. Resume it from the task first. Both drafts are unchanged."
            return nil
        }
        var next = channel
        next.draft = ""
        next.address(task.worker)
        next.draft = choice.draft.text
        guard next.target == task.worker else { return nil }
        channel = next
        let route = WorkerRoute(channel: task.channel, turn: task.turn, worker: task.worker)
        // Keep the selected thread live but freeze the other exchanges and
        // shared background at the moment the picker opened.
        var scope = choice.review.snapshot
        scope.setReply(choice.draft.text, for: task.worker)
        submitReply(route, generation: task.generation, directionScope: scope)
        guard let current = route.resolve(in: channel),
            current.generation != task.generation
                || (current.investigation != nil && channel.reply(to: task.worker).isEmpty)
        else {
            return nil
        }
        return route.turn
    }
}
