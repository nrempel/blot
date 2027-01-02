import SwiftUI
import UniformTypeIdentifiers

struct Conversation: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var github: GitHubConnections
    @EnvironmentObject private var reminders: ReminderDelegate
    @StateObject var login = Login()
    @ObservedObject private var intents = IntentCoordinator.shared
    @StateObject var router = Router()
    @StateObject var dictation = Dictation.app()
    @State private var channelsNeeds = false
    @State private var channelsPresentation = UUID()
    @State private var returnChoice: (ReturnReview, ReturnReview.Selection)?
    @State private var attentionTarget: AttentionItem.Target?
    @State var timing: CheckTiming?
    @State var checkRefusal: Store.TimingOffer?
    @State var questionReview: PublicQuestion?
    @State var separateQuestions = [QuestionAddition]()
    @State var skippedWeekly: WeeklyStart?
    @State var skippedHome: HomeRequest?
    @State var skippedRole: RoleChange?
    @State var skippedFormat: FormatRequest?
    @State private var historyRequest: Revisit?
    @State private var freshRepo: String?
    @State var consent = false
    @State private var welcomingPlan = false
    @State private var enableAfterDetails = false
    @State var resume = false
    @State var importing = false
    @State var selectionID: UUID?
    @State private var pageDestination: PageReview?
    @State var searchConsent: SearchConsent?
    @State var afterAdd: (() -> Void)?
    @State private var selectedBrowser: ReadStops?
    @State var browserControls: SnapshotJob?
    @State private var selectedDirection: (UUID, TaskChoice.Action)?
    @State var declined: [UUID: String] = [:]
    @State private var expanded = Set<UUID>()
    @State private var position = ScrollPosition(idType: UUID.self)
    @State private var pausedFollowing = Set<UUID>()
    @State private var followNewTurn: UUID?
    @State private var destination: UUID?
    @FocusState var focused: Bool
    @Environment(\.dynamicTypeSize) var typeSize: DynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var channel: Channel { store.channel }
    var ready: Bool { store.canRequest }
    private var planWelcome: PlanWelcome { PlanWelcome(slot: store.account.slot) }
    private var choosingAccount: Bool {
        if case .accounts = router.sheet { true } else { false }
    }
    private var canWelcome: Bool {
        store.planReady && !login.busy && !choosingAccount && store.issue == nil
    }
    var ineligible: Bool { store.state.requestPause == .ineligible }
    var checkingAccess: Bool { store.state.requestPause == .access || ineligible }

    private var conversationNavigation: some View {
        NavigationStack(path: $router.path) {
            timeline
                .modifier(DocumentRoutine())
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .docs(let id): DocsWatchDetails(id: id)
                    case .worker(let route):
                        WorkerThread(route: route) {
                            if store.identityMismatch {
                                router.present(.accounts)
                            } else if store.label == nil {
                                connect()
                            } else if store.suspended {
                                resume = true
                            } else {
                                store.discover()
                            }
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            focused = false
                            router.present(.channels)
                        } label: {
                            Label("Channels", systemImage: "sidebar.left")
                        }.accessibilityIdentifier("channels")
                    }
                    ToolbarItem(placement: .principal) {
                        Button {
                            router.present(.details)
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
                            Button("Channel brief", systemImage: "bookmark") { router.present(.brief()) }
                            Button("Channel details", systemImage: "slider.horizontal.3") {
                                router.present(.details)
                            }
                            if store.canSwitch {
                                Button("ChatGPT accounts", systemImage: "person.crop.circle") {
                                    router.present(.accounts)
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
                            }
                        } label: {
                            Label("Options", systemImage: "ellipsis")
                        }
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    composerBrowserControls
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
                                router.present(.returnReview(store.startReturnReview(now: timeline.date)))
                            } showBrief: { id in
                                router.present(.brief(item: id))
                            } dismiss: {
                                store.acknowledge(changes)
                            }.id(channel.id)
                        }
                    }
                }
                .safeAreaBar(edge: .bottom, spacing: 0) { composer }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 30).onEnded { drag in
                        if drag.startLocation.x < 28 && drag.translation.width > 65 {
                            router.present(.channels)
                        }
                    })
        }
        .onChange(of: router.path) { _, routes in store.readThread(routes.last?.worker) }
        .onChange(of: readyReminder, initial: true) { _, id in
            if let id { openReminder(id) }
        }
        .onChange(of: store.direction?.id) { _, id in
            if let id, let choice = store.direction {
                focused = false
                router.present(
                    .picker(
                        TaskChoice(
                            direction: id, options: choice.options, message: choice.draft.text,
                            questions: choice.questions)))
            } else {
                router.dismiss { if case .picker(let choice) = $0 { choice.direction != nil } else { false } }
            }
        }
    }

    /// Reviews the store raises by itself go through the router too, so they wait their turn.
    private var presentations: some View {
        conversationNavigation
            .computerSetup(store.computers, router: router)
            .sheet(
                item: Binding(get: { router.sheet }, set: { if $0 == nil { closeSheet() } }),
                onDismiss: finishSheet
            ) { sheet in
                content(of: sheet).onAppear { router.appeared(sheet.id) }
            }
            .onChange(of: store.draftReview?.id, initial: true) { _, _ in
                router.dismiss { if case .draftReview = $0 { true } else { false } }
                if let review = store.draftReview { router.present(.draftReview(review)) }
            }
            .onChange(of: store.pendingReview?.id, initial: true) { _, _ in
                router.dismiss { if case .replyReview = $0 { true } else { false } }
                if let review = store.pendingReview { router.present(.replyReview(review)) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .json, .pdf]) { result in
                guard let id = selectionID else { return }
                selectionID = nil
                if case .success(let url) = result, url.pathExtension.lowercased() == "pdf" {
                    router.present(
                        .document(
                            DocumentChoice(id: id, url: url, channel: channel.id, owner: store.state.owner)))
                    return
                }
                Task {
                    if await store.attachFile(id, read: { try await Passage.read(result.get()) }) {
                        if channel.passage != nil {
                            router.present(.attachment)
                        } else if let page = store.pageReview {
                            router.present(.page(page))
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $router.camera) {
                CameraCapture { bytes in
                    router.camera = false
                    guard let id = selectionID else { return }
                    selectionID = nil
                    guard let bytes else {
                        store.cancelFileSelection(id)
                        return
                    }
                    Task {
                        if await store.attachFile(id, read: { try await CameraImage.passage(from: bytes) }) {
                            if channel.passage != nil { router.present(.attachment) }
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
                        + consent.account + " · " + consent.model.label + "\n\n" + consent.draft.text)
            }
    }

    private func closeSheet() {
        switch router.sheet {
        case .computer: store.computers?.setup = nil
        case .draftReview: store.dismissDraftReview()
        case .replyReview: store.dismissReview()
        default: break
        }
        router.dismiss()
    }

    /// Act on what a sheet returned only after it has left the screen.
    private func finishSheet() {
        switch router.closed() {
        case .channels:
            channelsNeeds = false
            openAttention()
        case .details: finishDetails()
        case .home: openAttention()
        case .picker: finishChoice()
        case .returnReview: finishReturnReview()
        case .revisit:
            if let repo = freshRepo {
                freshRepo = nil
                router.present(.source(continuing: repo))
            }
        case .shared(nil): finishAdd()
        default: break
        }
        router.advance()
    }

    private func finishDetails() {
        if let proposal = historyRequest {
            historyRequest = nil
            if store.revisit(proposal.id, choice: proposal.choice) == proposal {
                router.present(.revisit(proposal))
            } else {
                store.issue = "This request changed. Open the answer again."
            }
        } else if enableAfterDetails {
            enableAfterDetails = false
            consent = true
        }
    }

    @ViewBuilder private func content(of sheet: Sheet) -> some View {
        switch sheet {
        case .accounts:
            if !store.testServerMode { AccountPicker() }
        case .answerCapture(let capture): AnswerCaptureSheet(capture: capture)
        case .attachment: attachmentPreview
        case .brief(let item): ChannelBrief(destination: $destination, reminderItem: item).id(channel.id)
        case .briefEntry(let entry):
            BriefEditor(channelID: entry.channel, item: entry.item, draft: entry.draft)
        case .computer(let setup):
            if let computers = store.computers { ComputerSetupSheet(computers: computers, setup: setup) }
        case .channels:
            Channels(needs: $channelsNeeds, selection: $attentionTarget, pageDestination: $pageDestination)
                .id(channelsPresentation)
        case .details:
            Details(
                destination: $destination, enablePlan: $enableAfterDetails, historyRequest: $historyRequest)
        case .docsWatch(let watch): docsWatch(watch)
        case .document(let choice): DocumentImport(choice: choice)
        case .documentation: DocumentationPicker(channel: channel.id, owner: store.state.owner)
        case .draftReview(let review): DraftReviewSheet(review: store.draftReview ?? review)
        case .drafts: savedDrafts
        case .followUpDraft(let review): FollowUpDraftSheet(review: review)
        case .format(let request): FormatReviewSheet(request: request) { skippedFormat = request }
        case .home(let request):
            HomeReview(
                request: request, skip: { skippedHome = request }, open: { attentionTarget = $0 })
        case .microsoft(let channel): MicrosoftConsent(channel: channel)
        case .newChannel(let draft): ChannelFromDraft(draft: draft)
        case .page(let review): PageReviewSheet(review: review)
        case .photo(let choice): PhotoReview(choice: choice)
        case .picker(let choice): taskPicker(choice)
        case .recurring(let proposal):
            ReminderSheet(
                id: proposal.id, prompt: proposal.sample.turn.prompt, channel: proposal.sample.name,
                previewOnly: store.tour, proposal: proposal)
        case .reminder(let request):
            ReminderSheet(
                id: request.id, prompt: request.prompt, channel: channel.name, previewOnly: store.tour)
        case .replyReview(let review): ReplyReviewSheet(review: store.pendingReview ?? review)
        case .results: resultPicker
        case .returnReview(let snapshot):
            ReturnReviewSheet(review: snapshot) { choice in
                returnChoice = (snapshot, choice)
                router.dismiss()
            }
        case .revisit(let proposal): RevisitSheet(review: proposal) { freshRepo = $0 }
        case .role(let change): RoleChangeSheet(change: change) { skippedRole = change }
        case .savedQuestion(let choice):
            SavedQuestionReview(choice: choice) { separateQuestions = choice.options }
        case .shared(let item): ShareReview(item: item) { addActions }
        case .source(let repo, let alert): sourceReview(continuing: repo, alert: alert)
        case .voice(let id): VoiceConversationSheet(channelID: id)
        case .weekly(let proposal): WeeklyStartReview(proposal: proposal) { skippedWeekly = proposal }
        }
    }

    private func taskPicker(_ choice: TaskChoice) -> some View {
        RunningTaskPicker(choice: choice) { action in
            if let id = choice.direction {
                selectedDirection = (id, action)
            } else if case .browserControls = action {
                selectedBrowser = choice.reads
            } else if case .task(let task) = action {
                store.confirmStop(task)
            }
            router.dismiss()
        }
    }

    @ViewBuilder private var attachmentPreview: some View {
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
                            if store.removeAttachment(passage, from: channel.id) { router.dismiss() }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { router.dismiss() } }
                }
            }
        }
    }

    @ViewBuilder private var resultPicker: some View {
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

    @ViewBuilder private func sourceReview(continuing repo: String?, alert: ReminderTap?) -> some View {
        if let alert,
            store.identityMismatch || store.channel.selection != nil
                || store.state.publicDestination(for: alert) != store.channel.id
        {
            ContentUnavailableView {
                Label("Review unavailable", systemImage: "bell.slash")
            } description: {
                Text("This check changed. Open the channel to review current changes.")
            } actions: {
                Button("Close") { router.dismiss() }
            }
        } else {
            SourceReview(
                channel: store.channel, owner: store.state.owner, continuing: repo, alert: alert)
        }
    }

    private func docsWatch(_ watch: DocsWatch) -> some View {
        NavigationStack {
            DocsWatchDetails(id: watch.id, close: { router.dismiss() })
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { router.dismiss() }
                    }
                }
        }
    }

    private var savedDrafts: some View {
        NavigationStack {
            SavedDraftList(channel: channel.id, owner: store.state.owner) { router.dismiss() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { router.dismiss() }
                    }
                }
        }
    }

    var body: some View {
        presentations
            .onChange(of: intents.openNeedsYou, initial: true) { _, show in
                guard show else { return }
                intents.openNeedsYou = false
                showNeedsYou()
            }
            .onChange(of: intents.openedChannel, initial: true) { _, opened in
                guard opened else { return }
                intents.openedChannel = false
                dismissChannelPresentations(keepingChannels: false)
                router.path = []
                if intents.composing {
                    intents.composing = false
                    router.dismiss { if case .voice = $0 { true } else { false } }
                    focused = true
                }
            }
            .onChange(of: intents.proactiveRoute, initial: true) { _, route in
                guard let route else { return }
                intents.proactiveRoute = nil
                openProactive(route)
            }
            .onOpenURL { url in
                if let link = BlotLink(url: url) { openLink(link) }
            }
            .onChange(of: store.state.planRetryAfter) { _, _ in
                if store.state.waitingToResume { resume = false }
            }
            .alert(checkingAccess ? "Check ChatGPT access?" : "Resume plan requests?", isPresented: $resume) {
                if ineligible && !store.testServerMode {
                    Button("Choose account") { router.present(.accounts) }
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

    private func dismissChannelPresentations(keepingChannels: Bool) {
        focused = false
        afterAdd = nil
        historyRequest = nil
        enableAfterDetails = false
        attentionTarget = nil
        pageDestination = nil
        returnChoice = nil
        freshRepo = nil
        selectionID = nil
        importing = false
        store.cancelFileSelection()
        searchConsent = nil
        timing = nil
        questionReview = nil
        selectedDirection = nil
        selectedBrowser = nil
        browserControls = nil
        store.endReturnReview()
        store.cancelDirection()
        store.dismissReview()
        store.dismissDraftReview()
        consent = false
        router.clear(keepingChannels: keepingChannels)
    }

    // A notification tap must not discard a half-written brief, interrupt
    // sign-in or dismiss an approval. Keep the ID until navigation is free.
    private var readyReminder: ReminderTap? {
        guard let id = reminders.navigation.ready, !store.tour, !store.sourceTour, !router.busy,
            !dictation.active, dictation.page == nil,
            timing == nil, checkRefusal == nil, questionReview == nil, searchConsent == nil, !importing,
            !store.readingFile,
            !login.busy, !consent, !welcomingPlan, !resume,
            store.direction == nil, store.pendingReview == nil, store.draftReview == nil, store.issue == nil
        else { return nil }
        return id
    }

    private func showNeedsYou() {
        dismissChannelPresentations(keepingChannels: true)
        router.dismiss { if case .accounts = $0 { true } else { false } }
        channelsPresentation = UUID()
        channelsNeeds = true
        router.present(.channels)
    }

    private func openLink(_ link: BlotLink) {
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        let channelID: UUID
        var turnID: UUID?
        var route: WorkerRoute?
        var itemID: UUID?
        switch link {
        case .needsYou:
            if IntentRouting.apply(.whatNeedsMe, to: store) { showNeedsYou() }
            return
        case .channel(let id), .repository(let id):
            channelID = id
        case .turn(let channel, let turn):
            channelID = channel
            turnID = turn
        case .worker(let channel, let turn, let worker):
            channelID = channel
            turnID = turn
            route = WorkerRoute(channel: channel, turn: turn, worker: worker)
        case .followUp(let channel, let item):
            channelID = channel
            itemID = item
        }
        guard let origin = store.state.channels.first(where: { $0.id == channelID }),
            turnID.map({ id in origin.turns.contains { $0.id == id } }) ?? true,
            route.map({ $0.resolve(in: origin) != nil }) ?? true,
            itemID.map({ id in origin.brief.contains { $0.id == id } }) ?? true
        else { return }
        if case .repository = link {
            guard origin.repositoryAttention(owner: store.state.owner) != nil else { return }
            guard !store.identityMismatch else {
                store.issue = "Check the account for this channel before reviewing its source."
                return
            }
        }

        guard IntentRouting.apply(.openChannel(channelID), to: store, includingArchived: true) else { return }
        dismissChannelPresentations(keepingChannels: false)
        router.dismiss { if case .accounts = $0 { true } else { false } }
        router.path = route.map { [.worker($0)] } ?? []
        if let turnID {
            expanded.insert(turnID)
            store.channel.anchor = turnID
            destination = turnID
        }
        if let itemID {
            router.present(.brief(item: itemID))
        }
        if case .repository = link {
            router.present(.source())
        }
    }

    private func openProactive(_ route: ProactiveRoute) {
        switch route {
        case .workerThread(let workerRoute):
            dismissChannelPresentations(keepingChannels: false)
            expanded.insert(workerRoute.turn)
            router.path = [.worker(workerRoute)]
        case .turn(_, let turnID):
            dismissChannelPresentations(keepingChannels: false)
            router.path.removeAll()
            destination = turnID
        case .followUp(_, let item):
            dismissChannelPresentations(keepingChannels: false)
            router.path.removeAll()
            router.present(.brief(item: item))
        case .routine:
            dismissChannelPresentations(keepingChannels: false)
            router.path.removeAll()
            router.present(store.channel.repositoryCheck != nil ? .source() : .details)
        case .resolved, .unavailable:
            break
        }
    }

    private func openReminder(_ tap: ReminderTap) {
        guard reminders.navigation.consume(tap) else { return }
        if tap.proactiveKind != nil {
            _ = intents.perform(.proactive(tap))
            return
        }
        let id = tap.id
        if tap.computer {
            guard !store.identityMismatch,
                let origin = store.state.channels.first(where: { $0.holds(computerTask: tap) })?.id
            else {
                store.issue = "That computer task isn’t available in this workspace."
                return
            }
            focused = false
            router.path.removeAll()
            store.open(origin)
            return
        }
        if tap.publicCheck {
            guard !store.identityMismatch, let origin = store.state.publicDestination(for: tap) else {
                store.issue = "That review changed or is no longer available in this workspace."
                return
            }
            focused = false
            router.path.removeAll()
            store.open(origin)
            router.present(.source(alert: tap))
            return
        }
        switch store.state.reminderDestination(id) {
        case .completed:
            store.issue = "That follow-up is already complete."
        case .unavailable:
            store.issue = "That item isn’t available in this workspace. Check the selected ChatGPT account."
        case .followUp(let channelID, let item):
            focused = false
            router.path.removeAll()
            store.open(channelID)
            router.present(.brief(item: item))
        case .request(let channelID):
            focused = false
            store.open(channelID)
            store.channel.anchor = id
            if let route = store.channel.resultThread(for: tap) {
                expanded.insert(id)
                router.path = [.worker(route)]
            } else {
                router.path.removeAll()
                destination = id
                if tap.scheduled {
                    if let revisit = store.reminderReview(id, version: tap.version) {
                        router.present(.revisit(revisit))
                    } else if tap.version != nil {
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
                router.path = [.worker(route)]
            }
        case .moveDraft(let task):
            if let route = store.moveDraftToFinishedThread(id, task: task) {
                expanded.insert(route.turn)
                router.path = [.worker(route)]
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
        router.path = [.worker(change.route)]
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
            router.present(.brief(item: item.id))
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
            router.present(.page(page))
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
            if let watch = store.channel.docsWatch { router.present(.docsWatch(watch)) }
        case .page:
            guard let origin = store.state.channels.first(where: { $0.id == target.channelID }),
                let review = store.pageReview(in: origin)
            else {
                store.issue = "Check the account before opening this page."
                return
            }
            store.open(origin.id)
            focused = false
            router.present(.page(review))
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
            router.present(.source())
        case .catchUp(let link), .found(let link, _):
            store.open(target.channelID)
            expanded.insert(link.turn)
            store.channel.anchor = link.turn
            router.path = [
                .worker(WorkerRoute(channel: link.channel, turn: link.turn, worker: link.worker))
            ]
        case .task(let route, _), .active(let route, _):
            store.open(target.channelID)
            expanded.insert(route.turn)
            store.channel.anchor = route.turn
            router.path = [.worker(route)]
        case .followUp(_, let id, _):
            store.open(target.channelID)
            router.present(.brief(item: id))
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
                            router.present(
                                .briefEntry(
                                    .init(
                                        channel: channel.id, draft: nil,
                                        item: BriefItem(kind: .remit, text: ""))))
                        } else {
                            router.present(.brief())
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
                router.present(.returnReview(store.startReturnReview(now: now)))
            }
            .buttonStyle(.borderedProminent).controlSize(.large).tint(.primary)
            .accessibilityLabel("Review all due follow-ups")
        } else if channel.emptyComposer && !store.readingFile {
            Button("Prepare", systemImage: "text.badge.plus") {
                if store.prepare(item) { focused = true }
            }.buttonStyle(.borderedProminent).controlSize(.large).tint(.primary).accessibilityHint(
                "Draft a question for review")
        }
        Button("Open brief", systemImage: "bookmark") { router.present(.brief()) }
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
        let reviewLocal: (Turn) -> Void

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
                    .showingComposerProposal(turn) { reviewLocal(turn) }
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
                if channel.turns.isEmpty && (channel.writes ?? []).isEmpty
                    && channel.computerTasks?.isEmpty != false
                {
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
                            router.present(.briefEntry(.init(channel: channel.id, draft: nil, item: item)))
                        },
                        followUp: { selection in
                            focused = false
                            router.present(.answerCapture(selection))
                        },
                        remind: { turn in
                            focused = false
                            router.present(.reminder(turn))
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
                        }, reviewLocal: reviewComposerProposal
                    ).equatable()
                    ComputerTasks(channel: channel).padding(.horizontal, 20).padding(.bottom, 16)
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
