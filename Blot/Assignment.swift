import AVFAudio
import NaturalLanguage
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Share the conversation clock. A separate periodic timeline per card can
// keep the compact navigation transition in a layout loop.
extension EnvironmentValues {
    @Entry var workStatusTick: Date = .distantPast
}

struct Assignment: View {
    @EnvironmentObject private var store: Store
    @Environment(\.workStatusTick) private var tick
    @Environment(\.dynamicTypeSize) private var typeSize
    var turn: Turn
    let composerStopWorker: UUID?
    let keep: (BriefItem) -> Void
    let followUp: (AnswerCapture) -> Void
    let remind: () -> Void
    let showSource: (ResultLink) -> Void
    let edit: (Worker) -> Void
    @Binding var expanded: Bool
    let showAnswer: (AttentionItem.Target, Bool) -> Void
    let reply: (Worker) -> Void
    @State private var example = false
    @State private var copying: Worker?
    @State private var deleting = false
    @State private var moving: ConversationMove?
    @State private var presentation: Presentation?
    @State private var stopping: AssignmentStop?
    @State private var stoppingWorkers: Set<UUID> = []
    @Environment(\.colorSchemeContrast) private var contrast
    private var running: Bool { turn.workers.contains { $0.phase == .running } }
    private var blocked: Bool { turn.needsDecision != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(turn.prompt).textSelection(.enabled).padding(.horizontal, 16).padding(.vertical, 12)
                .background(
                    Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 21)
                )
                .overlay {
                    if contrast == .increased {
                        RoundedRectangle(cornerRadius: 21).stroke(Color.primary.opacity(0.35), lineWidth: 1)
                    }
                }
                .padding(.leading, 34).frame(maxWidth: .infinity, alignment: .trailing)
            if !expanded {
                ForEach(turn.workers) { worker in
                    if worker.instructions.count > 1 {
                        latestReplyLink(worker)
                    }
                }
            }
            ForEach(Array((turn.workers.first?.references ?? []).enumerated()), id: \.element.id) {
                index, link in
                if let source = store.state.reviewed(link, in: store.channel.id) {
                    if link.formatSample == true {
                        DisclosureGroup(link.label(at: index)) {
                            Text(verbatim: source.excerpt).textSelection(.enabled)
                        }.font(.subheadline)
                    } else {
                        Button(link.label(at: index) + " · " + source.channelName, systemImage: "text.quote")
                        { showSource(link) }
                        .font(.subheadline)
                    }
                } else {
                    Text("Answer " + String(index + 1) + " unavailable").font(.subheadline).foregroundStyle(
                        .secondary)
                }
            }
            if let primary = turn.workers.first {
                if let file = primary.passage {
                    DisclosureGroup(file.name) { AttachmentContent(file: file) }.font(.subheadline)
                }
            }
            if let worker = turn.ordinaryAnswer {
                answer(worker)
                HStack(spacing: 8) {
                    actionsMenu
                    NavigationLink(value: Route.worker(route(for: worker))) {
                        Label("Open on its own page", systemImage: "arrow.up.right.square")
                            .labelStyle(.iconOnly)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("open-answer")
                }
                LivingDocumentLinks(turn: turn)
            } else {
                taskCard
            }
            if let primary = turn.workers.first, let part = store.investigationRecovery(primary) {
                InvestigationRetryButton(worker: primary, part: part, route: route(for: primary))
            }
            if let worker = turn.workers.first(where: { preferenceOffered(for: $0) }) {
                KeepPreference(route: route(for: worker), expanded: expanded)
            } else if let date = turn.suggestedDate, date > .now, !blocked, !running,
                turn.omitFromContext != true,
                turn.workers.allSatisfy({ DeviceCoverage($0)?.missing.isEmpty != false })
            {
                HStack {
                    Button(
                        "Track for " + date.formatted(date: .abbreviated, time: .shortened) + "?",
                        systemImage: "calendar.badge.plus"
                    ) {
                        keep(BriefItem(kind: .commitment, text: turn.prompt, source: turn.id, due: date))
                    }.multilineTextAlignment(.leading)
                    Spacer()
                    Button("Dismiss suggestion", systemImage: "xmark") { store.dismissFollowUp(turn.id) }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44).foregroundStyle(.secondary)
                }.font(.subheadline.weight(.medium))
            }
        }
        .deferReminderNavigation(
            while: stopping != nil || deleting || copying != nil || moving != nil || presentation != nil
        )
        .sheet(item: $presentation) { choice in
            switch choice {
            case .compare(let pair): DecisionDraft(pair: pair)
            case .read(let answer): ReadingSheet(answer: answer)
            }
        }
        .onChange(of: turn.workers.filter { $0.phase == .running }.map(\.generation)) { _, active in
            stoppingWorkers.formIntersection(active)
        }
        .sheet(item: $moving) { preview in
            MoveConversation(preview: preview)
        }
        .confirmationDialog(
            "Stop work on this request?",
            isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
            titleVisibility: .visible, presenting: stopping
        ) { scope in
            Button("Stop remaining tasks", role: .destructive) {
                if let workers = scope.remaining(in: store.channel) {
                    stoppingWorkers.formUnion(workers.map(\.generation))
                }
                store.stop(scope)
            }
            Button("Cancel", role: .cancel) {}
        } message: { scope in
            Text(
                "“" + scope.prompt + "”\n" + scope.names.joined(separator: " · ")
                    + "\nThis iPhone will stop receiving these answers. Partial text stays here. Requests may still count toward usage."
            )
        }
        .alert(
            "Edit as a new request?",
            isPresented: Binding(get: { copying != nil }, set: { if !$0 { copying = nil } }),
            presenting: copying
        ) { worker in
            Button("Copy to draft") { edit(worker) }
            Button("Cancel", role: .cancel) {}
        } message: { worker in
            Text(
                worker.deliveryNotice
                    + " Sending again uses your plan. Instructions and any attached text will be copied. Choose earlier answers and GitHub changes again if needed."
            )
        }
        .confirmDeletion(
            "Delete this request?", isPresented: $deleting, action: "Delete request",
            message:
                "This stops its tasks and linked requests, and removes its answers, evidence, reply drafts and reminder from this iPhone. Other messages, saved brief entries, preferences and data already sent to services remain."
        ) {
            _ = store.erase(.request(turn.id), in: store.channel.id)
        }
        .alert("Fictional evidence", isPresented: $example) {
            Button("Done") {}
        } message: {
            Text("Friday · iOS checkout now selects a plan on the first tap. Trial counts unavailable.")
        }
    }

    private func latestReplyLink(_ worker: Worker) -> some View {
        let latest = worker.latestCorrection ?? "Continue from here"
        return NavigationLink(value: Route.worker(route(for: worker))) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "arrow.turn.down.right").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if turn.workers.count > 1 {
                        Text(worker.title).font(.caption.weight(.semibold))
                    }
                    Text(verbatim: latest).lineLimit(2)
                }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Latest reply to " + worker.title + ". " + latest)
        .accessibilityHint("Open worker thread")
        .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 34)
        .padding(.top, -12)
    }

    private enum Presentation: Identifiable {
        case compare(AnswerPair)
        case read(SpokenAnswer)

        var id: UUID {
            switch self {
            case .compare(let pair): pair.id
            case .read(let answer): answer.id
            }
        }
    }

    private func route(for worker: Worker) -> WorkerRoute {
        WorkerRoute(channel: store.channel.id, turn: turn.id, worker: worker.id)
    }

    private func preferenceOffered(for worker: Worker) -> Bool {
        guard turn.omitFromContext != true, worker.instructions.count > 1,
            let review = store.preferenceReview(route(for: worker))
        else { return false }
        return review.source == turn.id
            || review.correction != review.previous
                && (expanded || review.suggestsStyle)
    }

    private func canRetry(_ worker: Worker) -> Bool {
        worker.canRetry && store.canRequest && !store.tour
    }

    private func canContinue(_ worker: Worker) -> Bool {
        canRetry(worker) && worker.canContinueAnswer && store.channel.archived != true
            && !store.sourceTour && store.channel.reply(to: worker.id).isEmpty
    }

    private func resolveButton(_ worker: Worker) -> some View {
        Button(
            store.tour
                ? "Use current findings" : (worker.answer.isEmpty ? "Close request" : "Keep partial")
        ) {
            store.resolve(worker, in: turn.id)
        }
        .accessibilityHint("Resolve " + worker.title + " without sending another request")
    }

    private func trackedAnswer<Content: View>(_ worker: Worker, content: () -> Content) -> some View {
        let target = AttentionItem.Target.active(route(for: worker), generation: worker.generation)
        return content()
            .onScrollVisibilityChange(threshold: 0.01) { showAnswer(target, $0) }
            .onDisappear { showAnswer(target, false) }
            .id(target)
    }

    private func answer(_ worker: Worker) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                if let profile = worker.specialist {
                    SpecialistInk(id: profile.id)
                    Text(profile.name).bold()
                } else {
                    Ink(finished: worker.phase == .finished)
                    Text(worker.role == nil ? "Blot" : worker.title).bold()
                }
            }.font(.subheadline).accessibilityAddTraits(.isHeader)
            trackedAnswer(worker) { ResultText(worker: worker, text: worker.answer) }
            if !worker.coverage.isEmpty {
                Text(worker.coverage).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var statusLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    private var taskCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusLayout {
                Group {
                    let status = WorkStatus(
                        turn: turn, now: max(tick, .now), stoppingWorkers: stoppingWorkers,
                        canRecover: store.canRequest && !store.tour)
                    Button {
                        expanded.toggle()
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            WorkStatusLine(status: status)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down").font(.caption.bold())
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("assignment")
                    .accessibilityLabel(
                        status.voiceOverLabel(
                            assignment: turn.prompt, action: expanded ? "Hide evidence" : "Show evidence")
                    )
                    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                }
                HStack(spacing: 8) {
                    if turn.workers.count == 1, let worker = turn.workers.first, worker.canStop,
                        worker.id != composerStopWorker
                    {
                        let waiting = stoppingWorkers.contains(worker.generation)
                        Button {
                            stoppingWorkers.insert(worker.generation)
                            store.stop(worker)
                        } label: {
                            Image(systemName: "stop.fill")
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .disabled(waiting)
                        .accessibilityLabel((waiting ? "Stopping " : "Stop ") + worker.title)
                        .accessibilityIdentifier("working-stop")
                    }
                    actionsMenu
                }
            }
            ForEach(expanded ? turn.workers : Array(turn.workers.filter { !$0.answer.isEmpty }.prefix(1))) {
                worker in
                let pair = worker.completedDeviceRetry
                if let pair {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pair.earlier.name + " · Earlier").font(.subheadline.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: pair.text).lineSpacing(3).textSelection(.enabled)
                    }
                } else if worker.activeDeviceRetry != nil, let earlier = worker.previous.last {
                    DisclosureGroup("Earlier answer") { Text(earlier).textSelection(.enabled) }
                        .font(.subheadline)
                }
                if !worker.answer.isEmpty {
                    if expanded && turn.workers.count > 1 {
                        Text(worker.title).font(.subheadline.weight(.semibold))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if let pair {
                            Text(pair.latest.name + " · Now checked").font(.subheadline.bold())
                                .accessibilityAddTraits(.isHeader)
                        }
                        trackedAnswer(worker) {
                            EvidenceFinding(
                                worker: worker, linked: expanded && !store.tour,
                                compact: !expanded && worker.phase != .running
                                    && DeviceCoverage(worker) == nil)
                        }
                    }
                }
                if expanded {
                    EvidenceSources(worker: worker, tour: store.tour, showExample: { example = true })
                }
            }
            MissingCoverage(summary: WorkStatus.missingCoverageSummary(for: turn))
            nextStep
            if expanded {
                ForEach(turn.workers) { worker in
                    Divider()
                    workerRow(worker)
                    if worker.canHandOffToOpenAI,
                        !store.tour, !store.sourceTour,
                        let computers = store.computers
                    {
                        KeepGoingHandoffButton(computers: computers) {
                            computers.requestHandoff(worker: worker.id, in: store.channel.id)
                        }
                    }
                }
                if running && !store.tour && !store.sourceTour {
                    ResultAlertButton(turn: turn)
                }
                LivingDocumentLinks(turn: turn)
                DisclosureGroup("How this was made") {
                    ForEach(turn.workers) { worker in
                        if turn.workers.count > 1 { Text(worker.title).font(.subheadline.bold()) }
                        WorkProvenance(worker: worker, includePast: true)
                    }
                }.font(.subheadline)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.primary.opacity(contrast == .increased ? 0.55 : 0.17))
                .frame(width: 1).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var nextStep: some View {
        if let worker = turn.needsDecision {
            Group {
                if worker.phase == .blocked, let query = worker.pendingTool?.query,
                    store.channel.archived != true, !store.identityMismatch
                {
                    DeviceDataConsentCard(route: route(for: worker), worker: worker, query: query)
                } else if worker.pendingTool != nil || worker.pageRequest != nil,
                    store.channel.archived != true, !store.identityMismatch
                {
                    NavigationLink(value: Route.worker(route(for: worker))) {
                        Label("Open thread", systemImage: "arrow.turn.down.right")
                    }
                    .accessibilityHint("Review the request from " + worker.title)
                } else if worker.isPlanPaused && !canRetry(worker) {
                    planRecoveryStep(worker)
                } else if canRetry(worker) {
                    recoveryButton(worker)
                } else if worker.lostAccess != nil, worker.phase == .blocked {
                    NavigationLink(value: Route.worker(route(for: worker))) {
                        Label("Reconnect", systemImage: "arrow.turn.down.right")
                    }
                    .accessibilityHint("Reconnect " + (worker.lostAccess ?? worker.title))
                } else {
                    resolveButton(worker)
                }
            }.buttonStyle(.bordered)
        } else if let worker = turn.workers.first(where: { $0.phase == .stopped && canRetry($0) }) {
            recoveryButton(worker).buttonStyle(.bordered)
        } else if let worker = turn.workers.first(where: { !$0.deviceGaps.isEmpty }),
            !store.tour, !store.sourceTour, store.channel.archived != true
        {
            ForEach(worker.deviceGaps, id: \.self) { kind in
                Button("Check " + kind.name) {
                    store.checkMissing(kind, for: worker, at: route(for: worker))
                }
                .font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .buttonStyle(.bordered).controlSize(.large).disabled(!store.canRequest)
                .accessibilityIdentifier("check-" + kind.rawValue)
            }
        } else if turn.workers.count == 1, let worker = turn.workers.first, worker.stoppedOnRequest,
            worker.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, worker.evidence.isEmpty,
            canRetry(worker)
        {
            retryButton(worker).buttonStyle(.bordered).controlSize(.large)
        } else if turn.canWeighAnswers, !store.tour, !store.sourceTour, store.channel.acceptsShare {
            Button("Weigh both answers…", systemImage: "arrow.triangle.merge") {
                if let current = store.answerPair(turn.id) {
                    presentation = .compare(current)
                } else {
                    store.issue = "Check your draft and the latest answers before comparing."
                }
            }
            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            .accessibilityHint("Review both excerpts and prepare a question without sending.")
            .accessibilityIdentifier("weigh-answers")
        }
    }

    private func workerRow(_ worker: Worker) -> some View {
        let waitingForStop = stoppingWorkers.contains(worker.generation)
        return HStack(spacing: 10) {
            NavigationLink(value: Route.worker(route(for: worker))) {
                HStack(spacing: 6) {
                    Text(worker.title).fontWeight(.medium)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.bold())
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Open worker thread")
            .accessibilityIdentifier("thread-" + worker.title)
            if worker.canStop, turn.workers.count > 1 {
                Button {
                    stoppingWorkers.insert(worker.generation)
                    store.stop(worker)
                } label: {
                    Label(waitingForStop ? "Stopping…" : "Stop", systemImage: "stop.fill")
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.disabled(waitingForStop)
                    .accessibilityLabel((waitingForStop ? "Stopping " : "Stop ") + worker.title)
            }
        }.font(.subheadline)
    }

    private var actionsMenu: some View {
        Menu {
            ForEach(turn.workers) { worker in
                if turn.workers.count > 1 {
                    Section(worker.title) { workerActions(worker) }
                } else {
                    workerActions(worker)
                }
            }
            if let worker = turn.needsDecision,
                canRetry(worker)
                    || worker.pendingTool != nil || worker.pageRequest != nil
            {
                resolveButton(worker)
            }
            if let scope = AssignmentStop(channel: store.channel.id, turn: turn) {
                Button("Stop all on this request", systemImage: "stop.circle") { stopping = scope }
                    .accessibilityHint("Review which tasks will stop")
            }
            if !running && !blocked {
                Button("Remind me", systemImage: "bell", action: remind)
                    .accessibilityIdentifier("reminder")
            }
            if !store.tour {
                Button("Remember this", systemImage: "bookmark") {
                    keep(BriefItem(kind: .fact, text: turn.prompt, source: turn.id))
                }
            }
            if !store.tour { moreMenu }
        } label: {
            Image(systemName: "ellipsis").dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(turn.ordinaryAnswer == nil ? "Assignment actions" : "Answer actions")
        .accessibilityIdentifier(turn.ordinaryAnswer == nil ? "assignment-menu" : "answer-menu")
    }

    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis.circle") {
            ForEach(turn.workers) { worker in
                if turn.workers.count > 1 {
                    Section(worker.title) { moreWorkerActions(worker) }
                } else {
                    moreWorkerActions(worker)
                }
            }
            if !store.sourceTour, turn.ordinaryAnswer != nil {
                Button("Move to a new channel", systemImage: "rectangle.stack.badge.plus") {
                    moving = ConversationMove(store.state, startingAt: turn.id)
                    if moving == nil {
                        store.issue =
                            "This exchange has linked work, sources or a reply draft. Keep it here to preserve those connections."
                    }
                }.accessibilityIdentifier("move-conversation")
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
        }
    }

    @ViewBuilder private func workerActions(_ worker: Worker) -> some View {
        replyButton(worker)
        if !worker.answer.isEmpty {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.setItems(
                    [[UTType.utf8PlainText.identifier: worker.answer]], options: [.localOnly: true])
            }.accessibilityLabel("Copy answer")
        }
        if !store.tour, !store.identityMismatch,
            let spoken = SpokenAnswer(route(for: worker), in: store.channel)
        {
            Button("Read aloud", systemImage: "speaker.wave.2") { presentation = .read(spoken) }
                .accessibilityHint("Plays this answer using iPhone speech")
        }
        if canRetry(worker), turn.needsDecision?.id != worker.id, worker.phase != .stopped {
            retryButton(worker)
        }
    }

    @ViewBuilder private func planRecoveryStep(_ worker: Worker) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let retryAfter = store.state.planRetryAfter, retryAfter > .now {
                TimelineView(.explicit([Date.now, retryAfter])) { context in
                    if context.date < retryAfter {
                        let time = retryAfter.formatted(
                            date: Calendar.current.isDateInToday(retryAfter) ? .omitted : .abbreviated,
                            time: .shortened)
                        Label("Try again after " + time, systemImage: "clock")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .accessibilityIdentifier("worker-retry-after")
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { planRecoveryButtons(worker) }
                VStack(alignment: .leading, spacing: 8) { planRecoveryButtons(worker) }
            }
        }
    }

    @ViewBuilder private func planRecoveryButtons(_ worker: Worker) -> some View {
        if store.state.requestPause == .limit && !store.testServerMode {
            Link("Manage usage", destination: PlanPause.usage)
        }
        if !worker.answer.isEmpty || store.testServerMode || store.state.requestPause != .limit {
            resolveButton(worker)
        }
    }

    @ViewBuilder private func recoveryButton(_ worker: Worker) -> some View {
        if canContinue(worker) {
            Button("Resume", systemImage: "arrow.right.circle") {
                store.reviewContinuation(worker, at: route(for: worker))
            }
            .accessibilityIdentifier("resume-work")
            .accessibilityHint("Review the partial answer before resuming " + worker.title)
        } else {
            retryButton(worker)
        }
    }

    @ViewBuilder private func moreWorkerActions(_ worker: Worker) -> some View {
        if !store.tour, worker.phase == .finished, let answer = worker.savedAnswers.first,
            let selection = AnswerCapture(route: route(for: worker), answer: answer)
        {
            KeepUpdatedButton(route: selection.route)
            Button("Make a follow-up", systemImage: "calendar.badge.plus") { followUp(selection) }
        }
        if worker.phase != .running && !store.tour {
            Button("Edit a copy", systemImage: "square.and.pencil") { copying = worker }
        }
    }

    private func retryButton(_ worker: Worker) -> some View {
        Button("Try again", systemImage: "arrow.clockwise") { store.reviewRetry(worker, in: turn.id) }
            .accessibilityIdentifier("try-again")
            .accessibilityHint("Review a new request for " + worker.title)
    }

    private func replyButton(_ worker: Worker) -> some View {
        let resume = store.channel.parkedDrafts?[worker.id] != nil
        let title = (resume ? "Resume draft for " : "Reply to ") + worker.title
        let short = turn.workers.count > 1 ? title : (resume ? "Resume draft" : "Reply")
        return Button(short, systemImage: "arrowshape.turn.up.left") { reply(worker) }
            .accessibilityLabel(title)
            .accessibilityIdentifier("reply-" + worker.title)
    }
}

struct InvestigationRetryButton: View {
    @EnvironmentObject private var store: Store
    let worker: Worker
    let part: InvestigationRecovery
    let route: WorkerRoute
    private var action: String {
        part == .modelSynthesis && worker.investigation?.modelAttempted == false
            ? "Update ChatGPT answer" : part.action
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(
                part == .modelSynthesis
                    ? "Sends the saved question and findings to ChatGPT again. Blot won’t contact GitHub."
                    : "Retries only the missing GitHub read. Nothing is sent to ChatGPT."
            )
            .font(.footnote).foregroundStyle(.secondary)
            Button(action, systemImage: "arrow.clockwise") {
                do { try store.retryInvestigation(worker, at: route) } catch {
                    store.issue = error.localizedDescription
                }
            }
            .buttonStyle(.bordered)
        }
        .accessibilityElement(children: .contain)
    }
}

