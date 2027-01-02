import SwiftUI

/// Resolve the live worker on every render. The navigation stack retains IDs only.
struct WorkerThread: View {
    @State private var pausedFollowing = false
    @State private var stoppingGeneration: UUID?
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize: DynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let route: WorkerRoute
    let connect: () -> Void
    @State private var keeping: Worker?
    @FocusState private var focused: Bool

    private var draft: Binding<String> {
        Binding(
            get: { store.channel.reply(to: route.worker) },
            set: { text in
                guard route.resolve(in: store.channel) != nil else { return }
                store.channel.setReply(text, for: route.worker)
            })
    }

    var body: some View {
        if let worker = route.resolve(in: store.channel) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if let profile = worker.specialist {
                            DisclosureGroup {
                                Text(profile.context).textSelection(.enabled)
                                    .font(.callout).padding(.top, 6)
                            } label: {
                                HStack {
                                    SpecialistInk(id: profile.id)
                                    Text("Role for this thread").font(.subheadline.weight(.medium))
                                }
                            }
                        }
                        ForEach(Array(worker.instructions.enumerated()), id: \.offset) { index, instruction in
                            instructionRow(instruction, index: index, worker: worker).id(index)
                            if index == 0 { evidence(worker) }
                            ForEach((worker.attempts ?? []).filter { $0.instruction == index }) { attempt in
                                DisclosureGroup {
                                    VStack(alignment: .leading, spacing: 10) {
                                        if let updated = attempt.updated {
                                            Text(updated.formatted()).font(.caption).foregroundStyle(
                                                .secondary)
                                        }
                                        if let receipt = ModelReceipt.text(
                                            model: attempt.requestModel, effort: attempt.requestEffort,
                                            effortUnsupported: attempt.effortUnsupported,
                                            fallback: attempt.autoModelFallback, answered: false)
                                        {
                                            Text(receipt).font(.caption).foregroundStyle(
                                                .secondary)
                                        }
                                        if let started = attempt.responseStarted {
                                            Text("Response started " + started.formatted())
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Text(attempt.note).font(.subheadline).foregroundStyle(.secondary)
                                        if let reading = attempt.reading {
                                            ToolReceipt(reading: reading, waiting: false)
                                        }
                                        if let reading = attempt.secondReading {
                                            ToolReceipt(reading: reading, waiting: false)
                                        }
                                        let later = attempt.laterReadings ?? []
                                        ForEach(later.indices, id: \.self) { index in
                                            ToolReceipt(reading: later[index], waiting: false)
                                        }
                                        if !attempt.answer.isEmpty {
                                            Text(attempt.answer).textSelection(.enabled)
                                        }
                                    }.padding(.vertical, 8)
                                } label: {
                                    Label(
                                        "Earlier attempt · " + attempt.phase.rawValue,
                                        systemImage: "clock.arrow.circlepath"
                                    )
                                    .font(.subheadline)
                                }
                            }
                            if index < worker.instructions.count - 1 {
                                ToolHistory(worker: worker, instruction: index)
                            }
                            if let previous = worker.answer(beforeRevisionAt: index) {
                                let stamp = worker.stamp(beforeRevisionAt: index)
                                let title =
                                    stamp?.continued == true
                                    ? "Partial answer"
                                    : (stamp?.phase == .running
                                        ? "Interrupted by your correction" : "Earlier answer")
                                earlierAnswer(previous, title: title, worker: worker, stamp: stamp)
                                if let limit = stamp?.reviewedBytes, limit >= 0, limit < previous.utf8.count {
                                    DisclosureGroup("Text that arrived after review") {
                                        VStack(alignment: .leading, spacing: 8) {
                                            Text("This part stayed out of your reply and its retries.")
                                                .foregroundStyle(.secondary)
                                            Text(
                                                verbatim: String(
                                                    decoding: previous.utf8.dropFirst(limit), as: UTF8.self)
                                            )
                                            .textSelection(.enabled)
                                        }.padding(.top, 6)
                                    }.font(.subheadline)
                                }
                            }
                        }
                        result(worker)
                        if worker.webGeneration != nil {
                            Text(
                                "Replies stay in this thread. Blot won’t search again or add channel context."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                        if worker.instructions.count > 1,
                            store.channel.turns.first(where: { $0.id == route.turn })?.omitFromContext != true
                        {
                            KeepPreference(route: route, expanded: false)
                        }
                        if worker.phase == .finished, worker.reusableInstructions.count > 1,
                            worker.specialist == nil, !store.tour, !store.sourceTour, !store.identityMismatch,
                            store.channel.archived != true
                        {
                            Button("Keep as specialist", systemImage: "person.crop.circle.badge.plus") {
                                keeping = worker
                            }.accessibilityIdentifier("keep-specialist")
                        }
                        status(worker).padding(.bottom, 16).id("end")
                    }
                    .padding(.horizontal, 20).padding(.top, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .modifier(
                    FollowStream(
                        scrollToEnd: { reader.scrollTo("end", anchor: .bottom) },
                        assignment: worker.generation,
                        bytes: worker.answer.utf8.count, running: worker.phase == .running,
                        paused: $pausedFollowing)
                )
                .onChange(of: worker.instructions.count, initial: true) { _, count in
                    guard count > 1 else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        reader.scrollTo(count - 1, anchor: .top)
                    }
                }
            }
            #if DEBUG
                .safeAreaInset(edge: .top, spacing: 0) {
                    if store.testServerMode { TestServerBadge().padding(.vertical, 4) }
                }
            #endif
            .sheet(item: $keeping) { snapshot in
                SpecialistEditor(
                    home: SpecialistHome(store.channel, owner: store.state.owner), source: route,
                    worker: snapshot)
            }
            .onChange(of: worker.phase) { _, phase in
                if phase != .running { stoppingGeneration = nil }
            }
            .deferReminderNavigation(while: keeping != nil)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(worker.title).font(.headline)
                        Text(store.channel.name + (store.tour ? " · Tour" : "")).font(.caption)
                            .foregroundStyle(.secondary)
                    }.lineLimit(1).accessibilityElement(children: .combine)
                }
                if worker.phase == .running {
                    ToolbarItem(placement: .topBarTrailing) {
                        let waitingForStop = stoppingGeneration == worker.generation
                        Button(waitingForStop ? "Stopping…" : "Stop", systemImage: "stop.fill") {
                            stoppingGeneration = worker.generation
                            store.stop(worker)
                        }
                        .disabled(waitingForStop)
                        .accessibilityLabel((waitingForStop ? "Stopping " : "Stop ") + worker.title)
                    }
                } else if !store.tour && !worker.savedAnswers.isEmpty {
                    if worker.phase == .finished {
                        ToolbarItem(placement: .topBarTrailing) { ReadAnswerButton(route: route) }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            AnswerReview(route: route, initial: worker.savedAnswers.first?.id, open: nil)
                        } label: {
                            Label("Review and export", systemImage: "doc.text")
                        }
                    }
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) { composer(worker) }
        } else {
            ContentUnavailableView("Task unavailable", systemImage: "text.bubble")
        }
    }

    private func result(_ worker: Worker) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let status = WorkStatus(
                    worker: worker, now: max(context.date, .now),
                    isStopping: stoppingGeneration == worker.generation, canRecover: store.canRequest)
                WorkStatusLine(status: status)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        status.voiceOverLabel(
                            assignment: worker.instructions.first ?? worker.title,
                            action: status.isStopping ? "Waiting for stop confirmation" : "Worker thread")
                    )
                    .accessibilityAddTraits(.isHeader)
            }
            if !worker.answer.isEmpty {
                EvidenceFinding(worker: worker, linked: !store.tour)
            }
            MissingCoverage(summary: WorkStatus.missingCoverageSummary(for: worker))
            if !worker.evidence.isEmpty || !worker.coverage.isEmpty || worker.sourceWindow != nil {
                DisclosureGroup(worker.sourceSummary ?? "Reviewed sources") {
                    EvidenceSources(worker: worker, tour: store.tour)
                }.font(.subheadline)
            }
            DisclosureGroup("How this was made") {
                WorkProvenance(worker: worker, includePast: false)
            }.font(.subheadline)
        }
    }

    private func earlierAnswer(_ text: String, title: String, worker: Worker, stamp: RevisionStamp?)
        -> some View
    {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Ink(finished: worker.phase == .finished)
                Text(title).font(.subheadline.weight(.semibold))
            }.accessibilityAddTraits(.isHeader)
            let phase = stamp?.phase
            if let receipt = ModelReceipt.text(
                model: stamp?.requestModel,
                effort: stamp?.requestEffort,
                effortUnsupported: stamp?.effortUnsupported,
                fallback: stamp?.autoModelFallback,
                answered: phase == .finished || phase == .partial)
            {
                Text(receipt).font(.caption).foregroundStyle(.secondary)
            }
            if stamp?.phase == .running, let started = stamp?.responseStarted {
                Text("Response started " + started.formatted()).font(.caption).foregroundStyle(.secondary)
            }
            ResultText(worker: worker, text: text, reviewed: worker.archivedCitationEvidence(stamp))
        }
    }

    @ViewBuilder private func instructionRow(_ instruction: String, index: Int, worker: Worker) -> some View {
        if index > 0, worker.stamp(beforeRevisionAt: index - 1)?.continued == true {
            DisclosureGroup {
                Text(verbatim: instruction).textSelection(.enabled).padding(.top, 6)
            } label: {
                Label("Continue from here", systemImage: "arrow.right.circle")
            }.font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text(verbatim: instruction)
                .textSelection(.enabled)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(
                    Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 21)
                )
                .padding(.leading, 30)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder private func evidence(_ worker: Worker) -> some View {
        if let file = worker.passage {
            DisclosureGroup(file.name) { AttachmentContent(file: file) }.font(.subheadline)
        }
        ForEach(Array(worker.references.enumerated()), id: \.element.id) { index, link in
            if let origin = store.state.reviewed(link, in: route.channel) {
                Text(
                    link.label(at: index) + " from " + origin.channelName
                        + " · Included in the first request"
                )
                .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Answer " + String(index + 1) + " unavailable").font(.subheadline).foregroundStyle(
                    .secondary)
            }
        }
        if !worker.unplacedAnswers.isEmpty {
            DisclosureGroup("Earlier answers without a matching instruction") {
                ForEach(Array(worker.unplacedAnswers.enumerated()), id: \.offset) { _, text in
                    Text(text).textSelection(.enabled)
                }
            }
        }
    }

    private func status(_ worker: Worker) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            #if DEBUG || targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--verify-continuation"),
                    !store.tour, !store.sourceTour, worker.phase == .running
                {
                    FinishResponseButton(route: route, worker: worker)
                }
            #endif
            if let diagnostic = store.diagnostic(for: worker) {
                DisclosureGroup("Request details") {
                    Text(diagnostic.summary).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            if worker.phase == .blocked, let query = worker.pendingTool?.query,
                !store.identityMismatch, store.channel.archived != true
            {
                DeviceDataConsentCard(route: route, worker: worker, query: query)
            } else if worker.phase == .blocked, let pending = worker.pendingTool,
                !store.identityMismatch, store.channel.archived != true
            {
                let owner = store.state.owner
                if draft.wrappedValue.isEmpty {
                    Button(pending.action, systemImage: pending == .clock ? "clock" : "equal.circle") {
                        do {
                            try store.prepareDeviceReply(route, worker: worker, owner: owner)
                            focused = true
                        } catch {
                            store.issue = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large).tint(.primary)
                    .accessibilityIdentifier("prepare-device-reply")
                    .accessibilityHint("Runs on this iPhone and prepares an editable reply. Nothing sends.")
                    Text("Review the result before sending. A reply starts a new request on your plan.")
                        .font(.footnote)
                } else {
                    Text("Clear this reply to prepare the device result here.").font(.footnote)
                }
            }
            if worker.phase == .blocked, let site = worker.pageRequest, store.channel.webPages == nil,
                !store.identityMismatch, store.channel.archived != true
            {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Let Blot open public web pages in " + store.channel.name + "?")
                        .font(.headline).foregroundStyle(.primary)
                    Text(
                        "ChatGPT asked to read " + site
                            + ". Blot fetches the page from this iPhone without cookies or sign-in and sends its text to ChatGPT as untrusted evidence. Only addresses you wrote or attached can be opened. Each page appears in Review activity. Turn this off anytime in channel settings."
                    ).font(.footnote)
                    HStack(spacing: 12) {
                        Button("Allow in this channel") {
                            store.allowWebPages(true)
                            store.reviewRetry(worker, in: route.turn)
                        }
                        .buttonStyle(.borderedProminent).tint(.primary)
                        .accessibilityIdentifier("allow-web-pages")
                        .accessibilityHint("Turns on page reading here, then shows the retry for review.")
                        Button("Not now") {
                            store.allowWebPages(false)
                            store.reviewRetry(worker, in: route.turn)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("decline-web-pages")
                        .accessibilityHint("Keeps page reading off here, then shows the retry for review.")
                    }
                }
            }
            recoveryActions(worker)
        }.font(.subheadline).foregroundStyle(.secondary).accessibilityElement(children: .contain)
    }

    @ViewBuilder private func recoveryActions(_ worker: Worker) -> some View {
        if let part = store.investigationRecovery(worker) {
            InvestigationRetryButton(worker: worker, part: part, route: route)
        }
        let retry = worker.canRetry && store.canRequest && !store.tour
        if retry && worker.canContinueAnswer && draft.wrappedValue.isEmpty
            && store.channel.archived != true && !store.sourceTour
        {
            HStack(spacing: 12) {
                Button {
                    store.reviewContinuation(worker, at: route)
                } label: {
                    Label("Continue from here", systemImage: "arrow.right.circle")
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }
                .buttonStyle(.borderedProminent).tint(.primary)
                .accessibilityIdentifier("review-continuation")
                .accessibilityHint("Review the partial answer before starting a new request.")
                Menu("Other options", systemImage: "ellipsis.circle") {
                    Button("Keep partial work") { store.resolve(worker, in: route.turn) }
                    Button("Review retry", systemImage: "arrow.clockwise") {
                        store.reviewRetry(worker, in: route.turn)
                    }
                }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
            }.controlSize(.large).padding(.top, 6)
        } else {
            if worker.phase == .blocked || worker.phase == .paused {
                Button(worker.answer.isEmpty ? "Close request" : "Keep partial work") {
                    store.resolve(worker, in: route.turn)
                }.buttonStyle(.bordered).padding(.top, 6)
            }
            if retry {
                Button("Review retry", systemImage: "arrow.clockwise") {
                    store.reviewRetry(worker, in: route.turn)
                }.buttonStyle(.bordered).padding(.top, 6)
            }
        }
    }

    private func composer(_ worker: Worker) -> some View {
        let stop = Channel.isStop(draft.wrappedValue)
        let enabled =
            !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (stop || (!store.loading && !store.needsModelChoice))
        return VStack(alignment: .leading, spacing: 8) {
            if !store.canRequest && !stop {
                if store.checkingModels {
                    ModelCheckProgress()
                } else if store.loading {
                    ProgressView("Connecting…")
                } else if store.identityMismatch {
                    Button(action: connect) {
                        Text("Choose another account").frame(minHeight: 44).contentShape(Rectangle())
                    }
                } else if let deadline = store.renewalDeadline, store.label != nil {
                    RenewalNotice(deadline: deadline)
                } else if let reason = store.state.requestPause, store.label != nil {
                    PlanNotice(
                        reason: reason, retryAfter: store.state.planRetryAfter,
                        testServer: store.testServerMode,
                        resume: connect)
                } else if store.needsModelChoice {
                    PlanModelMenu()
                } else if store.label == nil {
                    Button(store.connectTitle, action: connect)
                        .font(.subheadline).frame(minHeight: 44)
                } else {
                    ModelRecoveryNotice()
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message " + worker.title, text: draft, axis: .vertical)
                    .lineLimit(1...(typeSize.isAccessibilitySize ? 2 : 6)).padding(.vertical, 12).padding(
                        .leading, 14
                    )
                    .focused($focused).accessibilityIdentifier("thread-draft")
                ComposerKey(
                    available: stop || store.canRequest, enabled: enabled,
                    icon: stop ? "stop.fill" : "arrow.up",
                    label: (stop ? "Stop " : "Send to ") + worker.title,
                    identifier: "thread-send", focus: $focused
                ) {
                    store.submitReply(route, generation: worker.generation)
                }
            }.padding(5).modifier(WritingSurface())
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }
}

struct WorkStatusLine: View {
    let status: WorkStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: status.word.symbolName).accessibilityHidden(true)
            Text(status.statusLine).multilineTextAlignment(.leading)
        }.font(.inkStatus)
    }
}

