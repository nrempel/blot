import BackgroundTasks
import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers

@main
struct BlotApp: App {
    @UIApplicationDelegateAdaptor(ReminderDelegate.self) private var reminders
    @StateObject private var hub = IntentCoordinator.shared.hub
    @StateObject private var github = GitHubConnections.app()
    @StateObject private var sync = SyncController()
    @Environment(\.scenePhase) private var phase
    @State private var presented = false
    @State private var surfaces = LiveSurfaceController()

    private var surfacePreview: Bool {
        #if DEBUG
            ProcessInfo.processInfo.arguments.contains("--widget-preview")
        #else
            false
        #endif
    }

    private func syncSurfaces(_ store: Store, state: Workspace) {
        guard UIApplication.shared.isProtectedDataAvailable else {
            surfaces.endLiveActivities()
            return
        }
        guard
            surfacePreview
                || (!store.tour && !store.sourceTour
                    && ProcessInfo.processInfo.environment["BLOT_UI_TEST"] == nil)
        else { return }
        surfaces.sync(workspace: state, preview: surfacePreview)
    }

    var body: some Scene {
        let workspace = hub
        let connections = github
        return WindowGroup {
            let store = hub.current
            Group {
                if store.historyAvailable {
                    Conversation().id(store.account.slot)
                        .environmentObject(hub).environmentObject(store).environmentObject(reminders)
                        .environmentObject(github).tint(.primary)
                        .preferredColorScheme(
                            store.tour && ProcessInfo.processInfo.arguments.contains("--dark-tour")
                                ? .dark : nil
                        )
                        .task(id: presented ? store.account.slot : nil) {
                            // A cold system wake must never start a ChatGPT catalog request.
                            guard presented else { return }
                            if phase == .active { store.refreshShare() }
                            await store.loadAccount()
                            #if DEBUG || targetEnvironment(simulator)
                                if !store.testServerMode,
                                    ProcessInfo.processInfo.arguments.contains("--verify-private-browser")
                                {
                                    await BrowserTickets.shared.removeExpired()
                                }
                            #endif
                            if !Task.isCancelled, phase == .active {
                                store.checkOnReturn(includingOtherChannels: true)
                            }
                        }
                        .onChange(of: store.state.selected) { _, _ in
                            if phase == .active { store.checkOnReturn() }
                        }
                        .onReceive(store.$state) { state in
                            if presented { syncSurfaces(store, state: state) }
                        }
                        .onChange(of: GitHubConnections.scope(store), initial: true) { _, _ in
                            github.follow(store)
                        }
                        .onReceive(
                            NotificationCenter.default.publisher(
                                for: UIApplication.protectedDataWillBecomeUnavailableNotification)
                        ) { _ in
                            store.cancelPublicRefresh()
                            if store.responseWindow != nil { store.interrupt() }
                            surfaces.endLiveActivities()
                        }
                        .onChange(of: phase, initial: true) { _, value in
                            if value == .active {
                                // Retry an unreadable list or an unfinished disconnect after unlock.
                                github.reload()
                                github.tidy()
                                github.follow(store)
                                let returning = store.wasInBackground
                                store.enterForeground()
                                if returning { store.checkOnReturn(includingOtherChannels: true) }
                                if returning { Task { await sync.sync() } }
                                if presented { store.refreshShare() }
                                presented = true
                                syncSurfaces(store, state: store.state)
                            }
                            if value == .background && presented {
                                store.enterBackground()
                                if !surfacePreview { syncSurfaces(store, state: store.state) }
                                PublicRefresh.schedule(store)
                            } else if value == .inactive && presented {
                                store.save()
                            }
                        }
                } else {
                    HistoryRecovery(hub: hub)
                        .onAppear { surfaces.endLiveActivities() }
                }
            }
            .modifier(IntentScene(store: store))
            .environmentObject(sync).task(id: store.account.slot) { sync.attach(store) }
        }
        .backgroundTask(.appRefresh(PublicRefresh.identifier)) {
            await PublicRefresh.run(workspace, github: connections)
        }
    }
}

private struct IntentScene: ViewModifier {
    @ObservedObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var protectedData = UIApplication.shared.isProtectedDataAvailable
    private let coordinator = IntentCoordinator.shared

    func body(content: Content) -> some View {
        let donations = IntentRouting.spotlightDonations(
            for: store.state,
            allowed: protectedData && store.historyAvailable && !store.identityMismatch
                && !store.usesFictionalIntentWorkspace)
        content
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                    let id = SpotlightChannelDonation.channelID(from: identifier)
                else { return }
                _ = coordinator.perform(.openChannel(id))
            }
            .onChange(of: ObjectIdentifier(store), initial: true) { _, _ in
                if phase == .active { coordinator.resumePendingRoute() }
            }
            .onChange(of: donations, initial: true) { _, items in
                if !store.usesFictionalIntentWorkspace { coordinator.donateChannels(items) }
            }
            .onChange(of: phase, initial: true) { _, scene in
                guard scene == .active else { return }
                protectedData = UIApplication.shared.isProtectedDataAvailable
                coordinator.resumePendingRoute()
                if !store.usesFictionalIntentWorkspace { coordinator.donateChannels(donations) }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            ) { _ in
                protectedData = false
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification)
            ) { _ in
                protectedData = true
                if phase == .active { coordinator.resumePendingRoute() }
            }
            #if DEBUG
                .onAppear { coordinator.showTourRoute() }
            #endif
    }
}

@MainActor enum PublicRefresh {
    static let identifier = (Bundle.main.bundleIdentifier ?? "com.nrempel.blot") + ".public-history"

    static func schedule(_ store: Store) {
        let scheduler = BGTaskScheduler.shared
        guard let date = store.nextPublicRefresh() else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = date
        do {
            try scheduler.submit(request)
        } catch {
            store.issue = "Couldn’t schedule Background App Refresh. Blot can still check when you return."
        }
    }

    static func apply(_ proposal: CheckTiming, to store: Store) {
        do {
            try store.applyTiming(proposal)
            if case .once = proposal.action { return }
            schedule(store)
        } catch { store.issue = error.localizedDescription }
    }

    static func run(_ workspace: WorkspaceHub, github: GitHubConnections) async {
        let store = workspace.current
        guard store.historyAvailable else { return }
        // A cold background wake has no view yet. Bound channels must still be skipped.
        github.follow(store)
        defer { if workspace.current === store { schedule(store) } }
        await store.refreshPublicHistory(available: {
            workspace.current === store && UIApplication.shared.isProtectedDataAvailable
                && UIApplication.shared.backgroundRefreshStatus == .available
                && UIApplication.shared.applicationState == .background
        })
    }
}

private struct HistoryRecovery: View {
    let hub: WorkspaceHub
    @State private var failed = false