struct KeepPreference: View {
    @EnvironmentObject private var store: Store
    let route: WorkerRoute
    let expanded: Bool
    @State private var reviewing: PreferenceReview?
    @State private var applied: PreferenceReview?
    @State private var saved = ""
    @State private var skipped: UUID?

    var body: some View {
        if let review = store.preferenceReview(route) {
            if let applied, applied.generation == review.generation,
                applied.owner == review.owner, applied.identity == review.identity,
                review.source == route.turn, review.previous == saved
            {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Saved in " + review.name, systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: saved).font(.subheadline)
                    Text(WritingPreference.scope(review.name) + " " + WritingPreference.limit)
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Undo") {
                        do {
                            try store.changePreference(applied, text: saved, undo: true)
                            self.applied = nil
                            skipped = review.id
                        } catch { store.issue = error.localizedDescription }
                    }.frame(minHeight: 44)
                }.accessibilityElement(children: .contain)
            } else if review.correction != review.previous,
                expanded || (review.source != route.turn && review.suggestsStyle && skipped != review.id)
            {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { offer(review) }
                    VStack(alignment: .leading, spacing: 0) { offer(review) }
                }
                .sheet(item: $reviewing) { draft in
                    PreferenceEditor(review: draft) { text in
                        skipped = draft.id
                        if let text {
                            saved = text
                            applied = draft
                        }
                    }
                }
                .deferReminderNavigation(while: reviewing != nil)
            }
        }
    }

    @ViewBuilder private func offer(_ review: PreferenceReview) -> some View {
        Button {
            reviewing = review
        } label: {
            Label(
                expanded ? "Keep as writing preference" : "Keep this format in " + review.name,
                systemImage: "bookmark"
            )
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.leading).frame(minHeight: 44)
        }
        .accessibilityHint("Review and edit before saving.")
        if !expanded {
            Button("Just this time") { skipped = review.id }
                .font(.subheadline).frame(minHeight: 44)
                .accessibilityHint("Keeps this correction for this answer only.")
        }
    }
}

