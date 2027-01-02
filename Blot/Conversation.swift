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
    @State private var columnVisibility = NavigationSplitViewVisibility.detailOnly
    @State var compactColumn = NavigationSplitViewColumn.detail
    @State var sidebarPath: [Channels.Destination] = []
    @State private var attentionTarget: AttentionItem.Target?
    @State private var hasAlternateAccount = false
    @State var timing: CheckTiming?
    @State var checkRefusal: Store.TimingOffer?
    @State var questionReview: PublicQuestion?
    @State var separateQuestions = [QuestionAddition]()
    @State var skippedWeekly: WeeklyStart?
    @State var skippedHome: HomeRequest?
    @State var skippedRole: RoleChange?
    @State var skippedFormat: FormatRequest?
    @State private var freshRepo: String?
    @State private var welcomingPlan = false
    @State var resume = false
    @State var importing = false
    @State var selectionID: UUID?
    @State var searchConsent: SearchConsent?
    @State var afterAdd: (() -> Void)?
    @State private var selectedBrowser: ReadStops?
    @State var browserControls: SnapshotJob?
    @State private var selectedDirection: (UUID, TaskChoice.Action)?
    @State var declined: [UUID: String] = [:]
    @State private var expanded = Set<UUID>()
    @State private var position = ScrollPosition(idType: UUID.self)
    @State private var windowChannel: UUID?
    @State private var transcriptWindow = TranscriptWindow([])
    @State private var pendingScroll: TranscriptScroll?
    @State private var pausedFollowing = Set<UUID>()
    @State private var followNewTurn: UUID?
    @State private var destination: UUID?
    @State private var visibleCards = Set<UUID>()
    @State private var visibleAnswers = Set<AttentionItem.Target>()
    @State private var endIsVisible = true
    @State private var scrolling = false
    @State private var dragStart: CGFloat?
    @State private var followingLatest = false
    @FocusState var focused: Bool
    @Environment(\.dynamicTypeSize) var typeSize: DynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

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

    private var signedOut: Bool {
        guard store.accountStatus == .signedOut else { return false }
        #if DEBUG
            if store.testingDrafts && ProcessInfo.processInfo.arguments.contains("--signed-out") {
                return true
            }
        #endif
        return !store.usesFictionalIntentWorkspace
    }

    private var needsYouRequested: Bool { intents.openNeedsYou && !signedOut }

    private var navigation: some View {
        Group {
            if signedOut {
                loginGate
            } else {
                AttentionClock { now in
                    let attention = store.attention(at: now)
                    let sidebar = NavigationStack(path: $sidebarPath) {
                        Channels(
                            path: $sidebarPath, attention: attention, now: now, openChannel: openChannel,
                            openAttention: openAttention)
                    }
                    Group {
                        if horizontalSizeClass == .regular {
                            NavigationSplitView(columnVisibility: $columnVisibility) {
                                sidebar
                            } detail: {
                                conversationNavigation(attention)
                            }
                        } else {
                            // A collapsed split can ignore a column change after a detail pop.
                            // Keep the transcript and its path observer mounted behind Channels.
                            let browsing = compactColumn == .sidebar
                            conversationNavigation(attention)
                                .allowsHitTesting(!browsing)
                                .accessibilityHidden(browsing)
                                .overlay { if browsing { sidebar } }
                        }
                    }
                    .environment(\.workStatusTick, now)
                    .environment(\.marketplaceStarter, insertConnectorStarter)
                    .onChange(of: horizontalSizeClass, initial: true) { _, size in
                        columnVisibility = size == .regular ? .all : .detailOnly
                    }
                }
            }
        }
    }

    private var conversationVisible: Bool {
        horizontalSizeClass == .regular || compactColumn == .detail
    }

    private func conversationNavigation(_ attention: Attention) -> some View {
        NavigationStack(path: $router.path) {
            timeline(attention.inChannel(channel.id))
                .modifier(DocumentRoutine(visible: conversationVisible))
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .docs(let id): DocsWatchDetails(id: id)
                    case .channelResults(let id):
                        if id == channel.id {
                            WorkHistory(reuse: reuseResult, open: openResult, close: closeChannelPage)
                        }
                    case .channelPage(let id, let item):
                        if id == channel.id {
                            ChannelPage(
                                reminderItem: item,
                                close: closeChannelPage, open: openResult, reuse: reuseResult,
                                editFollowUp: {
                                    router.present(
                                        .briefEntry(.init(channel: id, draft: nil, item: $0, editing: true)))
                                },
                                reviewSource: { router.present(.source()) }
                            ).id(id)
                        }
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
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showSidebar()
                        } label: {
                            InkCountDrop(count: attention.needsYou.count)
                        }
                        .accessibilityLabel("Channels")
                        .accessibilityValue("\(attention.needsYou.count) need you")
                        .accessibilityIdentifier("channels")
                    }
                    ToolbarItem(placement: .principal) {
                        Button {
                            showChannelPage()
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
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    composerBrowserControls
                    #if DEBUG
                        if store.testServerMode { TestServerBadge().padding(.vertical, 4) }
                    #endif
                    attentionPill(attention.inChannel(channel.id))
                }
                .safeAreaBar(edge: .bottom, spacing: 0) { composer }
        }
        .onChange(of: router.path) { _, routes in store.readThread(routes.last?.worker) }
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
        navigation
            .computerSetup(signedOut ? nil : store.computers, router: router)
            .sheet(
                item: Binding(get: { router.sheet }, set: { if $0 == nil { closeSheet() } }),
                onDismiss: finishSheet
            ) { sheet in
                content(of: sheet).onAppear { router.appeared(sheet.id) }
            }
            .onChange(of: store.draftReview?.id, initial: true) { _, _ in
                router.dismiss { if case .draftReview = $0 { true } else { false } }
                if !signedOut, let review = store.draftReview { router.present(.draftReview(review)) }
            }
            .onChange(of: store.pendingReview?.id, initial: true) { _, _ in
                router.dismiss { if case .replyReview = $0 { true } else { false } }
                if !signedOut, let review = store.pendingReview { router.present(.replyReview(review)) }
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
            .onChange(of: searchConsent?.id) { _, _ in
                if let searchConsent { router.present(.consent(searchConsent)) }
            }
    }

    private func closeSheet() {
        switch router.sheet {
        case .computer: store.computers?.setup = nil
        case .computerSchedule: store.computers?.scheduling = nil
        case .draftReview: store.dismissDraftReview()
        case .replyReview: store.dismissReview()
        default: break
        }
        router.dismiss()
    }

    private func showChannelPage(item: UUID? = nil) {
        focused = false
        router.path = [.channelPage(channel.id, item: item)]
    }

    private func closeChannelPage() { router.path.removeAll() }

    private func openResult(_ id: UUID) {
        closeChannelPage()
        destination = id
    }

    private func reuseResult(_ proposal: Revisit) {
        guard store.revisit(proposal.id, choice: proposal.choice) == proposal else {
            store.issue = "This request changed. Open the answer again."
            return
        }
        closeChannelPage()
        router.present(.revisit(proposal))
    }

    /// Act on what a sheet returned only after it has left the screen.
    private func finishSheet() {
        switch router.closed() {
        case .consent:
            searchConsent = nil
        case .home:
            if let target = attentionTarget {
                attentionTarget = nil
                openAttention(target)
            }
        case .picker: finishChoice()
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

    @ViewBuilder private func content(of sheet: Sheet) -> some View {
        switch sheet {
        case .accounts:
            if !store.testServerMode { AccountPicker() }
        case .answerCapture(let capture): AnswerCaptureSheet(capture: capture)
        case .attachment: attachmentPreview
        case .briefEntry(let entry):
            BriefEditor(
                channelID: entry.channel, item: entry.item, editing: entry.editing, draft: entry.draft)
        case .computer(let setup):
            if let computers = store.computers { ComputerSetupSheet(computers: computers, setup: setup) }
        case .computerSchedule(let draft): ScheduleSheetHost(draft: draft)
        case .channels, .returnReview: EmptyView()
        case .consent(let search):
            consentContent(search)
        case .docsWatch(let watch): docsWatch(watch)
        case .document(let choice): DocumentImport(choice: choice)
        case .documentation: DocumentationPicker(channel: channel.id, owner: store.state.owner)
        case .draftReview(let review): DraftReviewSheet(review: store.draftReview ?? review)
        case .followUpDraft(let review): FollowUpDraftSheet(review: review)
        case .format(let request): FormatReviewSheet(request: request) { skippedFormat = request }
        case .gmail(let channel): GmailConsent(channel: channel)
        case .google(let channel): GoogleConsent(channel: channel)
        case .home(let request):
            HomeReview(
                request: request, skip: { skippedHome = request }, open: { attentionTarget = $0 })
        case .microsoft(let channel): MicrosoftConsent(channel: channel)
        case .newChannel(let draft): ChannelFromDraft(draft: draft)
        case .page(let review): PageReviewSheet(review: review)
        case .photo(let choice): PhotoReview(choice: choice) { router.present(.attachment) }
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

    var body: some View {
        presentations
            .onChange(of: needsYouRequested, initial: true) { _, show in
                guard show else { return }
                intents.openNeedsYou = false
                showNeedsYou()
            }
            .onChange(of: intents.openedChannel, initial: true) { _, opened in
                guard opened else { return }
                intents.openedChannel = false
                guard !signedOut else {
                    intents.composing = false
                    return
                }
                dismissChannelPresentations()
                showConversation()
                router.path = []
                if intents.composing {
                    intents.composing = false
                    router.dismiss { if case .voice = $0 { true } else { false } }
                    focused = true
                }
            }
            .onChange(of: readyReminder, initial: true) { _, id in
                if let id { openReminder(id) }
            }
            .onChange(of: intents.proactiveRoute, initial: true) { _, route in
                guard let route else { return }
                intents.proactiveRoute = nil
                openProactive(route)
            }
            .onOpenURL { url in
                if let link = BlotLink(url: url) { openLink(link) }
            }
            .onChange(of: signedOut) { _, signedOut in
                if signedOut {
                    compactColumn = .detail
                    columnVisibility = .detailOnly
                    sidebarPath.removeAll()
                    router.path = []
                    focused = false
                    router.dismiss { _ in true }
                }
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
                    "Eligible requests in Blot use your ChatGPT plan. Choose Manage usage in Settings to review your limits in ChatGPT."
                )
            }
            .alert(
                "Blot",
                isPresented: Binding(get: { store.issue != nil }, set: { if !$0 { store.issue = nil } })
            ) {
                if store.accountNotice?.kind == .keychainLocked {
                    Button("Try again") {
                        Task { await store.retryKeychain() }
                    }
                } else {
                    Button("OK") { store.issue = nil }
                }
            } message: {
                Text(store.issue ?? "")
            }
    }

    private func showSidebar(toggling: Bool = true) {
        focused = false
        if horizontalSizeClass == .regular {
            columnVisibility = toggling && columnVisibility == .all ? .detailOnly : .all
        } else {
            compactColumn = .sidebar
        }
    }

    private func showConversation() {
        compactColumn = .detail
    }

    private func openChannel(_ id: UUID) {
        focused = false
        router.path = []
        if id != channel.id { store.open(id) }
        showConversation()
    }

    private func dismissChannelPresentations() {
        focused = false
        afterAdd = nil
        attentionTarget = nil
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
        store.cancelDirection()
        store.dismissReview()
        store.dismissDraftReview()
        router.clear(keepingChannels: false)
    }

    // A notification tap must not discard a half-written brief, interrupt
    // sign-in or dismiss an approval. Keep the ID until navigation is free.
    private var readyReminder: ReminderTap? {
        guard !signedOut, let id = reminders.navigation.ready, !store.tour, !store.sourceTour, !router.busy,
            !dictation.active, dictation.page == nil,
            timing == nil, checkRefusal == nil, questionReview == nil, searchConsent == nil, !importing,
            !store.readingFile,
            !login.busy, !welcomingPlan, !resume,
            store.direction == nil, store.pendingReview == nil, store.draftReview == nil, store.issue == nil
        else { return nil }
        return id
    }

    private func showNeedsYou() {
        dismissChannelPresentations()
        router.dismiss { if case .accounts = $0 { true } else { false } }
        router.path = []
        sidebarPath.removeAll()
        showSidebar(toggling: false)
    }

    private func openLink(_ link: BlotLink) {
        guard !signedOut, UIApplication.shared.isProtectedDataAvailable else { return }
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
        dismissChannelPresentations()
        router.dismiss { if case .accounts = $0 { true } else { false } }
        showConversation()
        router.path = route.map { [.worker($0)] } ?? []
        if let turnID {
            expanded.insert(turnID)
            store.channel.anchor = turnID
            destination = turnID
        }
        if let itemID { showChannelPage(item: itemID) }
        if case .repository = link {
            router.present(.source())
        }
    }

    private func openProactive(_ route: ProactiveRoute) {
        guard !signedOut else { return }
        if case .resolved = route { return }
        if case .unavailable = route { return }
        dismissChannelPresentations()
        showConversation()
        switch route {
        case .workerThread(let workerRoute):
            expanded.insert(workerRoute.turn)
            router.path = [.worker(workerRoute)]
        case .open(.assignment(_, let turnID)):
            router.path.removeAll()
            destination = turnID
        case .open(.followUp(_, let item)):
            showChannelPage(item: item)
        case .open(.routine), .open(.check):
            if store.channel.repositoryCheck != nil {
                router.path.removeAll()
                router.present(.source())
            } else {
                showChannelPage()
            }
        case .open(.channel), .resolved, .unavailable:
            break
        }
    }

    private func openReminder(_ tap: ReminderTap) {
        guard reminders.navigation.consume(tap) else { return }
        if tap.proactiveKind != nil {
            _ = intents.perform(.proactive(tap))
            return
        }
        showConversation()
        let id = tap.id
        if tap.publicCheck {
            guard !store.identityMismatch, let origin = store.state.publicDestination(for: tap) else {
                if case .resolved(_, let detail) = store.resolveDeepLink("check.\(id)") {
                    store.issue = detail
                } else {
                    store.issue = "That review changed or is no longer available in this workspace."
                }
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
            store.open(channelID)
            showChannelPage(item: item)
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
                scrollToTranscript(turn, animation: .snappy)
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

    private func openAttention(_ target: AttentionItem.Target) {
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
        showConversation()
        router.path = []
        focused = false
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
            destination = target.cardID
        case .browser, .reconnect:
            store.open(target.channelID)
            focused = false
            destination = target.cardID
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
            showChannelPage(item: id)
        case .write(_, let id, _):
            openChannel(target.channelID)
            destination = id
        }
    }

    private var loginGate: some View {
        VStack(spacing: 22) {
            InkCompanion(writing: false, upcoming: false)
                .allowsHitTesting(false)
                .accessibilityRepresentation {
                    Image(systemName: "drop")
                        .accessibilityLabel("Blot")
                        .accessibilityIdentifier("ink-companion")
                }
            Text("What’s on your *mind?*")
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Button("Continue with ChatGPT", action: connect)
                .buttonStyle(InkPrimaryButtonStyle())
                .disabled(login.busy || store.loading)
                .accessibilityIdentifier("signin")
            if hasAlternateAccount, store.canSwitch {
                Button("Switch account") { router.present(.accounts) }
                    .font(.inkMeta)
                    .disabled(login.busy)
                    .accessibilityIdentifier("switch-account")
            }
        }
        .task(id: store.canSwitch) {
            hasAlternateAccount = false
            guard store.canSwitch, let profiles = try? await store.account.profiles(),
                !Task.isCancelled
            else { return }
            hasAlternateAccount = profiles.contains { $0.id != store.account.slot }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isGeneral: Bool { channel.id == store.state.channels.first?.id }

    private var opening: some View {
        let role = channel.openingRole
        let next = channel.upcoming.first
        return VStack(alignment: .leading, spacing: 12) {
            if isGeneral {
                InkCompanion(writing: focused, upcoming: next != nil)
                Text("What’s on your *mind?*")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if store.accountStatus.identity != nil, channel.emptyComposer {
                    Button("Plan a trip") { start("Help me plan a trip to ") }
                    Button("Sort out this week") { start("Help me sort out this week. ") }
                    Button("Read a letter or bill for me") { start("Read this letter or bill for me. ") }
                }
            } else if let role {
                Text(role.text).font(.inkRole).accessibilityIdentifier("channel-role")
                if let next {
                    Text(openingFact(next)).foregroundStyle(.secondary)
                } else if !role.shared {
                    Text("This role stays on this iPhone.").foregroundStyle(.secondary)
                }
                channelStarters
            } else {
                Text(channel.name).font(.inkRole)
                if let next { Text(openingFact(next)).foregroundStyle(.secondary) }
                channelStarters
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 26).padding(.vertical, 32)
    }

    @ViewBuilder private var channelStarters: some View {
        if store.accountStatus.identity != nil, channel.emptyComposer, channel.archived != true {
            Button("What’s due this week?") { start("What’s due this week?") }
            Button("Remind me about…") { start("Remind me about ") }
            Button("Help me plan…") { start("Help me plan ") }
        }
    }

    private func openingFact(_ item: BriefItem) -> String {
        guard let due = item.due else { return item.text }
        return due.formatted(.relative(presentation: .named)) + " · " + item.text
    }

    private func start(_ draft: String) {
        guard channel.emptyComposer else { return }
        store.draft = draft
        focused = true
    }

    private func attentionPill(_ attention: Attention) -> some View {
        let needs = attention.needsYou.filter { !visibleCards.contains($0.id.cardID) }
        let updates = attention.sinceYouLeft.filter {
            !$0.id.isVisible(cards: visibleCards, answers: visibleAnswers)
        }
        let items = needs.isEmpty ? updates : needs
        return InkGlassContainer {
            if let first = items.first {
                Button {
                    focused = false
                    resolveScroll(to: first.id.cardID)
                } label: {
                    Text(
                        needs.isEmpty
                            ? "\(items.count) since you left"
                            : (needs.count == 1 ? "1 needs you" : "\(needs.count) need you")
                    )
                    .font(.inkStatus)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .inkGlass(in: Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("attention-pill")
                .padding(.vertical, 4)
            }
        }
    }

    private func resolveScroll(to id: UUID) {
        expanded.insert(id)
        followNewTurn = nil
        followingLatest = false
        if channel.turns.last?.workers.contains(where: { $0.phase == .running }) == true {
            pausedFollowing.insert(channel.id)
        }
        scrollToTranscript(id, animation: .snappy)
    }

    private struct TranscriptScroll: Equatable {
        var channel: UUID
        var id: UUID
        var anchor: UnitPoint
        var animation: Animation?
    }

    private func scrollToTranscript(_ id: UUID, anchor: UnitPoint = .top, animation: Animation? = nil) {
        followNewTurn = nil
        let turns = channel.turns
        let origin = channel.writes?.first { $0.id == id }?.origin ?? id
        var window = windowChannel == channel.id ? transcriptWindow : TranscriptWindow(turns)
        let previous = window
        window.include(turnID: origin, in: turns)
        if window != previous || windowChannel != channel.id {
            pendingScroll = TranscriptScroll(
                channel: channel.id, id: id, anchor: anchor, animation: animation)
            windowChannel = channel.id
            transcriptWindow = window
        } else {
            withAnimation(reduceMotion ? nil : animation) { position.scrollTo(id: id, anchor: anchor) }
        }
    }

    private struct TimelineCount: Equatable {
        let channel: UUID
        let count: Int
        let hasDraft: Bool
    }

    @ViewBuilder private func transcriptContent(
        _ attention: Attention, turns: [Turn], range: Range<Int>, writes: [WriteProposal]
    ) -> some View {
        let visibleTurns = turns[range]
        let hiddenAfter = turns.count - range.upperBound
        let sources = (attention.needsYou + attention.sinceYouLeft).filter { $0.id.needsInlineCard }
        let unreadTurns = Set(
            attention.sinceYouLeft.compactMap { item -> UUID? in
                if case .active(let route, _) = item.id { return route.turn }
                return nil
            })
        if turns.isEmpty, writes.isEmpty,
            channel.computerTasks?.isEmpty != false && channel.computerSchedules?.isEmpty != false
        {
            opening
        }
        if !turns.isEmpty || !writes.isEmpty || !sources.isEmpty {
            TranscriptTurns(
                channelID: channel.id,
                turns: visibleTurns,
                hiddenBefore: range.lowerBound,
                hiddenAfter: hiddenAfter,
                writes: writes,
                unplacedWrites: writes.filter { write in !turns.contains { $0.id == write.origin } },
                expanded: expanded,
                unreadStart: visibleTurns.first { unreadTurns.contains($0.id) }?.id,
                sourceItems: sources,
                openAttention: openAttention,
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
                    withAnimation(reduceMotion || store.personalTour ? nil : .snappy) {
                        if open { expanded.insert(id) } else { expanded.remove(id) }
                    }
                },
                showAnswer: { target, visible in
                    if visible, store.state.selected == target.channelID {
                        visibleAnswers.insert(target)
                    } else {
                        visibleAnswers.remove(target)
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
                },
                reviewLocal: reviewComposerProposal,
                expandEarlier: { transcriptWindow.expandEarlier() },
                expandLater: { transcriptWindow.expandLater(in: channel.turns) }
            ).equatable()
        }
        ComputerTasks(channel: channel).padding(.horizontal, 20).padding(.bottom, 16)
    }

    private func transcriptScrollView(
        _ attention: Attention, turns: [Turn], range: Range<Int>, writes: [WriteProposal]
    ) -> some View {
        ScrollView {
            transcriptContent(attention, turns: turns, range: range, writes: writes)
        }
        .accessibilityIdentifier("conversation-transcript")
        .scrollDismissesKeyboard(.interactively)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
    }

    private func timeline(_ attention: Attention) -> some View {
        let channelID = channel.id
        let turns = channel.turns
        let window = windowChannel == channelID ? transcriptWindow : TranscriptWindow(turns)
        let range = window.range(in: turns)
        let visibleTurns = turns[range]
        let hiddenAfter = turns.count - range.upperBound
        let writes = channel.writes ?? []
        let latest = turns.last
        let running = latest?.workers.contains { $0.phase == .running } == true
        let hasDecision =
            latest.map { turn in
                turn.needsDecision != nil || turn.canWeighAnswers
                    || turn.workers.contains { !$0.deviceGaps.isEmpty }
            } ?? false
        let transcript = transcriptScrollView(attention, turns: turns, range: range, writes: writes)
            .scrollPosition($position, anchor: .top)
            .onChange(of: position.viewID(type: UUID.self)) { _, id in
                if let id, store.state.selected == channelID,
                    channel.turns.contains(where: { $0.id == id })
                        || channel.writes?.contains(where: { $0.id == id }) == true
                {
                    store.setAnchor(id)
                }
            }
            .onChange(of: channel.id, initial: true) { _, _ in
                pendingScroll = nil
                windowChannel = channelID
                transcriptWindow = TranscriptWindow(turns)
                focused = false
                visibleCards = []
                visibleAnswers = visibleAnswers.filter { $0.channelID == channelID }
                endIsVisible = true
                scrolling = false
                dragStart = nil
                followingLatest = false
                followNewTurn = nil
                if let destination {
                    resolveScroll(to: destination)
                    self.destination = nil
                } else if let id = channel.anchor {
                    scrollToTranscript(id)
                } else if let target = channel.target,
                    let turn = turns.first(where: { $0.workers.contains { $0.id == target } })
                {
                    scrollToTranscript(turn.id, anchor: .bottom)
                } else {
                    position.scrollTo(edge: .bottom)
                }
            }
            .onChange(of: destination) { _, id in
                guard let id else { return }
                resolveScroll(to: id)
                destination = nil
            }
            .onChange(of: pendingScroll) { _, request in
                guard let request, request.channel == channelID else { return }
                withAnimation(reduceMotion ? nil : request.animation) {
                    position.scrollTo(id: request.id, anchor: request.anchor)
                }
                pendingScroll = nil
            }
            .onChange(of: channel.anchor) { _, id in
                guard let id else { return }
                let origin = writes.first { $0.id == id }?.origin ?? id
                guard !visibleTurns.contains(where: { $0.id == origin }),
                    turns.contains(where: { $0.id == origin })
                else { return }
                scrollToTranscript(id)
            }
            .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.01) { ids in
                guard store.state.selected == channelID else { return }
                visibleCards = Set(ids)
            }
            .onChange(of: visibleAnswers) { _, _ in
                acknowledgeVisibleUpdates(attention)
            }
            .onChange(of: router.path) { _, path in
                if path.isEmpty { acknowledgeVisibleUpdates(attention) }
            }
            .onChange(of: attention.sinceYouLeft.map(\.id)) { _, _ in
                acknowledgeVisibleUpdates(attention)
            }
            .onChange(of: compactColumn) { _, column in
                if column == .detail { acknowledgeVisibleUpdates(attention) }
            }
            .onChange(of: channel.target) { _, target in
                guard let target,
                    let turn = channel.turns.first(where: { $0.workers.contains { $0.id == target } })
                else { return }
                guard destination == nil else { return }
                scrollToTranscript(turn.id, anchor: .bottom, animation: .easeOut(duration: 0.25))
            }
            .onChange(
                of: TimelineCount(channel: channelID, count: turns.count, hasDraft: !channel.draft.isEmpty)
            ) { old, new in
                guard old.channel == new.channel, old.count != new.count else { return }
                let sentDraft = old.hasDraft && !new.hasDraft
                transcriptWindow.update(from: old.count, in: turns, sentDraft: sentDraft)
                if new.count > old.count && (endIsVisible || sentDraft) {
                    pausedFollowing.remove(new.channel)
                    followNewTurn = channel.turns.last?.id
                    position.scrollTo(edge: .bottom)
                }
            }
        return transcript.onScrollPhaseChange { _, phase, context in
            scrolling = phase != .idle
            let offset = context.geometry.contentOffset.y
            if phase == .tracking || (phase == .interacting && dragStart == nil) {
                dragStart = offset
            } else if phase == .idle {
                if dragStart != nil && endIsVisible {
                    pausedFollowing.remove(channelID)
                } else if let dragStart, offset < dragStart - 1 {
                    followNewTurn = nil
                    followingLatest = false
                    if running || hasDecision { pausedFollowing.insert(channelID) }
                }
                dragStart = nil
            }
        }
        .onScrollGeometryChange(for: TranscriptViewport.self) { geometry in
            let height = geometry.contentSize.height
            // containerSize already excludes the composer and keyboard. The
            // scroll offset starts at -top, not zero.
            let remaining =
                height - geometry.contentInsets.top - geometry.contentOffset.y
                - geometry.containerSize.height
            return TranscriptViewport(
                stream: StreamViewport(
                    assignment: latest?.id,
                    bytes: latest?.workers.reduce(0) { $0 + $1.answer.utf8.count } ?? 0,
                    running: running, height: height, remaining: remaining),
                hasDecision: hasDecision, expanded: latest.map { expanded.contains($0.id) } ?? false,
                endIsVisible: hiddenAfter == 0 && remaining <= 1)
        } action: { before, after in
            endIsVisible = after.endIsVisible
            if before.stream.assignment != after.stream.assignment { followingLatest = false }
            if hiddenAfter == 0, !pausedFollowing.contains(channelID),
                after.shouldFollow(
                    from: before, following: followingLatest || after.stream.assignment == followNewTurn,
                    scrolling: scrolling, voiceOver: voiceOver)
            {
                position.scrollTo(edge: .bottom)
            }
            if !running { followingLatest = false }
        }
        .overlay(alignment: .bottomTrailing) {
            if !endIsVisible || hiddenAfter > 0 {
                Button {
                    pausedFollowing.remove(channelID)
                    followingLatest = running && !voiceOver
                    if hiddenAfter > 0, let latest {
                        scrollToTranscript(latest.id, anchor: .bottom, animation: running ? nil : .snappy)
                    } else {
                        withAnimation(running || reduceMotion ? nil : .snappy) {
                            position.scrollTo(edge: .bottom)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.down").frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .accessibilityLabel("Jump to latest")
                .accessibilityIdentifier("jump-latest")
                .padding(.trailing).padding(.bottom, 8)
            }
        }
    }

    private func acknowledgeVisibleUpdates(_ attention: Attention) {
        guard router.path.isEmpty, conversationVisible else { return }
        let displayed = attention.visibleInlineAnswers(in: channel, visible: visibleAnswers)
        if !displayed.isEmpty { store.acknowledge(displayed) }
    }
}
