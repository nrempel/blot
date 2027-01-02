import SwiftUI

extension Conversation {
    private var contextActions: some View {
        Menu {
            Section {
                if let count = channel.savedDrafts?.count, count > 0 {
                    Button("Saved drafts · " + String(count), systemImage: "doc.on.doc") {
                        focused = false
                        router.present(.drafts)
                    }.accessibilityIdentifier("saved-drafts")
                }
                if let draft = store.draftToSave(in: channel.id) {
                    Button("Set draft aside", systemImage: "tray.and.arrow.down") {
                        do {
                            try store.changeDraft(.save(draft), in: draft.channel, owner: draft.owner)
                        } catch { store.issue = error.localizedDescription }
                    }.accessibilityIdentifier("set-aside")
                }
            }
            Section {
                if let consent = store.searchConsent {
                    Button("Search the web…", systemImage: "globe") {
                        focused = false
                        searchConsent = consent
                    }
                }
                if let page = store.pageReview {
                    Button("Review saved page", systemImage: "globe") {
                        focused = false
                        router.present(.page(page))
                    }
                }
                if channel.passage == nil && !store.readingFile {
                    if !store.tour && !store.sourceTour {
                        Button("Camera", systemImage: "camera") {
                            focused = false
                            let origin = channel.id
                            Task {
                                if let problem = await CameraAccess.request() {
                                    store.issue = problem
                                } else if store.channel.id == origin, let id = store.beginFileSelection() {
                                    selectionID = id
                                    router.camera = true
                                }
                            }
                        }
                        Button("Text from photo", systemImage: "text.viewfinder") {
                            focused = false
                            router.present(
                                .photo(PhotoChoice(id: UUID(), channel: channel.id, owner: store.state.owner))
                            )
                        }
                    }
                    Button("Attach from Files", systemImage: "paperclip") {
                        focused = false
                        selectionID = store.beginFileSelection()
                        importing = selectionID != nil
                    }
                }
                Button("Earlier answer", systemImage: "text.quote") {
                    focused = false
                    router.present(.results)
                }
                if let computers = store.computers {
                    Button("Use a computer…", systemImage: "desktopcomputer") {
                        focused = false
                        computers.request(channel.draft, in: channel.id)
                    }.accessibilityIdentifier("use-computer")
                    if let task = channel.computerTasks?.last(where: { computers.canRepeat($0) }) {
                        Button("Repeat a computer task…", systemImage: "calendar.badge.clock") {
                            focused = false
                            computers.offer(task.id)
                        }.accessibilityIdentifier("repeat-computer")
                    }
                }
                if !store.tour && !store.sourceTour && store.canAttachPage {
                    Button("OpenAI Docs", systemImage: "book") {
                        focused = false
                        router.present(.documentation)
                    }
                }
                if channel.parallelReview != true && !channel.includeSource && channel.repositoryCheck == nil
                {
                    Button("Public GitHub", systemImage: "point.3.connected.trianglepath.dotted") {
                        focused = false
                        router.present(.source())
                    }
                }
            }
            Section {
                if channel.parallelReview != true && !channel.includeSource {
                    Button("Add independent review", systemImage: "person.2") {
                        store.channel.parallelReview = true
                    }
                }
                if store.canDirectDraft {
                    Button("Reply to running task…", systemImage: "arrowshape.turn.up.left") {
                        store.chooseDirection()
                    }
                }
                if store.canReviewDraft {
                    Button("Review before sending", systemImage: "text.magnifyingglass") {
                        focused = false
                        store.reviewDraft()
                    }
                }
            }
            if !store.readingFile, let draft = channel.movableDraft {
                Section {
                    if let followUp = channel.draftFollowUp {
                        Button("Make follow-up", systemImage: "calendar.badge.plus") {
                            focused = false
                            router.present(
                                .briefEntry(.init(channel: channel.id, draft: channel.draft, item: followUp)))
                        }.accessibilityIdentifier("draft-follow-up")
                    }
                    if let role = channel.draftRole {
                        Button("Use draft as channel role", systemImage: "bookmark") {
                            focused = false
                            router.present(
                                .briefEntry(.init(channel: channel.id, draft: channel.draft, item: role)))
                        }
                    }
                    Button("New channel from draft", systemImage: "square.and.pencil") {
                        focused = false
                        router.present(.newChannel(draft))
                    }
                }
            }
        } label: {
            Image(systemName: "plus").font(.title3).frame(width: 44, height: 44)
        }.accessibilityLabel("Connections and context")
            .accessibilityValue(channel.savedDrafts == nil ? "" : "Saved drafts available")
    }