private struct PreferenceEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let review: PreferenceReview
    let finish: (String?) -> Void
    @State private var proposed: String
    @State private var issue: String?

    init(review: PreferenceReview, finish: @escaping (String?) -> Void) {
        self.review = review
        self.finish = finish
        _proposed = State(initialValue: review.correction)
    }

    var body: some View {
        let value = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            Form {
                if !review.previous.isEmpty {
                    Section("Current preference") {
                        Text(verbatim: review.previous).textSelection(.enabled)
                    }
                }
                Section {
                    TextField("Writing preference", text: $proposed, axis: .vertical)
                        .lineLimit(2...10)
                } header: {
                    Text("For " + review.name)
                } footer: {
                    Text(
                        WritingPreference.scope(review.name)
                            + " Blot includes this writing preference in future messages to OpenAI in this channel. It grants no access or permission to act."
                    )
                }
                if WritingPreference.action(in: value) != nil {
                    Label(WritingPreference.rejected, systemImage: "hand.raised")
                        .foregroundStyle(.secondary)
                }
                if store.tour {
                    Text("Tour preview. Nothing leaves this iPhone or is stored.")
                        .accessibilityIdentifier("preview-only")
                }
                if let issue {
                    Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                }
                Button("Just this time") {
                    finish(nil)
                    dismiss()
                }
            }
            .navigationTitle("Writing preference")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(review.previous.isEmpty ? "Save" : "Replace") {
                        do {
                            try store.changePreference(review, text: value)
                            finish(value)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }.disabled(
                        value.isEmpty || value == review.previous
                            || WritingPreference.action(in: value) != nil)
                }
            }
        }
    }
}

