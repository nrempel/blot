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
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var matches: [WorkMatch]?
    let reuse: (Revisit) -> Void
    let open: (UUID) -> Void

    private struct Search: Equatable {
        let query: String
        let channel: UUID
        let running: [UUID]
    }

    var body: some View {
        List {
            if let matches {
                if matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(matches) { row in
                    if let key = row.answerID {
                        NavigationLink {
                            AnswerReview(
                                route: row.route, initial: key, open: open, search: row.search, reuse: reuse)
                        } label: {
                            summary(row)
                        }.accessibilityIdentifier("saved-answer")
                    } else {
                        Button {
                            open(row.route.turn)
                        } label: {
                            summary(row)
                        }
                    }
                }
            } else {
                ProgressView("Finding work…")
            }
        }
        .navigationTitle("Work and results").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search requests and versions")
        .task(
            id: Search(
                query: query, channel: store.channel.id,
                running: store.channel.workers.filter { $0.phase == .running }.map(\.generation))
        ) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            let channel = store.channel
            let search = query
            let task = Task.detached(priority: .userInitiated) { channel.work(matching: search) }
            let found = await withTaskCancellationHandler(
                operation: { await task.value }, onCancel: { task.cancel() })
            if !Task.isCancelled && channel.id == store.channel.id { matches = found }
        }
    }

    private func summary(_ row: WorkMatch) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(row.status)
                    Spacer()
                    Text(row.date, style: .date)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.status)
                    Text(row.date, style: .date)
                }
            }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(row.title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
            Text(highlighted(row.preview, matching: row.search)).lineLimit(
                typeSize.isAccessibilitySize ? 4 : 2
            )
            .foregroundStyle(.secondary)
            if let source = row.source {
                Label(source, systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4).multilineTextAlignment(.leading)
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
    @State private var sources = false
    @State private var joinedVersion: SavedAnswer.Key?
    @State private var exporting = false
    @State private var failure = false
    @State private var document: AnswerFile?
    @State private var capture: AnswerCapture?
    @State private var outline: AnswerCapture?
    @State private var reminder: Revisit?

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
        .navigationTitle(store.tour ? "Review answer · Tour" : "Review answer").navigationBarTitleDisplayMode(
            .inline
        )
        .deferReminderNavigation(
            while: capture != nil || outline != nil || reminder != nil || exporting || failure
        )
        .sheet(item: $reminder) { review in
            if case .generation(let generation) = review.choice?.version {
                ReminderSheet(
                    id: review.id, prompt: review.turn.prompt, channel: review.name,
                    previewOnly: false, generation: generation)
            }
        }
        .sheet(item: $capture) { AnswerCaptureSheet(capture: $0, search: search) }
        .sheet(item: $outline) { selection in
            if let item = selection.outline {
                BriefEditor(channelID: selection.route.channel, item: item, answer: selection)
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
            description: Text("Reopen work and results to check the latest version."))
    }

    private func review(_ worker: Worker, _ versions: [SavedAnswer], _ answer: SavedAnswer) -> some View {
        let comparison = worker.passage?.comparisonLink
        let earlier = worker.earlierParts(before: answer)
        let included = joinedVersion == answer.id ? earlier : []
        let output = answer.export(
            including: sources ? worker.evidence : [], coverage: worker.coverage,
            snapshot: sources ? worker.passage?.source : nil, comparison: sources ? comparison : nil,
            earlierParts: included)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if versions.count > 1 {
                    let number = versions.count - (versions.firstIndex(where: { $0.id == answer.id }) ?? 0)
                    Menu {
                        Picker(
                            "Version",
                            selection: Binding(
                                get: { answer.id },
                                set: {
                                    selected = $0
                                    sources = false
                                    joinedVersion = nil
                                })
                        ) {
                            ForEach(Array(versions.enumerated()), id: \.element.id) { index, value in
                                Text(versionLabel(value, number: versions.count - index)).tag(value.id)
                            }
                        }
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(versionLabel(answer, number: number)).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                        }
                    }
                    .accessibilityLabel("Version")
                    .accessibilityValue(versionLabel(answer, number: number))
                    .accessibilityIdentifier("answer-version")
                }
                if versions.count == 1 {
                    Text(versionLabel(answer, number: 1)).font(.subheadline).foregroundStyle(.secondary)
                }
                if let instruction = answer.instruction {
                    DisclosureGroup("Request for this version") {
                        Text(instruction).padding(.vertical, 6).textSelection(.enabled)
                    }
                }
                if let open {
                    Button("Show in conversation", systemImage: "arrow.up.left") { open(route.turn) }
                }
                if !store.tour, !store.sourceTour, let selection = AnswerCapture(route: route, answer: answer)
                {
                    if let index = versions.firstIndex(where: { $0.id == answer.id }),
                        versions.count > 1 || store.channel.turns.count > 1 || store.channel.workers.count > 1
                    {
                        NavigationLink {
                            CompareAnswers(selected: selection, number: versions.count - index)
                        } label: {
                            Label("Compare answers", systemImage: "arrow.left.arrow.right")
                        }.accessibilityIdentifier("compare-answers")
                    }
                    if store.channel.archived != true,
                        let proposal = store.revisit(
                            route.turn, choice: .init(route: route, version: answer.id))
                    {
                        if let reuse {
                            Button("Reuse instructions", systemImage: "doc.on.doc") { reuse(proposal) }
                                .accessibilityHint(
                                    "Review a new draft using your instructions through this version."
                                )
                                .accessibilityIdentifier("reuse-answer-instructions")
                        }
                        if case .generation = answer.id {
                            Button("Remind me about this version", systemImage: "bell") {
                                reminder = proposal
                            }
                            .accessibilityIdentifier("remind-answer-version")
                        }
                    }
                    Button("Make a follow-up", systemImage: "calendar.badge.plus") { capture = selection }
                    if selection.outline != nil {
                        Button("Keep this outline", systemImage: "list.bullet.indent") {
                            outline = selection
                        }
                        .accessibilityHint("Review the section titles before saving to this channel’s brief")
                        .accessibilityIdentifier("keep-answer-outline")
                    }
                }
                if let source = worker.sourceSummary {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source).font(.subheadline.weight(.medium))
                        Text(worker.coverage).font(.footnote).foregroundStyle(.secondary)
                        CitationWarning(
                            review: worker.citations(in: (included + [answer.text]).joined(separator: "\n")))
                    }
                }
                if !worker.evidence.isEmpty {
                    DisclosureGroup("Review sources") {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(worker.evidence) { item in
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
                if !earlier.isEmpty {
                    Toggle(
                        "Include earlier parts",
                        isOn: Binding(
                            get: { joinedVersion == answer.id },
                            set: { joinedVersion = $0 ? answer.id : nil })
                    )
                    .accessibilityIdentifier("include-earlier-parts")
                    Text(
                        "This answer continued after an interruption. Check for gaps or repetition in the preview before sharing."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                if !worker.evidence.isEmpty || worker.passage?.source != nil || comparison != nil {
                    Toggle(
                        comparison != nil && worker.evidence.isEmpty
                            ? "Include source link" : "Include source links and titles", isOn: $sources)
                }
                Divider()
                Text("Text to save or share").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                if let web = worker.webAnswer, output == web.plain {
                    Text(web.cited).tint(.blue).lineSpacing(3).textSelection(.enabled)
                } else {
                    Text(highlighted(output, matching: search)).lineSpacing(3).textSelection(.enabled)
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) {
            let save = Button("Save to Files", systemImage: "folder") {
                document = AnswerFile(text: output)
                exporting = true
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    save
                    Spacer()
                    ShareLink(item: output)
                }
                VStack(alignment: .leading, spacing: 12) {
                    save
                    ShareLink(item: output)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.font(.headline).padding().background(.bar).disabled(store.tour || store.sourceTour)
        }
    }

    private func versionLabel(_ answer: SavedAnswer, number: Int) -> String {
        if let timestamp = answer.date {
            let today = Calendar.current.isDateInToday(timestamp)
            let formatted = timestamp.formatted(date: today ? .omitted : .numeric, time: .shortened)
            return String(localized: "Version \(number) · \(answer.label) · \(formatted)")
        }
        return String(localized: "Version \(number) · \(answer.label)")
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

struct ChannelFiles: View {
    @EnvironmentObject private var store: Store
    @State private var query = ""
    let close: () -> Void

    var body: some View {
        let rows = store.channel.files.filter { $0.matches(query) }
        List {
            if rows.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            ForEach(rows) { row in
                NavigationLink {
                    FileReview(row: row, close: close)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: row.file.symbol)
                            Text(row.date, style: .date)
                        }.font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: row.title).font(.headline).lineLimit(2)
                        if let source = row.file.source {
                            Text(source.address).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(verbatim: row.request).lineLimit(2).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Channel files")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Find a file, page or request")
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
                    Toggle("Include both saved texts", isOn: $full)
                } header: {
                    Text("Draft in \(store.channel.name)")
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
            DisclosureGroup("A · \(a.title)") { AttachmentContent(file: a.file) }
            DisclosureGroup("B · \(b.title)") { AttachmentContent(file: b.file) }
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
                section(
                    String(localized: "This thread"),
                    rows: visible.filter { $0.capture.route == selected.route })
                section(
                    String(localized: "Other answers in \(store.channel.name)"),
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
                                if let date = row.date {
                                    Text(
                                        "Version \(row.number) · \(date.formatted(date: .abbreviated, time: .shortened))"
                                    )
                                    .font(.caption).foregroundStyle(.secondary)
                                } else {
                                    Text("Version \(row.number)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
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
