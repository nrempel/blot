import SwiftUI
import UniformTypeIdentifiers

// Keep display emphasis separate from the exact, plain-text export.
func highlighted(_ text: String, matching search: String) -> AttributedString {
    var value = AttributedString(text)
    if !search.isEmpty,
        let range = value.range(
            of: search, options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    {
        value[range].inlinePresentationIntent = .stronglyEmphasized
        value[range].foregroundColor = .primary
    }
    return value
}

struct WorkHistory: View {
    @State private var query = ""
    let reuse: (Revisit) -> Void
    let open: (UUID) -> Void
    let close: () -> Void

    var body: some View {
        List {
            ChannelResultRows(latestOnly: false, query: query, reuse: reuse, open: open, close: close)
        }
        .navigationTitle("All recent").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search answers and files")
    }
}

private enum ChannelResult: Identifiable {
    enum Key: Hashable {
        case work(WorkMatch.Key)
        case file(WorkerRoute)
        case check(UUID)
        case draft(UUID)
        case comparison
    }

    case work(WorkMatch)
    case file(ChannelFile)
    case check(CommitCheck)
    case draft(SavedDraft)
    case comparison(Passage)

    var id: Key {
        switch self {
        case .work(let row): .work(row.id)
        case .file(let row): .file(row.id)
        case .check(let row): .check(row.id)
        case .draft(let row): .draft(row.id)
        case .comparison: .comparison
        }
    }

    var date: Date {
        switch self {
        case .work(let row): row.date
        case .file(let row): row.date
        case .check(let row): row.date
        case .draft(let row): row.saved
        case .comparison(let row): row.source?.fetched ?? .distantPast
        }
    }
}

struct ChannelResultRows: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    let latestOnly: Bool
    var query = ""
    let reuse: (Revisit) -> Void
    let open: (UUID) -> Void
    let close: () -> Void
    @State private var work: [WorkMatch]?

    private struct Search: Equatable {
        let query: String
        let channel: UUID
        let activity: [Date?]
    }

    var body: some View {
        let channel = store.channel
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasResults =
            !channel.turns.isEmpty || !channel.files.isEmpty || channel.savedDrafts?.isEmpty == false
            || channel.commitChecks?.isEmpty == false
            || channel.comparisonPage != nil
        if hasResults || !latestOnly {
            Group {
                if latestOnly {
                    Section("Recent") {
                        rows(term)
                        if let work, results(work, term: term).count > 3 {
                            NavigationLink("All recent") {
                                WorkHistory(reuse: reuse, open: open, close: close)
                            }
                            .accessibilityIdentifier("work-history")
                        }
                    }
                } else {
                    rows(term)
                }
            }
            .task(id: Search(query: term, channel: channel.id, activity: channel.workers.map(\.updated))) {
                if !term.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
                guard !Task.isCancelled else { return }
                let lookup = Task.detached(priority: .userInitiated) { channel.work(matching: term) }
                let found = await withTaskCancellationHandler(
                    operation: { await lookup.value }, onCancel: { lookup.cancel() })
                if !Task.isCancelled && channel.id == store.channel.id { work = found }
            }
        }
    }

    @ViewBuilder private func rows(_ term: String) -> some View {
        if let work {
            let rows = results(work, term: term)
            if rows.isEmpty && !latestOnly {
                if term.isEmpty {
                    ContentUnavailableView("No answers yet", systemImage: "tray")
                } else {
                    ContentUnavailableView.search(text: term)
                }
            }
            ForEach(latestOnly ? Array(rows.prefix(3)) : rows) { row in
                switch row {
                case .work(let result):
                    if let worker = result.route.resolve(in: store.channel),
                        let cause = interruption(worker)
                    {
                        VStack(alignment: .leading, spacing: 6) {
                            summary(
                                result.title, kind: cause, date: result.date,
                                preview: result.answerID == nil ? "" : result.preview, search: result.search)
                            let canRetry =
                                !store.tour && !store.sourceTour && store.canRequest
                                && store.pendingReview == nil && worker.canRetry
                                && store.channel.archived != true
                            Button(canRetry ? "Review retry" : "Open conversation") {
                                open(result.route.turn)
                                if canRetry { store.reviewRetry(worker, in: result.route.turn) }
                            }
                            .buttonStyle(.bordered).controlSize(.large)
                            .accessibilityHint("Review what happened and what you can do next")
                        }.accessibilityIdentifier("interrupted-answer")
                    } else if let key = result.answerID {
                        NavigationLink {
                            AnswerReview(
                                route: result.route, initial: key, open: open, search: result.search,
                                reuse: reuse)
                        } label: {
                            summary(
                                result.title, kind: result.status, date: result.date,
                                preview: result.preview, search: result.search)
                        }.accessibilityIdentifier("saved-answer")
                    } else {
                        Button {
                            open(result.route.turn)
                        } label: {
                            summary(
                                result.title, kind: result.status, date: result.date, preview: result.preview)
                        }
                    }
                case .file(let file):
                    NavigationLink {
                        FileReview(row: file, close: close)
                    } label: {
                        summary(file.title, kind: "File", date: file.date, preview: file.request)
                    }
                case .check(let check):
                    SavedCheckRow(entry: check)
                case .draft(let draft):
                    NavigationLink {
                        SavedDraftReview(
                            item: draft, channel: store.channel.id, owner: store.state.owner, close: close)
                    } label: {
                        summary(draft.text, kind: "Saved draft", date: draft.saved)
                    }.accessibilityIdentifier("saved-draft-result")
                case .comparison(let file):
                    NavigationLink {
                        SavedComparisonPage(file: file, channel: store.channel.id, owner: store.state.owner)
                    } label: {
                        Label("Saved page for comparison", systemImage: "doc.on.doc")
                    }
                }
            }
        } else {
            ProgressView("Finding answers…")
        }
    }

    private func interruption(_ worker: Worker) -> String? {
        switch worker.phase {
        case .stopped:
            if worker.stoppedOnRequest { return "You stopped this" }
            if let access = worker.lostAccess { return "Lost access to " + access }
            return "Blot couldn’t finish"
        case .paused:
            if worker.isPlanPaused { return "ChatGPT usage limit reached" }
            if worker.isNetworkPaused { return "Connection lost" }
            return "Work was interrupted"
        default:
            return nil
        }
    }

    private func results(_ work: [WorkMatch], term: String) -> [ChannelResult] {
        let channel = store.channel
        var rows = work.map(ChannelResult.work)
        rows += channel.files.filter { $0.matches(term) }.map(ChannelResult.file)
        rows += (channel.commitChecks ?? []).filter {
            term.isEmpty || $0.repo.localizedStandardContains(term)
                || $0.result.record.localizedStandardContains(term)
                || !Evidence.matchingTitles(term, in: $0.commits ?? []).isEmpty
        }.map(ChannelResult.check)
        if !store.identityMismatch {
            rows += (channel.savedDrafts ?? []).filter {
                term.isEmpty || $0.text.localizedStandardContains(term)
            }.map(ChannelResult.draft)
        }
        if let comparison = channel.comparisonPage,
            term.isEmpty
                || [comparison.name, comparison.source?.address ?? ""].contains(where: {
                    $0.localizedStandardContains(term)
                })
        {
            rows.append(.comparison(comparison))
        }
        return rows.sorted { $0.date > $1.date }
    }

    private func summary(_ title: String, kind: String, date: Date, preview: String = "", search: String = "")
        -> some View
    {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
            Text(kind + " · " + date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
            if !preview.isEmpty {
                Text(highlighted(preview, matching: search))
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4).frame(minHeight: 44, alignment: .leading).multilineTextAlignment(.leading)
    }
}

struct AnswerReview: View {
    @EnvironmentObject private var store: Store
    let route: WorkerRoute
    let initial: SavedAnswer.Key?
    let open: ((UUID) -> Void)?
    var search = ""
    var reuse: ((Revisit) -> Void)? = nil
    @State private var selected: SavedAnswer.Key?
    @State private var comparing = false
    @State private var sources = false
    @State private var joinedVersion: SavedAnswer.Key?
    @State private var exporting = false
    @State private var failure = false
    @State private var document: AnswerFile?
    @State private var action: AnswerAction?
    @State private var shortcutIssue: String?

    private enum AnswerAction: Identifiable {
        case capture(AnswerCapture)
        case outline(AnswerCapture)
        case reminder(Revisit)

        var id: String {
            switch self {
            case .capture: "capture"
            case .outline: "outline"
            case .reminder: "reminder"
            }
        }
    }

    var body: some View {
        Group {
            if let worker = route.resolve(in: store.channel) {
                let versions = worker.savedAnswers
                if let key = selected ?? initial ?? versions.first?.id,
                    let answer = versions.first(where: { $0.id == key })
                {
                    review(worker, versions, answer)
                } else {
                    unavailable
                }
            } else {
                unavailable
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .deferReminderNavigation(while: action != nil || exporting || failure)
        .sheet(item: $action) { action in
            switch action {
            case .reminder(let review):
                if case .generation(let generation) = review.choice?.version {
                    ReminderSheet(
                        id: review.id, prompt: review.turn.prompt, channel: review.name,
                        previewOnly: false, generation: generation)
                }
            case .capture(let selection):
                AnswerCaptureSheet(capture: selection, search: search)
            case .outline(let selection):
                if let item = selection.outline {
                    BriefEditor(channelID: selection.route.channel, item: item, answer: selection)
                }
            }
        }
        .fileExporter(
            isPresented: $exporting, document: document, contentType: .plainText,
            defaultFilename: "Blot answer"
        ) { result in
            document = nil
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                failure = true
            }
        }
        .alert("Couldn’t save this file", isPresented: $failure) { Button("OK") {} }
    }

    private var unavailable: some View {
        ContentUnavailableView(
            "Answer unavailable", systemImage: "doc",
            description: Text("Reopen Recent to check the latest version."))
    }

    private func review(_ worker: Worker, _ versions: [SavedAnswer], _ answer: SavedAnswer) -> some View {
        let comparison = worker.passage?.comparisonLink
        let earlier = worker.earlierParts(before: answer)
        let included = joinedVersion == answer.id ? earlier : []
        let reviewed = answer.citationEvidence ?? worker.evidence
        let output = answer.export(
            including: sources ? reviewed : [], coverage: worker.coverage,
            snapshot: sources ? worker.passage?.source : nil, comparison: sources ? comparison : nil,
            earlierParts: included)
        let number = versions.count - (versions.firstIndex(where: { $0.id == answer.id }) ?? 0)
        let selection = AnswerCapture(route: route, answer: answer)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Group {
                    if let web = worker.webAnswer, output == web.plain {
                        Text(web.cited).tint(.blue).lineSpacing(3).textSelection(.enabled)
                    } else {
                        Text(highlighted(output, matching: search)).lineSpacing(3).textSelection(.enabled)
                    }
                }.accessibilityIdentifier("result-answer")
                if !store.tour, !store.sourceTour, !store.identityMismatch, store.channel.archived != true,
                    let prompt = store.channel.turns.first(where: { $0.id == route.turn })?.prompt
                        .trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
                {
                    if store.channel.routines?.contains(where: { $0.instructions == prompt }) == true {
                        Label("Saved as shortcut", systemImage: "checkmark").foregroundStyle(.secondary)
                    } else {
                        Button("Save this", systemImage: "plus") { saveShortcut(prompt) }
                            .buttonStyle(.bordered).controlSize(.large)
                            .accessibilityHint("Saves this request as a shortcut without sending it")
                            .accessibilityIdentifier("save-answer-shortcut")
                        if let shortcutIssue {
                            Text(shortcutIssue).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                if !included.isEmpty {
                    Text("Includes earlier parts. Check for gaps or repetition before sharing.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let instruction = answer.instruction {
                    DisclosureGroup("Request for this version") {
                        Text(instruction).padding(.vertical, 6).textSelection(.enabled)
                    }
                }
                if let source = worker.sourceSummary {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source).font(.subheadline.weight(.medium))
                        Text(answer.sourceCoverage(fallback: worker.coverage))
                            .font(.footnote).foregroundStyle(.secondary)
                        CitationWarning(
                            review: worker.citations(
                                in: (included + [answer.text]).joined(separator: "\n"),
                                reviewing: answer.citationEvidence))
                    }
                }
                if !reviewed.isEmpty {
                    DisclosureGroup("Review sources") {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(reviewed) { item in
                                if store.tour || store.sourceTour {
                                    Label(item.title, systemImage: "doc.text")
                                } else {
                                    CommitLinks(item: item)
                                }
                            }
                        }.padding(.vertical, 8)
                    }
                }
                if let file = worker.passage, file.source != nil || file.pdfPages != nil || comparison != nil
                {
                    DisclosureGroup(file.name) { AttachmentContent(file: file) }
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Version " + String(number) + (store.tour ? " · Tour" : ""))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Answer options", systemImage: "ellipsis") {
                    if versions.count > 1 {
                        Section("Versions") {
                            ForEach(Array(versions.enumerated()), id: \.element.id) { index, value in
                                Button {
                                    selected = value.id
                                    sources = false
                                    joinedVersion = nil
                                } label: {
                                    let title = versionLabel(value, number: versions.count - index)
                                    Label(title, systemImage: answer.id == value.id ? "checkmark" : "doc")
                                }
                            }
                        }
                    }
                    if let open {
                        Button("Show in conversation", systemImage: "arrow.up.left") { open(route.turn) }
                    }
                    if !store.tour && !store.sourceTour {
                        Button("Save to Files", systemImage: "folder") {
                            document = AnswerFile(text: output)
                            exporting = true
                        }
                        if let selection {
                            if versions.count > 1 || store.channel.turns.count > 1
                                || store.channel.workers.count > 1
                            {
                                Button("Compare answers", systemImage: "arrow.left.arrow.right") {
                                    comparing = true
                                }
                                .accessibilityIdentifier("compare-answers")
                            }
                            if store.channel.archived != true,
                                let proposal = store.revisit(
                                    route.turn, choice: .init(route: route, version: answer.id))
                            {
                                if let reuse {
                                    Button("Reuse instructions", systemImage: "doc.on.doc") {
                                        reuse(proposal)
                                    }
                                    .accessibilityIdentifier("reuse-answer-instructions")
                                }
                                if case .generation = answer.id {
                                    Button("Remind me about this version", systemImage: "bell") {
                                        action = .reminder(proposal)
                                    }
                                    .accessibilityIdentifier("remind-answer-version")
                                }
                            }
                            Button("Make a follow-up", systemImage: "calendar.badge.plus") {
                                action = .capture(selection)
                            }
                            if selection.outline != nil {
                                Button("Keep this outline", systemImage: "list.bullet.indent") {
                                    action = .outline(selection)
                                }
                                .accessibilityIdentifier("keep-answer-outline")
                            }
                        }
                    }
                    if !earlier.isEmpty {
                        Button {
                            joinedVersion = joinedVersion == answer.id ? nil : answer.id
                        } label: {
                            Label(
                                "Include earlier parts",
                                systemImage: joinedVersion == answer.id ? "checkmark" : "text.append")
                        }.accessibilityIdentifier("include-earlier-parts")
                    }
                    if !reviewed.isEmpty || worker.passage?.source != nil || comparison != nil {
                        Button {
                            sources.toggle()
                        } label: {
                            Label(
                                comparison != nil && reviewed.isEmpty
                                    ? "Include source link" : "Include source links and titles",
                                systemImage: sources ? "checkmark" : "link"
                            )
                        }
                    }
                }
                .accessibilityIdentifier("answer-version")
            }
        }
        .navigationDestination(isPresented: $comparing) {
            if let selection { CompareAnswers(selected: selection, number: number) }
        }
        .safeAreaInset(edge: .bottom) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    copy(output)
                    Spacer()
                    ShareLink(item: output)
                }
                VStack(alignment: .leading, spacing: 12) {
                    copy(output)
                    ShareLink(item: output)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.font(.headline).padding().background(.bar).disabled(store.tour || store.sourceTour)
        }
    }

    private func saveShortcut(_ prompt: String) {
        let names = (store.channel.routines ?? []).map(\.name)
        let title = prompt.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var number = 1
        var name = String(title.prefix(SavedRoutine.nameLimit))
        while names.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            number += 1
            let suffix = " (\(number))"
            name = String(title.prefix(SavedRoutine.nameLimit - suffix.count)) + suffix
        }
        do {
            try store.editRoutine(
                SavedRoutine(name: name, instructions: prompt), replacing: nil, in: store.channel.id)
            shortcutIssue = nil
        } catch {
            shortcutIssue =
                prompt.count > SavedRoutine.instructionLimit
                ? "This request is too long to save as a shortcut."
                : error.localizedDescription
        }
    }

    private func copy(_ text: String) -> some View {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
    }

    private func versionLabel(_ answer: SavedAnswer, number: Int) -> String {
        let date =
            answer.date.map { timestamp in
                let today = Calendar.current.isDateInToday(timestamp)
                return " · " + timestamp.formatted(date: today ? .omitted : .numeric, time: .shortened)
            } ?? ""
        return "Version " + String(number) + " · " + answer.label + date
    }
}

