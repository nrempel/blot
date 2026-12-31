import SwiftUI
import UniformTypeIdentifiers

@main
struct BlotApp: App {
    @UIApplicationDelegateAdaptor(ReminderDelegate.self) private var reminders
    @StateObject private var hub = WorkspaceHub()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            let store = hub.current
            Conversation().id(store.account.slot)
                .environmentObject(hub).environmentObject(store).environmentObject(reminders).tint(.primary)
                .preferredColorScheme(
                    store.tour && ProcessInfo.processInfo.arguments.contains("--dark-tour") ? .dark : nil
                )
                .task(id: store.account.slot) { await store.loadAccount() }
                .onChange(of: phase) { _, value in
                    if value == .background { store.interrupt() } else if value == .inactive { store.save() }
                }
        }
    }
}

struct Ink: View {
    @ScaledMetric private var height: CGFloat = 16
    let large: Bool
    init(large: Bool = false) { self.large = large }

    var body: some View {
        Image("Ink").resizable().scaledToFit().frame(height: large ? 3 * height : height)
            .accessibilityHidden(true)
    }
}

struct Conversation: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var reminders: ReminderDelegate
    @StateObject private var login = Login()
    @State private var channels = false
    @State private var accounts = false
    @State private var details = false
    @State private var consent = false
    @State private var resume = false
    @State private var importing = false
    @State private var selectionID: UUID?
    @State private var preview = false
    @State private var reviewSource = false
    @State private var stopOptions = [StopOption]()
    @State private var choosingResult = false
    @State private var declined: [UUID: String] = [:]
    @State private var expanded = Set<UUID>()
    @State private var position: UUID?
    @State private var atEnd = true
    @State private var path = [WorkerRoute]()
    @State private var destination: UUID?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var channel: Channel { store.channel }
    private var ready: Bool { store.tour || (!store.suspended && !store.model.isEmpty) }

    var body: some View {
        NavigationStack(path: $path) {
            timeline
                .navigationDestination(for: WorkerRoute.self) { route in
                    WorkerThread(route: route) {
                        if store.identityMismatch {
                            accounts = true
                        } else if store.label == nil {
                            consent = true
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
                                Text(channel.name + ((store.tour || store.sourceTour) ? " · Tour" : "")).font(
                                    .headline
                                ).lineLimit(
                                    1)
                                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(
                                    .secondary)
                            }
                        }.accessibilityHint("Channel details and connections").accessibilityIdentifier(
                            "details")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Channel details", systemImage: "slider.horizontal.3") { details = true }
                            if store.canSwitch {
                                Button("ChatGPT accounts", systemImage: "person.crop.circle") {
                                    accounts = true
                                }
                            }
                            if !store.models.isEmpty {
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
                    ReturnSummary(changes: channel.changes) { route in
                        focused = false
                        path.append(route)
                    } dismiss: {
                        store.channel.updates = nil
                        store.save()
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { composer }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 30).onEnded { drag in
                        if drag.startLocation.x < 28 && drag.translation.width > 65 { channels = true }
                    })
        }
        .onChange(of: reminders.destination, initial: true) { _, id in
            guard let id, !store.tour else { return }
            path.removeAll()
            reminders.destination = nil
            channels = false
            details = false
            preview = false
            reviewSource = false
            focused = false
            guard let origin = store.state.channels.first(where: { $0.turns.contains { $0.id == id } }) else {
                store.issue = "That request isn’t in this workspace. Check the selected ChatGPT account."
                return
            }
            store.open(origin.id)
            store.channel.anchor = id
            destination = id
        }
        .confirmationDialog(
            "Which task should stop?",
            isPresented: Binding(
                get: { !stopOptions.isEmpty }, set: { if !$0 { stopOptions = [] } }
            ), titleVisibility: .visible, presenting: stopOptions
        ) { options in
            ForEach(options) { option in
                Button(option.label) { store.confirmStop(option) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            _ in
            Text("Blot will stop receiving that answer on this iPhone. Usage may still count.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText]) { result in
            guard let id = selectionID else { return }
            selectionID = nil
            Task {
                if await store.attachFile(id, read: { try await Passage.read(result.get()) }) {
                    preview = true
                }
            }
        }
        .sheet(isPresented: $preview) {
            if let passage = channel.passage {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(
                                "On send, this text goes to OpenAI with your message in " + channel.name + "."
                            )
                            .font(.subheadline).foregroundStyle(.secondary)
                            Divider()
                            Text(passage.text).textSelection(.enabled)
                        }.padding()
                    }
                    .navigationTitle(passage.name).navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Remove") {
                                store.channel.passage = nil
                                preview = false
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { preview = false } }
                    }
                }
            }
        }
        .sheet(item: Binding(get: { store.pendingReview }, set: { if $0 == nil { store.dismissReview() } })) {
            review in
            ReplyReviewSheet(review: review)
        }
        .sheet(isPresented: $choosingResult) { ResultPicker(channel: store.channel) }
        .sheet(isPresented: $reviewSource) { SourceReview(channel: store.channel) }
        .sheet(isPresented: $accounts) { AccountPicker() }
        .sheet(isPresented: $channels) { Channels() }
        .sheet(isPresented: $details) { Details(destination: $destination) }
        .sheet(item: $login.browser, onDismiss: login.dismissed) { $0.ignoresSafeArea() }
        .alert("Resume plan requests?", isPresented: $resume) {
            Button("Resume") { store.resumePlan() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "No messages will be sent now. Your next request will use your ChatGPT plan and may still be limited."
            )
        }
        .alert("Use your ChatGPT plan?", isPresented: $consent) {
            Button("Continue") {
                login.start(store.account) { result in
                    switch result {
                    case .success:
                        if !UserDefaults.standard.bool(forKey: "planAcknowledged") {
                            store.issue = "You’re using your ChatGPT plan. Manage usage in ChatGPT settings."
                            UserDefaults.standard.set(true, forKey: "planAcknowledged")
                        }
                        Task { await store.loadAccount() }
                    case .failure(let error):
                        if !(error is CancellationError) {
                            store.issue = (error as? Problem)?.message ?? "Sign-in failed. Try again."
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Sending uses your eligible plan. OpenAI receives your message, recent answers and requests in this channel, its writing preference and any selected evidence. Signing in won’t send your draft."
            )
        }
        .alert(
            "Blot", isPresented: Binding(get: { store.issue != nil }, set: { if !$0 { store.issue = nil } })
        ) {
            Button("OK") { store.issue = nil }
        } message: {
            Text(store.issue ?? "")
        }
    }

    private var timeline: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if channel.turns.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Ink(large: true).padding(.bottom, 6)
                            Text("What’s on your mind?").font(.largeTitle.bold()).fixedSize(
                                horizontal: false, vertical: true)
                            if !focused {
                                Text(
                                    "Start with a question, a text file or a GitHub link. Your draft stays in this channel."
                                )
                                .foregroundStyle(.secondary).lineSpacing(3)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 24).padding(.top, focused ? 12 : 70)
                    }
                    ForEach(channel.turns) { turn in
                        Assignment(
                            turn: turn,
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
                            expanded: Binding(
                                get: { expanded.contains(turn.id) },
                                set: { open in
                                    withAnimation(reduceMotion ? nil : .snappy) {
                                        if open { expanded.insert(turn.id) } else { expanded.remove(turn.id) }
                                    }
                                })
                        ) { worker in
                            guard
                                channel.passage == nil && !channel.includeSource && channel.reference == nil
                                    && channel.parallelReview != true
                            else {
                                store.issue =
                                    "Remove the draft source before replying. Replies use the original evidence."
                                return
                            }
                            store.channel.address(worker.id)
                            focused = true
                        }
                        .padding(.horizontal, 20)
                        .id(turn.id)
                    }
                    Color.clear.frame(height: 1).id("end")
                        .onAppear { atEnd = true }
                        .onDisappear { atEnd = false }
                }.scrollTargetLayout().padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition(id: $position, anchor: .top)
            .onChange(of: position) { _, id in
                if let id, channel.turns.contains(where: { $0.id == id }) { store.channel.anchor = id }
            }
            .onChange(of: channel.id, initial: true) { _, _ in
                focused = false
                position = channel.anchor ?? channel.turns.last?.id
            }
            .onChange(of: destination) { _, id in
                guard let id else { return }
                expanded.insert(id)
                reader.scrollTo(id, anchor: .top)
                destination = nil
            }
            .onChange(of: channel.target) { _, target in
                guard let target,
                    let turn = channel.turns.first(where: { $0.workers.contains { $0.id == target } })
                else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    reader.scrollTo(turn.id, anchor: .bottom)
                }
            }
            .onChange(of: channel.turns.count) { old, new in
                if new > old && focused { reader.scrollTo("end", anchor: .bottom) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !atEnd && !channel.turns.isEmpty {
                    Button {
                        reader.scrollTo("end", anchor: .bottom)
                    } label: {
                        Image(systemName: "arrow.down").frame(width: 44, height: 44).background(
                            .regularMaterial, in: Circle())
                    }.accessibilityLabel("Jump to latest").padding(.trailing)
                }
            }
        }
    }

    private var canSend: Bool {
        if channel.requestsStop { return true }
        return !channel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !login.busy
            && !store.loading && !store.readingFile
    }

    private var composer: some View {
        VStack(spacing: 10) {
            if !ready {
                if store.loading || login.busy {
                    ProgressView("Connecting…")
                } else if store.identityMismatch {
                    Button("Choose another account") { accounts = true }
                } else if store.label == nil {
                    Button {
                        focused = false
                        consent = true
                    } label: {
                        Text("Continue with ChatGPT").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .background(Color(uiColor: .label), in: Capsule())
                    }.buttonStyle(.plain).accessibilityIdentifier("signin")
                } else {
                    if let reason = store.state.planPause {
                        PlanNotice(reason: reason) { resume = true }
                    } else {
                        Button("Reload ChatGPT models") { store.discover() }
                    }
                }
            }
            if store.readingFile {
                HStack {
                    ProgressView("Reading file…")
                    Spacer()
                    Button("Cancel") { store.cancelFileSelection() }
                }.font(.subheadline).padding(.horizontal, 8)
            }
            if let passage = channel.passage {
                HStack {
                    Button(passage.name, systemImage: "doc.text") { preview = true }.lineLimit(1)
                    Spacer()
                    Button("Remove attachment", systemImage: "xmark.circle.fill") {
                        store.channel.passage = nil
                    }
                    .labelStyle(.iconOnly)
                }.font(.subheadline).padding(.horizontal, 8)
            }
            if let link = channel.reference {
                HStack {
                    let origin = store.state.reviewed(link, in: channel.id)?.channelName
                    Button(
                        origin.map { "Answer from " + $0 } ?? "Replace unavailable answer",
                        systemImage: "text.quote"
                    ) {
                        choosingResult = true
                    }
                    Spacer()
                    Button("Remove answer", systemImage: "xmark.circle.fill") {
                        store.channel.reference = nil
                    }.labelStyle(.iconOnly)
                }.font(.subheadline).padding(.horizontal, 8)
            }
            if channel.parallelReview == true {
                Button("Answer + independent review · 2 requests", systemImage: "xmark.circle") {
                    store.channel.parallelReview = nil
                }.font(.subheadline).accessibilityHint("Remove the second worker")
            }
            if let recipient = channel.recipient {
                HStack {
                    Label("Reply to " + recipient.title, systemImage: "arrowshape.turn.up.left.fill")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Button("Clear reply", systemImage: "xmark.circle.fill") { store.channel.address(nil) }
                        .labelStyle(.iconOnly)
                }.padding(.horizontal, 8)
            } else if let snapshot = channel.selection {
                HStack {
                    Button(
                        snapshot.repo + " · " + String(snapshot.items.count) + " commits",
                        systemImage: "doc.text"
                    ) {
                        reviewSource = true
                    }.lineLimit(2).accessibilityIdentifier("selection")
                    Spacer()
                    Button("Remove commits", systemImage: "xmark.circle.fill") {
                        declined[channel.id] = snapshot.repo
                        store.channel.selection = nil
                    }.labelStyle(.iconOnly)
                }.font(.subheadline).padding(.horizontal, 8)
            } else if !store.tour, let repo = channel.suggestedRepo, declined[channel.id] != repo {
                HStack {
                    Button("Review changes in " + repo, systemImage: "doc.text.magnifyingglass") {
                        focused = false
                        reviewSource = true
                    }.accessibilityIdentifier("suggested-source")
                    Spacer()
                    Button("Later") { declined[channel.id] = repo }
                }.font(.subheadline).padding(.horizontal, 8)
            }
            HStack(alignment: .bottom, spacing: 8) {
                if !store.tour {
                    Menu {
                        Button("Earlier answer", systemImage: "text.quote") {
                            focused = false
                            choosingResult = true
                        }.disabled(channel.target != nil)
                        Button("Attach text file", systemImage: "doc") {
                            selectionID = store.beginFileSelection()
                            importing = selectionID != nil
                        }.disabled(channel.target != nil || channel.passage != nil || store.readingFile)
                        Button("Add independent review", systemImage: "person.2") {
                            store.channel.parallelReview = true
                        }
                        .disabled(channel.target != nil || channel.includeSource)
                        Button("Public GitHub", systemImage: "point.3.connected.trianglepath.dotted") {
                            focused = false
                            reviewSource = true
                        }.disabled(channel.target != nil || channel.parallelReview == true)
                    } label: {
                        Image(systemName: "plus").font(.title3).frame(width: 44, height: 44)
                    }.accessibilityLabel("Connections and context")
                }
                TextField(
                    channel.recipient.map { "Message " + $0.title } ?? "Message Blot",
                    text: $store.channel.draft, axis: .vertical
                )
                .lineLimit(1...6).focused($focused).padding(.vertical, 12)
                .padding(.leading, store.tour ? 14 : 0).accessibilityIdentifier("draft")
                Button {
                    if channel.requestsStop {
                        let options = channel.stopOptions
                        if options.count > 1 { stopOptions = options } else { store.submit() }
                    } else if store.identityMismatch {
                        accounts = true
                    } else if ready {
                        store.submit()
                        declined[channel.id] = nil
                    } else if store.label == nil {
                        consent = true
                    } else if store.suspended {
                        resume = true
                    } else {
                        store.discover()
                    }
                } label: {
                    Image(systemName: channel.requestsStop ? "stop.fill" : "arrow.up").font(.headline.bold())
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(width: 36, height: 36)
                        .background(Color(uiColor: .label).opacity(canSend ? 1 : 0.22), in: Circle()).frame(
                            width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel(
                    channel.requestsStop
                        ? "Stop task"
                        : (ready ? "Send" : (store.label == nil ? "Sign in to send" : "Check access"))
                ).accessibilityIdentifier("send")
                    .disabled(!canSend)
            }
            .padding(5).background(
                Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 27))
        }.padding(.horizontal, 16).padding(.vertical, 8).background(Color(uiColor: .systemBackground))
    }
}