    private func reviewCorrection(_ additions: [QuestionAddition]) {
        if store.canDirectDraft {
            store.chooseDirection(including: additions)
        } else {
            router.present(.savedQuestion(SavedQuestionChoice(options: additions)))
        }
    }

    var composer: some View {
        let proposal =
            declined[channel.id] == nil && github.account(for: channel.id) == nil ? store.publicQuestion : nil
        let request = store.formatRequest()
        let format = request == skippedFormat ? nil : request
        let additions = store.questionAdditions
        let routeCorrection = !additions.isEmpty && separateQuestions != additions
        let home: HomeRequest? = store.homeRequest.flatMap { $0 == skippedHome ? nil : $0 }
        let role: RoleChange? = store.roleChange.flatMap { $0 == skippedRole ? nil : $0 }
        let weekly = store.weeklyStart().flatMap { $0 == skippedWeekly ? nil : $0 }
        let reminder = store.recurringRevisit ?? store.tourRoutine
        let schedule = store.timingOffer(channel.timingProposal())
        let answerToStop = channel.composerStopAnswer
        let stop = channel.requestsStop
        let plan = channel.followUpReview
        let available =
            answerToStop != nil || ready || stop || role != nil || home != nil || routeCorrection
            || format != nil
            || weekly != nil || reminder != nil || schedule != nil || proposal != nil || plan != nil
        let enabled =
            answerToStop != nil || stop
            || (!login.busy && !store.loading && !store.readingFile && !dictation.active
                && !store.identityMismatch
                && !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let key: (icon: String, label: String) = {
            if answerToStop != nil { return ("stop.fill", "Stop answer") }
            if stop { return ("stop.fill", "Stop task") }
            if role != nil { return ("pencil", "Review channel role") }
            if let home { return (home.icon, home.label) }
            if routeCorrection { return ("doc.text.magnifyingglass", "Review correction") }
            if format != nil { return ("doc.text.magnifyingglass", "Review format example") }
            if weekly != nil { return ("calendar.badge.clock", "Review weekly public check") }
            if let reminder {
                return (
                    "bell.badge",
                    reminder.frequency == .daily ? "Review daily reminder" : "Review weekly reminder"
                )
            }
            if let schedule {
                if case .unavailable = schedule {
                    return ("calendar.badge.exclamationmark", "See why this check can’t run here")
                }
                if case .once = schedule.proposal.action {
                    return ("calendar.badge.clock", "Review one-time public check")
                }
                return ("calendar.badge.clock", "Review automatic checks")
            }
            if proposal != nil { return ("doc.text.magnifyingglass", "Review public changes") }
            if plan != nil { return ("doc.text.magnifyingglass", "Review draft") }
            return ("arrow.up", channel.composerSendLabel)
        }()
        return ComposerStack(dictation: dictation) {
            if let item = store.incoming, !store.identityMismatch {
                Button {
                    focused = false
                    router.present(.shared(item))
                } label: {
                    Label(
                        "Review " + item.title.lowercased(),
                        systemImage: "square.and.arrow.down"
                    )
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
            if !ready {
                if store.checkingModels {
                    ModelCheckProgress()
                } else if store.loading || login.busy {
                    ProgressView("Connecting…")
                } else if store.identityMismatch {
                    Button {
                        router.present(.accounts)
                    } label: {
                        Text("Choose another account").frame(minHeight: 44).contentShape(Rectangle())
                    }
                } else if store.label == nil {
                    Button(action: connect) {
                        Text(store.connectTitle)
                            .font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .background(Color(uiColor: .label), in: Capsule())
                    }.buttonStyle(.plain).accessibilityIdentifier("signin")
                        .accessibilityHint(
                            store.testServerMode
                                ? "Your draft stays unsent." : "Review plan access. Your draft stays unsent.")
                } else {
                    if let deadline = store.renewalDeadline {
                        RenewalNotice(deadline: deadline)
                    } else if let reason = store.state.requestPause {
                        PlanNotice(
                            reason: reason, retryAfter: store.state.planRetryAfter,
                            testServer: store.testServerMode
                        ) { resume = true }
                    } else if store.needsModelChoice {
                        PlanModelMenu()
                    } else {
                        ModelRecoveryNotice()
                    }
                }
            }
            #if DEBUG || targetEnvironment(simulator)
                if !store.testServerMode,
                    ProcessInfo.processInfo.arguments.contains("--verify-private-browser")
                {
                    // Preserve the in-memory grant and status task for each pending job.
                    // Only the selected channel can present controls or start a read.
                    ForEach(
                        store.state.channels.filter { item in
                            item.id == channel.id || item.snapshotJob != nil
                        }
                    ) { item in
                        LocalBrowserControl(
                            privateConnection: true, destination: item.id, controls: $browserControls
                        )
                        .containerValue(\.staysWhileDictating, true)
                    }
                } else if ProcessInfo.processInfo.arguments.contains("--verify-local-browser") {
                    #if targetEnvironment(simulator)
                        LocalBrowserControl(privateConnection: false, controls: $browserControls)
                            .containerValue(\.staysWhileDictating, true)
                    #endif
                }
            #endif
            if let notice = channel.snapshotFailure, notice.job.channel == channel.id,
                notice.job.owner == store.state.owner, !store.identityMismatch
            {
                BrowserNotice(notice: notice)
            }
            if let purpose = store.microsoftOffer {
                MicrosoftOfferBar(purpose: purpose) { router.present(.microsoft(channel.id)) }
            }
            if channel.needsFollowUpReview && !channel.requestsStop {
                Button("Follow-ups changed · Review draft", systemImage: "calendar.badge.exclamationmark") {
                    focused = false
                    if let review = channel.followUpReview { router.present(.followUpDraft(review)) }
                }
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("review-follow-ups")
            } else if let role {
                Button("Review channel role", systemImage: "pencil") {
                    focused = false
                    router.present(.role(role))
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            } else if let weekly {
                Button("Review weekly check", systemImage: "calendar.badge.clock") {
                    focused = false
                    router.present(.weekly(weekly))
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            } else if reminder == nil, let item = channel.capture {
                Button(
                    item.kind == .commitment ? "Make follow-up" : "Keep in brief · " + item.kind.rawValue,
                    systemImage: item.kind == .commitment ? "calendar.badge.plus" : "bookmark"
                ) {
                    focused = false
                    router.present(
                        .briefEntry(.init(channel: channel.id, draft: channel.draft, item: item)))
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44).accessibilityIdentifier(
                    "keep-draft")
            }
            if !focused, channel.target == nil, channel.muteResults != true,
                let watch = channel.docsWatch, watch.owner == store.state.owner,
                store.docsChecks[watch.id] == nil, let notice = watch.notice
            {
                NavigationLink(value: Route.docs(watch.id)) {
                    Label(notice, systemImage: "doc.text.magnifyingglass")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
            }
            if !focused, channel.passage == nil, channel.target == nil, let page = store.pageReview,
                let host = page.file.source?.link?.host
            {
                Button {
                    focused = false
                    router.present(.page(page))
                } label: {
                    Label(
                        channel.quietPageMatch ? "Title and text match · " + host : "Review page · " + host,
                        systemImage: channel.quietPageMatch ? "checkmark.circle" : "globe"
                    )
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.accessibilityHint("Saved for review. Not attached.")
                    .accessibilityIdentifier("review-page")
            }
            if store.readingFile {
                HStack {
                    ProgressView("Reading file…")
                    Spacer()
                    Button {
                        store.cancelFileSelection()
                    } label: {
                        Text("Cancel").frame(minHeight: 44).contentShape(Rectangle())
                    }
                }.font(.subheadline).padding(.horizontal, 8)
            }
            if let passage = channel.passage {
                HStack {
                    Button {
                        router.present(.attachment)
                    } label: {
                        Label(passage.name, systemImage: passage.symbol)
                            .lineLimit(1).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    Spacer()
                    Button {
                        _ = store.removeAttachment(passage, from: channel.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Remove attachment")
                }.font(.subheadline).padding(.horizontal, 8)
            }
            if let format {
                Button {
                    focused = false
                    router.present(.format(format))
                } label: {
                    Label(
                        "Find a format from "
                            + format.day.start.formatted(date: .abbreviated, time: .omitted),
                        systemImage: "doc.text.magnifyingglass")
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("find-format")
            }
            if !channel.references.isEmpty {
                Button {
                    focused = false
                    router.present(.results)
                } label: {
                    HStack {
                        let sources = channel.references.compactMap {
                            store.state.reviewed($0, in: channel.id)
                        }
                        if sources.count != channel.references.count {
                            Label("Review unavailable answers", systemImage: "exclamationmark.circle")
                        } else {
                            Label(
                                sources.count == 1
                                    ? (sources.first?.link.formatSample == true
                                        ? "Format example"
                                        : "Answer from " + (sources.first?.channelName ?? ""))
                                    : String(sources.count) + " earlier answers", systemImage: "text.quote")
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                    }.lineLimit(2).frame(minHeight: 44).contentShape(Rectangle())
                }.font(.subheadline).padding(.horizontal, 8)
                    .accessibilityHint("Review, add or remove answers").accessibilityIdentifier(
                        "attached-answers")
            }
            if channel.parallelReview == true {
                Button {
                    store.channel.parallelReview = nil
                } label: {
                    Label("Answer + independent review · 2 requests", systemImage: "xmark.circle")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.font(.subheadline).accessibilityHint("Remove the second worker")
            }
            if let targetLabel = channel.recipientLabel {
                let announcement = "Reply to " + targetLabel
                HStack {
                    Label(announcement, systemImage: "arrowshape.turn.up.left.fill")
                        .font(.subheadline.weight(.medium))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(announcement))
                        .accessibilityIdentifier("composer-target")
                    Spacer()
                    Button {
                        store.channel.address(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Clear reply").accessibilityIdentifier("clear-reply")
                }.padding(.horizontal, 8)
            } else if let snapshot = channel.selection {
                HStack {
                    Button {
                        router.present(.source())
                    } label: {
                        Label(
                            snapshot.repo + " · " + String(snapshot.items.count) + " commits",
                            systemImage: "doc.text"
                        ).lineLimit(2).frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("selection")
                    Spacer()
                    Button {
                        declined[channel.id] = snapshot.repo
                        store.channel.selection = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Remove commits")
                }.font(.subheadline).padding(.horizontal, 8)
            } else if let check = channel.repositoryCheck, !store.identityMismatch {
                HStack(spacing: 10) {
                    if check.active {
                        ProgressView().accessibilityHidden(true)
                        Text(check.summary).lineLimit(2)
                        Spacer()
                        Button("Stop") { store.endRepositoryCheck(check.id) }
                            .frame(minHeight: 44)
                    } else {
                        Button {
                            focused = false
                            router.present(.source())
                        } label: {
                            Label(check.summary, systemImage: "doc.text.magnifyingglass")
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }.disabled(channel.parallelReview == true)
                            .accessibilityIdentifier("review-check")
                        Spacer()
                        Button {
                            store.endRepositoryCheck(check.id, discard: true)
                        } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel("Discard public check")
                    }
                }.font(.subheadline).padding(.horizontal, 8)
            } else if !store.tour, channel.target == nil, channel.parallelReview != true,
                channel.draft.contains("://"), PublicHistory.suggestedRepos(in: channel.draft).count > 1,
                declined[channel.id] != "multiple"
            {
                HStack {
                    Button {
                        focused = false
                        router.present(.source())
                    } label: {
                        Label(
                            "Choose a public repository",
                            systemImage: "point.3.connected.trianglepath.dotted"
                        ).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    Spacer()
                    Button {
                        declined[channel.id] = "multiple"
                    } label: {
                        Text("Later").frame(minHeight: 44).contentShape(Rectangle())
                    }
                }.font(.subheadline).padding(.horizontal, 8)
            } else if !store.tour, let repo = channel.suggestedRepo, declined[channel.id] != repo {
                HStack {
                    Button {
                        focused = false
                        router.present(.source())
                    } label: {
                        Label("Review changes in " + repo, systemImage: "doc.text.magnifyingglass")
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("suggested-source")
                    Spacer()
                    Button(proposal == nil ? "Later" : "Skip check") { declined[channel.id] = repo }
                        .frame(minHeight: 44)
                }.font(.subheadline).padding(.horizontal, 8)
            }
            if routeCorrection {
                Button("Review correction…", systemImage: "text.badge.plus") {
                    focused = false
                    reviewCorrection(additions)
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("add-to-check")
            }
            HStack(alignment: .bottom, spacing: 8) {
                if !store.tour && channel.target == nil { contextActions }
                TextField(
                    channel.recipient.map { "Message " + $0.title } ?? "Message Blot",
                    text: $store.draft, axis: .vertical
                )
                .lineLimit(1...(typeSize.isAccessibilitySize ? 2 : 6)).focused($focused).padding(
                    .vertical, 12
                )
                .padding(.leading, store.tour || channel.target != nil ? 14 : 0).accessibilityIdentifier(
                    "draft")
                DictationKey(dictation: dictation) { focused = false }
                if !dictation.active,
                    (!store.tour && !store.sourceTour) || VoiceConversationSheet.synthetic
                {
                    Button {
                        focused = false
                        router.present(.voice(channel.id))
                    } label: {
                        Image(systemName: "waveform")
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("voice-mode")
                    .accessibilityLabel("Voice conversation")
                }
                ComposerKey(
                    available: available, enabled: enabled, icon: key.icon, label: key.label,
                    identifier: answerToStop == nil ? "send" : "composer-stop", focus: $focused
                ) {
                    if let answerToStop {
                        store.stop(answerToStop)
                    } else if stop {
                        let options = channel.stopOptions
                        let reads = store.readStops
                        if reads != nil || options.count > 1
                            || (!options.isEmpty && channel.asksWhichTaskToStop)
                        {
                            focused = false
                            router.present(
                                .picker(
                                    TaskChoice(
                                        direction: nil, options: options, message: channel.draft,
                                        reads: reads)))
                        } else {
                            store.submit()
                        }
                    } else if let role {
                        focused = false
                        router.present(.role(role))
                    } else if let home {
                        focused = false
                        router.present(.home(home))
                    } else if routeCorrection {
                        focused = false
                        reviewCorrection(additions)
                    } else if let format {
                        focused = false
                        router.present(.format(format))
                    } else if let weekly {
                        focused = false
                        router.present(.weekly(weekly))
                    } else if let proposal = reminder {
                        focused = false
                        router.present(.recurring(proposal))
                    } else if let offer = schedule {
                        focused = false
                        switch offer {
                        case .review(let proposal): timing = proposal
                        // Explain it here. The draft is never sent to ChatGPT as a question.
                        case .unavailable: checkRefusal = offer
                        }
                    } else if let proposal {
                        focused = false
                        questionReview = proposal
                    } else if let review = plan {
                        focused = false
                        router.present(.followUpDraft(review))
                    } else if ready {
                        store.submit(keepingSeparate: additions)
                        declined[channel.id] = nil
                    }
                }
                .alert(
                    "Check public changes?",
                    isPresented: Binding(
                        get: { questionReview != nil }, set: { if !$0 { questionReview = nil } }
                    ), presenting: questionReview
                ) { review in
                    Button("Save question and check") {
                        do { try store.checkChanges(review) } catch {
                            store.issue = error.localizedDescription
                        }
                    }
                    Button("Edit source or dates") {
                        router.present(.source(continuing: review.prior == nil ? nil : review.source.repo))
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { review in
                    Text(verbatim: review.explanation)
                }
                .alert(
                    "This check can’t run here",
                    isPresented: Binding(
                        get: { checkRefusal != nil }, set: { if !$0 { checkRefusal = nil } }
                    ), presenting: checkRefusal
                ) { offer in
                    Button("Change source or dates") {
                        // Keep the unchecked dates of the refused check, however old.
                        router.present(.source(continuing: offer.continuing))
                    }
                    Button("Dismiss check", role: .cancel) {}
                } message: { offer in
                    if case .unavailable(_, let reason) = offer {
                        Text(reason + " Nothing was sent to GitHub or ChatGPT. Your draft is unchanged.")
                    }
                }
                .alert(
                    timing?.prompt ?? "Automatic checks",
                    isPresented: Binding(
                        get: { timing != nil }, set: { if !$0 { timing = nil } }
                    ), presenting: timing
                ) { proposal in
                    Button(proposal.label, role: proposal.action == .stop ? .destructive : nil) {
                        PublicRefresh.apply(proposal, to: store)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { proposal in
                    Text(proposal.explanation)
                }
            }
            .padding(5).modifier(WritingSurface())
            .onChange(of: channel.id) { _, _ in
                separateQuestions = []
                skippedHome = nil
                skippedRole = nil
                skippedWeekly = nil
            }
            .onChange(of: channel.draft) { _, _ in
                declined[channel.id] = nil
                skippedFormat = nil
                skippedHome = nil
                skippedRole = nil
                skippedWeekly = nil
                separateQuestions = []
            }
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }
}

extension CheckTiming {
    fileprivate var label: String {
        switch action {
        case .frequency(let weekly): weekly == nil ? "Use daily checks" : "Use weekly checks"
        case .once: "Check now"
        case .pause: "Pause checks"
        case .resume: "Resume checks"
        case .stop: "Stop checks"
        }
    }

    fileprivate var prompt: String {
        switch action {
        case .frequency(let weekly):
            weekly == nil ? "Switch to daily checks?" : "Check public commits weekly?"
        case .once: "Check public commits once?"
        case .pause(let date): "Pause until " + date.formatted(date: .long, time: .omitted) + "?"
        case .resume: "Resume automatic checks?"
        case .stop: "Stop automatic checks?"
        }
    }

    fileprivate var explanation: String {
        let detail: String
        switch action {
        case .frequency(let weekly):
            var updated = permission
            updated.weekly = weekly
            let start =
                updated.next.map {
                    $0.formatted(.dateTime.weekday().month().day().hour().minute().timeZone())
                } ?? "your next visit"
            let trigger =
                permission.background == true
                ? "on return or when iOS allows background work"
                : (permission.onAppReturn == true ? "when you return to Blot" : "when you visit this channel")
            detail =
                (weekly?.summary ?? "At most once every 24 hours") + "\nEligible from " + start + ". "
                + "GitHub receives the repository and dates " + trigger + ". Alerts and pauses stay the same."
        case .once(let previous):
            let start = previous.through.formatted(date: .abbreviated, time: .shortened)
            let end = previous.nextReviewedStart?.formatted(date: .abbreviated, time: .shortened) ?? "now"
            detail =
                "GitHub receives the repository name and dates. Read up to 40 public commits from "
                + start + " to " + end + ". Your schedule and any pause stay the same."
        case .pause(let date):
            detail =
                "Automatic reads pause until "
                + date.formatted(.dateTime.weekday().month().day().hour().minute().timeZone())
                + ". Your next check includes the missed dates."
        case .resume:
            detail =
                "Allow automatic reads again at the next eligible opportunity. The daily limit still applies."
        case .stop:
            detail = "Turn off return and background checks. Saved results stay in this channel."
        }
        return permission.repo + "\n\n" + detail + " This message stays out of ChatGPT."
    }
}