private struct AnswerFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
            let value = String(data: data, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        text = value
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private struct OtherFilePicker: View {
    @EnvironmentObject private var store: Store
    let first: ChannelFile
    let close: () -> Void
    @State private var search = ""

    var body: some View {
        let choices = store.channel.files.filter {
            $0.id != first.id && TextComparison.supports($0.file) && $0.matches(search)
        }
        List {
            if choices.isEmpty {
                ContentUnavailableView.search(text: search)
            }
            ForEach(choices) { other in
                if let pair = TextComparison(
                    .files(first, other), in: store.channel, owner: store.state.owner)
                {
                    NavigationLink {
                        TextComparisonReview(pair: pair, close: close)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: other.title).font(.headline).lineLimit(2)
                            Text(other.date, style: .date).font(.caption)
                            Text(verbatim: other.request).foregroundStyle(.secondary).lineLimit(2)
                        }.privacySensitive().padding(.vertical, 4)
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "File or request")
        .navigationTitle("Compare with").navigationBarTitleDisplayMode(.inline)
    }
}

struct TextComparisonReview: View {
    @EnvironmentObject private var store: Store
    let pair: TextComparison
    let close: () -> Void
    @State private var full = false
    @State private var problem: String?

    var body: some View {
        let current = !store.identityMismatch && pair.available(in: store.channel, owner: store.state.owner)
        let draft = store.channel.draft
        let result = Result { try pair.attachment(full: full) }
        List {
            if current {
                Section {
                    copies
                } footer: {
                    Text(
                        "Check the selected text below. A difference in page or excerpt boundaries can look like an edit."
                    )
                }
                Section {
                    if let difference = pair.difference {
                        sample("A", difference.before)
                        sample("B", difference.after)
                    } else {
                        Label("The saved texts match", systemImage: "equal.circle")
                    }
                } header: {
                    Text("First difference")
                }
                Section {
                    Text(verbatim: draft.isEmpty ? TextComparison.question : draft)
                        .textSelection(.enabled)
                    Picker("Include", selection: $full) {
                        Text("First difference").tag(false)
                        Text("Both saved texts").tag(true)
                    }
                } header: {
                    Text("Draft in " + store.channel.name)
                }
                Section("Attachment preview") {
                    switch result {
                    case .success(let file):
                        Text(verbatim: file.text).font(.callout).textSelection(.enabled)
                    case .failure(let error):
                        Text(error.localizedDescription).foregroundStyle(.secondary)
                    }
                }
            } else {
                ContentUnavailableView("Reopen both sources", systemImage: "doc.on.doc")
            }
        }
        .privacySensitive()
        .navigationTitle("Compare texts").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if current, case .success = result {
                VStack(spacing: 8) {
                    if store.channel.acceptsShare {
                        Text(
                            "Recent messages stay out. Review the question and enabled channel context before sending."
                        )
                        Button("Prepare draft") {
                            do {
                                try store.prepareComparison(pair, full: full, draft: draft)
                                close()
                            } catch { problem = error.localizedDescription }
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                            .accessibilityIdentifier("prepare-text-comparison")
                    } else {
                        Text("Finish the current reply or remove its attachment first.")
                    }
                }.font(.footnote).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding().background(.bar)
            }
        }
        .alert(
            "Compare texts", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private var copies: some View {
        switch pair.origin {
        case .watch:
            DisclosureGroup("A · Saved copy") { AttachmentContent(file: pair.first) }
            DisclosureGroup("B · Latest copy") { AttachmentContent(file: pair.second) }
        case .files(let a, let b):
            DisclosureGroup("A · " + a.title) { AttachmentContent(file: a.file) }
            DisclosureGroup("B · " + b.title) { AttachmentContent(file: b.file) }
        }
    }

    private func sample(_ letter: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: letter).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(verbatim: text).textSelection(.enabled)
        }
    }
}

private struct FileReview: View {
    @EnvironmentObject private var store: Store
    @State private var failed = false
    let row: ChannelFile
    let close: () -> Void

    var body: some View {
        Group {
            if row.id.resolve(in: store.channel)?.passage == row.file {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(verbatim: row.request).font(.headline)
                        Text("This copy is from the original request. The source may have changed.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Divider()
                        if TextComparison.supports(row.file), store.channel.archived != true,
                            store.channel.files.contains(where: {
                                $0.id != row.id && TextComparison.supports($0.file)
                            })
                        {
                            NavigationLink {
                                OtherFilePicker(first: row, close: close)
                            } label: {
                                Label("Compare with another file", systemImage: "doc.on.doc")
                                    .frame(minHeight: 44)
                            }
                        }
                        AttachmentContent(file: row.file)
                    }.padding()
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 10) {
                        if store.canAttachPage {
                            Text("OpenAI receives this copy when you send your draft.")
                            Button("Attach to draft", systemImage: "paperclip") {
                                if store.reuse(row) { close() } else { failed = true }
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                        } else {
                            Text("Finish your reply or remove the current attachment to reuse this file.")
                        }
                    }
                    .font(.footnote).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding().background(.bar)
                }
            } else {
                ContentUnavailableView("File unavailable", systemImage: "doc")
            }
        }
        .navigationTitle(row.file.name).navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t attach this file", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Check the original request and available storage. Your draft is unchanged.")
        }
    }
}