struct Assignment: View {
    @EnvironmentObject private var store: Store
    var turn: Turn
    let showSource: (ResultLink) -> Void
    let edit: (Worker) -> Void
    @Binding var expanded: Bool
    let reply: (Worker) -> Void
    @State private var example = false
    @State private var remind = false
    @State private var copying: Worker?
    @State private var deleting = false
    private var running: Bool { turn.workers.contains { $0.phase == .running } }
    private var blocked: Bool { turn.workers.contains { $0.phase == .blocked } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(turn.prompt).textSelection(.enabled).padding(.horizontal, 16).padding(.vertical, 12)
                .background(
                    Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 21)
                )
                .padding(.leading, 34).frame(maxWidth: .infinity, alignment: .trailing)
            if let link = turn.workers.first?.reference {
                if let source = store.state.reviewed(link, in: store.channel.id) {
                    Button("Source · " + source.channelName, systemImage: "text.quote") { showSource(link) }
                        .font(.subheadline)
                } else {
                    Text("Original answer unavailable").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(turn.workers) { worker in
                if let file = worker.passage, worker.id == turn.workers.first?.id {
                    DisclosureGroup(file.name) { Text(file.text).textSelection(.enabled) }.font(.subheadline)
                }
                if !worker.answer.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Ink()
                            Text(worker.role == nil ? "Blot" : worker.title).bold()
                        }.font(.subheadline)
                        ResultText(worker: worker, text: worker.answer)
                        if !worker.coverage.isEmpty {
                            Text(worker.coverage).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 10) {
                        if running {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: blocked ? "exclamationmark.circle" : "text.alignleft")
                        }
                        Text(summary).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption.bold())
                            .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(.secondary)
                    }.contentShape(Rectangle()).frame(minHeight: 28)
                }.accessibilityIdentifier("assignment").accessibilityValue(
                    expanded ? "Expanded" : "Collapsed")
                if expanded {
                    ForEach(turn.workers) { worker in
                        Divider()
                        VStack(alignment: .leading, spacing: 7) {
                            NavigationLink(
                                value: WorkerRoute(
                                    channel: store.channel.id, turn: turn.id, worker: worker.id)
                            ) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(worker.title).font(.headline)
                                        Text(
                                            worker.phase == .running
                                                ? worker.note : worker.phase.rawValue + " · " + worker.note
                                        )
                                        .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(
                                        .tertiary)
                                }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(
                                    Rectangle())
                            }.buttonStyle(.plain).accessibilityHint("Open worker thread")
                                .accessibilityIdentifier("thread-" + worker.title)
                            if worker.instructions.count > 1, let text = worker.instructions.last {
                                Label(text, systemImage: "arrow.turn.down.right").lineLimit(3)
                            }
                            if !store.tour, worker.instructions.count > 1,
                                let correction = worker.instructions.last
                            {
                                KeepPreference(turn: turn.id, correction: correction)
                            }
                            if let reading = worker.readings?.last,
                                reading.instruction == worker.instructions.count - 1
                            {
                                ClockReceipt(reading: reading, waiting: worker.phase == .running)
                            }
                            ForEach(worker.evidence) { item in
                                if store.tour {
                                    Button(item.title, systemImage: "doc.text") { example = true }
                                } else {
                                    CommitLinks(item: item)
                                }
                            }
                            ViewThatFits(in: .horizontal) {
                                HStack { controls(worker) }
                                VStack(alignment: .leading) { controls(worker) }
                            }.buttonStyle(.bordered)
                        }.font(.subheadline)
                    }
                    if !running && !blocked || !store.tour {
                        Divider()
                        HStack {
                            if !running && !blocked {
                                Button("Remind me to revisit", systemImage: "bell") { remind = true }
                                    .accessibilityIdentifier("reminder")
                            }
                            if !store.tour {
                                Spacer()
                                Button("Delete request", systemImage: "trash", role: .destructive) {
                                    deleting = true
                                }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                                    .confirmationDialog(
                                        "Delete this request?", isPresented: $deleting,
                                        titleVisibility: .visible
                                    ) {
                                        Button("Delete request", role: .destructive) {
                                            _ = store.erase(.request(turn.id), in: store.channel.id)
                                        }
                                        Button("Cancel", role: .cancel) {}
                                    } message: {
                                        Text(
                                            "This stops its tasks and linked requests, and removes its answers, evidence, reply drafts and reminder from this iPhone. Other messages, saved preferences and data already sent to services remain."
                                        )
                                    }
                            }
                        }.font(.subheadline)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            if let attention = turn.workers.first(where: { $0.phase == .blocked || $0.phase == .paused }) {
                if !expanded { Text(attention.note).font(.subheadline).foregroundStyle(.secondary) }
                Button(
                    store.tour
                        ? "Use current findings"
                        : (attention.answer.isEmpty ? "Close request" : "Keep partial work")
                ) {
                    guard let i = store.channel.turns.firstIndex(where: { $0.id == turn.id }),
                        let j = turn.workers.firstIndex(where: { $0.id == attention.id })
                    else { return }
                    store.channel.turns[i].workers[j].phase = .partial
                    store.save()
                }.buttonStyle(.bordered)
            }
        }
        .alert(
            "Edit as a new request?",
            isPresented: Binding(get: { copying != nil }, set: { if !$0 { copying = nil } }),
            presenting: copying
        ) { worker in
            Button("Copy to draft") { edit(worker) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "The original may have reached OpenAI. Sending again uses your plan. Instructions and any attached text will be copied. Select GitHub again if needed."
            )
        }
        .sheet(isPresented: $remind) {
            ReminderSheet(turn: turn, channel: store.channel.name, previewOnly: store.tour)
        }
        .alert("Fictional evidence", isPresented: $example) {
            Button("Done") {}
        } message: {
            Text("Friday · iOS checkout now selects a plan on the first tap. Trial counts unavailable.")
        }
    }

    @ViewBuilder private func controls(_ worker: Worker) -> some View {
        Button(
            store.channel.parkedDrafts?[worker.id] == nil ? "Reply" : "Resume draft",
            systemImage: "arrowshape.turn.up.left"
        ) { reply(worker) }
        .accessibilityLabel(
            (store.channel.parkedDrafts?[worker.id] == nil ? "Reply to " : "Resume draft for ") + worker.title
        )
        .accessibilityIdentifier("reply-" + worker.title)
        if worker.phase != .running && !store.tour {
            Button("Edit copy", systemImage: "square.and.pencil") { copying = worker }
        }
        if worker.phase == .running {
            Button("Stop", systemImage: "stop.fill") { store.stop(worker) }
                .accessibilityLabel("Stop " + worker.title)
        }
    }

    private var summary: String {
        if blocked { return "Needs you · Review findings" }
        if let drafts = store.channel.parkedDrafts,
            let recipient = turn.workers.first(where: { drafts[$0.id] != nil })
        {
            return "Draft reply · " + recipient.title
        }
        if turn.workers.count > 1 {
            if store.tour { return running ? "Investigating trials · 2 checks" : "Review evidence" }
            let count = turn.workers.filter { $0.phase == .running }.count
            return running ? "\(count) working · View tasks" : "Review tasks"
        }
        guard let worker = turn.workers.first else { return "Details" }
        if running { return worker.note }
        return worker.phase == .finished
            ? (worker.evidence.isEmpty ? "Details & reply" : "Review sources") : worker.phase.rawValue
    }
}

