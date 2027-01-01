import SwiftUI
import UniformTypeIdentifiers

struct Conversation: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject private var reminders: ReminderDelegate
    @StateObject var login = Login()
    @ObservedObject private var intents = IntentCoordinator.shared
    @State private var channels = false
    @State private var channelsNeeds = false
    @State private var channelsPresentation = UUID()
    @State private var returnReview: ReturnReview?
    @State private var returnChoice: (ReturnReview, ReturnReview.Selection)?
    @State var reviewingShare: SharedItem?
    @State var movingDraft: ChannelDraft?
    @State var showingDrafts = false
    @State private var attentionTarget: AttentionItem.Target?
    @State var accounts = false
    @State private var details = false
    @State var brief = false
    struct Capture: Identifiable {
        let channel: UUID
        let draft: String?
        let item: BriefItem
        var id: UUID { item.id }
    }
    @State var capture: Capture?
    @State private var answerCapture: AnswerCapture?
    @State var planReview: FollowUpReview?
    @State var timing: CheckTiming?
    @State var questionReview: PublicQuestion?
    @State var addingToCheck: SavedQuestionChoice?
    @State var separateQuestions = [QuestionAddition]()
    @State private var reminderItem: UUID?
    @State private var reminderRequest: Turn?
    @State var weeklyReview: WeeklyStart?
    @State var skippedWeekly: WeeklyStart?
    @State var recurringReview: RecurringRevisit?
    @State var formatReview: FormatRequest?
    @State var homeReview: HomeRequest?
    @State var skippedHome: HomeRequest?
    @State var roleReview: RoleChange?
    @State var skippedRole: RoleChange?
    @State var skippedFormat: FormatRequest?
    @State private var revisit: Revisit?
    @State private var historyRequest: Revisit?
    @State var freshRepo: String?
    @State var consent = false
    @State private var welcomingPlan = false
    @State var voiceChannel: UUID?
    @State private var enableAfterDetails = false
    @State var resume = false
    @State var importing = false
    @State var selectionID: UUID?
    @State private var document: DocumentChoice?
    @State var photo: PhotoChoice?
    @State var capturingPhoto = false
    @State var preview = false
    @State var pageReview: PageReview?
    @State private var pageDestination: PageReview?
    @State private var docsDestination: DocsWatch?
    @State var showDocumentation = false
    @State var reviewSource = false
    @State private var sourceAlert: ReminderTap?
    @State var searchConsent: SearchConsent?
    @State var picker: TaskChoice?
    @State private var selectedBrowser: ReadStops?
    @State var browserControls: SnapshotJob?
    @State private var selectedDirection: (UUID, TaskChoice.Action)?
    @State var choosingResult = false
    @State var declined: [UUID: String] = [:]
    @State private var expanded = Set<UUID>()
    @State private var position = ScrollPosition(idType: UUID.self)
    @State private var pausedFollowing = Set<UUID>()
    @State private var followNewTurn: UUID?
    @State private var path = [WorkerRoute]()
    @State var destination: UUID?
    @FocusState var focused: Bool
    @Environment(\.dynamicTypeSize) var typeSize: DynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var channel: Channel { store.channel }
    var ready: Bool { store.canRequest }
    private var planWelcome: PlanWelcome { PlanWelcome(slot: store.account.slot) }
    private var canWelcome: Bool {
        store.planReady && !login.busy && !accounts && store.issue == nil
    }
    var ineligible: Bool { store.state.requestPause == .ineligible }
    var checkingAccess: Bool { store.state.requestPause == .access || ineligible }

    private var conversationNavigation: some View {
        NavigationStack(path: $path) {
            timeline
                .navigationDestination(for: WorkerRoute.self) { route in
                    WorkerThread(route: route) {
                        if store.identityMismatch {
                            accounts = true
                        } else if store.label == nil {
                            connect()
                        } else if store.suspended {
                            resume = true
                        } else {
                            store.discover()
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            focused = false
                            channels = true
                        } label: {
                            Label("Channels", systemImage: "sidebar.left")
                        }.accessibilityIdentifier("channels")
                    }
                    ToolbarItem(placement: .principal) {
                        Button {
                            details = true
                        } label: {
                            HStack(spacing: 5) {
                                if channel.id != store.state.channels.first?.id {
                                    ChannelSeal(id: channel.id, name: channel.name, size: 25)
                                }
                                Text(channel.name + ((store.tour || store.sourceTour) ? " · Tour" : "")).font(
                                    .headline
                                ).lineLimit(
                                    1)
                                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(
                                    .secondary
                                ).accessibilityHidden(true)
                            }
                        }.accessibilityHint("Channel details and connections").accessibilityIdentifier(
                            "details")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Channel brief", systemImage: "bookmark") { brief = true }
                            Button("Channel details", systemImage: "slider.horizontal.3") { details = true }
                            if store.canSwitch {
                                Button("ChatGPT accounts", systemImage: "person.crop.circle") {
                                    accounts = true
                                }
                            }
                            if store.label != nil && !store.tour && !store.sourceTour && !store.testServerMode
                            {
                                Section("Using ChatGPT plan") {
                                    if !store.models.isEmpty {
                                        PlanModelMenu()
                                    }
                                    Link(destination: PlanPause.usage) {
                                        Label("Manage usage", systemImage: "arrow.up.right")
                                    }
                                }
                            } else if store.testServerMode && !store.models.isEmpty {
                                PlanModelMenu()
                            } else if !store.models.isEmpty {
                                Picker("Model", selection: $store.model) {
                                    ForEach(store.models) { Text($0.displayName).tag($0.slug) }
                                }
                            }
                        } label: {
                            Label("Options", systemImage: "ellipsis")
                        }
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    #if DEBUG
                        if store.testServerMode { TestServerBadge().padding(.vertical, 4) }
                    #endif
                    if !channel.turns.isEmpty {
                        TimelineView(.everyMinute) { timeline in
                            let changes = channel.changes
                            ReturnSummary(
                                changes: changes, window: FollowUpWindow(channel, at: timeline.date),
                                now: timeline.date, writing: focused
                            ) { change in
                                openChange(change)
                            } review: {
                                returnReview = store.startReturnReview(now: timeline.date)
                            } showBrief: { id in
                                reminderItem = id
                                brief = true
                            } dismiss: {
                                store.acknowledge(changes)
                            }.id(channel.id)
                        }
                    }
                }
                .safeAreaBar(edge: .bottom, spacing: 0) { composer }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 30).onEnded { drag in
                        if drag.startLocation.x < 28 && drag.translation.width > 65 { channels = true }
                    })
        }
        .onChange(of: path) { _, routes in store.readThread(routes.last) }
        .onChange(of: readyReminder, initial: true) { _, id in
            if let id { openReminder(id) }
        }
        .onChange(of: store.direction?.id) { _, id in
            if let id, let choice = store.direction {
                focused = false
                picker = TaskChoice(
                    direction: id, options: choice.options, message: choice.draft.text,
                    questions: choice.questions)
            } else if picker?.direction != nil {
                picker = nil
            }
        }
    }

    private var importSheets: some View {
        conversationNavigation
            .sheet(item: $picker, onDismiss: finishChoice) { choice in
                RunningTaskPicker(choice: choice) { action in
                    if let id = choice.direction {
                        selectedDirection = (id, action)
                    } else if case .browserControls = action {
                        selectedBrowser = choice.reads
                    } else if case .task(let task) = action {
                        store.confirmStop(task)
                    }
                    picker = nil
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .json, .pdf]) { result in
                guard let id = selectionID else { return }
                selectionID = nil
                if case .success(let url) = result, url.pathExtension.lowercased() == "pdf" {
                    document = DocumentChoice(id: id, url: url, channel: channel.id, owner: store.state.owner)
                    return
                }
                Task {
                    if await store.attachFile(id, read: { try await Passage.read(result.get()) }) {
                        if channel.passage != nil { preview = true } else { pageReview = store.pageReview }
                    }
                }
            }
            .sheet(isPresented: $showDocumentation) {
                DocumentationPicker(channel: channel.id, owner: store.state.owner)
            }
            .sheet(item: $pageReview) { PageReviewSheet(review: $0) }
            .sheet(item: $photo) { PhotoReview(choice: $0) }
            .sheet(item: $document) { DocumentImport(choice: $0) }
            .sheet(
                isPresented: Binding(
                    get: { voiceChannel != nil }, set: { if !$0 { voiceChannel = nil } })
            ) {
                if let voiceChannel { VoiceConversationSheet(channelID: voiceChannel) }
            }
            .fullScreenCover(isPresented: $capturingPhoto) {
                CameraCapture { bytes in
                    capturingPhoto = false
                    guard let id = selectionID else { return }
                    selectionID = nil
                    guard let bytes else {
                        store.cancelFileSelection(id)
                        return
                    }
                    Task {
                        if await store.attachFile(id, read: { try await CameraImage.passage(from: bytes) }) {
                            if channel.passage != nil { preview = true }
                        }
                    }
                }
                .ignoresSafeArea()
                .onDisappear {
                    if let id = selectionID {
                        selectionID = nil
                        store.cancelFileSelection(id)
                    }
                }
            }
            .sheet(isPresented: $preview) {
                if let passage = channel.passage {
                    NavigationStack {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                let subject =
                                    passage.cameraImage == nil
                                    ? "this text"
                                    : (passage.text.isEmpty ? "this photo" : "this photo and recognized text")
                                Text(
                                    "On send, \(subject) goes to OpenAI with your message in \(channel.name)."
                                )
                                .font(.subheadline).foregroundStyle(.secondary)
                                Divider()
                                AttachmentContent(file: passage)
                            }.padding()
                        }
                        .navigationTitle(passage.name).navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Remove") {
                                    if store.removeAttachment(passage, from: channel.id) { preview = false }
                                }
                            }
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { preview = false } }
                        }
                    }
                }
            }
            .sheet(
                item: Binding(
                    get: { store.draftReview }, set: { if $0 == nil { store.dismissDraftReview() } })
            ) {
                DraftReviewSheet(review: $0)
            }
            .sheet(
                item: Binding(get: { store.pendingReview }, set: { if $0 == nil { store.dismissReview() } })
            ) {
                review in
                ReplyReviewSheet(review: review)
            }
            .sheet(isPresented: $choosingResult) {
                #if DEBUG
                    if store.tour && ProcessInfo.processInfo.arguments.contains("--comparison-tour") {
                        ResultPicker(channel: store.channel).dynamicTypeSize(.accessibility1)
                    } else {
                        ResultPicker(channel: store.channel)
                    }
                #else
                    ResultPicker(channel: store.channel)
                #endif
            }
            .alert(
                "Search the web?",
                isPresented: Binding(
                    get: { searchConsent != nil }, set: { if !$0 { searchConsent = nil } }
                ), presenting: searchConsent
            ) { consent in
                Button("Search") { store.search(consent) }
                Button("Cancel", role: .cancel) {}
            } message: { consent in
                Text(
                    "OpenAI receives only this question from your workspace. Search queries may go to external providers. Uses your ChatGPT plan if supported.\n\n"
                        + consent.account + " · " + consent.model + "\n\n" + consent.draft.text)
            }
    }

    private func finishRevisit() {
        if freshRepo != nil { reviewSource = true }
    }

    private func finishSourceReview() {
        freshRepo = nil
        sourceAlert = nil
    }

    private var sourceSheets: some View {
        importSheets
            .sheet(item: $revisit, onDismiss: finishRevisit) { proposal in
                RevisitSheet(review: proposal) { freshRepo = $0 }
            }
            .sheet(isPresented: $reviewSource, onDismiss: finishSourceReview) {
                if let sourceAlert,
                    store.identityMismatch || store.channel.selection != nil
                        || store.state.publicDestination(for: sourceAlert) != store.channel.id
                {
                    ContentUnavailableView {
                        Label("Review unavailable", systemImage: "bell.slash")
                    } description: {
                        Text("This check changed. Open the channel to review current changes.")
                    } actions: {
                        Button("Close") { reviewSource = false }
                    }
                } else {
                    SourceReview(
                        channel: store.channel, owner: store.state.owner, continuing: freshRepo,
                        alert: sourceAlert)
                }
            }
    }

    private var channelSheets: some View {
        sourceSheets
            .sheet(isPresented: $accounts) {
                if !store.testServerMode { AccountPicker() }
            }
            .sheet(item: $returnReview, onDismiss: finishReturnReview) { snapshot in
                ReturnReviewSheet(review: snapshot) { choice in
                    returnChoice = (snapshot, choice)
                    returnReview = nil
                }
            }
            .sheet(item: $homeReview, onDismiss: openAttention) { request in
                HomeReview(request: request, skip: { skippedHome = request }) { target in
                    attentionTarget = target
                }
            }
            .sheet(
                isPresented: $channels,
                onDismiss: {
                    channelsNeeds = false
                    openAttention()
                }
            ) {
                Channels(
                    needs: $channelsNeeds, selection: $attentionTarget, pageDestination: $pageDestination
                )
                .id(channelsPresentation)
            }
            .sheet(isPresented: $brief, onDismiss: { reminderItem = nil }) {
                ChannelBrief(destination: $destination, reminderItem: reminderItem).id(channel.id)
            }
            .sheet(item: $docsDestination) { watch in
                NavigationStack {
                    DocsWatchDetails(id: watch.id, close: { docsDestination = nil })
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { docsDestination = nil }
                            }
                        }
                }
            }
            .sheet(item: $roleReview) { change in
                RoleChangeSheet(change: change) { skippedRole = change }
            }
            .sheet(item: $capture) { selection in
                BriefEditor(channelID: selection.channel, item: selection.item, draft: selection.draft)
            }
    }

    private var planningSheets: some View {
        channelSheets
            .sheet(item: $planReview) { FollowUpDraftSheet(review: $0) }
            .sheet(item: $answerCapture) { AnswerCaptureSheet(capture: $0) }
            .sheet(item: $formatReview) { request in
                FormatReviewSheet(request: request) { skippedFormat = request }
            }
            .sheet(item: $weeklyReview) { proposal in
                WeeklyStartReview(proposal: proposal) { skippedWeekly = proposal }
            }
            .sheet(item: $recurringReview) { proposal in
                ReminderSheet(
                    id: proposal.id, prompt: proposal.sample.turn.prompt, channel: proposal.sample.name,
                    previewOnly: false, proposal: proposal)
            }
            .sheet(item: $reminderRequest) { request in
                ReminderSheet(
                    id: request.id, prompt: request.prompt, channel: channel.name, previewOnly: store.tour)
            }
            .sheet(item: $reviewingShare) { ShareReview(item: $0) }
            .sheet(isPresented: $showingDrafts) {
                NavigationStack {
                    SavedDraftList(channel: channel.id, owner: store.state.owner) { showingDrafts = false }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") { showingDrafts = false }
                            }
                        }
                }
            }
            .sheet(item: $movingDraft) { draft in ChannelFromDraft(draft: draft) }
    }

    var body: some View {
        planningSheets
            .onChange(of: intents.openNeedsYou, initial: true) { _, show in
                guard show else { return }
                intents.openNeedsYou = false
                dismissChannelPresentations()
                channelsPresentation = UUID()
                channelsNeeds = true
                channels = true
            }
            .onChange(of: intents.openedChannel, initial: true) { _, opened in
                guard opened else { return }
                intents.openedChannel = false
                dismissChannelPresentations()
                channels = false
                path = []
            }
            .sheet(
                isPresented: $details,
                onDismiss: {
                    if let proposal = historyRequest {
                        historyRequest = nil
                        if store.revisit(proposal.id, choice: proposal.choice) == proposal {
                            revisit = proposal
                        } else {
                            store.issue = "This request changed. Open the answer again."
                        }
                    } else if enableAfterDetails {
                        enableAfterDetails = false
                        consent = true
                    }
                }
            ) {
                Details(
                    destination: $destination, enablePlan: $enableAfterDetails,
                    historyRequest: $historyRequest)
            }
            .sheet(item: $login.browser, onDismiss: login.dismissed) { $0.ignoresSafeArea() }
            .onChange(of: store.state.planRetryAfter) { _, _ in
                if store.state.waitingToResume { resume = false }
            }
            .alert(checkingAccess ? "Check ChatGPT access?" : "Resume plan requests?", isPresented: $resume) {
                if ineligible && !store.testServerMode {
                    Button("Choose account") { accounts = true }
                }
                Button(checkingAccess ? "Check access" : "Resume") { store.resumePlan() }
                if store.state.requestPause == .access && !store.testServerMode {
                    Button("Sign in again") {
                        guard store.state.requestPause == .access, store.label != nil,
                            !store.identityMismatch,
                            !store.loading
                        else {
                            return
                        }
                        signIn()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(resumeMessage)
            }
            .onChange(of: canWelcome, initial: true) { _, ready in
                if ready && planWelcome.needed(for: store.accountStatus) { welcomingPlan = true }
                #if DEBUG
                    if store.tour && ProcessInfo.processInfo.arguments.contains("--plan-welcome-tour") {
                        welcomingPlan = true
                    }
                #endif
            }
            .alert("You’re using your ChatGPT plan", isPresented: $welcomingPlan) {
                Button("Got it") { if !store.tour { planWelcome.acknowledge() } }
            } message: {
                Text(
                    "Eligible requests in Blot use your ChatGPT plan. Choose Manage usage in the conversation menu to review your limits in ChatGPT settings."
                )
            }
            .alert("Use your ChatGPT plan?", isPresented: $consent) {
                Button("Continue") { signIn() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Sending uses your eligible plan. OpenAI receives your message, recent answers and requests in this channel, its writing preference, brief entries enabled for replies and any selected evidence. Signing in won’t send your draft."
                )
            }
            .alert(
                "Blot",
                isPresented: Binding(get: { store.issue != nil }, set: { if !$0 { store.issue = nil } })
            ) {
                Button("OK") { store.issue = nil }
            } message: {
                Text(store.issue ?? "")
            }
    }

    private func dismissChannelPresentations() {
        focused = false
        historyRequest = nil
        enableAfterDetails = false
        details = false
        attentionTarget = nil
        pageDestination = nil
        returnChoice = nil
        returnReview = nil
        homeReview = nil
        reminderItem = nil
        brief = false
        docsDestination = nil
        capture = nil
        roleReview = nil
        planReview = nil
        answerCapture = nil
        formatReview = nil
        weeklyReview = nil
        recurringReview = nil
        reminderRequest = nil
        showingDrafts = false
        movingDraft = nil
        reviewingShare = nil
        freshRepo = nil
        sourceAlert = nil
        revisit = nil
        reviewSource = false
        showDocumentation = false
        pageReview = nil
        photo = nil
        document = nil
        preview = false
        selectionID = nil
        importing = false
        store.cancelFileSelection()
        choosingResult = false
        searchConsent = nil
        timing = nil
        questionReview = nil
        addingToCheck = nil
        selectedDirection = nil
        selectedBrowser = nil
        browserControls = nil
        picker = nil
        store.cancelDirection()
        store.dismissReview()
        store.dismissDraftReview()
        consent = false
    }

    // A notification tap must not discard a half-written brief, interrupt
    // sign-in or dismiss an approval. Keep the ID until navigation is free.
    private var readyReminder: ReminderTap? {
        guard let id = reminders.navigation.ready, !store.tour, !store.sourceTour,
            returnReview == nil, returnChoice == nil, !channels, attentionTarget == nil,
            pageDestination == nil, docsDestination == nil, !accounts, !details, !brief,
            capture == nil, answerCapture == nil, planReview == nil, timing == nil, questionReview == nil,
            addingToCheck == nil, homeReview == nil, roleReview == nil,
            movingDraft == nil,
            !showingDrafts,
            reviewingShare == nil,
            reminderRequest == nil, weeklyReview == nil, recurringReview == nil, formatReview == nil,
            revisit == nil,
            historyRequest == nil,
            freshRepo == nil, !choosingResult,
            !preview, photo == nil, document == nil, pageReview == nil,
            !reviewSource, !showDocumentation, searchConsent == nil,
            !importing, !store.readingFile, !login.busy, !consent, !welcomingPlan, !resume, picker == nil,
            store.direction == nil,
            store.pendingReview == nil, store.draftReview == nil, store.issue == nil
        else { return nil }
        return id
    }

    private func openReminder(_ tap: ReminderTap) {
        guard reminders.navigation.consume(tap) else { return }
        let id = tap.id
        if tap.publicCheck {
            guard !store.identityMismatch, let origin = store.state.publicDestination(for: tap) else {
                store.issue = "That review changed or is no longer available in this workspace."
                return
            }
            focused = false
            path.removeAll()
            store.open(origin)
            freshRepo = nil
            sourceAlert = tap
            reviewSource = true
            return
        }
        switch store.state.reminderDestination(id) {
        case .completed:
            store.issue = "That follow-up is already complete."
        case .unavailable:
            store.issue = "That item isn’t available in this workspace. Check the selected ChatGPT account."
        case .followUp(let channelID, let item):
            focused = false
            path.removeAll()
            store.open(channelID)
            reminderItem = item
            brief = true
        case .request(let channelID):
            focused = false
            store.open(channelID)
            store.channel.anchor = id
            if let route = store.channel.resultThread(for: tap) {
                expanded.insert(id)
                path = [route]
            } else {
                path.removeAll()
                destination = id
                if tap.scheduled {
                    revisit = store.reminderReview(id, version: tap.version)
                    if tap.version != nil && revisit == nil {
                        store.issue =
                            "That version isn’t available to revisit right now. Check the original request."
                    }
                }
            }
        }
    }

    // Wait until the picker is gone before presenting a source review.
    private func finishChoice() {
        if let selectedBrowser {
            self.selectedBrowser = nil
            browserControls = store.browserForStop(selectedBrowser)
            return
        }
        guard let (id, action) = selectedDirection else {
            store.cancelDirection()
            return
        }
        selectedDirection = nil
        switch action {
        case .browserControls: return
        case .newQuestion: store.directDraft(id, to: nil)
        case .savedQuestion(let addition): store.directToQuestion(id, addition: addition)
        case .reviewNewAnswers: store.reviewNewAnswers(id)
        case .task(let task):
            if let turn = store.directDraft(id, to: task) {
                withAnimation(reduceMotion ? nil : .snappy) { position.scrollTo(id: turn, anchor: .top) }
            }
        case .combine(let pair):
            if let route = store.combineDrafts(id, pair: pair) {
                expanded.insert(route.turn)
                path = [route]
            }
        case .moveDraft(let task):
            if let route = store.moveDraftToFinishedThread(id, task: task) {
                expanded.insert(route.turn)
                path = [route]
            }
        }
    }

    private func openChange(_ change: ChannelChange) {
        guard change.matches(store.channel) else {
            store.issue = "This result changed. Open the latest update in the conversation."
            return
        }
        expanded.insert(change.route.turn)
        store.channel.anchor = change.route.turn
        path = [change.route]
    }

    private func finishReturnReview() {
        store.endReturnReview()
        guard let (review, choice) = returnChoice else { return }
        returnChoice = nil
        guard review.accepts(choice, in: store.state) else {
            store.issue = "This update changed. Check the channel again."
            return
        }
        switch choice {
        case .result(let change): openChange(change)
        case .reminder(let item):
            reminderItem = item.id
            brief = true
        case .read: store.acknowledge(review.changes)
        }
    }

    private func openAttention() {
        if let page = pageDestination {
            pageDestination = nil
            guard let channel = store.state.channels.first(where: { $0.id == page.id }),
                store.pageReview(in: channel) == page
            else {
                store.issue = "That saved page changed. Check the channel again."
                return
            }
            store.open(page.id)
            pageReview = page
            return
        }
        guard let target = attentionTarget else { return }
        attentionTarget = nil
        guard target.available(in: store.state, now: .now) else {
            store.issue = "This item changed. Open Channels to see its current status."
            return
        }
        if case .found = target, store.identityMismatch {
            store.issue = "Check the account before opening this result."
            return
        }
        if case .repository = target, store.identityMismatch {
            store.issue = "Check the account for this channel before reviewing its source."
            return
        }
        switch target {
        case .docs:
            guard !store.identityMismatch else {
                store.issue = "Check the account before reviewing this excerpt."
                return
            }
            store.open(target.channelID)
            focused = false
            docsDestination = store.channel.docsWatch
        case .page:
            guard let origin = store.state.channels.first(where: { $0.id == target.channelID }),
                let review = store.pageReview(in: origin)
            else {
                store.issue = "Check the account before opening this page."
                return
            }
            store.open(origin.id)
            focused = false
            pageReview = review
        case .reading, .rendering:
            guard !store.identityMismatch else {
                store.issue = "Check the account before opening this read."
                return
            }
            store.open(target.channelID)
            focused = false
        case .browser, .reconnect:
            store.open(target.channelID)
            focused = false
        case .repository:
            store.open(target.channelID)
            focused = false
            freshRepo = nil
            reviewSource = true
        case .catchUp(let link), .found(let link, _):
            store.open(target.channelID)
            expanded.insert(link.turn)
            store.channel.anchor = link.turn
            path = [WorkerRoute(channel: link.channel, turn: link.turn, worker: link.worker)]
        case .task(let route, _), .active(let route, _):
            store.open(target.channelID)
            expanded.insert(route.turn)
            store.channel.anchor = route.turn
            path = [route]
        case .followUp(_, let id, _):
            store.open(target.channelID)
            reminderItem = id
            brief = true
        }
    }

    private func opening(at now: Date) -> some View {
        let window = FollowUpWindow(channel, at: now)
        let next = window.first
        let remit = channel.openingRole
        return VStack(alignment: .leading, spacing: 12) {
            InkCompanion(writing: focused, upcoming: next != nil)
                .scaleEffect(focused ? 0.76 : 1, anchor: .bottomLeading)
                .padding(.leading, -6).padding(.top, focused ? -24 : 0).padding(.bottom, focused ? 0 : 8)
            if !focused, let item = next, let due = item.due {
                Text(
                    window.count > 1
                        ? window.heading
                        : (due < now ? "Overdue" : "Coming up") + " · "
                            + due.formatted(.relative(presentation: .named))
                )
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Text(item.text).font(.system(.title, design: .serif, weight: .semibold)).fixedSize(
                    horizontal: false, vertical: true
                ).lineLimit(typeSize.isAccessibilitySize ? nil : 5)
                if let remit {
                    roleSummary(remit)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { openingActions(item, window: window, now: now) }
                    VStack(alignment: .leading) { openingActions(item, window: window, now: now) }
                }
            } else {
                Text("What’s on your *mind?*").font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .fixedSize(
                        horizontal: false, vertical: true)
                if !focused {
                    if let remit {
                        roleSummary(remit)
                    } else {
                        Text(
                            store.accountStatus == .signedOut && !store.tour && !store.testServerMode
                                ? "Draft a question or a plan. Signing in won’t send it."
                                : "Bring me a question, a loose end or the beginning of a plan."
                        )
                        .font(.body).foregroundStyle(.secondary).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(channel.brief.isEmpty ? "Give Blot a role" : "Open brief", systemImage: "bookmark")
                    {
                        if channel.brief.isEmpty {
                            capture = Capture(
                                channel: channel.id, draft: nil, item: BriefItem(kind: .remit, text: ""))
                        } else {
                            brief = true
                        }
                    }.buttonStyle(.bordered).controlSize(.large).padding(.top, 6)
                }
            }
        }.font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26).padding(.top, focused ? 0 : 54)
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: focused)
    }

    private func roleSummary(_ role: BriefItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                role.shared ? "Role used in replies" : "Private role · Off for replies",
                systemImage: role.shared ? "text.bubble" : "lock"
            )
            .font(.subheadline.weight(.medium))
            .accessibilityIdentifier("channel-role-status")
            Text(role.text).font(.body).foregroundStyle(.secondary).lineSpacing(3)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 4).fixedSize(
                    horizontal: false, vertical: true
                )
                .accessibilityIdentifier("channel-role")
        }
    }

    @ViewBuilder private func openingActions(_ item: BriefItem, window: FollowUpWindow, now: Date)
        -> some View
    {
        if window.count > 1 {
            Button("Review all", systemImage: "list.bullet") {
                returnReview = store.startReturnReview(now: now)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).tint(.primary)
            .accessibilityLabel("Review all due follow-ups")
        } else if channel.emptyComposer && !store.readingFile {
            Button("Prepare", systemImage: "text.badge.plus") {
                if store.prepare(item) { focused = true }
            }.buttonStyle(.borderedProminent).controlSize(.large).tint(.primary).accessibilityHint(
                "Draft a question for review")
        }
        Button("Open brief", systemImage: "bookmark") { brief = true }
            .buttonStyle(.bordered).controlSize(.large).accessibilityIdentifier("due")
    }

    private struct TimelineCount: Equatable {
        let channel: UUID
        let count: Int
    }

    private struct TranscriptTurns: View, Equatable {
        let channelID: UUID
        let turns: [Turn]
        let writes: [WriteProposal]
        let expanded: Set<UUID>
        let keep: (BriefItem) -> Void
        let followUp: (AnswerCapture) -> Void
        let remind: (Turn) -> Void
        let showSource: (ResultLink) -> Void
        let edit: (Worker) -> Void
        let toggleExpanded: (UUID, Bool) -> Void
        let reply: (Worker) -> Void

        static func == (lhs: Self, rhs: Self) -> Bool {
            guard lhs.channelID == rhs.channelID, lhs.expanded == rhs.expanded,
                lhs.writes == rhs.writes, lhs.turns.count == rhs.turns.count
            else { return false }
            if lhs.turns.isEmpty { return true }
            let sameBuffer = lhs.turns.withUnsafeBufferPointer { a in
                rhs.turns.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress }
            }
            return sameBuffer || lhs.turns == rhs.turns
        }

        /// The decisions that belong under one request, or the ones with no request left to sit under.
        private func reviews(_ items: [WriteProposal]) -> some View {
            ForEach(items) { item in
                WriteReview(item: item).padding(.horizontal, 20).id(item.id)
            }
        }

        var body: some View {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(turns) { turn in
                    Assignment(
                        turn: turn,
                        keep: keep,
                        followUp: followUp,
                        remind: { remind(turn) },
                        showSource: showSource,
                        edit: edit,
                        expanded: Binding(
                            get: { expanded.contains(turn.id) },
                            set: { toggleExpanded(turn.id, $0) })
                    ) { worker in
                        reply(worker)
                    }
                    .padding(.horizontal, 20)
                    .id(turn.id)
                    if !writes.isEmpty { reviews(writes.filter { $0.origin == turn.id }) }
                }
                if !writes.isEmpty {
                    let known = Set(turns.map(\.id))
                    reviews(writes.filter { $0.origin.map(known.contains) != true })
                }
                Color.clear.frame(height: 16)
            }.scrollTargetLayout().padding(.top, 16)
        }
    }

    private var timeline: some View {
        let channelID = channel.id
        let latest = channel.turns.last
        let running = latest?.workers.contains { $0.phase == .running } == true
        return Group {
            ScrollView {
                if channel.turns.isEmpty {
                    TimelineView(.everyMinute) { time in
                        opening(at: time.date)
                    }.padding(.vertical, 16).id(channel.id)
                } else {
                    TranscriptTurns(
                        channelID: channel.id,
                        turns: channel.turns,
                        writes: channel.writes ?? [],
                        expanded: expanded,
                        keep: { item in
                            focused = false
                            capture = Capture(channel: channel.id, draft: nil, item: item)
                        },
                        followUp: { selection in
                            focused = false
                            answerCapture = selection
                        },
                        remind: { turn in
                            focused = false
                            reminderRequest = turn
                        },
                        showSource: { link in
                            guard store.state.reviewed(link, in: channel.id) != nil else { return }
                            store.open(link.channel)
                            destination = link.turn
                        },
                        edit: { worker in
                            if store.channel.editCopy(worker.id) {
                                store.save()
                                focused = true
                            } else {
                                store.issue = "Finish your draft first. It hasn’t been replaced."
                            }
                        },
                        toggleExpanded: { id, open in
                            withAnimation(reduceMotion ? nil : .snappy) {
                                if open { expanded.insert(id) } else { expanded.remove(id) }
                            }
                        },
                        reply: { worker in
                            let current = store.channel
                            guard
                                current.passage == nil && !current.includeSource
                                    && current.reference == nil
                                    && current.parallelReview != true
                            else {
                                store.issue =
                                    "Remove the draft source before replying. Replies use the original evidence."
                                return
                            }
                            store.channel.address(worker.id)
                            focused = true
                        }
                    ).equatable()
                }
            }
            .accessibilityIdentifier("conversation-transcript")
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($position, anchor: .top)
            .onChange(of: position.viewID(type: UUID.self)) { _, id in
                if let id, !channel.turns.isEmpty, id != channel.id { store.setAnchor(id) }
            }
            .onChange(of: channel.id, initial: true) { _, _ in
                focused = false
                followNewTurn = nil
                if let id = channel.anchor ?? channel.turns.last?.id {
                    position.scrollTo(id: id, anchor: .top)
                } else {
                    position.scrollTo(edge: .top)
                }
            }
            .onChange(of: destination) { _, id in
                guard let id else { return }
                if id != latest?.id {
                    followNewTurn = nil
                    if running { pausedFollowing.insert(channelID) }
                }
                expanded.insert(id)
                position.scrollTo(id: id, anchor: .top)
                destination = nil
            }
            .onChange(of: channel.target) { _, target in
                guard let target,
                    let turn = channel.turns.first(where: { $0.workers.contains { $0.id == target } })
                else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    position.scrollTo(id: turn.id, anchor: .bottom)
                }
            }
            .onChange(of: TimelineCount(channel: channel.id, count: channel.turns.count)) { old, new in
                if old.channel == new.channel && new.count > old.count {
                    pausedFollowing.remove(new.channel)
                    followNewTurn = channel.turns.last?.id
                    position.scrollTo(edge: .bottom)
                }
            }
            .modifier(
                FollowStream(
                    scrollToEnd: { position.scrollTo(edge: .bottom) }, assignment: latest?.id,
                    bytes: latest?.workers.reduce(0) { $0 + $1.answer.utf8.count } ?? 0,
                    running: running,
                    followOnArrival: followNewTurn,
                    paused: Binding(
                        get: { pausedFollowing.contains(channelID) },
                        set: { paused in
                            if paused {
                                pausedFollowing.insert(channelID)
                            } else {
                                pausedFollowing.remove(channelID)
                            }
                        })))
        }
    }

}