private struct CompareAnswers: View {
    @EnvironmentObject private var store: Store
    let selected: AnswerCapture
    let number: Int
    @State private var choices: [ComparisonAnswer]?
    @State private var search = ""

    var body: some View {
        List {
            if !selected.available(in: store.channel) || store.identityMismatch {
                ContentUnavailableView("Answer unavailable", systemImage: "doc")
            } else if let visible = choices {
                if visible.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView(
                            "No other finished answers", systemImage: "text.bubble",
                            description: Text("Finish another answer in this channel to compare them."))
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
                section("This thread", rows: visible.filter { $0.capture.route == selected.route })
                section(
                    "Other answers in " + store.channel.name,
                    rows: visible.filter { $0.capture.route != selected.route })
            } else {
                ProgressView("Finding answers…")
            }
        }
        .navigationTitle("Compare with").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Find a finished answer")
        .task(id: search) {
            let query = search
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled, !store.identityMismatch else { return }
            let channel = store.channel
            let target = selected
            let task = Task.detached(priority: .userInitiated) {
                ComparisonAnswer.choices(in: channel, for: target, matching: query)
            }
            let result = await withTaskCancellationHandler(
                operation: { await task.value }, onCancel: { task.cancel() })
            if !Task.isCancelled { choices = result }
        }
    }

