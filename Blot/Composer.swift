import SwiftUI

private struct ObservedComputerActions<Actions: View>: View {
    @ObservedObject var computers: ComputerCenter
    @ViewBuilder let actions: () -> Actions

    var body: some View { actions() }
}

extension Conversation {
    private var addButton: some View {
        Menu {
            if canAddPhoto {
                Button("Camera", systemImage: "camera") { addFromCamera() }
                Button("Photo library", systemImage: "photo.on.rectangle") { addPhoto(image: true) }
            }
            if canAttach {
                Button("Attach from Files", systemImage: "paperclip") {
                    focused = false
                    selectionID = store.beginFileSelection()
                    importing = selectionID != nil
                }
            }
            Button("Paste a link", systemImage: "link", action: pasteLink)
                .accessibilityIdentifier("paste-link")
            if let computers = store.computers {
                ObservedComputerActions(computers: computers) {
                    if computers.hasSavedKey {
                        Button("Use a computer…", systemImage: "desktopcomputer") {
                            focused = false
                            computers.request(channel.draft, in: channel.id)
                        }.accessibilityIdentifier("use-computer")
                    }
                }
            }
            Menu("More", systemImage: "ellipsis") {
                if canAddPhoto {
                    Button("Text from photo", systemImage: "text.viewfinder") { addPhoto(image: false) }
                }
                Button("Earlier answer", systemImage: "text.quote") {
                    focused = false
                    router.present(.results)
                }
                if let consent = store.searchConsent {
                    Button("Search the web…", systemImage: "globe") {
                        focused = false
                        searchConsent = consent
                    }
                }
                Button("Draft actions…", systemImage: "square.and.pencil") {
                    focused = false
                    router.present(.composerActions(.draft))
                }
                if let computers = store.computers {
                    ObservedComputerActions(computers: computers) {
                        computerMenuActions(computers)
                    }
                }
            }
        } label: {
            Image(systemName: "plus").font(.title3).frame(width: 44, height: 44)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Connections and context").accessibilityHint("Opens Add")
        .accessibilityIdentifier("composer-add")
    }

    private var canAttach: Bool { channel.passage == nil && !store.readingFile }

    private var canAddPhoto: Bool { canAttach && !store.tour && !store.sourceTour }

    private func addFromCamera() {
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

    private func addPhoto(image: Bool) {
        focused = false
        router.present(
            .photo(PhotoChoice(id: UUID(), channel: channel.id, owner: store.state.owner, image: image)))
    }

    @ViewBuilder private func computerMenuActions(_ computers: ComputerCenter) -> some View {
        let repeatTask = channel.computerTasks?.last(where: { computers.canRepeat($0) })
        let keepGoing =
            computers.hasSavedKey && !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if repeatTask != nil && keepGoing {
            Button("Computer actions…", systemImage: "desktopcomputer") {
                focused = false
                router.present(.composerActions(.computer))
            }
        } else {
            computerActions(computers, repeatTask: repeatTask, keepGoing: keepGoing)
        }
    }

    @ViewBuilder private func computerActions(
        _ computers: ComputerCenter, repeatTask: ComputerTask?, keepGoing: Bool, fromSheet: Bool = false
    ) -> some View {
        if let repeatTask {
            Button(
                computers.testServer ? "Repeat a computer task…" : "Run last computer task once…",
                systemImage: computers.testServer ? "calendar.badge.clock" : "arrow.clockwise"
            ) {
                focused = false
                if fromSheet { router.dismiss() }
                computers.offer(repeatTask.id, draft: channel.draft)
            }.accessibilityIdentifier("repeat-computer")
        }
        if keepGoing {
            Button("Keep going when I close Blot", systemImage: "icloud.and.arrow.up") {
                focused = false
                if fromSheet { router.dismiss() }
                computers.requestKeepGoing(channel.draft, in: channel.id)
            }.accessibilityIdentifier("keep-going-composer")
        }
    }

    func composerActions(_ group: ComposerActionGroup) -> some View {
        NavigationStack {
            List {
                switch group {
                case .draft:
                    additionalDraftActions
                case .computer:
                    if let computers = store.computers {
                        let task = channel.computerTasks?.last { computers.canRepeat($0) }
                        computerActions(
                            computers, repeatTask: task,
                            keepGoing: computers.hasSavedKey, fromSheet: true)
                    }
                }
            }
            .navigationTitle(group == .draft ? "Draft actions" : "Computer actions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { router.dismiss() } }
            }
        }
    }

    @ViewBuilder private var additionalDraftActions: some View {
        if let item = store.incoming {
            Button("Review " + item.title.lowercased(), systemImage: "square.and.arrow.down") {
                router.dismiss()
                router.present(.shared(item))
            }
        }
        if let page = store.pageReview {
            Button("Review saved page", systemImage: "globe") {
                router.dismiss()
                router.present(.page(page))
            }
        }
        draftActions { action in
            router.dismiss()
            action()
        }
        if channel.parallelReview == true {
            Button("Remove independent review", systemImage: "person.2") {
                router.dismiss()
                store.channel.parallelReview = nil
            }
        } else if !channel.includeSource {
            Button("Add independent review", systemImage: "person.2") {
                router.dismiss()
                store.channel.parallelReview = true
            }
        }
        if store.canDirectDraft {
            Button("Reply to running task…", systemImage: "arrowshape.turn.up.left") {
                router.dismiss()
                store.chooseDirection()
            }
        }
        if store.canReviewDraft {
            Button("Review before sending", systemImage: "text.magnifyingglass") {
                router.dismiss()
                store.reviewDraft()
            }
        }
    }

    /// Puts the copied link in the draft. Blot reads the page only after the question is sent and allowed.
    private func pasteLink() {
        let board = UIPasteboard.general
        guard let link = Channel.webLink(board.url?.absoluteString ?? board.string) else {
            store.issue = "There’s no link to paste. Copy a web address first, then choose Paste a link."
            return
        }
        store.channel.pasteLink(link)
        focused = true
    }

    @ViewBuilder private func draftActions(perform: @escaping (@escaping () -> Void) -> Void) -> some View {
        if let draft = store.draftToSave(in: channel.id) {
            Button("Set draft aside", systemImage: "tray.and.arrow.down") {
                perform {
                    do {
                        try store.changeDraft(.save(draft), in: draft.channel, owner: draft.owner)
                    } catch { store.issue = error.localizedDescription }
                }
            }.accessibilityIdentifier("set-aside")
        }
        if let count = channel.savedDrafts?.count, count > 0 {
            Button("Saved drafts · " + String(count), systemImage: "doc.on.doc") {
                perform { router.path.append(.channelResults(channel.id)) }
            }.accessibilityIdentifier("saved-drafts")
        }
        if !store.readingFile, let draft = channel.movableDraft {
            if let followUp = channel.draftFollowUp {
                Button("Make follow-up", systemImage: "calendar.badge.plus") {
                    perform {
                        router.present(
                            .briefEntry(.init(channel: channel.id, draft: channel.draft, item: followUp)))
                    }
                }.accessibilityIdentifier("draft-follow-up")
            }
            if let role = channel.draftRole {
                Button("Use draft as channel role", systemImage: "bookmark") {
                    perform {
                        router.present(
                            .briefEntry(.init(channel: channel.id, draft: channel.draft, item: role)))
                    }
                }.accessibilityIdentifier("draft-role")
            }
            Button("New channel from draft", systemImage: "square.and.pencil") {
                perform { router.present(.newChannel(draft)) }
            }
        }
    }

    private func reviewCorrection(_ additions: [QuestionAddition]) {
        if store.canDirectDraft {
            store.chooseDirection(including: additions)
        } else {
            router.present(.savedQuestion(SavedQuestionChoice(options: additions)))
        }
    }

    @ViewBuilder private var composerAccountNotice: some View {
        if store.checkingModels {
            HStack {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Checking ChatGPT models…")
                Button("Cancel") { store.stopCheckingModels() }
                    .accessibilityLabel("Cancel model check").frame(minHeight: 44)
            }
        } else if store.loading || login.busy {
            HStack {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Connecting…")
            }
        } else if store.identityMismatch {
            Button("Choose another account") { router.present(.accounts) }.frame(minHeight: 44)
        } else if store.label == nil {
            Button(action: connect) {
                Text(store.connectTitle)
                    .font(.headline).lineLimit(1)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(Color(uiColor: .label), in: Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("signin")
        } else if let deadline = store.renewalDeadline {
            Label(
                "Try ChatGPT again after " + deadline.formatted(date: .omitted, time: .standard),
                systemImage: "clock"
            ).accessibilityHint("Nothing will send automatically.").accessibilityIdentifier("session-wait")
        } else if let reason = store.state.requestPause {
            let title =
                switch reason {
                case .access: store.testServerMode ? "Check test server access" : "Check your ChatGPT account"
                case .ineligible:
                    store.testServerMode
                        ? "Check test server access" : "This workspace isn’t eligible for ChatGPT plan use"
                case .limit: store.testServerMode ? "Test server usage limit reached" : "Usage limit reached"
                case .unavailable:
                    store.testServerMode
                        ? "Test server availability unknown" : "ChatGPT plan availability unknown"
                }
            TimelineView(.explicit([Date.now, store.state.planRetryAfter ?? Date.now])) { context in
                let recovery = HStack {
                    if let retryAfter = store.state.planRetryAfter, retryAfter > context.date {
                        Text("Try again after " + retryAfter.formatted(date: .abbreviated, time: .shortened))
                            .accessibilityIdentifier("plan-retry-wait")
                    } else {
                        Button {
                            resume = true
                        } label: {
                            Text(checkingAccess ? "Check access…" : "Resume requests…")
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
                    if reason == .limit && !store.testServerMode {
                        Link(destination: PlanPause.usage) {
                            Image(systemName: "arrow.up.right").frame(width: 44, height: 44)
                        }.accessibilityLabel("Manage usage")
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(title)
                        recovery
                    }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 4) {
                        Text(title)
                        recovery
                    }
                }
                .font(.subheadline).lineLimit(nil).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else if store.needsModelChoice {
            PlanModelMenu()
        } else {
            HStack {
                Button("Reload ChatGPT models", systemImage: "arrow.clockwise") { store.discover() }
                    .accessibilityIdentifier("reload-models")
                    .accessibilityHint("Checks available models without sending your message.")
                    .frame(minHeight: 44)
                if let problem = store.modelCheckIssue {
                    Button("Check details", systemImage: "info.circle") {
                        store.issue = problem.diagnostic?.summary ?? problem.message
                    }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
            }
        }
    }

    @ViewBuilder var composerBrowserControls: some View {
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

                }
            } else if ProcessInfo.processInfo.arguments.contains("--verify-local-browser") {
                #if targetEnvironment(simulator)
                    LocalBrowserControl(privateConnection: false, controls: $browserControls)

                #endif
            }
        #endif

    }

    private var composerSkips: Store.ComposerSkips {
        .init(
            role: skippedRole, home: skippedHome, separateQuestions: separateQuestions,
            format: skippedFormat, weekly: skippedWeekly,
            publicQuestion: declined[channel.id] != nil || github.account(for: channel.id) != nil
        )
    }

    func reviewComposerProposal(_ turn: Turn) {
        if turn.proposalKind == .reminder,
            let target = store.savedReminderTarget(for: turn)
        {
            focused = false
            router.present(.reminder(target))
            return
        }
        guard let instruction = store.reopenComposerProposal(turn) else { return }
        focused = false
        switch instruction {
        case .role(let role): router.present(.role(role))
        case .home(let home): router.present(.home(home))
        case .correction(let additions): reviewCorrection(additions)
        case .format(let format): router.present(.format(format))
        case .weekly(let weekly): router.present(.weekly(weekly))
        case .reminder(let reminder): router.present(.recurring(reminder))
        case .timing(.review(let proposal)): timing = proposal
        case .timing(let offer): checkRefusal = offer
        case .publicQuestion(let question): questionReview = question
        case .followUp(let review): router.present(.followUpDraft(review))
        }
    }

    @ViewBuilder private var composerReplyLine: some View {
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
        }
    }

    @ViewBuilder private var composerAttachmentLine: some View {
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
        } else if let passage = channel.passage {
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
        } else if !channel.references.isEmpty {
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
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.font(.subheadline).padding(.horizontal, 8)
                .accessibilityHint("Review, add or remove answers").accessibilityIdentifier(
                    "attached-answers")
        } else if channel.parallelReview == true {
            Button {
                store.channel.parallelReview = nil
            } label: {
                Label("Answer + independent review · 2 requests", systemImage: "xmark.circle")
                    .frame(minHeight: 44).contentShape(Rectangle())
            }.font(.subheadline).accessibilityHint("Remove the second worker")
        } else if let snapshot = channel.selection {
            HStack {
                Button {
                    router.present(.source())
                } label: {
                    Label(
                        snapshot.repo + " · " + String(snapshot.items.count) + " commits",
                        systemImage: "doc.text"
                    ).frame(minHeight: 44).contentShape(Rectangle())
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
                    Text(check.summary)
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
        }
    }

    @ViewBuilder private func composerSuggestionLine(
        snapshotFailure: SnapshotFailure?, role: RoleChange?, weekly: WeeklyStart?,
        capture: BriefItem?, docsNotice: String?, pageSuggestion: PageReview?, format: FormatRequest?,
        multipleRepos: Bool, suggestedRepo: String?, correction: [QuestionAddition]?
    ) -> some View {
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
        } else if let notice = snapshotFailure {
            Menu {
                if let review = store.browserQuestionRecovery(notice) {
                    Button(review.saving == nil ? "Reopen saved question" : "Save draft and reopen question")
                    {
                        do { try store.restoreBrowserQuestion(review) } catch {
                            store.issue = error.localizedDescription
                        }
                    }
                }
                Button("Details") { store.issue = notice.reason.message + "\n" + notice.job.address }
                Button("Dismiss browser notice") {
                    do { try store.dismissBrowserFailure(notice) } catch {
                        store.issue = error.localizedDescription
                    }
                }
            } label: {
                Label(notice.reason.message, systemImage: "exclamationmark.circle").frame(minHeight: 44)
            }
        } else if let purpose = store.microsoftOffer {
            MicrosoftOfferBar(purpose: purpose) { router.present(.microsoft(channel.id)) }
        } else if store.gmailOffer {
            // A draft that names Gmail gets Gmail first, even when it also mentions meetings.
            GmailOfferBar { router.present(.gmail(channel.id)) }
        } else if store.googleOffer {
            GoogleOfferBar { router.present(.google(channel.id)) }
        } else if channel.needsFollowUpReview && !channel.requestsStop {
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
        } else if let item = capture {
            Button(
                item.kind == .commitment ? "Make follow-up" : "Keep in brief · " + item.kind.rawValue,
                systemImage: item.kind == .commitment ? "calendar.badge.plus" : "bookmark"
            ) {
                focused = false
                router.present(
                    .briefEntry(.init(channel: channel.id, draft: channel.draft, item: item)))
            }.font(.subheadline.weight(.medium)).frame(minHeight: 44).accessibilityIdentifier(
                "keep-draft")
        } else if let notice = docsNotice, let watch = channel.docsWatch {
            NavigationLink(value: Route.docs(watch.id)) {
                Label(notice, systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        } else if let page = pageSuggestion, let host = page.file.source?.link?.host {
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
        } else if let format {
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
        } else if multipleRepos {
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
        } else if let repo = suggestedRepo {
            HStack {
                Button {
                    focused = false
                    router.present(.source())
                } label: {
                    Label("Review changes in " + repo, systemImage: "doc.text.magnifyingglass")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("suggested-source")
                Spacer()
                Button("Later") { declined[channel.id] = repo }
                    .frame(minHeight: 44)
            }.font(.subheadline).padding(.horizontal, 8)
        } else if let correction {
            Button("Review correction…", systemImage: "text.badge.plus") {
                focused = false
                reviewCorrection(correction)
            }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("add-to-check")
        }
    }

    var composer: some View {
        let instruction = store.composerInstruction(skips: composerSkips)
        let request = store.formatRequest()
        let format = request == skippedFormat ? nil : request
        let correction: [QuestionAddition]? =
            if case .correction(let additions) = instruction {
                additions
            } else {
                nil
            }
        let role = store.roleChange.flatMap { $0 == skippedRole ? nil : $0 }
        let weekly = store.weeklyStart().flatMap { $0 == skippedWeekly ? nil : $0 }
        let reminder = store.recurringRevisit ?? store.tourRoutine
        let answerToStop = channel.composerStopAnswer
        let stop = channel.requestsStop
        let available = answerToStop != nil || (ready && !store.sourceTour) || stop || instruction != nil
        let enabled =
            answerToStop != nil || stop
            || (!login.busy && !store.loading && !store.readingFile && !dictation.active
                && !store.identityMismatch
                && !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let key: (icon: String, label: String) = {
            if answerToStop != nil { return ("stop.fill", "Stop answer") }
            if stop { return ("stop.fill", "Stop task") }
            return ("arrow.up", channel.composerSendLabel)
        }()
        let snapshotFailure = channel.snapshotFailure.flatMap {
            $0.job.channel == channel.id && $0.job.owner == store.state.owner && !store.identityMismatch
                ? $0 : nil
        }
        let docsNotice: String? =
            !focused && channel.target == nil && channel.muteResults != true
                && channel.docsWatch?.owner == store.state.owner
                && channel.docsWatch.map({ store.docsChecks[$0.id] == nil }) == true
            ? channel.docsWatch?.notice : nil
        let pageSuggestion =
            !focused && channel.passage == nil && channel.target == nil ? store.pageReview : nil
        let multipleRepos =
            !store.tour && channel.target == nil && channel.parallelReview != true
            && channel.draft.contains("://") && PublicHistory.suggestedRepos(in: channel.draft).count > 1
            && declined[channel.id] != "multiple"
        let suggestedRepo =
            !store.tour ? channel.suggestedRepo.flatMap { declined[channel.id] == $0 ? nil : $0 } : nil
        let line = ComposerLine.resolve(
            replyTarget: channel.recipientLabel != nil,
            accountNotice: (!ready && !store.sourceTour) || login.busy || store.checkingModels,
            attachments: store.readingFile || channel.passage != nil || !channel.references.isEmpty
                || channel.selection != nil || channel.repositoryCheck != nil
                || channel.parallelReview == true,
            suggestion: store.incoming != nil || snapshotFailure != nil || store.microsoftOffer != nil
                || store.googleOffer || store.gmailOffer
                || (channel.needsFollowUpReview && !channel.requestsStop)
                || role != nil || weekly != nil || (reminder == nil && channel.capture != nil)
                || docsNotice != nil
                || pageSuggestion != nil || format != nil || multipleRepos || suggestedRepo != nil
                || correction != nil,
            plan: store.planReady && channel.turns.isEmpty && channel.emptyComposer)
        let accessibilityLayout = typeSize.isAccessibilitySize
        let layout =
            accessibilityLayout
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
        let showsAdd = (!store.tour || store.personalTour) && channel.target == nil
        return ComposerStack(dictation: dictation) {
            Group {
                switch line {
                case .replyTarget: composerReplyLine
                case .accountNotice: composerAccountNotice
                case .attachments: composerAttachmentLine
                case .suggestion:
                    composerSuggestionLine(
                        snapshotFailure: snapshotFailure, role: role, weekly: weekly,
                        capture: reminder == nil ? channel.capture : nil, docsNotice: docsNotice,
                        pageSuggestion: pageSuggestion, format: format, multipleRepos: multipleRepos,
                        suggestedRepo: suggestedRepo, correction: correction)
                case .plan:
                    Link("Using ChatGPT plan · Manage usage", destination: PlanPause.usage)
                        .font(.subheadline).frame(minHeight: 44)
                case nil:
                    EmptyView()
                }
            }.lineLimit(1)
            layout {
                if !accessibilityLayout && showsAdd { addButton }
                TextField(
                    channel.recipient.map { "Message " + $0.title } ?? "Message Blot",
                    text: $store.draft,
                    selection: Binding(
                        get: { draftSelection },
                        set: { _ in if draftSelection != nil { draftSelection = nil } }),
                    axis: .vertical
                )
                .lineLimit(1...(typeSize.isAccessibilitySize ? 2 : 6)).focused($focused).padding(
                    .vertical, 12
                )
                .padding(.leading, accessibilityLayout || !showsAdd ? 14 : 0)
                .padding(.trailing, accessibilityLayout ? 14 : 0)
                .accessibilityIdentifier("draft")
                .contextMenu {
                    if !focused {
                        draftActions { action in action() }
                    }
                }
                HStack(alignment: .bottom, spacing: 8) {
                    if accessibilityLayout {
                        if showsAdd { addButton }
                        Spacer(minLength: 0)
                    }
                    composerControls(
                        available: available, enabled: enabled, key: key, answerToStop: answerToStop,
                        stop: stop, hasInstruction: instruction != nil)
                }
                .padding(.horizontal, accessibilityLayout ? 8 : 0)
                .padding(.bottom, accessibilityLayout ? 4 : 0)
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

    @ViewBuilder private func composerControls(
        available: Bool, enabled: Bool, key: (icon: String, label: String), answerToStop: Worker?,
        stop: Bool, hasInstruction: Bool
    ) -> some View {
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
                    store.sendFromComposer()
                }
            } else {
                if hasInstruction { focused = false }
                store.sendFromComposer(skips: composerSkips)
            }
        }
        .alert(
            "Check public changes?",
            isPresented: Binding(
                get: { questionReview != nil }, set: { if !$0 { questionReview = nil } }
            ), presenting: questionReview
        ) { review in
            if store.canInvestigate(review) {
                Button("Investigate and answer") {
                    do { try store.investigate(review) } catch {
                        store.issue = error.localizedDescription
                    }
                }
            }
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
            Text(
                verbatim: store.canInvestigate(review)
                    ? review.investigationExplanation : review.explanation)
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
}

extension View {
    @ViewBuilder func showingComposerProposal(_ turn: Turn, review: @escaping () -> Void) -> some View {
        if turn.isComposerProposal {
            ComposerProposalCard(turn: turn, review: review)
        } else {
            self
        }
    }
}

private struct ComposerProposalCard: View {
    @EnvironmentObject private var store: Store
    let turn: Turn
    let review: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: turn.prompt).textSelection(.enabled).padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 21)
                )
                .padding(.leading, 34).frame(maxWidth: .infinity, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Label(Turn.composerProposalLabel, systemImage: "iphone").font(.caption)
                    .foregroundStyle(.secondary)
                Group {
                    if turn.proposalKind == .reminder {
                        ReminderProposalAction(turn: turn, key: SavedReminder.key(for: store), review: review)
                    } else {
                        Button("Review proposal", action: review).frame(minHeight: 44)
                            .accessibilityIdentifier("review-local-proposal")
                    }
                }
                .contextMenu {
                    if !store.tour {
                        Button("Delete proposal", systemImage: "trash", role: .destructive) {
                            _ = store.erase(.request(turn.id), in: store.channel.id)
                        }
                    }
                }
            }
        }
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