private struct KeepPreference: View {
    @EnvironmentObject private var store: Store
    let turn: UUID
    let correction: String
    @State private var reviewing = false
    @State private var proposed = ""
    @State private var undo: Restore?

    private struct Restore {
        let text: String
        let source: UUID?
        let applied: String
    }

    var body: some View {
        if let undo, store.channel.preferenceSource == turn, store.channel.preference == undo.applied {
            HStack {
                Label("Saved in " + store.channel.name, systemImage: "checkmark")
                Spacer()
                Button("Undo") {
                    store.channel.setPreference(undo.text, from: undo.source)
                    store.save()
                    self.undo = nil
                }
            }
        } else {
            Button("Keep as writing preference", systemImage: "bookmark") {
                proposed = correction
                reviewing = true
            }.alert("Remember in " + store.channel.name + "?", isPresented: $reviewing) {
                TextField("Writing preference", text: $proposed)
                Button("Save") {
                    undo = Restore(
                        text: store.channel.preference, source: store.channel.preferenceSource,
                        applied: proposed)
                    store.channel.setPreference(proposed, from: turn)
                    store.save()
                }.disabled(proposed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Just this time", role: .cancel) {}
            } message: {
                Text(
                    "This replaces the channel’s writing preference and goes to OpenAI with future messages here. It grants no access. You can change or forget it under the channel title."
                )
            }
        }
    }
}

struct PlanNotice: View {
    let reason: PlanPause
    let resume: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            Text(reason == .limit ? "Plan limit reached" : "Plan availability unknown")
                .font(.subheadline.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { actions }
                VStack { actions }
            }.font(.subheadline)
        }.frame(maxWidth: .infinity)
    }
    @ViewBuilder private var actions: some View {
        Link("ChatGPT usage", destination: PlanPause.usage).underline()
        Button("Resume requests…", action: resume)
    }
}
