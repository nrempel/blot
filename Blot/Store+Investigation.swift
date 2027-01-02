import Foundation

extension Store {
    func canInvestigate(
        _ proposal: PublicQuestion, source: any GitHubEvidenceSource = PublicGitHubSource()
    ) -> Bool {
        canChangeDraft && canRequest && !testingDrafts && !testServerMode && proposal.prior == nil
            && (source.scopeID != PublicGitHubSource.scope || !usesPrivateGitHub(proposal.question.channel))
    }

    @discardableResult
    func investigate(
        _ proposal: PublicQuestion, source: any GitHubEvidenceSource = PublicGitHubSource(),
        synthesis: ReadOnlyInvestigation.Synthesis? = nil
    ) throws -> Task<Void, Never> {
        guard canInvestigate(proposal, source: source), draftToSave(in: channel.id) == proposal.question,
            channel.repo == proposal.source.repo, channel.name == proposal.channelName,
            let index = state.channels.firstIndex(where: { $0.id == proposal.question.channel })
        else { throw Problem("The question or ChatGPT access changed. Review it again.") }
        let send = try investigationSynthesis(synthesis)
        let metadata = InvestigationMetadata(
            repo: proposal.source.repo, dateWindow: proposal.source.window, accountScope: source.accountScope,
            scopeID: source.scopeID, includePulls: true)
        var worker = Worker(
            title: "Checking " + channel.name, instructions: [proposal.question.text], repo: metadata.repo,
            requestWithheld: true, note: "Checking commits on this iPhone",
            coverage: metadata.scope, sourceWindow: metadata.dateWindow, investigation: metadata)
        worker.updated = .now
        let turn = Turn(prompt: proposal.question.text, workers: [worker])
        var next = state
        next.channels[index].draft = ""
        next.channels[index].turns.append(turn)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save this investigation. Nothing was sent.")
        }
        state = next
        let route = WorkerRoute(channel: proposal.question.channel, turn: turn.id, worker: worker.id)
        return runInvestigation(worker, at: route, source: source, synthesis: send)
    }

    func investigationRecovery(_ worker: Worker) -> InvestigationRecovery? {
        guard canChangeDraft, !away, !testServerMode, channel.archived != true,
            let info = worker.investigation, channel.repo == info.repo,
            [.partial, .blocked, .paused, .stopped].contains(worker.phase)
        else { return nil }
        let blocksAnonymous = info.scopeID == PublicGitHubSource.scope && usesPrivateGitHub(channel.id)
        guard let part = info.failedPart(allowModel: canRequest), part == .modelSynthesis || !blocksAnonymous
        else { return nil }
        return part
    }

    @discardableResult
    func retryInvestigation(
        _ original: Worker, at route: WorkerRoute,
        source: any GitHubEvidenceSource = PublicGitHubSource(),
        synthesis: ReadOnlyInvestigation.Synthesis? = nil
    ) throws -> Task<Void, Never> {
        guard let part = investigationRecovery(original), route.resolve(in: channel) == original,
            let info = original.investigation, source.scopeID == info.scopeID,
            source.accountScope == info.accountScope,
            let index = state.channels.firstIndex(where: { $0.id == route.channel }),
            let turn = channel.turns.firstIndex(where: { $0.id == route.turn }),
            let position = channel.turns[turn].workers.firstIndex(of: original)
        else { throw Problem("The investigation or GitHub access changed. Review the original task.") }
        let send = try investigationSynthesis(synthesis)
        var worker = original
        worker.generation = UUID()
        worker.phase = .running
        worker.note = "Recovering this investigation"
        worker.requestWithheld = true
        worker.responseStarted = nil
        worker.updated = .now
        if part != .modelSynthesis && !worker.answer.isEmpty && info.answerEvidence == nil {
            worker.investigation?.answerEvidence = worker.evidence
            worker.investigation?.answerCoverage = worker.coverage
        }
        var next = state
        next.channels[index].turns[turn].workers[position] = worker
        next.channels[index].updates?.removeAll { $0 == worker.id }
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the retry. Nothing was sent.")
        }
        state = next
        return runInvestigation(worker, at: route, source: source, synthesis: send, retry: part)
    }

    private func investigationSynthesis(_ provided: ReadOnlyInvestigation.Synthesis?) throws
        -> ReadOnlyInvestigation.Synthesis
    {
        if let provided { return provided }
        #if os(iOS)
            return ReadOnlyInvestigation.live
        #else
            throw Problem.invalid
        #endif
    }

    func steerInvestigation(_ worker: Worker, at route: WorkerRoute) {
        let text = channel.reply(to: worker.id)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let index = state.channels.firstIndex(where: { $0.id == route.channel })
        else { return }
        var next = state
        guard
            next.update(
                worker.id, generation: worker.generation,
                {
                    if !$0.answer.isEmpty {
                        let stamp = RevisionStamp(
                            offset: $0.previous.count, generation: UUID(), updated: $0.updated,
                            phase: .stopped, requestModel: $0.requestModel, requestEffort: $0.requestEffort,
                            effortUnsupported: $0.effortUnsupported, autoModelFallback: $0.autoModelFallback,
                            responseStarted: $0.responseStarted,
                            citationEvidence: $0.investigationCitationEvidence,
                            citationCoverage: $0.investigationCitationCoverage)
                        $0.revisions = ($0.revisions ?? []) + [stamp]
                        $0.answerPositions =
                            ($0.answerPositions ?? $0.legacyPositions)
                            + [$0.instructions.count - 1]
                        $0.previous.append($0.answer)
                        $0.answer = ""
                        $0.investigation?.answerEvidence = nil
                        $0.investigation?.answerCoverage = nil
                    }
                    $0.instructions.append(text)
                    $0.note =
                        $0.requestWithheld == true
                        ? "Correction saved for the answer"
                        : "Correction saved. ChatGPT will answer again using it."
                    $0.responseStarted = nil
                    $0.requestWithheld = true
                })
        else { return }
        next.channels[index].setReply("", for: worker.id)
        if next.channels[index].target == worker.id { next.channels[index].address(nil) }
        guard checkpointState(next) else {
            scheduleSave()
            return
        }
        state = next
    }

    private func runInvestigation(
        _ worker: Worker, at route: WorkerRoute, source: any GitHubEvidenceSource,
        synthesis: @escaping ReadOnlyInvestigation.Synthesis, retry: InvestigationRecovery? = nil
    ) -> Task<Void, Never> {
        let scopedSource: any GitHubEvidenceSource
        if let source = source as? PublicGitHubSource {
            scopedSource = PublicGitHubSource { [weak self] request in
                guard await self?.usesPrivateGitHub(route.channel) == false else {
                    throw Problem("This channel no longer allows anonymous GitHub reads.")
                }
                return try await source.read(request)
            }
        } else {
            scopedSource = source
        }
        let choice = AutoModelPolicy.choose(
            from: models, selected: channel.selectedModel, characters: 0, isComplex: true)
        let owner = state.owner
        let identity = accountStatus.identity
        failures[worker.id] = nil
        investigationGenerations.insert(worker.generation)
        let task = Task {
            @MainActor func current() throws -> Worker {
                try Task.checkCancellation()
                guard !away, !locked, !identityMismatch, state.owner == owner,
                    accountStatus.identity == identity,
                    let origin = state.channels.first(where: { $0.id == route.channel }),
                    let turn = origin.liveTurns.first(where: { $0.id == route.turn }),
                    let live = turn.workers.first(where: { $0.id == route.worker }),
                    live.generation == worker.generation,
                    live.phase == .running
                else { throw CancellationError() }
                return live
            }

            @MainActor func record(_ edit: (inout Worker) -> Void) throws {
                _ = try current()
                var next = state
                guard
                    next.update(
                        worker.id, generation: worker.generation, reading: reading,
                        reviewingUpdates: reviewingUpdates, edit)
                else { throw CancellationError() }
                guard checkpointState(next) else {
                    scheduleSave()
                    throw Problem("Couldn’t save investigation progress on this iPhone.")
                }
                state = next
            }

            @MainActor func saveEvidence(_ info: InvestigationMetadata, _ rows: [Evidence]) throws {
                try record {
                    $0.investigation = info
                    $0.evidence = rows
                    $0.coverage = info.coverage(for: rows)
                    if info.pullTargets?.isEmpty == false {
                        $0.note = "Checking linked pull requests"
                    } else if info.commitRecovery == .commitPage2 {
                        $0.note = "First commit page saved"
                    } else {
                        $0.note = "Commit evidence saved"
                    }
                }
            }

            var modelPhase = false
            defer { investigationGenerations.remove(worker.generation) }
            let saved: Bool
            do {
                guard let metadata = try current().investigation else { throw Problem.invalid }
                let investigation = ReadOnlyInvestigation(source: scopedSource)
                let (gathered, rows) =
                    if let retry {
                        try await investigation.retryFailedPart(
                            retry, metadata: metadata, evidence: worker.evidence, save: saveEvidence)
                    } else {
                        try await investigation.gather(
                            metadata, evidence: worker.evidence, save: saveEvidence)
                    }
                var info = gathered
                let sourceRetry = retry != nil && retry != .modelSynthesis
                let wasSteered = try current().instructions != worker.instructions
                if sourceRetry && (rows != worker.evidence || info != metadata || wasSteered) {
                    info.modelPending = true
                    info.modelAttempted = false
                } else if !sourceRetry && info.modelPending && !info.modelRetryDenied {
                    modelPhase = true
                    guard let choice else {
                        throw Problem("No eligible model is selected for this channel.", recovery: .catalog)
                    }
                    info.modelAttempted = true
                    try saveEvidence(info, rows)
                    let grant = CheckedGrant(account: account) {
                        _ = try current()
                        if let reason = self.state.requestPause { throw reason.problem }
                        guard self.label != nil else { throw Problem.login }
                    }
                    while true {
                        let live = try current()
                        var hasDelivered = false
                        try record { $0.note = "Waiting for ChatGPT" }
                        let inference = Inference(
                            account: grant, allowTools: false, effort: choice.effort,
                            beforeOpen: { effortUnsupported in
                                try grant.check()
                                guard try current().instructions == live.instructions else {
                                    throw InvestigationCorrection()
                                }
                                try record {
                                    $0.requestWithheld = nil
                                    $0.requestModel = choice.model.displayName
                                    $0.requestEffort = effortUnsupported ? nil : choice.effort
                                    $0.effortUnsupported = effortUnsupported ? true : nil
                                    $0.autoModelFallback = choice.fellBackToDefault ? true : nil
                                }
                            })
                        do {
                            try await synthesis(
                                inference, choice.model.slug,
                                ReadOnlyInvestigation.input(for: live, metadata: info),
                                {
                                    guard (try? current().instructions) == live.instructions else { return }
                                    try? record { $0.recordResponseStart(.now) }
                                },
                                { text in
                                    guard (try? current().instructions) == live.instructions else { return }
                                    if self.state.update(
                                        worker.id, generation: worker.generation, reading: self.reading,
                                        reviewingUpdates: self.reviewingUpdates,
                                        {
                                            $0.note = "Writing"
                                            if !hasDelivered {
                                                $0.answer = ""
                                                $0.investigation?.answerEvidence = nil
                                                $0.investigation?.answerCoverage = nil
                                            }
                                            $0.answer += text
                                        })
                                    {
                                        hasDelivered = true
                                        self.scheduleSave()
                                    }
                                })
                        } catch {
                            if case .pause = (error as? Problem)?.recovery { throw error }
                            if try current().instructions != live.instructions, state.requestPause == nil {
                                continue
                            }
                            throw error
                        }
                        if try current().instructions != live.instructions { continue }
                        if !hasDelivered { try record { $0.answer = "" } }
                        break
                    }
                    info.modelPending = false
                    info.answerEvidence = nil
                    info.answerCoverage = nil
                }
                let finalInfo = info
                try record {
                    $0.investigation = finalInfo
                    $0.coverage = finalInfo.coverage(for: rows)
                    let report = ReadOnlyInvestigation.report(for: $0, metadata: finalInfo)
                    $0.limitedCoverage = report.isPartial
                    $0.phase = report.isPartial ? .partial : .finished
                    $0.note =
                        finalInfo.modelPending
                        ? "Review saved evidence before asking ChatGPT for an updated answer"
                        : (rows.isEmpty
                            ? "No commits returned in the reviewed window" : "Read-only GitHub review")
                }
                saved = true
            } catch {
                guard (try? current()) != nil else { return }
                let problem = (error as? Problem) ?? (error as? URLError).map(Problem.transport)
                if modelPhase, let problem {
                    handle(problem)
                    if let diagnostic = problem.diagnostic {
                        failures[worker.id] = (worker.generation, diagnostic)
                    }
                }
                // Account handling may clear the label. The route and generation
                // still protect this local record from a stale completion.
                guard
                    state.update(
                        worker.id, generation: worker.generation, reading: reading,
                        reviewingUpdates: reviewingUpdates,
                        {
                            if modelPhase {
                                $0.investigation?.modelRetryDenied = problem?.retryDenied == true
                            }
                            if let info = $0.investigation { $0.coverage = info.coverage(for: $0.evidence) }
                            $0.limitedCoverage = true
                            $0.phase = $0.evidence.isEmpty && $0.answer.isEmpty ? .blocked : .partial
                            $0.note =
                                modelPhase
                                ? (problem?.message ?? "ChatGPT didn’t finish the answer.")
                                : "GitHub couldn’t complete the commit check."
                        })
                else { return }
                saved = save()
            }
            jobs[worker.id] = nil
            if saved { recordDecisionArrival(worker, in: route.channel) }
            await checkAlert(after: worker, saved: saved)
        }
        jobs[worker.id] = task
        return task
    }
}