    var body: some View {
        ContentUnavailableView {
            Label("History unavailable", systemImage: "lock.doc")
        } description: {
            Text(
                "Blot couldn’t read your conversations. Unlock this iPhone and try again. Your saved files won’t be replaced."
            )
        } actions: {
            Button("Try again") { failed = !hub.reopenHistory() }
                .buttonStyle(.bordered).tint(.primary)
        }
        .alert("Still unable to open history", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Keep Blot installed to preserve the files. Restart your iPhone and try again.")
        }
    }
}

struct Conversation: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @EnvironmentObject private var reminders: ReminderDelegate
    @StateObject private var login = Login()
    @ObservedObject private var intents = IntentCoordinator.shared
    @StateObject private var dictation = Dictation.app()
    @State private var channels = false
    @State private var channelsNeeds = false
    @State private var channelsPresentation = UUID()
    @State private var returnReview: ReturnReview?
    @State private var returnChoice: (ReturnReview, ReturnReview.Selection)?
    @State private var reviewingShare: SharedItem?
    @State private var movingDraft: ChannelDraft?
    @State private var showingDrafts = false
    @State private var attentionTarget: AttentionItem.Target?
    @State private var accounts = false
    @State private var details = false
    @State private var brief = false
    private struct Capture: Identifiable {
        let channel: UUID
        let draft: String?
        let item: BriefItem
        var id: UUID { item.id }
    }
    @State private var capture: Capture?
    @State private var answerCapture: AnswerCapture?
    @State private var planReview: FollowUpReview?
    @State private var timing: CheckTiming?
    @State private var checkRefusal: Store.TimingOffer?
    @State private var questionReview: PublicQuestion?
    @State private var addingToCheck: SavedQuestionChoice?
    @State private var separateQuestions = [QuestionAddition]()
    @State private var reminderItem: UUID?
    @State private var reminderRequest: Turn?
    @State private var weeklyReview: WeeklyStart?
    @State private var skippedWeekly: WeeklyStart?
    @State private var recurringReview: RecurringRevisit?
    @State private var formatReview: FormatRequest?
    @State private var homeReview: HomeRequest?
    @State private var skippedHome: HomeRequest?
    @State private var roleReview: RoleChange?
    @State private var skippedRole: RoleChange?
    @State private var skippedFormat: FormatRequest?
    @State private var revisit: Revisit?
    @State private var historyRequest: Revisit?
    @State private var freshRepo: String?
    @State private var consent = false
    @State private var welcomingPlan = false
    @State private var voiceChannel: UUID?
    @State private var enableAfterDetails = false
    @State private var resume = false
    @State private var importing = false
    @State private var selectionID: UUID?
    @State private var document: DocumentChoice?
    @State private var photo: PhotoChoice?
    @State private var capturingPhoto = false
    @State private var preview = false
    @State private var pageReview: PageReview?
    @State private var pageDestination: PageReview?
    @State private var docsDestination: DocsWatch?
    @State private var showDocumentation = false
    @State private var reviewSource = false
    @State private var sourceAlert: ReminderTap?
    @State private var searchConsent: SearchConsent?
    @State private var picker: TaskChoice?
    @State private var selectedBrowser: ReadStops?
    @State private var browserControls: SnapshotJob?
    @State private var selectedDirection: (UUID, TaskChoice.Action)?
    @State private var choosingResult = false
    @State private var declined: [UUID: String] = [:]
    @State private var expanded = Set<UUID>()
    @State private var position = ScrollPosition(idType: UUID.self)
    @State private var pausedFollowing = Set<UUID>()
    @State private var followNewTurn: UUID?
    @State private var path = [WorkerRoute]()
    @State private var destination: UUID?
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize: DynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var channel: Channel { store.channel }
    private var ready: Bool { store.canRequest }
    private var planWelcome: PlanWelcome { PlanWelcome(slot: store.account.slot) }
    private var canWelcome: Bool {
        store.planReady && !login.busy && !accounts && store.issue == nil
    }
    private var ineligible: Bool { store.state.requestPause == .ineligible }
    private var checkingAccess: Bool { store.state.requestPause == .access || ineligible }
    private var resumeMessage: String {
        #if DEBUG
            if store.testServerMode {
                return "The next request goes to the test server. Nothing will be sent now."
            }
        #endif
        if ineligible {
            return
                "Choose another account or workspace. If your eligibility changed, choose Check access to reload the model list. Your previous request won’t be repeated."
        }
        return checkingAccess
            ? "Check access reloads the model list. If that fails, sign in again with the same ChatGPT account to renew plan access and check its models. Neither action sends a message."
            : "No messages will be sent now. Your next request will use your ChatGPT plan and may still be limited."
    }

    private var conversationNavigation: some View {
        NavigationStack(path: $path) {
            timeline
                .modifier(DocumentRoutine())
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
                        + consent.account + " · " + consent.model.label + "\n\n" + consent.draft.text)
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
                    previewOnly: store.tour, proposal: proposal)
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
                showNeedsYou()
            }
            .onChange(of: intents.openedChannel, initial: true) { _, opened in
                guard opened else { return }
                intents.openedChannel = false
                dismissChannelPresentations()
                channels = false
                path = []
                if intents.composing {
                    intents.composing = false
                    voiceChannel = nil
                    focused = true
                }
            }
            .onChange(of: intents.proactiveRoute, initial: true) { _, route in
                guard let route else { return }
                intents.proactiveRoute = nil
                switch route {
                case .workerThread(let workerRoute):
                    dismissChannelPresentations()
                    channels = false
                    expanded.insert(workerRoute.turn)
                    path = [workerRoute]
                case .turn(_, let turnID):
                    dismissChannelPresentations()
                    channels = false
                    path.removeAll()
                    destination = turnID
                case .followUp(_, let item):
                    dismissChannelPresentations()
                    channels = false
                    path.removeAll()
                    reminderItem = item
                    brief = true
                case .routine:
                    dismissChannelPresentations()
                    channels = false
                    path.removeAll()
                    if store.channel.repositoryCheck != nil {
                        reviewSource = true
                    } else {
                        details = true
                    }
                case .resolved, .unavailable:
                    break
                }
            }
            .onOpenURL { url in
                if let link = BlotLink(url: url) { openLink(link) }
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

    private func connect() {
        focused = false
        #if DEBUG
            if store.testServerMode {
                Task { await store.loadAccount() }
                return
            }
        #endif
        consent = true
    }

    private func signIn() {
        guard !store.testServerMode else { return }
        focused = false
        guard store.save() else { return }
        #if targetEnvironment(simulator)
            let checkCancellation = store.cancellationCheck()
        #endif
        login.start(store.account) { result in
            switch result {
            case .success:
                Task { await store.loadAccount(afterSignIn: true) }
            case .failure(let error):
                if error is CancellationError {
                    #if targetEnvironment(simulator)
                        checkCancellation()
                    #endif
                } else {
                    let problem = error as? Problem
                    store.issue = problem?.message ?? "Sign-in failed. Try again."
                    if problem?.recovery == .consent {
                        Task { await store.loadAccount() }
                    }
                }
            }
        }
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

    private func showNeedsYou() {
        dismissChannelPresentations()
        accounts = false
        channelsPresentation = UUID()
        channelsNeeds = true
        channels = true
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
        dismissChannelPresentations()
        channels = false
        accounts = false
        path = route.map { [$0] } ?? []
        if let turnID {
            expanded.insert(turnID)
            store.channel.anchor = turnID
            destination = turnID
        }
        if let itemID {
            reminderItem = itemID
            brief = true
        }
        if case .repository = link {
            reviewSource = true
        }
    }

    private func openReminder(_ tap: ReminderTap) {
        guard reminders.navigation.consume(tap) else { return }
        if tap.proactiveKind != nil {
            _ = intents.perform(.proactive(tap))
            return
        }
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

    private var contextActions: some View {
        Menu {
            Section {
                if let count = channel.savedDrafts?.count, count > 0 {
                    Button("Saved drafts · " + String(count), systemImage: "doc.on.doc") {
                        focused = false
                        showingDrafts = true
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
                        pageReview = page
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
                                    capturingPhoto = true
                                }
                            }
                        }
                        Button("Text from photo", systemImage: "text.viewfinder") {
                            focused = false
                            photo = PhotoChoice(id: UUID(), channel: channel.id, owner: store.state.owner)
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
                    choosingResult = true
                }
                if !store.tour && !store.sourceTour && store.canAttachPage {
                    Button("OpenAI Docs", systemImage: "book") {
                        focused = false
                        showDocumentation = true
                    }
                }
                if channel.parallelReview != true && !channel.includeSource && channel.repositoryCheck == nil
                {
                    Button("Public GitHub", systemImage: "point.3.connected.trianglepath.dotted") {
                        focused = false
                        reviewSource = true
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
                            capture = Capture(channel: channel.id, draft: channel.draft, item: followUp)
                        }.accessibilityIdentifier("draft-follow-up")
                    }
                    if let role = channel.draftRole {
                        Button("Use draft as channel role", systemImage: "bookmark") {
                            focused = false
                            capture = Capture(channel: channel.id, draft: channel.draft, item: role)
                        }
                    }
                    Button("New channel from draft", systemImage: "square.and.pencil") {
                        focused = false
                        movingDraft = draft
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
            addingToCheck = SavedQuestionChoice(options: additions)
        }
    }

    private var composer: some View {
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
                    reviewingShare = item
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
                        accounts = true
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
            if let purpose = store.microsoftOffer { MicrosoftOfferBar(purpose: purpose) }
            if channel.needsFollowUpReview && !channel.requestsStop {
                Button("Follow-ups changed · Review draft", systemImage: "calendar.badge.exclamationmark") {
                    focused = false
                    planReview = channel.followUpReview
                }
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("review-follow-ups")
            } else if let role {
                Button("Review channel role", systemImage: "pencil") {
                    focused = false
                    roleReview = role
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            } else if let weekly {
                Button("Review weekly check", systemImage: "calendar.badge.clock") {
                    focused = false
                    weeklyReview = weekly
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            } else if reminder == nil, let item = channel.capture {
                Button(
                    item.kind == .commitment ? "Make follow-up" : "Keep in brief · " + item.kind.rawValue,
                    systemImage: item.kind == .commitment ? "calendar.badge.plus" : "bookmark"
                ) {
                    focused = false
                    capture = Capture(channel: channel.id, draft: channel.draft, item: item)
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44).accessibilityIdentifier(
                    "keep-draft")
            }
            if !focused, channel.target == nil, channel.muteResults != true,
                let watch = channel.docsWatch, watch.owner == store.state.owner,
                store.docsChecks[watch.id] == nil, let notice = watch.notice
            {
                NavigationLink {
                    DocsWatchDetails(id: watch.id)
                } label: {
                    Label(notice, systemImage: "doc.text.magnifyingglass")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
            }
            if !focused, channel.passage == nil, channel.target == nil, let page = store.pageReview,
                let host = page.file.source?.link?.host
            {
                Button {
                    focused = false
                    pageReview = page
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
                        preview = true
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
                    formatReview = format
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
                    choosingResult = true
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
                        reviewSource = true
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
                            reviewSource = true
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
                        reviewSource = true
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
                        reviewSource = true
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
                        voiceChannel = channel.id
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
                            picker = TaskChoice(
                                direction: nil, options: options, message: channel.draft, reads: reads)
                        } else {
                            store.submit()
                        }
                    } else if let role {
                        focused = false
                        roleReview = role
                    } else if let home {
                        focused = false
                        homeReview = home
                    } else if routeCorrection {
                        focused = false
                        reviewCorrection(additions)
                    } else if let format {
                        focused = false
                        formatReview = format
                    } else if let weekly {
                        focused = false
                        weeklyReview = weekly
                    } else if let proposal = reminder {
                        focused = false
                        recurringReview = proposal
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
                        planReview = review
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
                        freshRepo = review.prior == nil ? nil : review.source.repo
                        reviewSource = true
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
                        freshRepo = offer.continuing
                        reviewSource = true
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
            .sheet(item: $addingToCheck) { choice in
                SavedQuestionReview(choice: choice) { separateQuestions = choice.options }
            }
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

extension WeeklyCheck {
    var summary: String {
        let days = Calendar(identifier: .gregorian).weekdaySymbols
        guard (1...days.count).contains(weekday) else { return "Check schedule" }
        let time = Date(timeIntervalSinceReferenceDate: Double(hour * 3600 + minute * 60))
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = .gmt
        return days[weekday - 1] + " · " + time.formatted(style) + " · " + zone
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

struct ModelCheckProgress: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("Checking ChatGPT models…").fixedSize(horizontal: false, vertical: true)
            Button("Cancel") { store.stopCheckingModels() }
                .accessibilityLabel("Cancel model check")
                .frame(minHeight: 44)
        }
        .font(.subheadline)
    }
}

struct ModelRecoveryNotice: View {
    @EnvironmentObject private var store: Store
    @State private var showingDetails = false

    var body: some View {
        VStack(spacing: 2) {
            if let problem = store.modelCheckIssue {
                Text(problem.message)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button("Reload ChatGPT models", systemImage: "arrow.clockwise") { store.discover() }
                    .accessibilityIdentifier("reload-models")
                    .accessibilityHint("Checks available models without sending your message.")
                    .frame(minHeight: 44)
                if let diagnostic = store.modelCheckIssue?.diagnostic {
                    Button("Check details", systemImage: "info.circle") { showingDetails = true }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .alert("ChatGPT model check", isPresented: $showingDetails) {
                            Button("Done", role: .cancel) {}
                        } message: {
                            Text(verbatim: diagnostic.summary)
                        }
                }
            }.font(.subheadline.weight(.medium))
        }.frame(maxWidth: .infinity)
    }
}

struct PlanModelMenu: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Menu {
            if store.needsModelChoice {
                Text("Your saved model isn’t listed for this account.")
            }
            Button {
                store.chooseModel(nil)
            } label: {
                if store.channel.selectedModel == nil {
                    Label("Auto", systemImage: "checkmark")
                } else {
                    Text("Auto")
                }
            }
            ForEach(store.models) { choice in
                Button {
                    store.chooseModel(choice.slug)
                } label: {
                    if choice.slug == store.channel.selectedModel {
                        Label(choice.displayName, systemImage: "checkmark")
                    } else {
                        Text(choice.displayName)
                    }
                }
            }
        } label: {
            if store.needsModelChoice {
                Label("Choose another model", systemImage: "arrow.triangle.2.circlepath")
                    .frame(minHeight: 44)
            } else {
                let name =
                    store.models.first { $0.slug == store.channel.selectedModel }?.displayName ?? "Auto"
                Label("Model · " + name, systemImage: "cpu")
            }
        }
        .disabled(store.loading || store.suspended)
        .accessibilityIdentifier("plan-model")
    }
}

struct RenewalNotice: View {
    let deadline: Date

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Try ChatGPT again after " + deadline.formatted(date: .omitted, time: .standard))
                    .font(.subheadline.weight(.medium))
                Text("Session renewal is on hold. Nothing will send automatically.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "clock")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("session-wait")
    }
}

#if DEBUG
    struct TestServerBadge: View {
        var body: some View {
            Text("Test server").font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.primary.opacity(0.08), in: Capsule())
                .accessibilityIdentifier("test-server-badge")
        }
    }
#endif

struct PlanNotice: View {
    let reason: PlanPause
    let retryAfter: Date?
    var testServer = false
    let resume: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if reason == .limit {
                // The code alone says neither which limit applies nor when it resets.
                Text(
                    "This may be your ChatGPT plan’s limit or a limit set for Blot. On Plus, the five-hour limit is shared with every app using your plan. Your draft is saved."
                )
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // The banner sits above the composer. Keep it from covering the conversation.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityIdentifier("plan-limit-detail")
            }
            if let retryAfter, retryAfter > Date.now {
                TimelineView(.explicit([Date.now, retryAfter])) { context in
                    if context.date < retryAfter {
                        let time = retryAfter.formatted(
                            date: Calendar.current.isDateInToday(retryAfter) ? .omitted : .abbreviated,
                            time: .standard)
                        VStack(spacing: 4) {
                            Label("Try again after " + time, systemImage: "clock")
                                .font(.subheadline)
                            Text("Nothing will send automatically.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("plan-retry-wait")
                        if reason == .limit && !testServer {
                            Link("Manage usage", destination: PlanPause.usage)
                                .font(.subheadline).frame(minHeight: 44)
                        }
                    } else {
                        controls
                    }
                }
            } else {
                controls
            }
        }.frame(maxWidth: .infinity)
    }
    private var title: String {
        #if DEBUG
            if testServer {
                switch reason {
                case .access, .ineligible: return "Check test server access"
                case .limit: return "Test server usage limit reached"
                case .unavailable: return "Test server availability unknown"
                }
            }
        #endif
        return switch reason {
        case .access: "Check your ChatGPT account"
        case .ineligible: "This workspace isn’t eligible for ChatGPT plan use"
        case .limit: "Usage limit reached"
        case .unavailable: "ChatGPT plan availability unknown"
        }
    }
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { actions }
            VStack { actions }
        }.font(.subheadline)
    }
    @ViewBuilder private var actions: some View {
        if reason == .access || reason == .ineligible {
            Button(action: resume) {
                Text("Check access…").frame(minHeight: 44).contentShape(Rectangle())
            }
        } else {
            if !testServer {
                Link(destination: PlanPause.usage) {
                    Text("Manage usage").foregroundStyle(Color(uiColor: .systemBackground))
                }.buttonStyle(.borderedProminent)
            }
            Button(action: resume) {
                Text("Resume requests…").frame(minHeight: 44).contentShape(Rectangle())
            }
        }
    }
}

#if DEBUG || targetEnvironment(simulator)
    private struct ComputerPairing: View {
        @Environment(\.dismiss) private var dismiss
        let expected: SnapshotJob?
        let articles: [String]
        let accept: (LocalBrowserGrant) -> Bool
        @State private var host = ""
        @State private var code = ""
        @State private var scan: LocalBrowserGrant.Scan?
        @State private var scanning = false
        @State private var choice: LocalBrowserGrant?
        @State private var title = ""
        @State private var issue: String?
        @State private var contacting = false
        @State private var task: Task<Void, Never>?

        var body: some View {
            NavigationStack {
                Form {
                    if let choice {
                        if title.isEmpty && !articles.isEmpty {
                            Section("From this draft") {
                                ForEach(articles, id: \.self) { address in
                                    Button {
                                        title = address
                                    } label: {
                                        Text(verbatim: address).multilineTextAlignment(.leading)
                                            .privacySensitive()
                                    }.accessibilityHint("Fill in this address for review. Nothing is sent.")
                                }
                            }
                        }
                        Section {
                            TextField("Article title or link", text: $title, axis: .vertical)
                                .lineLimit(1...4).autocorrectionDisabled()
                                .textInputAutocapitalization(.sentences)
                            if let address = BrowserSource.article(title) {
                                Text(verbatim: address).font(.footnote).foregroundStyle(.secondary)
                                Button("Choose article") {
                                    do {
                                        let selected = try choice.selectingArticle(title)
                                        if accept(selected) {
                                            dismiss()
                                        } else {
                                            issue = "Reopen the original channel and pair again."
                                        }
                                    } catch {
                                        issue = "Check the title or request a fresh invitation."
                                    }
                                }
                            } else if !title.isEmpty {
                                Text(
                                    "Use a plain article title or a direct English Wikipedia link without a query or section."
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        } header: {
                            Label("English Wikipedia", systemImage: "book")
                        } footer: {
                            Text(
                                "Choose one article. Blot will ask before sending the address to your computer. Redirects can’t be followed."
                            )
                        }
                    } else {
                        Section {
                            if let scan {
                                Label(scan.host, systemImage: "desktopcomputer").font(.headline)
                                if expected == nil {
                                    Text(scan.id.uuidString.lowercased()).font(.footnote).foregroundStyle(
                                        .secondary)
                                }
                                LabeledContent("Code expires") {
                                    Text(Date(timeIntervalSince1970: Double(scan.expires)), style: .time)
                                }
                                Button("Enter manually") { self.scan = nil }
                            } else {
                                #if DEBUG
                                    if PairingCamera.supported {
                                        Button("Scan invitation", systemImage: "qrcode.viewfinder") {
                                            issue = nil
                                            task?.cancel()
                                            task = Task { @MainActor in
                                                let available = await PairingCamera.available()
                                                guard !Task.isCancelled, !contacting else { return }
                                                if available {
                                                    scanning = true
                                                } else {
                                                    issue =
                                                        "Camera unavailable. Enter the name and code manually."
                                                }
                                            }
                                        }
                                    }
                                #endif
                                if let computer = expected?.computer {
                                    Text(computer).textSelection(.enabled)
                                } else {
                                    TextField("Computer name ending in .ts.net", text: $host)
                                        .keyboardType(.URL).textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                }
                                SecureField("Eight-digit code", text: $code).keyboardType(.numberPad)
                            }
                        } footer: {
                            Text(
                                scan == nil
                                    ? "Use only the name and code shown on your own computer. The code goes to that address over HTTPS. Your conversation stays here."
                                    : "Check the computer name and job ID against your terminal. Connecting sends the one-time code to this computer."
                            )
                        }
                        .disabled(contacting)
                        if let expected {
                            Section("Resume this job on your computer") {
                                Text(expected.id.uuidString.lowercased()).textSelection(.enabled)
                                Text(expected.address)
                            }
                        }
                        Section {
                            if contacting {
                                ProgressView("Connecting…")
                            } else {
                                Button(
                                    expected == nil ? "Connect" : "Reconnect and check status",
                                    action: connect
                                )
                                .disabled(
                                    scan == nil && (code.count != 8 || (expected?.computer ?? host).isEmpty))
                            }

                        } footer: {
                            Text(
                                "Access lasts up to ten minutes or until you close Blot. You’ll review any new page before the computer reads it."
                            )
                        }
                    }
                    if let issue { Text(issue).foregroundStyle(.secondary) }
                }
                .navigationTitle("Private browser").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            task?.cancel()
                            dismiss()
                        }
                    }
                }
            }
            #if DEBUG
                .fullScreenCover(isPresented: $scanning) {
                    NavigationStack {
                        PairingCamera { payload in
                            guard scanning else { return }
                            scanning = false
                            guard let payload else {
                                issue = "Couldn’t scan the invitation. Enter the code manually."
                                return
                            }
                            do {
                                scan = try LocalBrowserGrant.Scan(payload, expected: expected)
                                code = ""
                                host = ""
                            } catch {
                                issue = "Check the computer and job, then scan a current Blot invitation."
                            }
                        }
                        .navigationTitle("Tap the job’s QR code")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { scanning = false }
                            }
                        }
                    }
                }
            #endif
            .onDisappear { task?.cancel() }
        }

        private func connect() {
            guard !contacting else { return }
            let computer =
                expected?.computer ?? host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let digits = code
            let invitation = scan
            task?.cancel()
            scan = nil
            code = ""
            issue = nil
            contacting = true
            task = Task { @MainActor in
                defer { contacting = false }
                do {
                    let grant = try await LocalBrowserGrant.pair(
                        host: computer, code: digits, scan: invitation, expected: expected)
                    try Task.checkCancellation()
                    if grant.needsArticle, expected == nil {
                        choice = grant
                        return
                    }
                    guard accept(grant) else {
                        issue =
                            "This invitation doesn’t match the channel or saved job. Make a new one on your computer."
                        return
                    }
                    dismiss()
                } catch {
                    if !Task.isCancelled {
                        issue =
                            (error as? Problem)?.message
                            ?? "Check the private network and computer name, then request a fresh code."
                    }
                }
            }
        }
    }

    /// The operator supplies exactly one capability to this app launch.
    /// Never attach a page or send a message on completion.
    private struct LocalBrowserControl: View {
        @EnvironmentObject private var store: Store
        @Environment(\.scenePhase) private var phase
        @Environment(\.dictating) private var dictating
        let privateConnection: Bool
        var destination: UUID? = nil
        @Binding var controls: SnapshotJob?
        private var visible: Bool { destination == nil || destination == store.channel.id }
        @State private var pairing = false
        @State private var pairedChannel: UUID?
        @State private var recoverAfterClose = false

        private var recoverable: SnapshotJob? {
            guard privateConnection, let destination, phase == .active, grant == nil, !pairing, !busy
            else { return nil }
            return store.recoverableBrowser(in: destination)
        }
        @State private var grant: LocalBrowserGrant?
        @State private var watching: UUID?
        @State private var reconnecting = false
        @State private var disconnected: UUID?
        @State private var retryDue: Date?

        private var pending: SnapshotJob? {
            guard phase == .active, !busy, let grant else { return nil }
            return store.pendingBrowser(grant)
        }

        @State private var checkedControls: UUID?
        @State private var reviewed: SnapshotJob?

        // Opening an independent job interrupts the long wait until its due
        // time so the sheet checks whether the computer still accepts Stop.
        private var watchID: String? {
            guard let grant, let job = pending else { return nil }
            let checking = job.independent == true && reviewed?.id == job.id
            return grant.connectionID.uuidString + (checking ? ".review" : ".watch")
        }

        @State private var inspecting = false
        @State private var later = false
        @State private var savedQuestion: DraftToSave?
        @State private var quietIfMatching = false
        @State private var readDate = Date()
        @State private var submitted = false
        @State private var busy = false
        @State private var failure: String?

        var body: some View {
            VStack(spacing: 0) {
                if !dictating, visible, privateConnection, !busy, !store.tour, !store.identityMismatch,
                    store.channel.importedPage == nil, store.channel.snapshotProgress?.preview == nil,
                    grant.flatMap(candidate) == nil || disconnected != nil
                        || (grant?.readOnly == true && store.channel.snapshotProgress?.step != .scheduled)
                        || (grant?.expires ?? 0) <= Date().timeIntervalSince1970
                {
                    if let recovery = store.channel.browserRecovery(owner: store.state.owner, now: .now) {
                        VStack(spacing: 3) {
                            Text(recovery.title).font(.subheadline.weight(.medium))
                            Text(recovery.detail).font(.footnote).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    } else if let job = store.channel.snapshotJob, let date = job.scheduledDate,
                        store.channel.snapshotProgress?.step == .scheduled
                    {
                        Label {
                            Text(
                                "Scheduled for "
                                    + date.formatted(.dateTime.month().day().hour().minute().timeZone()))
                        } icon: {
                            Image(systemName: "clock")
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button(
                        store.channel.snapshotJob == nil
                            ? "Connect private browser" : "Reconnect private browser",
                        systemImage: "desktopcomputer"
                    ) {
                        pairing = true
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                if !dictating, visible, let grant, let job = candidate(grant) {
                    Button {
                        failure = nil
                        inspecting = false
                        recoverAfterClose = false
                        later = false
                        quietIfMatching = false
                        savedQuestion = nil
                        readDate = Date(
                            timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 60) * 60 + 3600)
                        reviewed = job
                    } label: {
                        if let screen = store.channel.snapshotProgress?.screen {
                            let end = Date(timeIntervalSince1970: Double(screen.expires))
                            TimelineView(.explicit([Date.now, end].sorted())) { context in
                                Label(browserTitle(at: max(context.date, Date.now)), systemImage: "macbook")
                            }
                        } else {
                            TimelineView(.everyMinute) { time in
                                Label(browserTitle(at: max(time.date, Date.now)), systemImage: "macbook")
                            }
                        }
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                } else if !dictating, !privateConnection, let job = store.channel.snapshotJob,
                    store.channel.snapshotProgress?.preview == nil
                {
                    Text("Reconnect the browser on your computer · " + job.id.uuidString.lowercased())
                        .font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .onChange(of: controls) { _, job in
                guard let job, visible, job.channel == store.channel.id else { return }
                controls = nil
                guard store.channel.snapshotJob == job, job.owner == store.state.owner,
                    store.channel.snapshotProgress?.preview == nil, !busy, !store.identityMismatch
                else {
                    store.issue = "Check the latest browser status. Nothing was stopped."
                    return
                }
                if let grant, candidate(grant) == job {
                    reviewed = job
                } else if privateConnection {
                    pairing = true
                } else {
                    store.issue = "Use the job ID on your computer to stop this browser."
                }
            }
            .sheet(isPresented: $pairing) {
                ComputerPairing(expected: store.channel.snapshotJob, articles: store.channel.draftArticles) {
                    invitation in
                    guard visible, !store.tour, !store.identityMismatch else { return false }
                    if let current = store.channel.snapshotJob {
                        guard !invitation.canStart, store.pendingBrowser(invitation) == current else {
                            return false
                        }
                    } else {
                        guard invitation.canStart, store.channel.importedPage == nil,
                            !store.state.channels.contains(where: { $0.snapshotJob?.id == invitation.id })
                        else { return false }
                    }
                    pairedChannel = store.channel.id
                    recoverAfterClose = false
                    submitted = !invitation.canStart
                    disconnected = nil
                    grant = invitation
                    return true
                }
            }
            .onAppear {
                guard !privateConnection, grant == nil else { return }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("browser-grant.json")
                guard let data = try? Data(contentsOf: file) else { return }
                do {
                    try FileManager.default.removeItem(at: file)
                    grant = try JSONDecoder().decode(LocalBrowserGrant.self, from: data)
                } catch {
                    store.issue = "Reconnect the browser on your computer."
                }
            }
            .task(id: recoverable.map { $0.id.uuidString + (visible ? ".open" : ".away") }) {
                guard let job = recoverable, let ticket = await BrowserTickets.shared.savedTicket(job),
                    !Task.isCancelled, recoverable == job,
                    let saved = store.recoverBrowser(ticket, in: job.channel)
                else { return }
                pairedChannel = job.channel
                submitted = true
                grant = saved
            }
            .task(id: grant.map { $0.id.uuidString + String($0.expires) }) {
                guard privateConnection, let current = grant else { return }
                let remaining = current.expires - Date().timeIntervalSince1970
                if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
                guard !Task.isCancelled, grant?.id == current.id, grant?.expires == current.expires else {
                    return
                }
                reviewed = nil
                grant = nil
                pairedChannel = nil
            }
            .onChange(of: reviewed?.id) { _, id in
                if id == nil { checkedControls = nil }
            }
            .task(id: watchID) {
                checkedControls = nil
                retryDue = nil
                guard let job = pending, let grant else { return }
                submitted = true
                watching = job.id
                reconnecting = false
                disconnected = nil
                failure = nil
                defer { if !Task.isCancelled { watching = nil } }
                do {
                    let reviewing = reviewed?.id == job.id
                    _ = try await store.followBrowser(
                        grant, job: job,
                        checked: {
                            if reviewing && reviewed?.id == job.id { checkedControls = grant.connectionID }
                        },
                        reconnecting: { retrying in reconnecting = retrying },
                        waitingForDue: { due in
                            checkedControls = nil
                            retryDue = due
                        })
                } catch {
                    if !Task.isCancelled, store.pendingBrowser(grant) == job {
                        disconnected = job.id
                        failure = "Reconnect your computer and check this job again."
                    }
                }
            }
            .onChange(of: store.channel.snapshotProgress?.preview != nil) { _, ready in
                if ready { reviewed = nil }
            }
            .onChange(of: store.channel.id) { _, _ in
                reviewed = nil
                pairing = false
            }
            .sheet(item: $reviewed) { proposed in
                if let grant {
                    let job =
                        store.channel.snapshotJob.flatMap { $0.id == proposed.id ? $0 : nil } ?? proposed
                    browserDetails(grant, job: job)
                }
            }
        }

        @ViewBuilder private func startOptions(_ grant: LocalBrowserGrant, job: SnapshotJob) -> some View {
            let deadline = grant.returnDeadline(for: later ? Int(readDate.timeIntervalSince1970) : nil)
            if let draft = store.draftToSave(in: job.channel), store.channel.archived != true {
                Toggle(
                    "Save question with this read",
                    isOn: Binding(
                        get: { savedQuestion == draft },
                        set: { savedQuestion = $0 ? draft : nil }))
                if savedQuestion == draft {
                    Text(verbatim: draft.text)
                    Text(
                        "This frees the composer. Only the page address goes to your computer. The question stays in Saved Drafts until you open it."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if grant.allowInspection == true && !later {
                Toggle("Choose a screen", isOn: $inspecting)
                if inspecting {
                    Text(
                        "Scroll the saved page for up to four minutes. Hand it back to keep one image on this iPhone. Links and forms stay off."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if grant.allowLater == true && !inspecting {
                Toggle("Read later", isOn: $later)
                    .onChange(of: later) { _, _ in
                        recoverAfterClose = false
                        quietIfMatching = false
                    }
                if later {
                    DatePicker(
                        "Read once", selection: $readDate,
                        in: Date.now...Date.now.addingTimeInterval(86400),
                        displayedComponents: [.date, .hourAndMinute])
                    Text(
                        grant.independent == true
                            ? "Keep your computer awake. This one read continues after Blot and the pairing terminal close. Stop it with the job ID on your computer. Reads over a minute late are skipped."
                            : "Keep the computer awake and the host open. Blot can close. A read missed by more than a minute is skipped."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if let saved = store.channel.comparisonPage?.source, saved.address == job.address,
                        saved.canCompareQuietly, saved.fetched < readDate
                    {
                        Toggle("Keep matching reads quiet", isOn: $quietIfMatching)
                        if quietIfMatching {
                            Text(
                                "If the saved title and text match, keep the result here and skip “Needs you”. Images aren’t compared."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if readDate.timeIntervalSince1970 >= grant.expires
                        && !(recoverAfterClose && deadline != nil)
                    {
                        Text(
                            "Access expires before this read. Use the job ID on your computer or pair again after the host closes."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if grant.supportsRecovery
                && (!later || deadline != nil || readDate.timeIntervalSince1970 < grant.expires)
            {
                Toggle("Reconnect after closing", isOn: $recoverAfterClose)
                if recoverAfterClose {
                    let until = Date(timeIntervalSince1970: deadline ?? grant.expires).formatted(
                        .dateTime.month().day().hour().minute().timeZone())
                    Text(
                        "Reopening Blot in any channel checks this job. Read-only access stays in Keychain until \(until)."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if later && grant.independent == true {
                        Text(
                            "Leave the pairing terminal open or choose “keep” if offered there. With background access, use your computer to stop the read."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                    if deadline != nil {
                        let end = Date(timeIntervalSince1970: grant.expires).formatted(
                            date: .omitted, time: .shortened)
                        Text("After \(end), use the job ID on your computer to stop the read.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            let scheduleTitle = grant.independent == true ? "Schedule independent read" : "Schedule one read"
            Button(later ? scheduleTitle : "Read on my computer") {
                perform(.start, grant, job)
            }.disabled(later && readDate <= Date.now)
        }

        private func pausedBrowser(_ screen: BrowserScreen, _ grant: LocalBrowserGrant, _ job: SnapshotJob)
            -> some View
        {
            Section {
                BrowserImage(frame: screen.viewport)
                if !screen.excerpt.isEmpty {
                    DisclosureGroup("Nearby page text") {
                        Text(verbatim: screen.excerpt).font(.callout).textSelection(.enabled)
                    }
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if !screen.allows(.finish, now: context.date) {
                        Text("The pause ended. Check status before continuing.")
                    } else if grant.readOnly || grant.allowInspection != true {
                        Text(
                            "Reconnect with screen controls enabled on your computer to scroll or hand back.")
                    } else {
                        VStack(spacing: 12) {
                            HStack {
                                Button("Up", systemImage: "arrow.up") {
                                    perform(.check, grant, job, control: (.up, screen))
                                }.disabled(!screen.allows(.up, now: context.date))
                                Button("Down", systemImage: "arrow.down") {
                                    perform(.check, grant, job, control: (.down, screen))
                                }.disabled(!screen.allows(.down, now: context.date))
                            }.buttonStyle(.bordered)
                            Button("Hand back this screen") {
                                perform(.check, grant, job, control: (.finish, screen))
                            }.buttonStyle(.borderedProminent)
                            HStack {
                                Text("Time left")
                                Text(Date(timeIntervalSince1970: Double(screen.expires)), style: .timer)
                                    .monospacedDigit()
                            }.font(.caption).foregroundStyle(.secondary)
                        }.controlSize(.large).disabled(busy || store.channel.snapshotStopPending != nil)
                    }
                }
            } header: {
                Text("Browser paused")
            } footer: {
                Text(
                    "Hand back to review the page. If the saved screen matches, you can attach just the nearby text. Nothing is sent yet."
                )
            }
        }

        private func browserDetails(_ grant: LocalBrowserGrant, job: SnapshotJob) -> some View {
            NavigationStack {
                List {
                    if store.channel.snapshotJob == job, let screen = store.channel.snapshotProgress?.screen {
                        pausedBrowser(screen, grant, job)
                    }
                    Section {
                        if let computer = job.computer {
                            Text(computer).font(.headline)
                            Text("Uses that computer’s resources. No ChatGPT plan usage.")
                        }
                        Text(job.address).textSelection(.enabled)
                        Label(store.channel.name, systemImage: "number")
                    } header: {
                        Text("Public page")
                    } footer: {
                        Text(
                            "Your computer fetches this page once. An isolated browser reads the saved HTML without scripts or sign-in. Your draft stays here. Review the result before sharing it with ChatGPT."
                        )
                    }
                    Section {
                        if busy {
                            ProgressView("Contacting your computer…")
                        } else if store.channel.snapshotJob == job {
                            if let progress = store.channel.snapshotProgress {
                                if progress.step == .waiterStopped, let date = job.scheduledDate {
                                    Label("Scheduled read paused", systemImage: "pause.circle")
                                    Text(date, format: .dateTime.month().day().hour().minute().timeZone())
                                    Text(
                                        "The computer stopped waiting for this page. Before the scheduled time, restore the original job on your computer. Then check status here."
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                if progress.step == .scheduled, let date = job.scheduledDate {
                                    LabeledContent("Scheduled for") {
                                        Text(
                                            date,
                                            format: .dateTime.month().day().hour().minute().timeZone()
                                        )
                                    }
                                    if job.quietIfMatching == true, store.channel.comparisonPage != nil {
                                        Text("Matching title and text will stay out of Needs you.")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Text(
                                        job.independent == true
                                            ? "Keep your computer awake. The read continues after pairing closes. If you can’t reconnect, use this job ID on your computer."
                                            : "Keep the computer awake and the host open. Check back after the scheduled time."
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                LabeledContent(
                                    progress.step == .scheduled || progress.step == .waiterStopped
                                        || progress.screen != nil
                                        || progress.handback != nil
                                        ? "Last confirmed"
                                        : (progress.step == .running || progress.step == .handedBack
                                            ? "Last seen running" : "Accepted")
                                ) {
                                    Text(progress.confirmed, style: .relative)
                                }
                            } else {
                                Text("Start unconfirmed")
                            }
                            if store.channel.snapshotStopPending == job.id {
                                Text("Stop unconfirmed. The browser may still be running.")
                            } else if store.channel.snapshotProgress?.handback != nil {
                                Text(
                                    "Handback unconfirmed. Check status to see whether the browser is still paused."
                                )
                            }
                            if let retryDue, watching == job.id, pending == job {
                                Text(
                                    "While open, Blot will check again on \(retryDue.formatted(.dateTime.month().day().hour().minute()))."
                                )
                                .foregroundStyle(.secondary)
                                Button("Check now") { perform(.check, grant, job) }
                            } else if watching == job.id && pending == job
                                && (reconnecting
                                    || (store.channel.snapshotProgress?.step != .scheduled
                                        && store.channel.snapshotProgress?.screen == nil))
                            {
                                ProgressView(reconnecting ? "Reconnecting…" : "Checking for updates…")
                            } else {
                                Button("Check status") { perform(.check, grant, job) }
                            }
                            if grant.readOnly {
                                LabeledContent("Read-only until") {
                                    Text(
                                        Date(timeIntervalSince1970: grant.expires),
                                        format: .dateTime.month().day().hour().minute().timeZone())
                                }
                                Text("Use the job ID on your computer to stop this browser.")
                                    .foregroundStyle(.secondary)
                                Button("Forget saved access") {
                                    Task {
                                        let removed = await BrowserTickets.shared.forget(job)
                                        guard self.grant?.id == job.id, self.grant?.readOnly == true
                                        else { return }
                                        guard removed else {
                                            failure =
                                                "Couldn’t remove saved access. Unlock your iPhone and try again."
                                            return
                                        }
                                        reviewed = nil
                                        self.grant = nil
                                        pairedChannel = nil
                                    }
                                }
                            } else if store.browserIsReadOnly(grant) {
                                Label("Read-only access", systemImage: "lock")
                                Text("Pairing ended. Use the job ID on your computer to stop this read.")
                                    .foregroundStyle(.secondary)
                            } else if store.channel.snapshotStopPending == nil {
                                if job.independent != true
                                    || (checkedControls == grant.connectionID && disconnected != job.id)
                                {
                                    Button("Stop browser", role: .destructive) {
                                        perform(.stop, grant, job)
                                    }
                                } else if disconnected != job.id && retryDue == nil {
                                    ProgressView("Checking controls…")
                                }
                            }
                        } else if !submitted && grant.canStart {
                            startOptions(grant, job: job)
                        }
                        if let notice = store.channel.snapshotFailure, notice.job == job {
                            Text(notice.reason.message)
                        } else if let failure {
                            Text(failure).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text(job.id.uuidString.lowercased()).textSelection(.enabled)
                    }
                }
                .navigationTitle("Browser").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { reviewed = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }

        private func browserTitle(at now: Date) -> String {
            if busy { return "Contacting your computer…" }
            if store.channel.snapshotJob == nil { return "Read a page on your computer" }
            if let job = store.channel.snapshotJob {
                if store.channel.snapshotStopPending == job.id { return "Stop unconfirmed · Check browser" }
                if store.channel.snapshotProgress?.handback != nil {
                    return "Handback unconfirmed · Check browser"
                }
                if disconnected == job.id { return "Status unavailable · Check browser" }
                if let retryDue, watching == job.id, pending == job {
                    return "Status unavailable · Checking again "
                        + retryDue.formatted(.relative(presentation: .numeric))
                }
                if reconnecting && watching == job.id && pending == job {
                    return "Reconnecting to your computer…"
                }
                if store.channel.snapshotProgress?.step == .waiterStopped {
                    return "Scheduled read paused · Check computer"
                }
                if let recovery = store.channel.browserRecovery(owner: store.state.owner, now: now) {
                    return recovery.title
                }
                if store.channel.snapshotProgress?.step == .scheduled, let date = job.scheduledDate {
                    if date <= now { return "Read due · Awaiting confirmation" }
                    return "Scheduled · " + date.formatted(date: .abbreviated, time: .shortened)
                }
                if let screen = store.channel.snapshotProgress?.screen {
                    return screen.allows(.finish, now: now)
                        ? "Choose a browser screen" : "Screen expired · Check status"
                }
                if let handoff = store.channel.browserHandoff(owner: store.state.owner, now: now) {
                    return handoff
                }
                if watching == job.id && pending == job {
                    return "Reading on your computer…"
                }
            }
            return store.channel.snapshotProgress == nil
                ? "Check browser on computer" : "Browser on computer · Check status"
        }

        private func candidate(_ grant: LocalBrowserGrant) -> SnapshotJob? {
            guard visible, !privateConnection || pairedChannel == store.channel.id,
                !store.identityMismatch, !store.tour, store.channel.importedPage == nil,
                store.channel.snapshotProgress?.preview == nil,
                BrowserSource.supports(grant.url)
            else { return nil }
            let job = SnapshotJob(
                id: grant.id, address: grant.url, channel: store.channel.id, owner: store.state.owner,
                computer: grant.host)
            if let current = store.channel.snapshotJob {
                return store.pendingBrowser(grant) == current ? current : nil
            }
            guard grant.canStart, !submitted,
                !store.state.channels.contains(where: { $0.snapshotFailure?.job.id == job.id }),
                !store.state.channels.contains(where: { $0.snapshotJob?.id == job.id })
            else { return nil }
            return job
        }

        private func perform(
            _ action: LocalBrowserGrant.Action, _ grant: LocalBrowserGrant, _ job: SnapshotJob,
            control: (BrowserScreen.Command, BrowserScreen)? = nil
        ) {
            guard !busy, candidate(grant) == job else { return }
            var submission = job
            if action == .start && inspecting { submission.inspection = true }
            if action == .start && later {
                submission.scheduledFor = Int(readDate.timeIntervalSince1970)
                submission.independent = grant.independent == true ? true : nil
                if quietIfMatching, let saved = store.channel.comparisonPage?.source,
                    saved.address == job.address, saved.canCompareQuietly, saved.fetched < readDate
                {
                    submission.quietIfMatching = true
                }
            }
            let job = submission
            let question = action == .start ? savedQuestion : nil
            let recover =
                recoverAfterClose
                && (grant.returnDeadline(for: job.scheduledFor) != nil
                    || Double(job.scheduledFor ?? 0) < grant.expires)
            busy = true
            failure = nil
            Task {
                defer { busy = false }
                do {
                    let outcome = try await store.localBrowser(
                        grant, job: job, action: action, recoverAfterClose: recover, control: control,
                        question: question)
                    submitted = true
                    switch outcome {
                    case .ready: reviewed = nil
                    case .interrupted: failure = "The browser stopped. Your draft is saved."
                    case .unavailable: failure = "The computer couldn’t read this page."
                    case .missed: failure = "The computer missed this read."
                    case .accepted, .running, .scheduled, .waiterStopped, .inspecting: break
                    }
                } catch {
                    if store.state.channels.contains(where: { $0.snapshotJob == job }) {
                        submitted = true
                    }
                    failure =
                        (error as? Problem)?.message
                        ?? "Couldn’t reach your computer. Reconnect and check the same job."
                }
            }
        }
    }
#endif

private struct BrowserNotice: View {
    @EnvironmentObject private var store: Store
    let notice: SnapshotFailure

    @State private var recovery: Store.BrowserQuestionRecovery?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            message
            if let review = store.browserQuestionRecovery(notice) {
                Button("Reopen saved question…", systemImage: "text.bubble") {
                    recovery = review
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
        .alert(
            "Reopen saved question?",
            isPresented: Binding(
                get: { recovery != nil }, set: { if !$0 { recovery = nil } }
            ), presenting: recovery
        ) { review in
            Button(review.saving == nil ? "Open as draft" : "Save draft and open") {
                do { try store.restoreBrowserQuestion(review) } catch {
                    store.issue = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { review in
            Text(
                verbatim: review.question.text + "\n\n"
                    + (review.saving == nil ? "" : "Your current draft will move to Saved Drafts. ")
                    + "This clears the notice. Nothing will be sent or fetched.")
        }
    }

    private var message: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(notice.reason.message).font(.subheadline.weight(.medium))
                Text(verbatim: notice.job.address)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .accessibilityLabel(notice.job.address)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button {
                do { try store.dismissBrowserFailure(notice) } catch {
                    store.issue = error.localizedDescription
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Dismiss browser notice")
        }
    }
}