struct EvidenceFinding: View {
    let worker: Worker
    let linked: Bool
    var compact = false

    var body: some View {
        let claims = EvidenceClaim.inAnswer(worker.answer, worker: worker, allowLinks: linked)
        let text = claims.reduce(into: AttributedString()) { $0 += $1.attributed }
        VStack(alignment: .leading, spacing: 6) {
            Text(text).lineSpacing(3).lineLimit(compact ? 3 : nil).textSelection(.enabled)
            if linked, worker.repo != nil, worker.phase != .running {
                CitationWarning(review: worker.citations(in: worker.answer))
            }
        }
    }
}

struct MissingCoverage: View {
    let summary: String?

    var body: some View {
        if let summary {
            Text(summary).font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("missing-coverage")
        }
    }
}

struct EvidenceSources: View {
    let worker: Worker
    let tour: Bool
    var showExample: (() -> Void)? = nil

    private func windowLabel(_ window: DateInterval) -> String? {
        let zone = TimeZone.current
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.timeZone = zone
        guard let label = formatter.string(from: window) else { return nil }
        return label + " · " + zone.identifier
    }

    var body: some View {
        let cited = tour ? [] : worker.citations(in: worker.answer).destinations
        let dates = worker.sourceWindow.flatMap(windowLabel)
        VStack(alignment: .leading, spacing: 8) {
            if let dates {
                Text(dates).foregroundStyle(.secondary)
            }
            if !worker.coverage.isEmpty && (worker.investigation != nil || dates == nil) {
                Text(worker.coverage).foregroundStyle(.secondary)
            }
            ForEach(worker.evidence) { item in
                if tour {
                    if let showExample {
                        Button(item.title, systemImage: "doc.text", action: showExample)
                    } else {
                        Label(item.title, systemImage: "doc.text")
                    }
                } else {
                    CommitLinks(item: item, cited: cited)
                }
            }
        }.font(.subheadline)
    }
}

