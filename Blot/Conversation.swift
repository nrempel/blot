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
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var sidebarPath: [Channels.Destination] = []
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
    @State private var historyRequest: Revisit?
    @State private var freshRepo: String?
    @State var consent = false
    @State private var welcomingPlan = false
    @State private var enableAfterDetails = false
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
                TimelineView(.everyMinute) { tick in
                    let now = max(tick.date, .now)
                    let attention = Attention(store.state, at: now)
                    NavigationSplitView(
                        columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn
                    ) {
                        NavigationStack(path: $sidebarPath) {
                            Channels(
                                path: $sidebarPath, attention: attention, now: now, openChannel: openChannel,
                                openAttention: openAttention, showAccounts: { router.present(.accounts) })
                        }
                    } detail: {
                        conversationNavigation(attention)
                    }
                    .onChange(of: horizontalSizeClass, initial: true) { _, size in
                        columnVisibility = size == .regular ? .all : .detailOnly
                    }
                }
            }
        }
    }

    private func conversationNavigation(_ attention: Attention) -> some View {
        NavigationStack(path: $router.path) {
            timeline(attention.inChannel(channel.id))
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
        case .details: finishDetails()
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
        case .channels, .returnReview: EmptyView()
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
                    "Eligible requests in Blot use your ChatGPT plan. Open Settings from Channels to review your limits."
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
        historyRequest = nil
        enableAfterDetails = false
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
        consent = false
        router.clear(keepingChannels: false)
    }

    // A notification tap must not discard a half-written brief, interrupt
    // sign-in or dismiss an approval. Keep the ID until navigation is free.
    private var readyReminder: ReminderTap? {
        guard !signedOut, let id = reminders.navigation.ready, !store.tour, !store.sourceTour, !router.busy,
            !dictation.active, dictation.page == nil,
            timing == nil, checkRefusal == nil, questionReview == nil, searchConsent == nil, !importing,
            !store.readingFile,
            !login.busy, !consent, !welcomingPlan, !resume,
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
        if let itemID {
            router.present(.brief(item: itemID))
        }
        if case .repository = link {
            router.present(.source())
        }
    }

    private func openProactive(_ route: ProactiveRoute) {
        guard !signedOut else { return }
        switch route {
        case .resolved, .unavailable: return
        default: break
        }
        dismissChannelPresentations()
        showConversation()
        switch route {
        case .workerThread(let workerRoute):
            expanded.insert(workerRoute.turn)
            router.path = [.worker(workerRoute)]
        case .turn(_, let turnID):
            router.path.removeAll()
            destination = turnID
        case .followUp(_, let item):
            router.path.removeAll()
            router.present(.brief(item: item))
        case .routine:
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
        showConversation()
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
            router.present(.brief(item: id))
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
        .accessibilityIdentifier("sign-in-gate")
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
                    Button("Read a document") { start("Help me read a document. ") }
                    Button("Think something through") { start("Help me think through ") }
                    Button("Make a plan") { start("Help me make a plan for ") }
                }
            } else if let role {
                Text(role.text).font(.inkRole).accessibilityIdentifier("channel-role")
                Text(
                    openingFact(
                        next,
                        fallback: role.shared
                            ? "Nothing scheduled. I’ll use this role when you write here."
                            : "Nothing scheduled. This role stays on this iPhone.")
                )
                .foregroundStyle(.secondary)
            } else {
                Text(channel.name).font(.inkRole)
                Text(openingFact(next, fallback: "Nothing scheduled. Write a message to get started."))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 26).padding(.vertical, 32)
    }

    private func openingFact(_ item: BriefItem?, fallback: String) -> String {
        guard let item, let due = item.due else { return fallback }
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
        withAnimation(reduceMotion ? nil : .snappy) {
            position.scrollTo(id: id, anchor: .top)
        }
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
        let unreadStart: UUID?
        let sourceItems: [AttentionItem]
        let openAttention: (AttentionItem.Target) -> Void
        let keep: (BriefItem) -> Void
        let followUp: (AnswerCapture) -> Void
        let remind: (Turn) -> Void
        let showSource: (ResultLink) -> Void
        let edit: (Worker) -> Void
        let toggleExpanded: (UUID, Bool) -> Void
        let showAnswer: (AttentionItem.Target, Bool) -> Void
        let reply: (Worker) -> Void
        let reviewLocal: (Turn) -> Void

        static func == (lhs: Self, rhs: Self) -> Bool {
            guard lhs.channelID == rhs.channelID, lhs.expanded == rhs.expanded,
                lhs.writes == rhs.writes, lhs.turns.count == rhs.turns.count,
                lhs.unreadStart == rhs.unreadStart,
                lhs.sourceItems.elementsEqual(
                    rhs.sourceItems,
                    by: {
                        $0.id == $1.id && $0.title == $1.title && $0.detail == $1.detail && $0.kind == $1.kind
                    })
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
                    if unreadStart == turn.id {
                        BrushLine(label: "Since you left").padding(.horizontal, 20)
                    }
                    Assignment(
                        turn: turn,
                        keep: keep,
                        followUp: followUp,
                        remind: { remind(turn) },
                        showSource: showSource,
                        edit: edit,
                        expanded: Binding(
                            get: { expanded.contains(turn.id) },
                            set: { toggleExpanded(turn.id, $0) }),
                        showAnswer: showAnswer,
                        reply: reply
                    )
                    .showingComposerProposal(turn) { reviewLocal(turn) }
                    .padding(.horizontal, 20)
                    .id(turn.id)
                    if !writes.isEmpty { reviews(writes.filter { $0.origin == turn.id }) }
                }
                if !writes.isEmpty {
                    let known = Set(turns.map(\.id))
                    reviews(writes.filter { $0.origin.map(known.contains) != true })
                }
                ForEach(sourceItems) { item in
                    Button {
                        openAttention(item.id)
                    } label: {
                        InkStatusRow(
                            status: item.kind == .ready ? .ready : .needsYou,
                            fact: item.displayText.primary
                        )
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                    .id(item.id.cardID)
                }
                Color.clear.frame(height: 16)
            }.scrollTargetLayout().padding(.top, 16)
        }
    }

    private struct TranscriptViewport: Equatable {
        let stream: StreamViewport
        let endIsVisible: Bool
    }

    private func timeline(_ attention: Attention) -> some View {
        let channelID = channel.id
        let latest = channel.turns.last
        let running = latest?.workers.contains { $0.phase == .running } == true
        let sources = (attention.needsYou + attention.sinceYouLeft).filter { $0.id.needsInlineCard }
        let unreadTurns = Set(
            attention.sinceYouLeft.compactMap { item -> UUID? in
                if case .active(let route, _) = item.id { return route.turn }
                return nil
            })
        return ScrollView {
            if channel.turns.isEmpty, channel.writes?.isEmpty != false,
                channel.computerTasks?.isEmpty != false
            {
                opening
            }
            if !channel.turns.isEmpty || channel.writes?.isEmpty == false || !sources.isEmpty {
                TranscriptTurns(
                    channelID: channel.id,
                    turns: channel.turns,
                    writes: channel.writes ?? [],
                    expanded: expanded,
                    unreadStart: channel.turns.first { unreadTurns.contains($0.id) }?.id,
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
                        withAnimation(reduceMotion ? nil : .snappy) {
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
                    reviewLocal: reviewComposerProposal
                ).equatable()
            }
            ComputerTasks(channel: channel).padding(.horizontal, 20).padding(.bottom, 16)
        }
        .accessibilityIdentifier("conversation-transcript")
        .scrollDismissesKeyboard(.interactively)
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
            } else if let id = channel.anchor ?? channel.turns.last?.id {
                position.scrollTo(id: id, anchor: .top)
            } else {
                position.scrollTo(edge: .top)
            }
        }
        .onChange(of: destination) { _, id in
            guard let id else { return }
            resolveScroll(to: id)
            destination = nil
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
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                position.scrollTo(id: turn.id, anchor: .bottom)
            }
        }
        .onChange(of: TimelineCount(channel: channel.id, count: channel.turns.count)) { old, new in
            if old.channel == new.channel && new.count > old.count && endIsVisible {
                pausedFollowing.remove(new.channel)
                followNewTurn = channel.turns.last?.id
                position.scrollTo(edge: .bottom)
            }
        }
        .onScrollPhaseChange { _, phase, context in
            scrolling = phase != .idle
            let offset = context.geometry.contentOffset.y
            if phase == .tracking || (phase == .interacting && dragStart == nil) {
                dragStart = offset
            } else if phase == .idle {
                if running, let dragStart, offset < dragStart - 1 {
                    followingLatest = false
                    pausedFollowing.insert(channelID)
                }
                dragStart = nil
            }
        }
        .onScrollGeometryChange(for: TranscriptViewport.self) { geometry in
            let height = geometry.contentSize.height
            let remaining =
                height + geometry.contentInsets.bottom - geometry.contentOffset.y
                - geometry.containerSize.height
            return TranscriptViewport(
                stream: StreamViewport(
                    assignment: latest?.id,
                    bytes: latest?.workers.reduce(0) { $0 + $1.answer.utf8.count } ?? 0,
                    running: running, height: height, remaining: remaining),
                endIsVisible: remaining <= 1)
        } action: { before, after in
            endIsVisible = after.endIsVisible
            if before.stream.assignment != after.stream.assignment || !running { followingLatest = false }
            let following =
                running && !voiceOver
                && (followingLatest || (latest != nil && latest?.id == followNewTurn))
            let catchingUp =
                following && !scrolling && !after.stream.nearBottom
                && (after.stream.bytes > before.stream.bytes
                    || before.stream.assignment != after.stream.assignment)
            if !pausedFollowing.contains(channelID),
                catchingUp
                    || after.stream.shouldFollow(
                        from: before.stream, scrolling: scrolling, voiceOver: voiceOver)
            {
                position.scrollTo(edge: .bottom)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !endIsVisible {
                Button {
                    pausedFollowing.remove(channelID)
                    followingLatest = running && !voiceOver
                    withAnimation(running || reduceMotion ? nil : .snappy) {
                        position.scrollTo(edge: .bottom)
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
        guard router.path.isEmpty, horizontalSizeClass == .regular || compactColumn == .detail else { return }
        let displayed = attention.visibleInlineAnswers(in: channel, visible: visibleAnswers)
        if !displayed.isEmpty { store.acknowledge(displayed) }
    }
}