struct BrowserImage: View {
    let frame: BrowserViewport
    @State private var expanded = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let image = UIImage(data: frame.png) {
            Button {
                expanded = true
            } label: {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).stroke(
                            contrast == .increased
                                ? Color.primary.opacity(0.45) : Color.secondary.opacity(0.25))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Enlarge saved browser image")
            .sheet(isPresented: $expanded) {
                NavigationStack {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image).resizable().frame(width: 1280, height: 900)
                            .accessibilityLabel("Saved browser image")
                    }
                    .navigationTitle("Saved image")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { expanded = false }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    frame.captured, format: .dateTime.year().month().day().hour().minute().second().timeZone()
                )
                Text(
                    frame.offset == nil
                        ? "First screen only · Image stays out of your message"
                        : "Browser image · Stays out of your message")
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct AttachmentContent: View {
    let file: Passage
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let link = file.comparisonLink {
                Link("Open source page", destination: link)
                Text("Unverified copies. Only the text below is included. Images stay on this device.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if file.textComparison == true {
                Text(
                    "Two saved texts. Recent conversation stays out. Your enabled brief and writing preferences still apply."
                )
                .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if file.dayPlan == true {
                Text(
                    file.timeOnlyPlan == true
                        ? "This copy includes private times. Blot skips automatic channel context for this task. Check dates and anything you add before sending."
                        : "Saved copy. Check the dates before sending. Changes to the originals won’t appear here."
                )
                .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if let docs = file.documentation {
                if let link = docs.link { Link(docs.address, destination: link) }
                Text(docs.fetched, format: .dateTime.year().month().day().hour().minute().timeZone())
                Text(
                    docs.partial
                        ? "OpenAI Docs · " + docs.scope + ". The rest of this page is omitted."
                        : "OpenAI Docs · Page text"
                )
                .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if let photo = file.cameraImage {
                if let image = UIImage(data: photo.jpeg) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.25)) }
                        .accessibilityLabel("Attached camera photo")
                }
                Text("Photo downscaled and location metadata removed. Sent to OpenAI with your message.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if !file.text.isEmpty {
                    Divider()
                    Text("Recognized text (on-device). Check names and numbers.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if file.photoText == true {
                Text("Text only. Photo recognition can misread numbers and layout.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if file.pdfPages != nil {
                Text("Text only. Check tables and reading order against the original PDF.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if let source = file.source {
                if source.nearby == true {
                    Text(verbatim: file.text).textSelection(.enabled)
                    Divider()
                }
                if !source.title.isEmpty { Text(verbatim: source.title).font(.headline) }
                if let link = source.link { Link(source.address, destination: link) }
                if let frame = source.viewport {
                    BrowserImage(frame: frame)
                }
                Text("Page fetched").font(.caption).foregroundStyle(.secondary)
                Text(source.fetched, format: .dateTime.year().month().day().hour().minute().timeZone())
                Text(
                    source.nearby == true
                        ? "Text near your chosen screen may extend beyond the image. The image stays out of your message. The excerpt is unverified."
                        : source.truncated
                            ? "Imported, unverified excerpt. The text was cut short. Scripts and linked resources were excluded."
                            : "Imported, unverified snapshot. Scripts and linked resources were excluded."
                )
                .font(.subheadline).foregroundStyle(.secondary)
                Divider()
            }
            if file.source?.nearby != true && !file.text.isEmpty {
                Text(verbatim: file.text).textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SnapshotComparisonView: View {
    let saved: Passage
    let incoming: Passage
    let comparison: PageComparison

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(comparison.summary, systemImage: "doc.on.doc").font(.headline)
            if let previous = saved.source, let current = incoming.source {
                Text("Saved copy · " + previous.fetched.formatted())
                Text("Incoming copy · " + current.fetched.formatted())
                if previous.fetched >= current.fetched {
                    Text("The incoming copy has the same or an earlier timestamp.")
                        .font(.subheadline.weight(.medium))
                }
            }
            if let title = comparison.title { difference(title, label: "Title") }
            if let body = comparison.body { difference(body, label: "First text difference") }
            Text(
                comparison.partial
                    ? "At least one copy was cut short. Only the captured title and text are compared."
                    : "Compared the captured title and text on this iPhone. Images and live content are excluded."
            )
            .font(.footnote).foregroundStyle(.secondary)
            DisclosureGroup("Read saved copy") {
                AttachmentContent(file: saved).padding(.top, 10)
            }
        }
        .font(.subheadline)
        .padding(16)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func difference(_ change: PageComparison.Change, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold))
            Text("Saved").font(.caption).foregroundStyle(.secondary)
            Text(verbatim: change.before.isEmpty ? "Empty" : change.before)
            Text("Incoming").font(.caption).foregroundStyle(.secondary)
            Text(verbatim: change.after.isEmpty ? "Empty" : change.after)
        }.textSelection(.enabled)
    }
}

private struct PageQuestionReview: View {
    @EnvironmentObject private var store: Store
    let review: PageReview
    let saved: Passage
    let original: SavedDraft?
    let close: () -> Void
    @State private var useOriginal = true
    private enum Selection: String, CaseIterable {
        case first = "First difference"
        case phrase = "Around a phrase"
        case full = "All captured text"
    }
    @State private var selection = Selection.first
    @State private var phrase = ""
    @State private var savedMatch = 1
    @State private var incomingMatch = 1
    @State private var problem: String?

    private var scope: PageQuestion.Scope {
        switch selection {
        case .first: .first
        case .full: .full
        case .phrase: .phrase(phrase, saved: savedMatch, incoming: incomingMatch)
        }
    }

    @ViewBuilder private func occurrence(_ name: String, count: Int, number: Binding<Int>) -> some View {
        if count > 1 {
            Stepper(value: number, in: 1...count) {
                Text(name + " · " + String(number.wrappedValue) + " of " + String(count))
            }
            .accessibilityLabel(name + " match")
            .accessibilityValue(String(number.wrappedValue) + " of " + String(count))
        }
    }

    var body: some View {
        let saving = store.draftToSave(in: review.id)
        let selected = useOriginal ? original : nil
        let canPrepare =
            (store.channel.emptyComposer || saving != nil)
            && store.channel.archived != true && store.pageReview == review
            && store.channel.comparisonPage == saved
        let result = Result { try PageQuestion(review: review, saved: saved, scope: scope) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Question in " + store.channel.name).font(.headline)
                if original != nil {
                    Picker("Question", selection: $useOriginal) {
                        Text("Saved question").tag(true)
                        Text("General comparison").tag(false)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("comparison-question")
                }
                Text(verbatim: selected?.text ?? PageQuestion.question)
                    .privacySensitive()
                Picker("Include", selection: $selection) {
                    ForEach(Selection.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("page-comparison-scope")
                if selection == .phrase {
                    TextField(
                        "Find in both copies",
                        text: Binding(
                            get: { phrase },
                            set: {
                                phrase = $0
                                savedMatch = 1
                                incomingMatch = 1
                            })
                    )
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .accessibilityIdentifier("page-comparison-phrase")
                    Text(
                        "Search page text on this iPhone. The attachment includes your phrase, both titles and a passage around each selected match."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if case .success(let question) = result, let matches = question.matches {
                        occurrence("Saved", count: matches.saved, number: $savedMatch)
                        occurrence("Incoming", count: matches.incoming, number: $incomingMatch)
                    }
                } else {
                    Text(
                        selection == .full
                            ? "Review both copies below. Captures may be incomplete."
                            : "Only the titles and the first text difference, if any, are included."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Divider()
                switch result {
                case .success(let question):
                    AttachmentContent(file: question.file)
                case .failure(let error):
                    Text(error.localizedDescription).font(.callout)
                }
            }.padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Ask about changes")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if case .success(let question) = result {
                VStack(spacing: 10) {
                    if let selected, store.channel.snapshotQuestion != selected {
                        Text("The saved question changed. Open the page again to review it.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if canPrepare {
                        Text("Both copies stay here. You can edit the question before sending to OpenAI.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button {
                            do {
                                try store.preparePageQuestion(question, resuming: selected, saving: saving)
                                close()
                            } catch { problem = error.localizedDescription }
                        } label: {
                            Text(saving == nil ? "Prepare draft" : "Save draft and prepare")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.glassProminent)
                            .accessibilityIdentifier("prepare-page-question")
                    } else {
                        Text("Check that the channel is active and finish the current draft first.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity).padding().background(.bar)
            }
        }
        .alert(
            "Draft unchanged",
            isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }
}

struct PageReviewSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let review: PageReview
    @State private var problem: String?
    @State private var discarding = false
    @State private var keeping = false
    @State private var replacing: Passage?
    @State private var useNearby = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var attachment: Passage {
        if useNearby, let excerpt = review.nearby { return excerpt }
        return review.file
    }

    private var textPicker: some View {
        Picker("Text to attach", selection: $useNearby) {
            Text("Page text").tag(false)
            Text("Excerpt").tag(true)
        }
        .accessibilityIdentifier("page-text-choice")
    }

    @ViewBuilder private var textChoice: some View {
        if review.nearby != nil {
            if typeSize.isAccessibilitySize {
                textPicker.pickerStyle(.menu)
            } else {
                textPicker.pickerStyle(.segmented)
            }
            Text(
                useNearby
                    ? "Attaching this excerpt keeps the source details and removes the rest of the page from this review."
                    : "Choose Excerpt to attach only the text near your selected screen."
            )
            .font(.footnote).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(
                        "Saved in " + store.channel.name
                            + ". Attach to include the source and page text when you send your message to OpenAI."
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                    textChoice
                    if store.pageReview == review, let question = store.channel.snapshotQuestion {
                        let saving = store.draftToSave(in: review.id)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Saved question").font(.subheadline.weight(.medium))
                            Text(verbatim: question.text)
                            Button {
                                finish(.resume(question, saving: saving))
                            } label: {
                                Label("Attach to saved question", systemImage: "text.bubble")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.glass)
                            .disabled(!store.canAttachPage || (saving == nil && !store.channel.emptyComposer))
                            .accessibilityIdentifier("resume-page-question")
                            if saving != nil {
                                Text("Your current draft will move to Saved Drafts.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !useNearby { comparisonActions }
                    Divider()
                    AttachmentContent(file: attachment)

                }.padding()
            }
            .navigationTitle("Review page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Discard saved page", systemImage: "trash", role: .destructive) {
                        discarding = true
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if store.canReplaceLink(with: review) {
                        let draft = store.channel.draft
                        Button("Replace link") { finish(.replaceLink(draft: draft)) }
                            .accessibilityHint(
                                "Use the selected text and source in your draft. Nothing is sent."
                            )
                            .accessibilityIdentifier("replace-page-link")
                    } else {
                        Button(useNearby ? "Attach excerpt" : "Attach") { finish(.attach) }
                            .disabled(!store.canAttachPage || store.pageReview != review)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !store.canAttachPage {
                    Text(
                        store.canReplaceLink(with: review)
                            ? "Replace the link in your draft with the selected text and its source. Your question stays in place."
                            : "Finish the current reply or remove its attachment to add this page."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding().background(.bar)
                }
            }
            .confirmationDialog(
                "Discard this copy? The original stays in Files or on the host.", isPresented: $discarding,
                titleVisibility: .visible
            ) {
                Button("Discard page", role: .destructive) { finish(.discard) }
            }
            .alert(
                "Page review",
                isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
            ) {
                Button("OK") { problem = nil }
            } message: {
                Text(problem ?? "")
            }
            .onChange(of: store.pageReview) { _, current in
                if current != review { dismiss() }
            }
        }
    }

    @ViewBuilder private var comparisonActions: some View {
        if let saved = store.channel.comparisonPage, store.pageReview == review,
            let comparison = PageComparison(saved: saved, incoming: review.file)
        {
            SnapshotComparisonView(saved: saved, incoming: review.file, comparison: comparison)
            if comparison.title != nil || comparison.body != nil {
                NavigationLink {
                    PageQuestionReview(
                        review: review, saved: saved, original: store.channel.snapshotQuestion
                    ) { dismiss() }
                } label: {
                    Label("Ask about changes", systemImage: "text.bubble")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("ask-page-changes")
            }
        }
        Button("Keep for comparison", systemImage: "bookmark") {
            replacing = store.channel.comparisonPage
            keeping = true
        }
        .disabled(store.pageReview != review)
        .accessibilityIdentifier("keep-page-comparison")
        .confirmationDialog(
            "Keep this page in this channel?", isPresented: $keeping,
            titleVisibility: .visible
        ) {
            Button(replacing == nil ? "Keep page" : "Replace saved page") {
                finish(.keep(replacing: replacing))
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let previous = replacing?.source {
                Text(
                    "This replaces the saved copy of " + previous.address + " from "
                        + previous.fetched.formatted() + ". Nothing is attached or sent.")
            } else {
                Text(
                    "Save the text, source and any image on this iPhone. Blot compares the next copy of this address here. Nothing is attached or sent."
                )
            }
        }
    }

    private func finish(_ choice: Store.SnapshotChoice) {
        do {
            try store.finishSnapshot(review, choice: choice, useNearby: useNearby)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

/// Capture the actual answer at the tap. Never substitute a newer reply.
struct ReadAnswerButton: View {
    @EnvironmentObject private var store: Store
    let route: WorkerRoute
    @State private var answer: SpokenAnswer?

    var body: some View {
        if !store.tour, !store.identityMismatch, let current = SpokenAnswer(route, in: store.channel) {
            Button {
                answer = current
            } label: {
                Label("Read aloud", systemImage: "speaker.wave.2")
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityHint("Plays this answer using iPhone speech")
            .sheet(item: $answer) { ReadingSheet(answer: $0) }
            .deferReminderNavigation(while: answer != nil)
        }
    }
}

private struct ReadingSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var player = AnswerSpeech()
    let answer: SpokenAnswer

    private var current: Bool {
        !store.identityMismatch && answer.isCurrent(in: store.channel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: answer.text)
                    .font(.body).lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
            }
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 10) {
                    if player.unavailable {
                        Text("No suitable voice is available. Check your voice settings in Accessibility.")
                            .font(.subheadline)
                    } else {
                        ProgressView(value: player.position)
                            .accessibilityLabel("Reading progress").tint(.primary)
                        HStack(spacing: 20) {
                            Image(systemName: "waveform")
                                .symbolEffect(
                                    .variableColor.iterative, isActive: player.playing && !reduceMotion
                                )
                                .accessibilityHidden(true)
                            Button(player.action, systemImage: player.playing ? "pause.fill" : "play.fill") {
                                if current && phase == .active { player.toggle(answer.text) }
                            }
                            .buttonStyle(.glassProminent).controlSize(.large)
                            Spacer(minLength: 0)
                            Button("Stop", systemImage: "stop.fill") {
                                player.stop()
                                dismiss()
                            }.buttonStyle(.glass).controlSize(.large).labelStyle(.iconOnly)
                        }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
            }
            .navigationTitle("Read aloud").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        player.stop()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            guard current, phase == .active else {
                dismiss()
                return
            }
            NotificationCenter.default.post(name: .blotWillSpeak, object: nil)
            player.toggle(answer.text)
        }
        .onDisappear { player.stop() }
        .onChange(of: current) { _, valid in
            if !valid {
                player.stop()
                dismiss()
            }
        }
        .onChange(of: phase) { _, value in
            if value != .active { player.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            player.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) {
            note in
            guard let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            else { return }
            player.stop()
        }
    }
}

@MainActor
private final class AnswerSpeech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var playing = false
    @Published private(set) var position = 0.0
    @Published private(set) var unavailable = false
    private let synthesizer = AVSpeechSynthesizer()
    private var reading: AVSpeechUtterance?
    private var length = 1
    var action: String {
        if playing { return "Pause" }
        if reading != nil { return "Resume" }
        return position == 1 ? "Replay" : "Play"
    }

    func toggle(_ text: String) {
        if playing {
            if synthesizer.pauseSpeaking(at: .immediate) { playing = false } else { stop() }
        } else if reading != nil {
            if synthesizer.continueSpeaking() { playing = true } else { stop() }
        } else {
            let language = NLLanguageRecognizer.dominantLanguage(for: String(text.prefix(1000)))?.rawValue
            guard
                let voice = AVSpeechSynthesisVoice(language: language)
                    ?? AVSpeechSynthesisVoice(language: nil),
                !voice.voiceTraits.contains(.isPersonalVoice)
            else {
                unavailable = true
                return
            }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            synthesizer.delegate = self
            length = max(1, text.utf16.count)
            reading = utterance
            position = 0
            playing = true
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        reading = nil
        playing = false
        position = 0
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance
    ) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let reading, ObjectIdentifier(reading) == key else { return }
            position = min(1, Double(range.location) / Double(length))
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        finish(ObjectIdentifier(utterance), completed: true)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        finish(ObjectIdentifier(utterance), completed: false)
    }

    private nonisolated func finish(_ key: ObjectIdentifier, completed: Bool) {
        Task { @MainActor in
            guard let reading, ObjectIdentifier(reading) == key else { return }
            self.reading = nil
            position = completed ? 1 : 0
            playing = false
        }
    }
}

private struct DecisionDraft: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let pair: AnswerPair
    @State private var question: String
    @State private var includeFile = false
    @State private var endings = Set<UUID>()
    @State private var issue: String?

    init(pair: AnswerPair) {
        self.pair = pair
        _question = State(initialValue: pair.question)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Question for Blot", text: $question, axis: .vertical)
                        .lineLimit(3...10).accessibilityIdentifier("decision-question")
                    if let saving = pair.saving {
                        Label("Save current draft first", systemImage: "tray.and.arrow.down")
                            .font(.subheadline.weight(.medium))
                        Text(verbatim: saving.text).lineLimit(3).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("New draft in " + pair.name)
                } footer: {
                    Text(
                        "Sending shares your question, both excerpts and enabled channel context with OpenAI."
                    )
                }
                if let file = pair.originalFile {
                    Section {
                        DisclosureGroup(file.name) { AttachmentContent(file: file) }
                        Toggle("Include original attachment", isOn: $includeFile)
                            .accessibilityIdentifier("decision-source")
                    } footer: {
                        if includeFile {
                            Text(
                                "Sending shares the saved text and source details again. Images stay on this iPhone."
                            )
                        } else {
                            Text("The attachment stays out. Either answer may still quote it.")
                        }
                    }
                }
                ForEach(Array(pair.answers.enumerated()), id: \.element.id) { index, answer in
                    Section {
                        if !pair.corrections[index].isEmpty {
                            DisclosureGroup("Follow-up instructions") {
                                Text(verbatim: pair.corrections[index].joined(separator: "\n\n"))
                                    .textSelection(.enabled)
                                Text(
                                    "For your review only. Add any requirements you want to keep to your question."
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if let ending = pair.endings[answer.id] {
                            AnswerPortion(id: answer.id, endings: $endings, number: index + 1)
                                .accessibilityIdentifier("decision-portion-" + String(index + 1))
                            Text(verbatim: endings.contains(answer.id) ? ending.excerpt : answer.excerpt)
                                .textSelection(.enabled)
                        } else {
                            Text(verbatim: answer.excerpt).textSelection(.enabled)
                        }
                    } header: {
                        Text(verbatim: "Answer " + String(index + 1) + " · " + pair.titles[index])
                    } footer: {
                        if answer.truncated { Text("Only the excerpt shown here is included.") }
                    }
                }
            }
            .privacySensitive()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Weigh both answers").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaBar(edge: .bottom) {
                Button {
                    do {
                        try store.prepareDecision(
                            pair, question: question, includeFile: includeFile, endings: endings)
                        dismiss()
                    } catch { issue = error.localizedDescription }
                } label: {
                    Text(pair.saving == nil ? "Prepare draft" : "Save draft and prepare")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).controlSize(.large).tint(.primary)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.horizontal).padding(.vertical, 8)
            }
            .alert(
                "Draft unchanged",
                isPresented: Binding(
                    get: { issue != nil }, set: { if !$0 { issue = nil } }
                )
            ) {
                Button("OK") { issue = nil }
            } message: {
                Text(issue ?? "")
            }
        }
    }
}

private struct MoveConversation: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let preview: ConversationMove
    @State private var selected: Set<UUID>
    @State private var name = ""
    @State private var issue: String?

    init(preview: ConversationMove) {
        self.preview = preview
        _selected = State(initialValue: [preview.id])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Channel name", text: $name)
                        .accessibilityIdentifier("conversation-channel-name")
                    if !name.isEmpty && !store.state.availableName(name) {
                        Text("Choose a name you haven’t used yet.").foregroundStyle(.secondary)
                    }
                    if let issue { Text(issue).foregroundStyle(.secondary) }
                } footer: {
                    Text(
                        "Moves the selected questions and answers from " + preview.name
                            + " in their original order. Drafts, connections and the channel brief stay behind. Sharing starts off. Nothing is sent."
                    )
                }

                if let initial = preview.turns.first(where: { $0.id == preview.id }) {
                    Section("Moving with you") {
                        exchange(initial)
                    }
                }

                if preview.turns.count > 1 {
                    Section {
                        ForEach(preview.turns.reversed()) { turn in
                            if turn.id != preview.id {
                                HStack(alignment: .top, spacing: 8) {
                                    let included = selected.contains(turn.id)
                                    Button {
                                        if included {
                                            selected.remove(turn.id)
                                        } else {
                                            selected.insert(turn.id)
                                        }
                                    } label: {
                                        Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                            .font(.title3).frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel((included ? "Leave behind " : "Move ") + turn.prompt)
                                    .accessibilityAddTraits(included ? .isSelected : [])
                                    exchange(turn)
                                }
                            }
                        }
                    } header: {
                        Text("Bring related messages")
                    } footer: {
                        Text(
                            "Only completed exchanges without attachments, linked work or pending replies appear here."
                        )
                    }
                }
            }
            .navigationTitle("New channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move (\(selected.count))") {
                        do {
                            try store.moveConversation(preview, selected: selected, named: name)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }
                    .disabled(!store.state.availableName(name))
                    .accessibilityIdentifier("confirm-conversation-move")
                }
            }
        }
    }

    private func exchange(_ turn: Turn) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: turn.prompt).font(.body.weight(.medium))
                Text(verbatim: turn.workers.first?.answer ?? "").textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: turn.prompt).font(.body.weight(.medium)).lineLimit(2)
                Text(turn.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
                if turn.omitFromContext == true {
                    Label("Excluded from replies", systemImage: "eye.slash").font(.caption)
                }
            }.padding(.vertical, 4)
        }
    }
}

struct SavedQuestionReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let choice: SavedQuestionChoice
    let separate: () -> Void
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            List {
                ForEach(choice.options) { option in
                    Section {
                        Text(verbatim: option.combined).privacySensitive()
                        Button("Update question") {
                            do {
                                try store.addToQuestion(option)
                                dismiss()
                            } catch { issue = error.localizedDescription }
                        }
                        .accessibilityLabel(Text(verbatim: "Update question for " + option.source))
                        .disabled(!store.questionAdditions.contains(option))
                    } header: {
                        Text(verbatim: option.source).textCase(nil).privacySensitive()
                    }
                }
                Section {
                    Button("Keep separate") {
                        separate()
                        dismiss()
                    }.disabled(store.questionAdditions != choice.options)
                } footer: {
                    Text(
                        "Updating a question changes only the text saved on this iPhone. The source and evidence stay the same. Keep separate to return to the composer without sending."
                    )
                }
            }
            .navigationTitle("Review correction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert(
                "Draft unchanged",
                isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })
            ) {
                Button("OK") { issue = nil }
            } message: {
                Text(issue ?? "")
            }
        }
    }
}