struct WorkProvenance: View {
    let worker: Worker
    let includePast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let receipt = ModelReceipt.text(
                model: worker.requestModel, effort: worker.requestEffort,
                effortUnsupported: worker.effortUnsupported, fallback: worker.autoModelFallback,
                answered: worker.phase == .finished || worker.phase == .partial)
            {
                Text(receipt)
            }
            if let started = worker.responseStarted {
                Text("Response started " + started.formatted())
            }
            ToolHistory(worker: worker, instruction: worker.instructions.count - 1)
            if includePast {
                ForEach(worker.attempts ?? []) { attempt in
                    Text(attempt.note)
                    if !attempt.answer.isEmpty { Text(attempt.answer).textSelection(.enabled) }
                }
                ForEach(Array(worker.previous.enumerated()), id: \.offset) { _, answer in
                    if !answer.isEmpty { Text(answer).textSelection(.enabled) }
                }
            }
        }.font(.subheadline).foregroundStyle(.secondary)
    }
}

struct ResultText: View {
    let worker: Worker
    let text: String
    var reviewed: [Evidence]? = nil

    var body: some View {
        Group {
            if let web = worker.webAnswer, text == web.plain {
                Text(web.cited).tint(.blue)
            } else if worker.phase == .running || worker.repo == nil {
                Text(text)
            } else {
                let review = worker.citations(in: text, reviewing: reviewed)
                Text(review.text)
                CitationWarning(review: review)
            }
        }.lineSpacing(3).textSelection(.enabled)
    }
}