    @ViewBuilder private func section(_ title: String, rows: [ComparisonAnswer]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { row in
                    if row.capture.available(in: store.channel) {
                        NavigationLink {
                            AnswerChangeReview(reference: row, selected: selected, number: number)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: row.title).font(.headline).lineLimit(2)
                                Text(
                                    "Version \(row.number)"
                                        + (row.date.map {
                                            " · " + $0.formatted(date: .abbreviated, time: .shortened)
                                        } ?? "")
                                )
                                .font(.caption).foregroundStyle(.secondary)
                                Text(verbatim: WorkMatch.excerpt(row.capture.text, matching: search))
                                    .lineLimit(3)
                            }.padding(.vertical, 4).privacySensitive()
                        }
                    }
                }
            }
        }
    }
}

private struct AnswerChangeReview: View {
    @EnvironmentObject private var store: Store
    let reference: ComparisonAnswer
    let selected: AnswerCapture
    let number: Int
    @State private var result: AnswerChanges?

    var body: some View {
        List {
            if store.identityMismatch || !selected.available(in: store.channel)
                || !reference.capture.available(in: store.channel)
            {
                ContentUnavailableView("Answer unavailable", systemImage: "doc")
            } else if let result {
                Section {
                    DisclosureGroup("Reference · Version \(reference.number)") {
                        Text(verbatim: reference.title).font(.headline)
                        Text(verbatim: reference.capture.text).textSelection(.enabled)
                    }
                    DisclosureGroup("Selected · Version \(number)") {
                        if let prompt = store.channel.turns.first(where: { $0.id == selected.route.turn })?
                            .prompt
                        {
                            Text(verbatim: prompt).font(.headline)
                        }
                        Text(verbatim: selected.text).textSelection(.enabled)
                    }
                } footer: {
                    Text("Only answer text is compared on this iPhone. Files and sources stay separate.")
                }
                if result.changes.isEmpty {
                    Label("The answer text matches", systemImage: "equal.circle")
                }
                ForEach(result.changes.indices, id: \.self) { index in
                    let change = result.changes[index]
                    Section(
                        result.excerptOnly
                            ? "First difference only · Long answers"
                            : "Change \(index + 1) of \(result.changes.count)"
                    ) {
                        if let before = change.before {
                            passage(before, label: "Reference", symbol: "minus.circle")
                        }
                        if let after = change.after {
                            passage(after, label: "Selected", symbol: "plus.circle.fill")
                        }
                    }
                }
            } else {
                ProgressView("Comparing answers…")
            }
        }
        .privacySensitive()
        .navigationTitle("What changed").navigationBarTitleDisplayMode(.inline)
        .task {
            let old = reference.capture.text
            let new = selected.text
            let changes = await Task.detached(priority: .userInitiated) {
                AnswerChanges(reference: old, selected: new)
            }.value
            if !Task.isCancelled { result = changes }
        }
    }

