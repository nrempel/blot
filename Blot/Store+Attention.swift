import Foundation

extension Store {
    func sidebarPreview(for channel: Channel, now: Date = .now) -> String {
        if !locked, !identityMismatch, channel.muteResults != true, channel.blocked == nil,
            channel.repositoryCheck?.active != true,
            let handoff = channel.browserHandoff(owner: state.owner, now: now)
        {
            return handoff
        }
        if channel.blocked == nil, channel.repositoryCheck == nil,
            let upcoming = FollowUpWindow(channel, at: now).first, let due = upcoming.due, due > now
        {
            return due.formatted(.relative(presentation: .named)) + " · " + upcoming.text
        }
        guard channel.muteResults != true, channel.repositoryCheck == nil, channel.blocked == nil,
            let page = pageReview(in: channel)?.file, let source = page.source, !channel.quietPageMatch
        else { return channel.preview }
        return PageComparison(saved: channel.comparisonPage, incoming: page)?.summary
            ?? "Review page · " + (source.title.isEmpty ? source.address : source.title)
    }

    func startReturnReview(now: Date) -> ReturnReview {
        reviewingUpdates = channel.id
        return ReturnReview(channel: channel, owner: state.owner, now: now)
    }

    func endReturnReview() { reviewingUpdates = nil }

    func readThread(_ route: WorkerRoute?) {
        reading = nil
        guard let route, route.resolve(in: channel) != nil else { return }
        reading = route
        if let change = channel.changes.first(where: { $0.route == route && !$0.needsAttention }) {
            acknowledge([change])
        }
    }

    func acknowledge(_ displayed: [ChannelChange]) {
        channel.acknowledge(displayed)
        save()
    }

    func markAllSeen(_ displayed: Attention, at now: Date = .now) {
        guard !locked, !identityMismatch else { return }
        let displayedByTarget = Dictionary(grouping: displayed.sinceYouLeft, by: \.id)
        let seen = Attention(state, at: now).sinceYouLeft.filter { item in
            displayedByTarget[item.id]?.contains {
                $0.date == item.date && AttentionNoticeReceipt($0) == AttentionNoticeReceipt(item)
            } == true
        }
        let byChannel = Dictionary(grouping: seen, by: \.id.channelID)
        guard !byChannel.isEmpty else { return }
        var next = state
        for index in next.channels.indices {
            let channel = next.channels[index]
            guard let items = byChannel[channel.id] else { continue }
            let targets = Set(items.map(\.id))
            let answers = channel.changes.filter { change in
                !change.needsAttention
                    && targets.contains(.active(change.route, generation: change.generation))
            }
            next.channels[index].acknowledge(answers)
            let notices = Set(items.compactMap(AttentionNoticeReceipt.init))
            if !notices.isEmpty {
                let current = channel.attentionNoticeReceipts(owner: state.owner, at: now)
                next.channels[index].seenAttentionNotices = (channel.seenAttentionNotices ?? [])
                    .intersection(current).union(notices)
            }
        }
        if checkpointState(next) { state = next }
    }

    func open(_ id: UUID) {
        prepareToOpen(id)
        ensureChannelLoaded(id)
        state.open(id)
        _ = resolvedSelectedIndex()
        save()
    }

    func openSettingIntentDraft(_ destination: Channel) -> Bool {
        guard !locked, !identityMismatch, !readingFile, fileSelection == nil,
            pendingReview == nil, draftReview == nil, direction == nil,
            let index = state.channels.firstIndex(where: { $0.id == destination.id })
        else { return false }
        var next = state
        next.channels[index] = destination
        next.open(destination.id)
        guard checkpointState(next) else {
            scheduleSave()
            return false
        }
        prepareToOpen(destination.id)
        state = next
        ensureChannelLoaded(destination.id)
        _ = resolvedSelectedIndex()
        return true
    }

    private func prepareToOpen(_ id: UUID) {
        if id != channel.id { reading = nil }
        cancelFileSelection()
        direction = nil
        pendingReview = nil
        draftReview = nil
    }

    var homeRequest: HomeRequest? {
        guard canChangeDraft, !testingDrafts, !loading else { return nil }
        return HomeRequest(state)
    }

    private func prepareHome(
        _ next: inout Workspace, for kind: HomeRequest.Kind,
        replacing request: HomeRequest?, saving: DraftToSave?
    ) throws {
        if let request {
            guard saving == nil, request.kind == kind, homeRequest == request else {
                throw Problem("The original message changed. Review it again.")
            }
            next.channels[0].draft = ""
        }
        guard next.channels[0].makeRoom(saving: saving, owner: state.owner) else {
            throw Problem("Review the existing draft in the first channel.")
        }
    }

    func prepareDay(
        _ review: DayPlan, saving: DraftToSave? = nil,
        replacing request: HomeRequest? = nil, now: Date = .now
    ) throws {
        guard canChangeDraft, !away, state.owner == review.owner,
            let index = state.channels.firstIndex(where: { $0.id == review.destination }),
            state.channels[index].name == review.name, state.channels[index].archived != true
        else { throw Problem("Check the destination and finish any existing draft first.") }
        let available = DayPlan.available(in: state, at: now, only: review.channelOnly)
        guard review.entries.allSatisfy(available.contains) else {
            throw Problem("A follow-up changed. Review the selection again.")
        }
        var next = state
        if let scope = review.channelOnly {
            guard scope == state.selected, scope == review.destination else {
                throw Problem("Return to the original channel to prepare the plan.")
            }
            if let request {
                guard request.kind == .day, request.channelOnly, homeRequest == request, saving == nil
                else { throw Problem("The original message changed. Review it again.") }
                next.channels[index].draft = ""
            }
            guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                throw Problem("Review the current draft before preparing a plan.")
            }
        } else {
            guard index == 0, request?.channelOnly != true else { throw Problem.invalid }
            try prepareHome(&next, for: .day, replacing: request, saving: saving)
        }
        next.open(review.destination)
        next.channels[index].draft = review.prompt
        next.channels[index].passage = review.file
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the day plan. Check available storage.")
        }
        reading = nil
        state = next
    }

    func prepareCatchUp(
        _ answers: [ResultSummary], in destination: UUID, saving: DraftToSave? = nil,
        replacing request: HomeRequest? = nil, from review: ReturnReview? = nil
    ) throws {
        guard canChangeDraft, !away
        else {
            throw Problem("Finish the current review before preparing a catch-up.")
        }
        var next = state
        if let review {
            guard review.channel == destination, review.owner == state.owner, state.selected == destination,
                let index = next.channels.firstIndex(where: { $0.id == destination })
            else {
                throw Problem("Reopen the original channel to catch up.")
            }
            if let request {
                guard request.channelOnly, request.kind == .catchUp, homeRequest == request, saving == nil
                else { throw Problem("Your message changed. Review it again.") }
                next.channels[index].draft = ""
            }
            guard next.channels[index].makeRoom(saving: saving, owner: state.owner) else {
                throw Problem("Check the existing draft in this channel.")
            }
        } else {
            guard request?.channelOnly != true, next.channels.first?.id == destination else {
                throw Problem("Check the destination again.")
            }
            try prepareHome(&next, for: .catchUp, replacing: request, saving: saving)
        }
        try next.prepareCatchUp(answers, in: destination, from: review)
        guard checkpointState(next) else {
            scheduleSave()
            throw Problem("Couldn’t save the catch-up. Both drafts are unchanged.")
        }
        reading = nil
        state = next
    }
}