struct CitationWarning: View {
    let review: GitHubCitations

    var body: some View {
        if let warning = review.warning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .font(.footnote.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        }
    }
}

struct ReplyReviewSheet: View {
    @EnvironmentObject private var store: Store
    private let initial: ReplyReview
    init(review: ReplyReview) { initial = review }
    private var review: ReplyReview {
        guard let latest = store.pendingReview, latest.id == initial.id else { return initial }
        return latest
    }
    @State private var choices = RequestChoices()
    @State private var selected = Set<UUID>()

    @ViewBuilder private var liveAnswer: some View {
        if let worker = review.liveWorker(in: store.channel) {
            let changed = review.canRefresh(worker)
            let finished = worker.phase == .finished || worker.phase == .partial
            if changed || finished
                || (!review.isComparisonReply && review.answerVersion != nil && !review.hasLongAnswer)
            {
                Section {
                    if finished {
                        Label("This task finished while you reviewed", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.medium))
                        Text("Sending starts a new response. The completed answer stays in the thread.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if changed {
                        Button(
                            review.isComparisonReply ? "Review newer text" : "Include newer text",
                            systemImage: "arrow.clockwise"
                        ) {
                            choices.includeComparisonAnswer = false
                            store.refreshReplyAnswer(review.id)
                        }
                    }
                    if !review.isComparisonReply, !review.hasLongAnswer, !review.reviewedAnswer.isEmpty {
                        DisclosureGroup("Answer text included") {
                            Text(verbatim: review.reviewedAnswer).textSelection(.enabled)
                        }
                    }
                } footer: {
                    if changed {
                        Text(
                            review.isComparisonReply
                                ? "More text arrived. After refreshing, choose again whether to include it."
                                : "More text arrived. It stays out of this reply unless you include it.")
                    }
                }
            }
        }
    }