    private func passage(_ text: String, label: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if text.allSatisfy(\.isWhitespace) {
                Text("Blank line").italic()
            } else {
                Text(verbatim: text).lineSpacing(3).textSelection(.enabled)
            }
        }.padding(.vertical, 4)
    }
}

struct FormatReviewSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let request: FormatRequest
    let finished: () -> Void
    @State private var matches: [FormatRequest.Match]?
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(verbatim: request.name).font(.headline)
                    Text(request.day.start, format: .dateTime.weekday(.wide).month().day().year())
                    Text(request.zone.identifier).font(.footnote).foregroundStyle(.secondary)
                }
                if let matches {
                    if matches.isEmpty {
                        ContentUnavailableView(
                            "No finished answers", systemImage: "doc.text.magnifyingglass",
                            description: Text(
                                "Check Work and results for other dates or versions without a completion time."
                            )
                        )
                        .listRowBackground(Color.clear)
                    } else if matches.count == 1, let match = matches.first {
                        example(match)
                    } else {
                        Section("Which answer?") {
                            ForEach(matches) { match in
                                NavigationLink {
                                    List { example(match) }.navigationTitle("Review example")
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        heading(match)
                                        Text(verbatim: match.sample.excerpt).lineLimit(2).foregroundStyle(
                                            .secondary)
                                    }.padding(.vertical, 4)
                                }
                            }
                        }
                    }
                    Button("Continue without an example") {
                        finished()
                        dismiss()
                    }
                } else {
                    ProgressView("Checking this channel…")
                }
            }
            .navigationTitle("Use a format")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                let channel = store.channel
                let query = request
                let search = Task.detached(priority: .userInitiated) { query.matches(in: channel) }
                let found = await withTaskCancellationHandler {
                    await search.value
                } onCancel: {
                    search.cancel()
                }
                if !Task.isCancelled { matches = found }
            }
        }
        .environment(\.timeZone, request.zone)
        .alert(
            "Couldn’t attach example",
            isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })
        ) {
            Button("OK") { dismiss() }
        } message: {
            Text(issue ?? "")
        }
    }

    private func heading(_ match: FormatRequest.Match) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: match.sample.title).font(.headline).lineLimit(3)
            Text(
                "Version \(match.version) · \(match.sample.date, format: .dateTime.month().day().hour().minute())"
            )
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func example(_ match: FormatRequest.Match) -> some View {
        Section {
            heading(match)
            Text(verbatim: match.sample.excerpt).textSelection(.enabled)
        } header: {
            Text("Text to include")
        } footer: {
            if match.sample.truncated { Text("Only the first 6,000 characters are included.") }
        }
        Section {
            Button("Attach format example", systemImage: "text.quote") {
                do {
                    try store.attachFormat(match, for: request)
                    finished()
                    dismiss()
                } catch { issue = error.localizedDescription }
            }.accessibilityIdentifier("attach-format")
        } footer: {
            Text(
                "When you send, OpenAI receives this text as an example. Check for private details. Blot leaves the rest of this request out of recent context."
            )
        }
    }
}