    private var contextReview: some View {
        Section {
            DisclosureGroup("Messages in this request") {
                ForEach(Array(review.scoped(choices).conversation.enumerated()), id: \.offset) { _, message in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(
                            message["role"] == "assistant"
                                ? "Blot" : (message["role"] == "developer" ? "Worker instructions" : "You")
                        )
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Text(message["content"] ?? "").textSelection(.enabled)
                    }.padding(.vertical, 4)
                }
            }
        } header: {
            Text("Conversation context")
        } footer: {
            if review.planned.revisions?.last?.reviewedBytes != nil {
                Text("Text that arrived after your last review stays in the thread, outside this request.")
            } else {
                Text("This list reflects your choices. New text is never added automatically.")
            }
        }
    }

    @ViewBuilder private var previousResponse: some View {
        if review.continuing, let ending = review.answerExcerpt(ending: true) {
            Section {
                DisclosureGroup("Review partial answer") {
                    Text(verbatim: ending).textSelection(.enabled).padding(.vertical, 4)
                }
            } header: {
                Text("Where Blot stopped")
            } footer: {
                Text(
                    review.hasLongAnswer
                        ? "Only the ending goes with this request. Everything you received stays in the thread."
                        : "The partial answer goes with this request and stays in the thread.")
            }
        } else if review.isComparisonReply || review.hasLongAnswer || review.original.webGeneration != nil,
            let answer = review.answerExcerpt(ending: choices.useAnswerEnding)
        {
            Section {
                if review.isComparisonReply {
                    Toggle("Include previous response", isOn: $choices.includeComparisonAnswer)
                        .accessibilityIdentifier("include-comparison-response")
                } else if review.original.webGeneration != nil {
                    Toggle(
                        "Include previous response",
                        isOn: Binding(
                            get: { !choices.omitSearchAnswer },
                            set: { choices.omitSearchAnswer = !$0 })
                    )
                    .accessibilityIdentifier("include-search-response")
                }
                if review.hasLongAnswer && !choices.omitSearchAnswer {
                    Picker("Part to use", selection: $choices.useAnswerEnding) {
                        Text("Beginning").tag(false)
                        Text("End").tag(true)
                    }
                    .accessibilityIdentifier("reply-answer-portion")
                }
                DisclosureGroup("Review text") {
                    Text(verbatim: answer).textSelection(.enabled).padding(.vertical, 4)
                }
            } header: {
                Text("Previous response")
            } footer: {
                if review.isComparisonReply {
                    Text(
                        "The response may quote sources that are no longer shared. Only include it if needed."
                    )
                }
                if review.hasLongAnswer {
                    Text(
                        "Up to 6,000 characters for this request. Choose End to continue from the last lines. The full answer stays in this thread."
                    )
                }
            }
        }
    }

    private var reviewTitle: String {
        if review.continuing { return "Continue from here?" }
        return review.retry ? "Review retry" : "Reuse saved material?"
    }

    private var confirmTitle: String {
        if review.continuing { return "Send and continue" }
        return review.retry ? "Retry this task" : "Send reply"
    }

    private var answerReview: some View {
        Section {
            ForEach(Array(review.original.references.enumerated()), id: \.element.id) { index, link in
                let name = link.label(at: index)
                if let source = review.excerpts.first(where: { $0.link == link }) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(
                            isOn: Binding(
                                get: { selected.contains(source.id) },
                                set: { include in
                                    if include {
                                        selected.insert(source.id)
                                    } else {
                                        selected.remove(source.id)
                                    }
                                })
                        ) {
                            Text(name + " · " + source.channelName)
                            Text(source.date, format: .dateTime.year().month().day().hour().minute())
                        }
                        DisclosureGroup(source.truncated ? "Review excerpt" : "Review answer") {
                            Text(source.excerpt).textSelection(.enabled)
                        }.font(.subheadline)
                    }.padding(.vertical, 4)
                } else {
                    Text(name + " unavailable").foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Earlier answers")
        } footer: {
            if review.retry && review.isComparisonReply {
                Text(
                    "Choose any excerpts to send again with your correction. Leave them off to retry without attachments. Earlier messages may still quote them."
                )
            } else if review.retry {
                Text(
                    "Select each answer to send its numbered text to OpenAI again. Channel names stay here. To change the selection, cancel and choose Edit copy."
                )
            } else {
                Text(
                    "Only selected excerpts are attached again. Earlier messages may still quote them. The original answer numbers stay the same."
                )
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section((review.retry ? "Retry in " : "Reply in ") + review.channel) {
                    Text(review.original.title).font(.headline)
                    Text(review.message).textSelection(.enabled)
                    if review.original.webGeneration != nil {
                        Label("No new web search", systemImage: "globe")
                            .font(.subheadline.weight(.medium))
                        Text(
                            "Only the messages shown below go to ChatGPT. Your channel history, brief and writing preferences stay out."
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if review.retry {
                        Text(
                            review.original.deliveryNotice
                                + " This starts one new attempt for this task. Other tasks and drafts stay unchanged."
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                liveAnswer
                if review.retry && !review.original.answer.isEmpty {
                    Section {
                        DisclosureGroup("Read partial answer") {
                            Text(review.original.answer).textSelection(.enabled)
                        }
                    } footer: {
                        Text(
                            "This unfinished answer stays on your iPhone. You can cancel and keep it without retrying."
                        )
                    }
                }
                ContextChoicesSection(
                    channel: review.snapshot, history: review.snapshot.automaticHistory(for: review.planned),
                    choices: $choices)
                previousResponse
                contextReview
                if !review.original.references.isEmpty { answerReview }
                if let file = review.original.passage {
                    Section("Saved attachment") {
                        DisclosureGroup(file.name) { AttachmentContent(file: file) }
                    }
                }
                if let repo = review.original.repo {
                    Section {
                        Text(review.original.coverage).font(.subheadline).foregroundStyle(.secondary)
                        ForEach(review.original.evidence) { item in
                            CommitLinks(item: item)
                            if let date = item.committed {
                                Text(date, format: .dateTime.year().month().day().hour().minute())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text(repo)
                    } footer: {
                        Text("Saved snapshot. Blot won’t contact GitHub again.")
                    }
                }
                Section {
                    LabeledContent("ChatGPT", value: review.account)
                    LabeledContent("Model", value: review.model.label)
                } footer: {
                    Text(
                        review.retry
                            ? "OpenAI receives the reviewed messages, context and selected material. The interrupted output stays on this iPhone."
                            : "OpenAI receives the reviewed messages, context and saved material. This starts a new request on your plan."
                    )
                }
            }
            .navigationTitle(reviewTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.dismissReview() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    store.confirmReview(
                        review.id, selected: selected, choices: choices, answerVersion: review.answerVersion)
                } label: {
                    Text(confirmTitle).font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .background(Color(uiColor: .label), in: Capsule())
                }.buttonStyle(.plain)
                    .disabled(!review.accepts(selected))
                    .opacity(review.accepts(selected) ? 1 : 0.45)
                    .padding().background(.bar)
            }
        }
    }
}

struct ToolHistory: View {
    let worker: Worker
    let instruction: Int

    var body: some View {
        let records = (worker.readings ?? []).filter { $0.instruction == instruction }
        ForEach(records.indices, id: \.self) { index in
            ToolReceipt(
                reading: records[index],
                waiting: worker.phase == .running && instruction == worker.instructions.count - 1
                    && index == records.count - 1)
        }
    }
}

struct ToolReceipt: View {
    let reading: ToolReading
    let waiting: Bool

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                if let page = reading.page {
                    Text(page.title).fontWeight(.medium)
                    if let url = page.url {
                        Text(verbatim: url).foregroundStyle(.primary).textSelection(.enabled)
                    }
                    if let contacted = page.contacted, !contacted.isEmpty {
                        if page.failure != nil || contacted.count > 1 {
                            Text(verbatim: "Contacted " + contacted.joined(separator: ", "))
                        }
                    } else if page.failure != nil {
                        Text("No site was contacted")
                    }
                    Text(
                        verbatim: [
                            page.status.map { "Status \($0)" },
                            page.bytes.map { $0.formatted(.byteCount(style: .file)) },
                            page.failure.map { "Not read: " + $0 },
                        ].compactMap { $0 }.joined(separator: " · ")
                    ).monospacedDigit()
                } else if let data = reading.data {
                    Text("Read " + data.kind.name + " on this iPhone").fontWeight(.medium)
                    Text(verbatim: data.summary).foregroundStyle(.primary)
                    if let scope = data.scope { Text(verbatim: scope) }
                    Text(data.kind.fields + " · Sent to OpenAI as untrusted evidence")
                } else if let calculation = reading.calculation {
                    Text("Calculated on this iPhone").fontWeight(.medium)
                    if let steps = calculation.steps {
                        ForEach(steps.indices, id: \.self) { index in
                            Text(verbatim: "\(index + 1). " + steps[index])
                                .monospacedDigit().foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .accessibilityLabel("Step \(index + 1) of \(steps.count), " + steps[index])
                        }
                        if calculation.rounded { Text("≈ marks a rounded result") }
                    } else {
                        Text(verbatim: calculation.equation).monospacedDigit().foregroundStyle(.primary)
                            .textSelection(.enabled)
                        if calculation.rounded { Text("Rounded result") }
                    }
                } else {
                    Text("Read device clock").fontWeight(.medium)
                }
                Text(reading.timestamp).monospacedDigit()
                if reading.draftedLocally == true {
                    Text("Prepared as a draft · No automatic follow-up")
                } else if reading.responseCompleted {
                    Text("Follow-up response received")
                } else if reading.followUpWithheld == true {
                    Text(
                        reading.page == nil
                            ? "Device result kept on this iPhone" : "Page text kept on this iPhone")
                } else if let started = reading.followUpStarted {
                    Text("Follow-up started " + started.formatted())
                    if !waiting { Text("Completion unconfirmed") }
                } else if !waiting {
                    Text("Follow-up delivery unconfirmed")
                }
            }
        } icon: {
            Image(
                systemName: reading.page != nil
                    ? "globe"
                    : reading.data?.kind.symbol ?? (reading.calculation == nil ? "clock" : "equal.circle"))
        }.font(.subheadline).foregroundStyle(.secondary).accessibilityElement(children: .contain)
    }
}

private struct ContextChoicesSection: View {
    let channel: Channel
    let history: [Worker]
    @Binding var choices: RequestChoices

    var body: some View {
        if !history.isEmpty || !channel.sharedBrief.isEmpty || !channel.preference.isEmpty {
            Section {
                if !history.isEmpty {
                    Toggle(
                        "Recent messages",
                        isOn: Binding(
                            get: { !choices.omitHistory }, set: { choices.omitHistory = !$0 }))
                    DisclosureGroup("View recent exchanges") {
                        ForEach(history) { worker in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(worker.contextRequest).fontWeight(.medium)
                                Text(worker.contextAnswer)
                            }.textSelection(.enabled).padding(.vertical, 6)
                        }
                    }
                }
                ForEach(channel.sharedBrief) { item in
                    Toggle(
                        isOn: Binding(
                            get: { !choices.excluded.contains(item.id) },
                            set: { include in
                                if include {
                                    choices.excluded.remove(item.id)
                                } else {
                                    choices.excluded.insert(item.id)
                                }
                            })
                    ) {
                        Text(item.kind.rawValue)
                        Text(item.description)
                    }
                }
                if !channel.preference.isEmpty {
                    Toggle(
                        isOn: Binding(get: { !choices.omitPreference }, set: { choices.omitPreference = !$0 })
                    ) {
                        Text("Writing preference")
                        Text(channel.preference)
                    }
                }
            } header: {
                Text("Include this time")
            } footer: {
                Text(
                    "These choices apply to this send only. Channel settings stay the same. Earlier messages can contain copies of brief entries."
                )
            }
        }
    }

}

struct DraftReviewSheet: View {
    @EnvironmentObject private var store: Store
    let review: DraftReview
    @State private var choices = RequestChoices()
    private var channel: Channel { review.snapshot }

    var body: some View {
        NavigationStack {
            List {
                Section("Message to " + channel.name) {
                    Text(channel.draft).textSelection(.enabled)
                }
                ContextChoicesSection(channel: channel, history: review.history, choices: $choices)
                attachments
                Section {
                    Toggle("Allow a second device check", isOn: $choices.allowSecondTool)
                        .accessibilityIdentifier("allow-second-tool")
                } footer: {
                    Text(
                        choices.allowSecondTool
                            ? (channel.parallelReview == true
                                ? "Each worker can use the clock or calculator twice. Up to six requests on your ChatGPT plan for this send."
                                : "Blot can use the clock or calculator twice. Up to three requests on your ChatGPT plan for this send.")
                            : "Each worker can use the clock or calculator once. Returning the result uses another request on your plan."
                    )
                }
                Section {
                    LabeledContent("ChatGPT", value: review.account)
                    LabeledContent("Model", value: review.model.label)
                } footer: {
                    Text(
                        channel.parallelReview == true
                            ? "Both workers receive the same message, attachments and enabled context. The independent review uses a second request on your plan."
                            : "OpenAI receives your message, attachments and enabled context. Cancel to edit the draft or remove attachments."
                    )
                }
            }
            .navigationTitle("Review before sending").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.dismissDraftReview() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    store.confirmDraft(review.id, choices: choices)
                } label: {
                    Text(channel.parallelReview == true ? "Send both requests" : "Send to Blot")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.glassProminent).tint(.primary).padding()
            }
        }
    }

    @ViewBuilder private var attachments: some View {
        if channel.passage != nil || channel.selection != nil || !review.excerpts.isEmpty {
            Section("Attachments") {
                if let file = channel.passage {
                    DisclosureGroup(file.name) { AttachmentContent(file: file) }
                }
                if let source = channel.selection {
                    DisclosureGroup(source.repo) {
                        Text(source.coverage)
                        ForEach(source.items) { item in
                            CommitLinks(item: item)
                            if let date = item.committed {
                                Text(date, format: .dateTime.year().month().day().hour().minute())
                            }
                        }
                    }
                }
                ForEach(Array(review.excerpts.enumerated()), id: \.element.id) { index, result in
                    DisclosureGroup(result.link.label(at: index) + " · " + result.channelName) {
                        Text(result.excerpt).textSelection(.enabled)
                    }
                }
            }
        }
    }
}

struct RunningTaskPicker: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let choice: TaskChoice
    let select: (TaskChoice.Action) -> Void
    private var stopping: Bool { choice.direction == nil }
    @State private var combination: ThreadDraftPair?

    private var browserControlsAvailable: Bool {
        #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--verify-local-browser") { return true }
        #endif
        #if DEBUG || targetEnvironment(simulator)
            return ProcessInfo.processInfo.arguments.contains("--verify-private-browser")
        #else
            return false
        #endif
    }

    @ViewBuilder private func readChoices(_ reads: ReadStops) -> some View {
        let current = store.readStops
        if let check = reads.check {
            let available = reads.matches(current) && current?.check == check
            Section {
                Button(role: .destructive) {
                    store.confirmReadStop(reads)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: check.repo).fontWeight(.medium).foregroundStyle(.primary)
                        Text(verbatim: check.range).font(.subheadline).foregroundStyle(.secondary)
                        Label(available ? "Stop check" : "Check ended or changed", systemImage: "stop.circle")
                    }.padding(.vertical, 4)
                }.disabled(!available).accessibilityIdentifier("stop-public-check")
            } header: {
                Text("GitHub")
            } footer: {
                Text(
                    "Keeps saved questions and any commits already received. Future checks stay as scheduled."
                )
            }
        }
        if let browser = reads.browser {
            let available = reads.matches(current) && current?.browser == browser
            Section {
                Text(verbatim: browser.address).privacySensitive()
                if let due = browser.scheduledDate {
                    Text(due, format: .dateTime.month().day().hour().minute().timeZone())
                }
                if available {
                    if browserControlsAvailable {
                        Button("Open browser controls", systemImage: "macbook") {
                            select(.browserControls)
                        }
                    }
                    DisclosureGroup("Stop from your computer") {
                        Text("Use this job ID on the paired computer.")
                        Text(verbatim: browser.id.uuidString.lowercased()).font(.caption.monospaced())
                            .privacySensitive().textSelection(.enabled)
                    }
                } else {
                    Text("Browser job ended or changed")
                }
            } header: {
                Text("Browser on your computer")
            } footer: {
                if available && browserControlsAvailable {
                    Text(
                        "Opening controls won’t stop the browser. Check access there before requesting a stop."
                    )
                }
            }
        }
    }

    var body: some View {
        let live = store.channel.runningTasks
        NavigationStack {
            List {
                if !stopping {
                    let hasNewAnswers =
                        store.direction.map {
                            $0.id == choice.direction && $0.hasNewAnswers(in: store.channel)
                        } ?? false
                    Section {
                        Text(verbatim: choice.message).lineLimit(4)
                        Button(
                            choice.questions.isEmpty ? "Send as new question" : "Review as new question",
                            systemImage: choice.questions.isEmpty ? "arrow.up.circle" : "text.magnifyingglass"
                        ) {
                            select(.newQuestion)
                        }
                        if hasNewAnswers {
                            Button("Review with new answers", systemImage: "text.magnifyingglass") {
                                select(.reviewNewAnswers)
                            }.accessibilityIdentifier("review-new-answers")
                        }
                    } footer: {
                        if hasNewAnswers {
                            Text("New answers stay out of your question unless you review them.")
                        }
                    }
                }
                if !stopping, !choice.questions.isEmpty {
                    Section {
                        ForEach(choice.questions) { option in
                            DisclosureGroup {
                                Text(verbatim: option.combined).textSelection(.enabled)
                                Button("Update saved question", systemImage: "text.badge.plus") {
                                    select(.savedQuestion(option))
                                }
                                .accessibilityLabel(
                                    Text(verbatim: "Update saved question for " + option.source))
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: option.source).font(.footnote.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Text(verbatim: option.original.text).lineLimit(2)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            .privacySensitive()
                        }
                    } header: {
                        Text("Saved questions")
                    } footer: {
                        Text(
                            "Updating a question only changes its text on this iPhone. The check and running tasks continue unchanged."
                        )
                    }
                }
                if stopping, let reads = choice.reads {
                    readChoices(reads)
                }
                if !choice.options.isEmpty {
                    Section {
                        ForEach(choice.options) { task in
                            let current = live.contains(task)
                            let finished = !stopping && task.finishedRoute(in: store.channel) != nil
                            let reply = store.channel.reply(to: task.worker)
                            let occupied = !stopping && !reply.isEmpty
                            Button {
                                if occupied {
                                    combination = ThreadDraftPair(
                                        task: task, reply: reply, message: choice.message)
                                } else {
                                    select(finished ? .moveDraft(task) : .task(task))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(task.label).font(.subheadline.weight(.semibold)).foregroundStyle(
                                        .secondary)
                                    Text(verbatim: task.prompt).font(.body.weight(.medium))
                                    if let correction = task.correction {
                                        Label(correction, systemImage: "arrow.turn.down.right")
                                            .font(.subheadline)
                                    }
                                    if let source = task.source {
                                        Label(source, systemImage: "paperclip").font(.footnote)
                                    }
                                    if occupied && (current || finished)
                                        && store.channel.preparedFollowUps == nil
                                    {
                                        Label("Review both drafts", systemImage: "doc.on.doc")
                                            .font(.subheadline.weight(.medium))
                                    } else if finished && !occupied {
                                        Label(
                                            "Finished · Move draft to thread",
                                            systemImage: "arrow.turn.down.right"
                                        )
                                        .font(.subheadline.weight(.medium))
                                    } else if !current || occupied {
                                        Text(
                                            occupied
                                                ? "Draft waiting in this thread" : "Task ended or changed"
                                        )
                                        .font(.footnote.weight(.medium))
                                    } else {
                                        Label(
                                            stopping
                                                ? "Stop"
                                                : (task.source == nil && !task.hasAnswers
                                                    ? "Revise" : "Review and revise"),
                                            systemImage: stopping ? "stop.circle" : "arrowshape.turn.up.left"
                                        )
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(stopping ? Color.red : Color.accentColor)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(
                                (!current && !finished)
                                    || (occupied && store.channel.preparedFollowUps != nil)
                            )
                            .accessibilityHint(
                                occupied
                                    ? "Preview both drafts without sending."
                                    : finished ? "Opens the finished answer with your draft unsent." : "")
                        }
                    } header: {
                        Text(stopping ? "Stop one task" : "Reply to a task")
                    } footer: {
                        Text(
                            stopping
                                ? "Stops receiving that answer on this iPhone. Usage may still count."
                                : "Revising starts a new answer. Both requests may count toward usage. Moving a draft opens the finished answer without sending."
                        )
                    }
                }
            }
            .navigationDestination(item: $combination) { pair in
                List {
                    Section(pair.task.label) {
                        Text(verbatim: pair.task.prompt)
                    }
                    Section {
                        Text(verbatim: pair.combined).textSelection(.enabled)
                    } header: {
                        Text("Combined reply")
                    } footer: {
                        Text(
                            "Your channel message goes below the existing reply. You can edit both in the thread before sending."
                        )
                    }
                    if pair.destination(in: store.channel) != nil {
                        Button("Combine in thread", systemImage: "arrow.turn.down.right") {
                            select(.combine(pair))
                        }
                    } else {
                        Text("The task or a draft changed. Go back to check both drafts.")
                    }
                }
                .privacySensitive()
                .navigationTitle("Review drafts")
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationTitle(stopping ? "Which task?" : "Where should this go?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// Use the actual viewport, since a lazy stack can instantiate its last row
/// well before the reader reaches it. Avoid publishing every offset change.
struct FollowStream: ViewModifier {
    let scrollToEnd: () -> Void
    let assignment: UUID?
    let bytes: Int
    let running: Bool
    var followOnArrival: UUID? = nil
    @Binding var paused: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrolling = false
    @State private var showJump = false
    @State private var followingLatest = false
    @State private var dragStart: CGFloat?

    func body(content: Content) -> some View {
        let id = assignment
        let length = bytes
        let working = running
        return
            content
            .onScrollPhaseChange { _, phase, context in
                scrolling = phase != .idle
                let offset = context.geometry.contentOffset.y
                if phase == .tracking || (phase == .interacting && dragStart == nil) {
                    dragStart = offset
                } else if phase == .idle {
                    if working, let dragStart, offset < dragStart - 1 {
                        followingLatest = false
                        paused = true
                    }
                    dragStart = nil
                }
            }
            .onScrollGeometryChange(for: StreamViewport.self) { geometry in
                let height = geometry.contentSize.height
                return StreamViewport(
                    assignment: id, bytes: length, running: working, height: height,
                    remaining: height + geometry.contentInsets.bottom - geometry.contentOffset.y
                        - geometry.containerSize.height)
            } action: { before, after in
                if before.assignment != after.assignment || !working { followingLatest = false }
                let following =
                    working && !voiceOver && !paused
                    && (followingLatest || (id != nil && id == followOnArrival))
                let catchingUp =
                    following && !scrolling && !after.nearBottom
                    && (after.bytes > before.bytes || before.assignment != after.assignment)
                let follow =
                    !paused
                    && (catchingUp
                        || after.shouldFollow(from: before, scrolling: scrolling, voiceOver: voiceOver))
                if follow { scrollToEnd() }
                showJump = !following && !follow && !after.nearBottom
            }
            .overlay(alignment: .bottomTrailing) {
                if showJump && assignment != nil {
                    Button {
                        paused = false
                        showJump = false
                        followingLatest = running && !voiceOver
                        withAnimation(running || reduceMotion ? nil : .snappy) {
                            scrollToEnd()
                        }
                    } label: {
                        Image(systemName: "arrow.down")
                            .frame(minWidth: 44, minHeight: 44)
                    }.buttonStyle(.glass).buttonBorderShape(.circle)
                        .accessibilityLabel("Jump to latest")
                        .accessibilityIdentifier("jump-latest")
                        .padding(.trailing).padding(.bottom, 8)
                }
            }
    }
}

#if DEBUG || targetEnvironment(simulator)
    /// Opt-in device check. UIKit may refuse or revoke the brief extension.
    private struct FinishResponseButton: View {
        @EnvironmentObject private var store: Store
        @Environment(\.scenePhase) private var phase
        let route: WorkerRoute
        let worker: Worker
        private struct Choice {
            let single: ResponseWindow
            let pair: ResponseWindow?
        }
        @State private var confirming: Choice?
        @State private var requestingAlert = false

        var body: some View {
            if let active = store.responseWindow {
                if active.route.turn == route.turn && active.covers(worker) {
                    Button("Turn off extra time", systemImage: "hourglass") {
                        store.cancelWindow()
                    }.buttonStyle(.bordered)
                    if active.paired {
                        Text("Both replies share this time. Turning it off applies to both.")
                            .font(.footnote)
                    } else {
                        Text("iOS may pause this response when time runs out.").font(.footnote)
                    }
                    if !active.paired && store.channel.muteResults != true && store.channel.archived != true {
                        Toggle(
                            "Alert me if it finishes while I’m away",
                            isOn: Binding(
                                get: { store.windowAlert == active.id },
                                set: { value in
                                    requestingAlert = true
                                    Task {
                                        defer { requestingAlert = false }
                                        await store.setWindowAlert(value, for: active) {
                                            try await ReminderDelegate.requestDueAccess()
                                        }
                                    }
                                })
                        )
                        .disabled(requestingAlert)
                        .deferReminderNavigation(while: requestingAlert)
                        Text("One private alert for a result or a problem. Returning cancels it.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else if let window = ResponseWindow(route: route, worker: worker) {
                Button("Try to finish if I leave", systemImage: "hourglass") {
                    confirming = Choice(single: window, pair: window.includingReview(in: store.channel))
                }.buttonStyle(.bordered)
                    .deferReminderNavigation(while: confirming != nil)
                    .alert(
                        confirming?.pair == nil
                            ? "Allow extra time for this response?" : "Which replies can keep going?",
                        isPresented: Binding(
                            get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                        presenting: confirming
                    ) { choice in
                        if let pair = choice.pair {
                            Button("Both replies") { allow(pair) }
                            Button("Just this reply") { allow(choice.single) }
                        } else {
                            Button("Allow once") { allow(choice.single) }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { choice in
                        if choice.pair != nil {
                            Text(
                                "This reply and its independent review have started. This iPhone can briefly receive one or both on your ChatGPT plan. Other work pauses. No new requests or tools will start. Permission ends when you return or iOS stops it."
                            )
                        } else {
                            Text(
                                "This iPhone can keep receiving the current response briefly on your ChatGPT plan. Other tasks pause. No new requests or tools will start. iOS can stop it at any time. Returning to Blot ends this permission."
                            )
                        }
                    }
            }
        }

        private func allow(_ choice: ResponseWindow) {
            guard phase == .active else { return }
            let allowed = store.allowFinish(choice) { expire in
                let app = UIApplication.shared
                guard app.isProtectedDataAvailable else { return nil }
                let id = app.beginBackgroundTask(withName: "Finish response") {
                    MainActor.assumeIsolated { expire() }
                }
                guard id != .invalid else { return nil }
                return { app.endBackgroundTask(id) }
            }
            if !allowed { store.issue = "Extra time isn’t available. Keep Blot open to receive this answer." }
        }
    }
#endif
