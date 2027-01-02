import SwiftUI

private struct TitleSelection: View {
    let rows: [Evidence]
    @Binding var selection: Set<String>
    @State private var query = ""
    @Binding var expanded: Bool

    var body: some View {
        DisclosureGroup("Select by title", isExpanded: $expanded) {
            TextField("Word or phrase", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            let matches = Evidence.matchingTitles(query, in: rows)
            Text(
                "Searches commit titles and any loaded pull request titles on this iPhone. Check the list for changes with different wording."
            )
            .font(.footnote).foregroundStyle(.secondary)
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if matches.isEmpty {
                    Text("No matches. Your selection is unchanged.").font(.subheadline)
                } else {
                    Button("Select only matches (\(matches.count) of \(rows.count))") {
                        selection = matches
                        expanded = false
                    }
                }
            }
            if selection.count < rows.count {
                Button("Select all (\(rows.count))") {
                    selection = Set(rows.map(\.id))
                    expanded = false
                }
            }
        }
    }
}

struct SourceReview: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var github: GitHubConnections
    @State private var connectingGitHub = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var repo: String
    @State private var dates: PublicHistory.ReviewDates
    private let suggestions: [String]
    private let pastedRepository: String?
    @State private var changingRepository = false
    @State private var defaultDates = false
    @State private var continuingFrom: Channel.ReviewContinuation?
    private var lastCheck: Channel.ReviewContinuation? {
        store.channel.nextReview(for: repo, now: .now)
    }
    @State private var selection: Set<String>
    @State private var choosingTitles = false
    @State private var changingWindow = false
    @State private var destination: SourceDestination
    @State private var confirmingReview = false
    @State private var confirmingSelection = false
    @State private var confirmingRemainder = false
    @State private var confirmingPage = false
    @State private var confirmingPulls = false
    @State private var useSaved = true
    @State private var preview: Preview?
    @State private var problem: String?
    @State private var request: PublicHistory?
    @State private var lookup: PullLookup?
    @State private var lookupIndex = 0
    @State private var proposedLookup: PullLookup?
    @State private var lookupWarning: String?
    @State private var check: Check?

    private var fictionalCommits: Bool { store.sourceTour || store.personalTour }

    private struct Check {
        let source: PublicHistory
        let prior: Channel.ReviewContinuation
        let result: PublicHistory.Result?
        let owner: UUID?
    }

    @FocusState private var editing: Bool
    private let channelID: UUID
    private let savedCheck: RepositoryCheck?

    private func alertMatches(in preview: Preview) -> Set<String> {
        guard let savedCheck, savedCheck.repo == repo, savedCheck.window == preview.window,
            let notice = store.channel.publicNotice(owner: store.state.owner), notice.check == savedCheck.id,
            let alert = store.channel.onReturn?.alert, !alert.phrase.isEmpty
        else { return [] }
        return Set(preview.rows.filter(alert.matches).map(\.id))
    }

    private struct Preview {
        var rows: [Evidence]
        let range: String
        let window: DateInterval?
        let incomplete: Bool
        var highlighted: Set<String> = []
    }

    init(channel: Channel, owner: UUID?, continuing: String? = nil, alert: ReminderTap? = nil) {
        channelID = channel.id
        let review = SourceDestination(channel, owner: owner)
        _destination = State(initialValue: review)
        _useSaved = State(initialValue: review.routine == nil)
        let pending =
            continuing == nil && channel.selection == nil && channel.repositoryCheck?.active == false
            ? channel.repositoryCheck : nil
        savedCheck = pending
        let links = PublicHistory.suggestedRepos(in: channel.draft)
        pastedRepository =
            pending == nil && channel.selection == nil && continuing == nil && links.count == 1
            ? links.first : nil
        suggestions =
            pending == nil && channel.selection == nil && continuing == nil && links.count > 1 ? links : []
        if let pending, !pending.active {
            _repo = State(initialValue: pending.repo)
            _dates = State(initialValue: .init(start: pending.window.start, through: pending.window.end))
            let focused = alert.flatMap { channel.alertSelection(for: $0, owner: owner) }
            _selection = State(initialValue: pending.reviewSelection(focused: focused))
            if let rows = pending.reviewRows {
                _problem = State(initialValue: pending.message)
                _preview = State(
                    initialValue: Preview(
                        rows: rows, range: pending.range, window: pending.window,
                        incomplete: pending.incomplete, highlighted: focused ?? []))
            } else {
                _problem = State(
                    initialValue: pending.message
                        ?? "The read was interrupted. Check the dates before trying again.")
            }
            return
        }
        let project = continuing.flatMap { $0 == channel.repo && channel.selection == nil ? $0 : nil }
        _continuingFrom = State(initialValue: project.flatMap { channel.nextReview(for: $0, now: .now) })
        let proposed = links.count > 1 ? nil : channel.suggestedRepo ?? channel.repo
        _repo = State(initialValue: project ?? channel.selection?.repo ?? pastedRepository ?? proposed ?? "")
        let now = Date()
        if let window = channel.selection?.window {
            _dates = State(initialValue: .init(start: window.start, through: window.end))
        } else {
            let fallback = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
            let suggested = PublicHistory.suggestedDates(channel.draft, now: now)
            _defaultDates = State(initialValue: suggested == nil && !channel.draft.isEmpty)
            _dates = State(initialValue: suggested ?? .init(start: fallback, through: now))
        }
        _selection = State(initialValue: Set(channel.selection?.items.map(\.id) ?? []))
        if let saved = channel.selection {
            _preview = State(
                initialValue: Preview(
                    rows: saved.items, range: saved.range, window: saved.window,
                    incomplete: saved.incompleteCommits ?? saved.limited))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let preview {
                    if request != nil {
                        Section {
                            ProgressView("Reading earlier commits…")
                            Button("Stop") { request = nil }
                        }
                    }
                    if privateAccount?.needsReconnect == true { privateAccess }
                    attachmentDestination
                    evidence(preview).disabled(request != nil)
                    personalReview(preview)
                    checkAction
                    if !fictionalCommits && !preview.rows.isEmpty {
                        pullRequests(preview).disabled(request != nil)
                    }
                    if let problem { Text(problem).font(.subheadline) }
                } else if let savedCheck, savedCheck.canRepeatWindow, !changingWindow {
                    recovery(savedCheck)
                } else {
                    if pastedRepository == nil || privateAccount?.needsReconnect == true { privateAccess }
                    Section {
                        if !suggestions.isEmpty {
                            Menu("Choose a repository from your draft", systemImage: "link") {
                                ForEach(suggestions, id: \.self) { option in
                                    Button(option) { repo = option }
                                }
                            }
                        }
                        if pastedRepository == nil || changingRepository {
                            TextField("GitHub link or owner/project", text: $repo)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($editing)
                                .accessibilityIdentifier("public-repo")
                        } else {
                            Button("Change repository") {
                                changingRepository = true
                            }
                        }
                        if let lastCheck {
                            Toggle(
                                isOn: Binding(
                                    get: { continuingFrom == lastCheck },
                                    set: {
                                        check = nil
                                        continuingFrom = $0 ? lastCheck : nil
                                    }
                                )
                            ) {
                                if let next = lastCheck.nextReviewedStart {
                                    Text("Review missed period")
                                    Text(lastCheck.through.formatted() + " – " + next.formatted())
                                } else {
                                    Text("Since last complete review")
                                    Text(
                                        lastCheck.through,
                                        format: .dateTime.year().month().day().hour().minute().second())
                                }
                            }
                        }
                        if continuingFrom == nil || continuingFrom != lastCheck {
                            DatePicker(
                                "From", selection: $dates.start, in: ...Date.now, displayedComponents: .date
                            )
                            .accessibilityIdentifier("changes-from")
                            DatePicker(
                                "Through", selection: $dates.through, in: ...Date.now,
                                displayedComponents: .date
                            )
                            .accessibilityIdentifier("changes-through")
                        }
                    } header: {
                        Text(
                            (fictionalCommits ? "Fictional tour · " : "")
                                + (privateAccount.map { "Repository · @" + $0.login } ?? "Public repository"))
                    } footer: {
                        if pastedRepository == nil {
                            Text(
                                (continuingFrom == nil || continuingFrom != lastCheck
                                    ? dateExplanation
                                    : "Time shown in " + TimeZone.current.identifier
                                        + ". Includes a one-second overlap at reviewed boundaries. A boundary commit may appear again.")
                                    + (privateAccount.map {
                                        " GitHub receives the repository name and dates with @" + $0.login
                                            + "’s read-only access."
                                    } ?? " GitHub receives the repository name and dates. No account is used.")
                            )
                        }
                    }.disabled(request != nil)
                    Section {
                        if request != nil {
                            HStack {
                                ProgressView().accessibilityHidden(true)
                                Text("Reading public commits…")
                            }
                            Button("Stop") { request = nil }
                        } else {
                            Button(readChangesLabel, systemImage: "doc.text.magnifyingglass") {
                                editing = false
                                problem = nil
                                do {
                                    let text = repo.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let links = PublicHistory.suggestedRepos(in: text)
                                    let input = links.count == 1 ? links[0] : text
                                    if let continuingFrom {
                                        guard continuingFrom == lastCheck else {
                                            self.continuingFrom = nil
                                            throw Problem(
                                                "The previous review changed. Check the dates again.")
                                        }
                                        request = try continuingFrom.history(input)
                                    } else {
                                        request = try dates.history(input)
                                    }
                                } catch { problem = error.localizedDescription }
                            }.disabled(repo.isEmpty).accessibilityIdentifier("preview-commits")
                        }
                    } footer: {
                        if store.personalTour {
                            Text("Shows fictional commits. No request goes to GitHub.")
                        } else {
                            Text(
                                privateAccount.map { "Reads commits from GitHub with @" + $0.login + "." }
                                    ?? "Reads public commits from GitHub. No account used."
                            )
                        }
                    }
                    if pastedRepository != nil && privateAccount == nil { privateAccess }
                    if !store.tour && !store.sourceTour && continuingFrom == nil && request == nil,
                        privateAccount == nil, store.channel.repositoryCheck == nil,
                        store.channel.selection == nil
                    {
                        let question = store.draftToSave(in: channelID)
                        Section {
                            Button(
                                question == nil ? "Check in channel" : "Save question and check",
                                systemImage: "arrow.turn.down.left"
                            ) {
                                do {
                                    let text = repo.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let links = PublicHistory.suggestedRepos(in: text)
                                    let source = try dates.history(links.count == 1 ? links[0] : text)
                                    try store.checkRepository(source, in: channelID, saving: question)
                                    dismiss()
                                } catch { problem = error.localizedDescription }
                            }.disabled(repo.isEmpty).accessibilityIdentifier("check-in-channel")
                        } footer: {
                            Text(
                                (question == nil
                                    ? "" : "Your question moves to Saved drafts on this iPhone. ")
                                    + "Keep chatting while Blot checks. For a complete list, Blot also asks GitHub about pull requests for the first five commits. Review before sharing."
                            )
                        }
                    }
                    if let problem {
                        Section {
                            Text(problem)
                            if !store.personalTour, github.configured, privateAccount == nil {
                                Button("Connect GitHub for private access", systemImage: "lock.open") {
                                    connectingGitHub = true
                                }
                            }
                            checkAction
                            Button("Use pasted changes instead") {
                                if let savedCheck { store.endRepositoryCheck(savedCheck.id, discard: true) }
                                store.channel.selection = nil
                                store.save()
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle(
                pastedRepository != nil
                    ? "Review changes" : preview == nil ? "Public GitHub" : "Review commits"
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if let preview, canSaveReview(preview) {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Save for later", systemImage: "bookmark") {
                            do {
                                try store.saveCommitReview(preview.rows, selected: selection, to: destination)
                                dismiss()
                            } catch { problem = error.localizedDescription }
                        }
                        .accessibilityHint("Keeps your choices in this channel without attaching or sending")
                        .accessibilityIdentifier("save-commit-review")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let preview, !choosingTitles {
                    VStack(spacing: 12) {
                        Button {
                            attach(preview)
                        } label: {
                            Text(attachmentLabel(preview))
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                                .foregroundStyle(Color(uiColor: .systemBackground))
                                .background(Color(uiColor: .label), in: Capsule())
                        }.buttonStyle(.plain)
                            .disabled(
                                request != nil || lookup != nil || store.channel.target != nil
                                    || store.channel.parallelReview == true || needsFreeComposer
                                    || (!preview.rows.isEmpty && selection.isEmpty)
                            )
                            .accessibilityIdentifier("attach-commits")
                    }.padding().background(.bar)
                }
            }
            .task(id: request?.until) {
                guard let current = request else { return }
                check = nil
                let owner = store.state.owner
                do {
                    let result = try await fetch(current)
                    try Task.checkCancellation()
                    guard request?.until == current.until, store.channel.id == channelID else { return }
                    if let continuingFrom, continuingFrom != lastCheck {
                        self.continuingFrom = nil
                        throw Problem("The previous review changed. Check the dates again.")
                    }
                    let rows =
                        continuingFrom == nil
                        ? result.rows
                        : store.channel.comparingCommits(result.rows, for: current.repo, now: .now)
                    if let continuingFrom {
                        check = Check(source: current, prior: continuingFrom, result: result, owner: owner)
                    }
                    repo = current.repo
                    choosingTitles = false
                    selection = Set(result.rows.map(\.id))
                    preview = Preview(
                        rows: rows, range: current.range, window: current.window,
                        incomplete: result.incomplete)
                    problem = result.incomplete ? result.rateLimit?.message : nil
                } catch {
                    guard !Task.isCancelled, request?.until == current.until else { return }
                    if let continuingFrom {
                        check = Check(source: current, prior: continuingFrom, result: nil, owner: owner)
                    }
                    problem =
                        (error as? Problem)?.message ?? (error as? GitHubFailure)?.errorDescription
                        ?? "Couldn’t finish the read. Check your connection or paste the changes."
                }
                request = nil
            }
            .task(id: lookup?.id) {
                guard !fictionalCommits, let current = lookup else { return }
                defer { if lookup?.id == current.id { lookup = nil } }
                lookupWarning = nil
                let lease = github.lease(for: channelID)
                guard lease != nil || !github.blocksAnonymous(channelID) else { return }
                await current.run(
                    // An account's commits are never written to the public cache.
                    cache: lease == nil ? .shared : .none,
                    using: lease.map { github.reader($0) } ?? store.publicGitHubTransport(),
                    current: { commit in
                        lookup?.id == current.id && store.channel.id == channelID
                            && store.state.owner == destination.owner && !store.identityMismatch
                            && store.historyAvailable && !store.wasInBackground && current.repo == repo
                            && selection.contains(commit.id) && preview?.rows.contains(commit) == true
                    }, starting: { lookupIndex = $0 },
                    received: { commit, result in
                        guard let index = preview?.rows.firstIndex(of: commit) else { return }
                        if result.unavailable == true, let previous = commit.pulls,
                            previous.unavailable != true
                        {
                            lookupWarning =
                                "Couldn’t refresh " + String(commit.id.prefix(8))
                                + ". Showing the previous lookup."
                        } else {
                            preview?.rows[index].pulls = result
                        }
                    }, limited: { lookupWarning = $0 })
            }
            .onChange(of: dates) { _, _ in
                defaultDates = false
                check = nil
            }
            .onChange(of: repo) { _, _ in
                continuingFrom = nil
                check = nil
            }
            .sheet(isPresented: $connectingGitHub) {
                GitHubConnect(channel: (channelID, store.channel.name), reconnecting: privateAccount)
            }
            .onChange(of: github.bindings[channelID]) { _, _ in
                // A different account must never continue a read started by another.
                request = nil
                lookup = nil
            }
            .onChange(of: store.channel.id) { _, id in
                if id != channelID {
                    lookup = nil
                    request = nil
                    dismiss()
                }
            }
        }
    }

    private func canSaveReview(_ preview: Preview) -> Bool {
        guard let savedCheck, savedCheck == destination.check, !store.sourceTour, !store.tour,
            store.channel.archived != true, lookup == nil, request == nil, savedCheck.repo == repo,
            savedCheck.window == preview.window, savedCheck.incomplete == preview.incomplete,
            let candidate = try? savedCheck.savingReview(preview.rows, selected: selection)
        else { return false }
        return candidate != savedCheck
            && (savedCheck.reviewRows != preview.rows || savedCheck.reviewSelection() != selection)
    }

    private var privateAccount: GitHubAccount? { github.account(for: channelID) }

    /// Offered inline, never required. Public repositories work without it.
    @ViewBuilder private var privateAccess: some View {
        if !store.personalTour, let account = privateAccount {
            if account.needsReconnect == true {
                Section {
                    Text("GitHub access for @" + account.login + " expired or was revoked.")
                    Button("Reconnect @" + account.login, systemImage: "arrow.clockwise") {
                        connectingGitHub = true
                    }
                } footer: {
                    Text(
                        (preview?.incomplete == true
                            ? "Showing commits read before access stopped. Reconnect, or use current findings. "
                            : "") + "Blot won’t use another account in this channel.")
                }
            }
        } else if !store.personalTour && github.configured && (preview == nil) {
            Section {
                Button("Connect GitHub", systemImage: "lock.open") { connectingGitHub = true }
                    .accessibilityIdentifier("inline-connect-github")
            } header: {
                Text("Private repository")
            } footer: {
                Text(
                    "I need read access to its commits and pull requests. Blot explains what’s shared first.")
            }
        }
    }

    private var dateExplanation: String {
        let zone = TimeZone.current.identifier
        if defaultDates {
            return "Check the default dates. The range starts at midnight in " + zone + "."
        }
        if Calendar.current.isDateInToday(dates.through) {
            return "From midnight in " + zone + " until now."
        }
        return "Includes both dates in " + zone + "."
    }

    private var readChangesLabel: String {
        let text = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        let links = PublicHistory.suggestedRepos(in: text)
        let destination = links.count == 1 ? (links.first ?? text) : text
        return destination.isEmpty ? "Show changes" : "Show changes in " + destination
    }

    private var availableInstructions: String? {
        guard let check = destination.check, check.repo == repo else { return nil }
        if let question = destination.question { return question.text }
        guard preview?.window == check.window else { return nil }
        return destination.routine?.text
    }

    private var restoresQuestion: Bool {
        useSaved && availableInstructions != nil
    }

    private var needsFreeComposer: Bool {
        restoresQuestion
            && (!destination.canRestoreQuestion
                || (!store.canRevisit && store.draftToSave(in: channelID) == nil))
    }

    private func attachmentLabel(_ preview: Preview) -> String {
        if restoresQuestion && !destination.draft.isEmpty && !needsFreeComposer {
            return destination.routine == nil
                ? "Save draft and attach to question" : "Save draft and reuse instructions"
        }
        if restoresQuestion {
            return destination.routine == nil
                ? "Attach to saved question" : "Prepare with original instructions"
        }
        return preview.rows.isEmpty ? "Attach empty result" : "Attach selection (\(selection.count))"
    }

    @ViewBuilder private var attachmentDestination: some View {
        if let instructions = availableInstructions {
            let routine = destination.routine != nil
            Section {
                Picker("Attach to", selection: $useSaved) {
                    Text(routine ? "Original instructions" : "Saved question").tag(true)
                    Text(
                        destination.draft.isEmpty && destination.canRestoreQuestion
                            ? "New draft" : "Current draft"
                    ).tag(false)
                }.pickerStyle(.menu)
                let text = restoresQuestion ? instructions : destination.draft
                if !text.isEmpty { Text(text).privacySensitive() }
            } footer: {
                if needsFreeComposer {
                    Text(
                        "Finish the current draft or remove its attachments to reopen this question. You can also choose Current draft above."
                    )
                } else if restoresQuestion && !destination.draft.isEmpty {
                    Text("Your current text will move to Saved drafts. Nothing sends automatically.")
                } else if routine {
                    Text(
                        restoresQuestion
                            ? "Check the wording and dates before sending. You can edit the instructions in your draft."
                            : "Choose Original instructions to reuse the request and corrections from when you set up this check."
                    )
                } else if !restoresQuestion {
                    Text("The original question stays in Saved drafts.")
                }
            }
        }
        if let previous = destination.repo, previous != repo {
            Section {
                Text(
                    "Attaching changes the channel’s public source from " + previous + " to " + repo
                        + ". Return checks for the previous source will turn off.")
            }
        }
    }

    @ViewBuilder private func recovery(_ pending: RepositoryCheck) -> some View {
        Section {
            Label(pending.repo, systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
            Text(pending.range).font(.subheadline).foregroundStyle(.secondary)
            if let problem { Text(problem) }
        } header: {
            Text(pending.stage == .failed ? "Couldn’t check commits" : "Check interrupted")
        }
        Section {
            if store.channel.archived == true {
                Text("Restore this channel to check again.")
            } else if store.channel.target != nil || store.channel.parallelReview == true {
                Text("Finish the current reply or independent review to check again.")
            } else if let refusal = store.anonymousCheckRefusal(in: channelID) {
                // The saved check is anonymous. Offer only what can work here.
                Text(refusal)
                Button("Change source or dates", systemImage: "pencil") {
                    problem = nil
                    changingWindow = true
                }
            } else {
                Button("Check the same dates", systemImage: "arrow.clockwise") {
                    do {
                        try store.repeatCommitRead(pending, in: channelID)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }.accessibilityIdentifier("repeat-commit-check")
                Button("Change source or dates", systemImage: "pencil") {
                    problem = nil
                    changingWindow = true
                }
            }
            Button("Dismiss check", role: .destructive) {
                guard store.channel.id == channelID, store.channel.repositoryCheck == pending else {
                    problem = "This check changed. Review the latest result in the channel."
                    return
                }
                store.endRepositoryCheck(pending.id, discard: true)
                dismiss()
            }
        } footer: {
            Text(
                store.anonymousCheckRefusal(in: channelID) == nil
                    ? "Checking again sends only the repository name and dates to GitHub. Blot reads up to 40 default branch commits. Your draft stays here. Dismissing leaves these dates open for the next review."
                    : "Your draft stays here. Dismissing leaves these dates open for the next review."
            )
        }
    }

    @ViewBuilder private func personalReview(_ preview: Preview) -> some View {
        if let savedCheck, savedCheck.repo == repo, savedCheck.window == preview.window,
            request == nil, lookup == nil, !choosingTitles, !preview.incomplete,
            !store.tour, !store.sourceTour, let rows = destination.reviewableCommits(at: .now),
            rows
                == preview.rows.map({
                    Evidence(id: $0.id, title: $0.title, url: $0.url, committed: $0.committed)
                })
        {
            if Set(rows.map(\.id)) == selection {
                fullReview(preview)
            } else if !selection.isEmpty, !needsFreeComposer, store.channel.archived != true,
                store.channel.target == nil, store.channel.parallelReview != true,
                let portion = try? SourceSelection(
                    repo: repo, rows: preview.rows, selected: selection, range: preview.range,
                    incomplete: false, window: preview.window),
                destination.reviewAlongside(portion, at: .now) != nil
            {
                combinedReview(portion, count: rows.count)
            }
        } else if let savedCheck, savedCheck == destination.check, savedCheck.incomplete,
            store.anonymousCheckRefusal(in: channelID) == nil,
            !store.tour, !store.sourceTour, request == nil, lookup == nil, !choosingTitles,
            let portion = try? SourceSelection(
                repo: repo, rows: preview.rows, selected: selection,
                range: preview.range, incomplete: preview.incomplete, window: preview.window),
            let (_, remaining) = destination.splitReview(portion, now: .now)
        {
            Section {
                Button("Mark reviewed and continue", systemImage: "arrow.right.circle") {
                    confirmingRemainder = true
                }
                .accessibilityIdentifier("review-and-continue")
                .confirmationDialog(
                    "Check the remaining dates?", isPresented: $confirmingRemainder,
                    titleVisibility: .visible
                ) {
                    Button("Save and check remaining dates") {
                        do {
                            try store.reviewAndContinue(portion, to: destination)
                            dismiss()
                        } catch { problem = error.localizedDescription }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(verbatim: continuationMessage(portion, remaining: remaining))
                }
            } footer: {
                Text(
                    "Keep these commits in Saved checks. GitHub receives the repository and remaining dates, including one second of overlap. Nothing goes to ChatGPT."
                )
            }
        }
    }

    private func fullReview(_ preview: Preview) -> some View {
        Section {
            Button("Mark as reviewed", systemImage: "checkmark.circle") {
                confirmingReview = true
            }
            .accessibilityIdentifier("mark-commits-reviewed")
            .confirmationDialog(
                "Mark this period as reviewed?", isPresented: $confirmingReview,
                titleVisibility: .visible
            ) {
                Button("Mark as reviewed") {
                    do {
                        try store.markCommitsReviewed(destination, selected: selection)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    repo + " · " + preview.range
                        + "\nKeep this repository and the complete commit list in Saved checks. Pull request details won’t be saved. Your drafts stay as they are."
                )
            }
        } footer: {
            Text(
                "Save your place without sending to ChatGPT. You can turn on return checks from the channel title."
            )
        }
    }

    private func combinedReview(_ portion: SourceSelection, count: Int) -> some View {
        let selected = portion.items.count
        return Section {
            Button("Mark all reviewed and attach selection", systemImage: "checkmark.circle") {
                confirmingSelection = true
            }
            .accessibilityIdentifier("review-and-attach")
            .confirmationDialog(
                "Mark all \(count) commits as reviewed?", isPresented: $confirmingSelection,
                titleVisibility: .visible
            ) {
                Button("Mark all reviewed and attach \(selected)") {
                    do {
                        try store.attachSource(
                            portion, to: destination, useQuestion: restoresQuestion, markAllReviewed: true)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    verbatim: portion.repo + " · " + portion.range + "\n"
                        + "Save all titles and links on this iPhone. The next check can skip this period. "
                        + "Only your selection goes into the draft. Nothing sends now."
                        + (restoresQuestion && !destination.draft.isEmpty
                            ? " Your current text moves to Saved drafts." : ""))
            }
        } footer: {
            Text("Save the full list in Saved checks. Your draft will show partial coverage.")
        }
    }

    private func continuationMessage(_ portion: SourceSelection, remaining: PublicHistory) -> String {
        """
        Save the complete list for \(portion.range).
        Replace the partial result with up to 40 commits from \(remaining.repo) for \(remaining.range). Your drafts stay here.
        """
    }

    @ViewBuilder private var checkAction: some View {
        if let check, request == nil, lookup == nil, continuingFrom == check.prior,
            check.source.repo == repo, !store.sourceTour, !store.tour,
            let outcome = store.channel.commitCheckResult(
                check.source, from: check.prior,
                response: check.result, now: .now)
        {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    do {
                        try store.keepCheck(
                            check.source, from: check.prior, response: check.result,
                            in: channelID, owner: check.owner)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                } label: {
                    Label("Save check · " + outcome.rawValue, systemImage: "checkmark.circle")
                }
                .accessibilityIdentifier("save-local-check")
                Text(
                    outcome == .unchanged
                        ? "Save the dates in this channel without sending to ChatGPT. The next review will include any missed period."
                        : "Keep the dates on this iPhone. The next review will still cover this period."
                )
                .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func resumePage(_ saved: RepositoryCheck, preview: Preview) -> some View {
        if saved.canResumeCommits, store.anonymousCheckRefusal(in: channelID) == nil, !store.sourceTour,
            !store.tour,
            store.channel.archived != true,
            saved == destination.check, saved.reviewRows == preview.rows, saved.repo == repo,
            saved.window == preview.window, selection == Set(preview.rows.map(\.id)),
            lookup == nil, !choosingTitles
        {
            Button("Load next page of commits", systemImage: "arrow.down.circle") {
                confirmingPage = true
            }
            .accessibilityIdentifier("resume-commit-page")
            .confirmationDialog(
                "Keep these commits and load up to 20 more?", isPresented: $confirmingPage,
                titleVisibility: .visible
            ) {
                Button("Load next page") {
                    do {
                        try store.resumeCommitPage(destination)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    verbatim: "GitHub receives " + saved.repo + " and " + saved.range
                        + ". Changes between reads can leave gaps. Coverage stays partial. Nothing goes to ChatGPT."
                )
            }
        }
    }

    @ViewBuilder private func resumePulls(_ saved: RepositoryCheck, preview: Preview) -> some View {
        let pending = saved.unfinishedPulls
        if !pending.isEmpty, !fictionalCommits, store.channel.archived != true,
            store.anonymousCheckRefusal(in: channelID) == nil, saved == destination.check,
            saved.rows == preview.rows,
            selection == Set(preview.rows.map(\.id)), lookup == nil, !choosingTitles
        {
            let ids = pending.map { String($0.id.prefix(8)) }.joined(separator: ", ")
            Button("Resume pull request checks", systemImage: "arrow.clockwise") {
                confirmingPulls = true
            }
            .accessibilityIdentifier("resume-pull-checks")
            .confirmationDialog(
                "Check the remaining commits?", isPresented: $confirmingPulls, titleVisibility: .visible
            ) {
                Button("Continue in channel") {
                    do {
                        try store.resumePullChecks(destination)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    verbatim: "GitHub receives " + saved.repo + " and the full IDs for " + ids
                        + ". Blot keeps completed lookups and your drafts. Nothing goes to OpenAI.")
            }
        }
    }

    @ViewBuilder private func evidence(_ preview: Preview) -> some View {
        Section {
            Button {
                check = nil
                self.lookup = nil
                choosingTitles = false
                self.preview = nil
                lookupWarning = nil
                self.problem = nil
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(repo, systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
                        Text(preview.range).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "pencil")
                }.multilineTextAlignment(.leading)
            }.accessibilityHint("Change source or dates")
            if let savedCheck, savedCheck.review != nil, savedCheck.repo == repo,
                savedCheck.window == preview.window, savedCheck.reviewRows == preview.rows,
                savedCheck.reviewSelection() == selection
            {
                Label("Saved for later", systemImage: "bookmark.fill")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if savedCheck?.remainingDates == true {
                Text("Attaching includes only this period. Earlier commits stay in Saved checks.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if preview.incomplete {
                Label("Partial coverage. Other changes may exist.", systemImage: "exclamationmark.circle")
                if let savedCheck { resumePage(savedCheck, preview: preview) }
                if let window = preview.window, let shorter = PublicHistory.earlierHalf(repo, window: window)
                {
                    Button {
                        problem = nil
                        request = shorter
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Preview earlier half")
                            Text(shorter.range).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.disabled(lookup != nil)
                    Text(
                        "GitHub receives the repository and these dates. A new preview replaces your selection and linked pull requests here."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let savedCheck, savedCheck.repo == repo && savedCheck.window == preview.window {
                resumePulls(savedCheck, preview: preview)
                let checked = preview.rows.filter { $0.pulls != nil && $0.pulls?.unavailable != true }.count
                if !preview.rows.isEmpty {
                    Text(
                        "Pull requests checked for " + String(checked) + " of " + String(preview.rows.count)
                            + " commits. Each lookup includes up to ten pull requests."
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        } header: {
            if fictionalCommits { Text("Fictional tour") }
        } footer: {
            Text(
                "If you attach commits, your next message in " + store.channel.name
                    + " will send OpenAI the repository, time range and selected dates, titles and short IDs."
                    + (preview.rows.contains { $0.reviewedBefore == true && selection.contains($0.id) }
                        ? " It also flags which selected commits appeared in earlier complete reviews." : "")
            )
        }
        if preview.rows.isEmpty {
            Section { Text("GitHub returned no commits for this period on the default branch.") }
        } else {
            let matches = alertMatches(in: preview)
            let prioritized = !preview.highlighted.isEmpty && preview.highlighted.count < preview.rows.count
            if preview.rows.count > 1 {
                Section {
                    if prioritized && selection == preview.highlighted && !choosingTitles {
                        Button("Select all (\(preview.rows.count))", systemImage: "checkmark.circle") {
                            selection = Set(preview.rows.map(\.id))
                            choosingTitles = false
                        }.disabled(lookup != nil)
                    }
                    if restoresQuestion, let phrase = destination.question?.changePhrase {
                        let suggested = Evidence.matchingTitles(phrase, in: preview.rows)
                        if suggested.isEmpty {
                            Text(
                                "No loaded title mentions “" + phrase + "”. Check the list for other wording."
                            )
                            .font(.subheadline).foregroundStyle(.secondary).privacySensitive()
                        } else if suggested.count < preview.rows.count && selection != suggested {
                            Button {
                                selection = suggested
                                choosingTitles = false
                            } label: {
                                Text(
                                    verbatim: "Select only “" + phrase + "” matches ("
                                        + String(suggested.count) + ")")
                            }
                            .disabled(lookup != nil).privacySensitive()
                            .accessibilityHint("Matches loaded commit and pull request titles only")
                        }
                    }
                    let fresh = Evidence.newCommitIDs(in: preview.rows)
                    if !fresh.isEmpty, fresh.count < preview.rows.count, selection != fresh, fresh != matches
                    {
                        Button("Select only new commits (\(fresh.count))", systemImage: "checklist") {
                            selection = fresh
                            choosingTitles = false
                        }.disabled(lookup != nil)
                            .accessibilityHint("Excludes commits marked Reviewed before")
                    }
                    if !matches.isEmpty && matches.count < preview.rows.count && selection != matches {
                        Button("Select only alert matches (\(matches.count))", systemImage: "bell") {
                            selection = matches
                            choosingTitles = false
                        }.disabled(lookup != nil)
                    }
                    TitleSelection(rows: preview.rows, selection: $selection, expanded: $choosingTitles)
                        .id(preview.range).disabled(lookup != nil)
                }
            }
            Section(prioritized ? "Default branch · Alert matches first" : "Default branch") {
                ForEach(Evidence.showingFirst(preview.highlighted, in: preview.rows)) { row in
                    HStack(alignment: .top, spacing: 12) {
                        Button {
                            if !selection.insert(row.id).inserted {
                                if lookup?.commits.contains(row) == true { lookup = nil }
                                selection.remove(row.id)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(
                                    systemName: selection.contains(row.id)
                                        ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading, spacing: 6) {
                                    if row.reviewedBefore == true {
                                        Text("Reviewed before").font(.caption.weight(.medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    if matches.contains(row.id) {
                                        Label("Matches your alert", systemImage: "bell")
                                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    }
                                    Text(row.title.isEmpty ? "Untitled commit" : row.title)
                                    HStack {
                                        Text(String(row.id.prefix(8))).monospaced()
                                        if let date = row.committed { Text(date, style: .date) }
                                    }.font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle()).multilineTextAlignment(.leading)
                        }.buttonStyle(.plain)
                            .accessibilityValue(selection.contains(row.id) ? "Included" : "Excluded")
                            .accessibilityIdentifier("include-" + String(row.id.prefix(8)))
                        Link(destination: row.url) {
                            Image(systemName: "arrow.up.right").frame(width: 44, height: 44)
                        }.buttonStyle(.borderless).accessibilityLabel(
                            "Open commit " + String(row.id.prefix(8)))
                    }
                }
            }
        }
    }

    @ViewBuilder private func pullRequests(_ snapshot: Preview) -> some View {
        let selected = snapshot.rows.filter { selection.contains($0.id) }
        if !selected.isEmpty {
            let batch = PullLookup(repo: repo, selected: selected)
            Section {
                if let lookup, lookup.commits.indices.contains(lookupIndex) {
                    let layout =
                        typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        HStack {
                            ProgressView().accessibilityHidden(true)
                            let prefix = String(lookup.commits[lookupIndex].id.prefix(8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Checking " + prefix)
                                if lookup.commits.count > 1 {
                                    Text("Commit \(lookupIndex + 1) of \(lookup.commits.count)")
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }.accessibilityElement(children: .combine)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Button("Stop") { self.lookup = nil }
                            .buttonStyle(.borderless).frame(minHeight: 44)
                            .accessibilityLabel("Stop pull request checks")
                    }
                } else {
                    Menu {
                        if batch.commits.count > 1 {
                            Button("Check next \(batch.commits.count)…", systemImage: "checklist") {
                                proposedLookup = batch
                            }
                            Divider()
                        }
                        ForEach(selected) { row in
                            Button(String(row.id.prefix(8)) + " · " + row.title) {
                                lookupIndex = 0
                                lookup = PullLookup(repo: repo, commit: row)
                            }
                        }
                    } label: {
                        Label("Check linked pull requests", systemImage: "arrow.triangle.branch")
                    }
                    .confirmationDialog(
                        "Check these commits?",
                        isPresented: Binding(
                            get: { proposedLookup != nil }, set: { if !$0 { proposedLookup = nil } }
                        ), titleVisibility: .visible, presenting: proposedLookup
                    ) { proposal in
                        Button("Check \(proposal.commits.count) commits") {
                            guard proposal.repo == repo, proposal.commits == batch.commits else { return }
                            lookupIndex = 0
                            lookup = proposal
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { proposal in
                        let ids = proposal.commits.map { String($0.id.prefix(8)) }.joined(separator: ", ")
                        Text(
                            verbatim: "GitHub receives " + proposal.repo + " and the full IDs for " + ids
                                + ". Blot stops at the first failed lookup. Nothing goes to OpenAI.")
                    }
                }
                if let lookupWarning {
                    Text(lookupWarning).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(selected) { row in
                    if let pulls = row.pulls {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(String(row.id.prefix(8)) + " · " + pulls.summary)
                                .font(.subheadline.weight(.medium))
                            PullLinks(review: pulls)
                            Button("Remove lookup") {
                                if lookup?.commits.contains(row) == true { lookup = nil }
                                lookupWarning = nil
                                if let i = preview?.rows.firstIndex(where: { $0.id == row.id }) {
                                    preview?.rows[i].pulls = nil
                                }
                            }.buttonStyle(.borderless).font(.subheadline)
                        }
                    }
                }
            } footer: {
                Text(
                    "GitHub receives each full commit ID. Sending shares up to 10 linked pull request numbers, titles and statuses per commit with OpenAI. Remove a lookup to leave it out."
                )
            }
        }
    }

    private func fetch(_ source: PublicHistory) async throws -> PublicHistory.Result {
        #if DEBUG
            if fictionalCommits {
                let examples = [
                    ("a839f024", "Move plan selection to the first tap"),
                    ("b735aac0", "Refresh internal test snapshots"),
                    ("ceb280c3", "Clarify the trial start button on iOS"),
                ]
                return PublicHistory.Result(
                    rows: examples.map { item in
                        Evidence(id: item.0, title: item.1, url: URL(string: "https://example.org")!)
                    }, incomplete: false)
            }
        #endif
        if let account = privateAccount {
            guard let lease = github.lease(for: channelID), lease.account == account.id else {
                throw GitHubFailure.expired
            }
            return try await github.read(source, lease: lease)
        }
        // Never read anonymously while this channel's binding is unknown.
        guard !github.blocksAnonymous(channelID) else { throw GitHubFailure.unreadable }
        return try await source.read(using: store.publicGitHubTransport())
    }

    private func attach(_ preview: Preview) {
        guard store.channel.id == channelID, store.channel.target == nil,
            store.channel.parallelReview != true
        else { return }
        do {
            let snapshot = try SourceSelection(
                repo: repo, rows: preview.rows, selected: selection,
                range: preview.range, incomplete: preview.incomplete, window: preview.window)
            try store.attachSource(snapshot, to: destination, useQuestion: restoresQuestion)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

struct AnswerPortion: View {
    let id: UUID
    @Binding var endings: Set<UUID>
    var number: Int? = nil

    var body: some View {
        LabeledContent("Part to use") {
            Picker(
                "Part to use",
                selection: Binding(
                    get: { endings.contains(id) },
                    set: { ending in
                        if ending { endings.insert(id) } else { endings.remove(id) }
                    })
            ) {
                Text("Beginning").tag(false)
                Text("End").tag(true)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel(number.map { "Part to use for Answer " + String($0) } ?? "Part to use")
            .frame(minHeight: 44)
        }
    }
}

struct ResultPicker: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var matches: [ResultLink]?
    @State private var endings = Set<UUID>()
    @State private var failure = false
    let channelID: UUID

    init(channel: Channel) { channelID = channel.id }

    private var selected: [ResultLink] { store.channel.references }

    @ViewBuilder private var attached: some View {
        if !selected.isEmpty {
            Section {
                ForEach(Array(selected.enumerated()), id: \.element.id) { index, link in
                    HStack {
                        if let result = store.state.reviewed(link, in: channelID) {
                            NavigationLink(value: link) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(link.label(at: index) + " · " + result.channelName)
                                        .font(.subheadline.weight(.medium))
                                    Text(result.excerpt).lineLimit(2).foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Label(
                                "Answer " + String(index + 1) + " unavailable",
                                systemImage: "exclamationmark.circle")
                            Spacer()
                        }
                        Button {
                            failure = !store.selectAnswer(link, in: channelID, adding: false)
                        } label: {
                            Image(systemName: "minus.circle").frame(width: 44, height: 44)
                        }.buttonStyle(.borderless).accessibilityLabel("Remove answer " + String(index + 1))
                            .accessibilityIdentifier("remove-answer-" + String(index + 1))
                    }
                }
            } header: {
                Text("Attached to " + store.channel.name + (store.tour ? " · Tour" : ""))
            } footer: {
                Text(
                    "Your next message includes the selected excerpts in this order. Remove unavailable answers before sending."
                )
            }
        }
    }

    @ViewBuilder private var candidates: some View {
        if selected.count < ResultLink.limit {
            if let matches {
                let available = matches.filter { match in !selected.contains { $0.id == match.id } }
                if available.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "No more answers" : "No matches", systemImage: "text.quote",
                        description: Text(
                            "Finished answers appear here. To include another channel, open its title and turn on Allow result selection."
                        )
                    ).listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(available) { link in
                            if let result = store.state.reviewed(link, in: channelID) {
                                NavigationLink(value: link) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        heading(result)
                                        Text(result.title).font(.headline).lineLimit(2)
                                        Text(result.excerpt).foregroundStyle(.secondary).lineLimit(3)
                                    }.padding(.vertical, 5)
                                }
                            }
                        }
                    } header: {
                        Text("Choose up to " + String(ResultLink.limit))
                    } footer: {
                        Text("Showing up to 60 recent matches from this channel and channels you’ve allowed.")
                    }
                }
            } else {
                ProgressView("Finding answers…")
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                attached
                candidates
            }.navigationTitle("Earlier answers")
                .searchable(text: $query, prompt: "Search answers and requests")
                .task(id: query) {
                    if !query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
                    guard !Task.isCancelled else { return }
                    let snapshot = store.state
                    let search = query
                    let destination = channelID
                    let task = Task.detached(priority: .userInitiated) {
                        snapshot.results(in: destination, matching: search)
                    }
                    let found = await withTaskCancellationHandler(
                        operation: { await task.value }, onCancel: { task.cancel() })
                    if !Task.isCancelled { matches = found.map(\.link) }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
                .navigationDestination(for: ResultLink.self) { original in
                    let included = selected.contains(original)
                    let link = selection(original, included: included)
                    if let result = store.state.reviewed(link, in: channelID) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                heading(result)
                                Text(result.title).font(.title2.bold())
                                if result.truncated && !included {
                                    AnswerPortion(id: link.id, endings: $endings)
                                        .accessibilityIdentifier("answer-portion")
                                }
                                Divider()
                                Text(verbatim: result.excerpt).lineSpacing(3).textSelection(.enabled)
                                if result.truncated {
                                    Text(
                                        link.ending == true
                                            ? "Ending · Earlier text omitted"
                                            : "Beginning · Later text omitted"
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                            }.padding(20)
                        }
                        .navigationTitle("Review answer").navigationBarTitleDisplayMode(.inline)
                        .safeAreaInset(edge: .bottom) {
                            VStack(spacing: 12) {
                                Text(
                                    "When you send in " + store.channel.name
                                        + ", OpenAI receives the selected answer text. This selection only includes the excerpt above."
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                                Button {
                                    if store.selectAnswer(link, in: channelID, adding: !included) {
                                        dismiss()
                                    } else {
                                        failure = true
                                    }
                                } label: {
                                    Text(
                                        included
                                            ? "Remove answer" : "Attach answer " + String(selected.count + 1)
                                    ).font(.headline)
                                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                                        .foregroundStyle(Color(uiColor: .systemBackground))
                                        .background(Color(uiColor: .label), in: Capsule())
                                }.buttonStyle(.plain)
                            }.padding().background(.bar)
                        }
                    } else {
                        ContentUnavailableView(
                            "Answer unavailable", systemImage: "text.quote",
                            description: Text(
                                "The source was revised, removed or made private. Choose a new answer."))
                    }
                }
        }
        .alert("Couldn’t update the selection", isPresented: $failure) {
            Button("OK") {}
        } message: {
            Text("Check access to the answer and available storage. Your draft is unchanged.")
        }
        .onChange(of: store.channel.id) { _, id in if id != channelID { dismiss() } }
    }

    private func selection(_ original: ResultLink, included: Bool) -> ResultLink {
        guard !included, endings.contains(original.id) else { return original }
        var link = original
        link.ending = true
        return link
    }

    private func heading(_ result: ResultSummary) -> some View {
        HStack {
            Label(result.channelName, systemImage: "number")
            Spacer()
            Text(result.date, style: .date)
        }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
    }
}

struct PullLinks: View {
    let review: PullReview
    var cited: Set<URL> = []
    var body: some View {
        ForEach(review.items) { pull in
            Link(destination: pull.url) {
                Label(
                    (cited.contains(pull.url) ? "Cited · " : "") + pull.label, systemImage: "arrow.up.right")
            }.buttonStyle(.borderless)
        }
    }
}

struct CommitLinks: View {
    let item: Evidence
    var cited: Set<URL> = []
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Link(destination: item.url) {
                Label(
                    (cited.contains(item.url) ? "Cited · " : "") + String(item.id.prefix(8)) + " · "
                        + item.title, systemImage: "arrow.up.right")
            }
            if item.reviewedBefore == true {
                Text("Reviewed before").font(.caption).foregroundStyle(.secondary)
            }
            if let pulls = item.pulls {
                Text(pulls.summary).foregroundStyle(.secondary)
                PullLinks(review: pulls, cited: cited)
            }
        }
    }
}

/// Search text stays separate from the draft, including on repeated opens.
struct DocumentationPicker: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channel: UUID
    let owner: UUID?
    @State private var query = ""
    @State private var results: [Documentation.Page]?
    @State private var review: Documentation.Review?
    @State private var term = ""
    @State private var matches = [Int]()
    @State private var filtering: UUID?
    @State private var position = 0
    @State private var watching = false
    @State private var kept = Set<Int>()
    @State private var reviewing = false
    @State private var selectionIssue: String?

    private var index: Int? {
        guard let review, matches.indices.contains(position),
            review.excerpts.indices.contains(matches[position])
        else { return nil }
        return matches[position]
    }

    private var file: Passage? {
        guard let review else { return nil }
        if reviewing { return try? review.attachment(kept) }
        guard kept.isEmpty, let index else { return nil }
        return review.excerpts[index]
    }

    private func toggle(_ index: Int, in review: Documentation.Review) {
        selectionIssue = nil
        if kept.remove(index) != nil {
            if kept.isEmpty { reviewing = false }
            return
        }
        do {
            let proposed = kept.union([index])
            _ = try review.attachment(proposed)
            kept = proposed
        } catch {
            selectionIssue = error.localizedDescription
        }
    }

    private func watch(_ selection: Passage, onAppReturn: Bool) {
        guard current else { return }
        do {
            try store.changeDocsWatch(
                .start(selection, onAppReturn: onAppReturn), channel: channel, owner: owner, expected: nil)
            dismiss()
        } catch { issue = error.localizedDescription }
    }

    @ViewBuilder private func excerpts(_ review: Documentation.Review) -> some View {
        if reviewing {
            Button("Back to page", systemImage: "chevron.left") { reviewing = false }
            ForEach(kept.sorted(), id: \.self) { number in
                Button("Remove excerpt \(number + 1)", systemImage: "minus.circle") {
                    toggle(number, in: review)
                }
            }
            if let file { AttachmentContent(file: file) }
        } else {
            Button(
                kept.isEmpty ? "Back to results" : "Clear selection and return to results",
                systemImage: "chevron.left"
            ) { select(nil) }
            browse(review)
            if let index {
                if review.excerpts.count > 1 {
                    let included = kept.contains(index)
                    Button(
                        included ? "Remove excerpt \(index + 1)" : "Keep excerpt \(index + 1)",
                        systemImage: included ? "checkmark.circle.fill" : "plus.circle"
                    ) {
                        toggle(index, in: review)
                    }
                    .accessibilityHint("Choose up to four excerpts to review together.")
                    .accessibilityIdentifier("docs-keep")
                    if let selectionIssue {
                        Text(selectionIssue).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if kept.isEmpty && store.channel.docsWatch == nil && store.channel.archived != true {
                    let selection = review.excerpts[index]
                    Button("Watch this text…", systemImage: "eye") { watching = true }
                        .disabled(!current)
                        .confirmationDialog(
                            "When should Blot check for changes?",
                            isPresented: $watching, titleVisibility: .visible
                        ) {
                            Button("When I open this channel") { watch(selection, onAppReturn: false) }
                            Button("When I open Blot") { watch(selection, onAppReturn: true) }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text(
                                (selection.documentation?.address ?? "")
                                    + "\n\nBlot saves this excerpt in " + store.channel.name
                                    + " and checks it at most once a day. Checking when you open Blot includes visits to other channels. Only the page address goes to OpenAI Docs. No plan usage or background requests."
                            )
                        }
                }
                AttachmentContent(file: review.excerpts[index])
            }
        }
    }

    private func select(_ review: Documentation.Review?) {
        self.review = review
        kept = []
        reviewing = false
        selectionIssue = nil
        filtering = nil
        term = ""
        matches = review.map { Array($0.excerpts.indices) } ?? []
        position = 0
        issue = nil
    }

    @ViewBuilder private func browse(_ review: Documentation.Review) -> some View {
        if review.excerpts.count > 1 {
            TextField(
                "Filter excerpts on this iPhone",
                text: Binding(
                    get: { term },
                    set: {
                        guard term != $0 else { return }
                        term = $0
                        filtering = UUID()
                        matches = []
                        position = 0
                    })
            )
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .accessibilityIdentifier("docs-filter")
            if filtering != nil {
                ProgressView("Filtering on this iPhone…")
            } else if matches.isEmpty {
                Text("No matching excerpts. Try a shorter phrase.").foregroundStyle(.secondary)
            } else if matches.count > 1 {
                HStack {
                    Button {
                        position = max(0, position - 1)
                    } label: {
                        Label("Previous excerpt", systemImage: "chevron.left").frame(
                            minWidth: 44, minHeight: 44)
                    }.disabled(position == 0)
                    Spacer()
                    Text("\(position + 1) of \(matches.count)")
                        .monospacedDigit().contentTransition(.numericText())
                        .accessibilityLabel("Selection \(position + 1) of \(matches.count)")
                    Spacer()
                    Button {
                        if position + 1 < matches.count { position += 1 }
                    } label: {
                        Label("Next excerpt", systemImage: "chevron.right").frame(minWidth: 44, minHeight: 44)
                    }.disabled(position + 1 >= matches.count)
                }
                .buttonStyle(.borderless).labelStyle(.iconOnly).controlSize(.large)
            }
        }
    }
    @State private var issue: String?
    @State private var pending: Request?

    private enum Request: Equatable {
        case search(String)
        case fetch(Documentation.Page)
    }

    private var current: Bool {
        store.channel.id == channel && store.state.owner == owner && !store.identityMismatch && !store.tour
            && !store.sourceTour && store.canAttachPage
    }

    var body: some View {
        NavigationStack {
            List {
                if let review {
                    Section {
                        excerpts(review)
                    } footer: {
                        Text(
                            "Attaching saves this text and its source in " + store.channel.name
                                + ". Sending your draft shares them with ChatGPT.")
                    }
                } else {
                    Section {
                        TextField("Search public documentation", text: $query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onChange(of: query) { _, _ in
                                results = nil
                                issue = nil
                            }
                            .accessibilityIdentifier("docs-query")
                        Button("Search", systemImage: "magnifyingglass") {
                            results = nil
                            pending = .search(query)
                        }.disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !current)
                    } footer: {
                        Text(
                            "OpenAI Docs receives the search terms and the page you choose. No account or channel history is shared. Use public information only."
                        )
                    }.disabled(pending != nil)
                    if let results {
                        if results.isEmpty {
                            Text("No matching pages. Try another search.")
                        } else {
                            Section("Top matches") {
                                ForEach(results) { page in
                                    Button {
                                        pending = .fetch(page)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(verbatim: page.title).font(.body.weight(.medium))
                                            Text(verbatim: page.url.absoluteString).font(.footnote)
                                                .foregroundStyle(.secondary)
                                        }.multilineTextAlignment(.leading).padding(.vertical, 5)
                                    }.accessibilityHint("Read this page from OpenAI Docs")
                                }
                            }.disabled(pending != nil || !current)
                        }
                    }
                }
                if pending != nil {
                    HStack {
                        ProgressView()
                        Spacer()
                        Button("Stop") { pending = nil }
                    }
                }
                if let issue { Text(issue).foregroundStyle(.secondary) }
            }
            .navigationTitle(reviewing ? "Review excerpts" : "OpenAI Docs").navigationBarTitleDisplayMode(
                .inline
            )
            .onChange(of: index) { _, _ in selectionIssue = nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if !kept.isEmpty && !reviewing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Review (\(kept.count))") { reviewing = true }
                            .accessibilityIdentifier("docs-review")
                    }
                } else if let file {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Attach") {
                            guard current, let id = store.beginFileSelection() else { return }
                            Task {
                                if await store.attachFile(id, read: { file }) {
                                    dismiss()
                                } else {
                                    issue = "Couldn’t attach this page. Check your draft."
                                }
                            }
                        }.disabled(!current).accessibilityIdentifier("docs-attach")
                    }
                }
            }
            .task(id: filtering) {
                guard let filtering, let review else { return }
                let query = term
                if !query.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                guard !Task.isCancelled else { return }
                let filtered = await review.filtered(query)
                guard !Task.isCancelled, self.filtering == filtering else { return }
                position = 0
                matches = filtered
                self.filtering = nil
            }
            .task(id: pending) {
                guard let pending, current else { return }
                issue = nil
                defer { if !Task.isCancelled && self.pending == pending { self.pending = nil } }
                do {
                    let docs = Documentation()
                    switch pending {
                    case .search(let text):
                        let pages = try await docs.search(text)
                        guard !Task.isCancelled, current, self.pending == pending else { return }
                        results = pages
                    case .fetch(let page):
                        let value = try await docs.fetch(page)
                        guard !Task.isCancelled, current, self.pending == pending else { return }
                        select(value)
                    }
                } catch {
                    guard !Task.isCancelled, self.pending == pending else { return }
                    issue =
                        (error as? Problem)?.message
                        ?? "Couldn’t read OpenAI Docs. Check your connection and try again."
                }
            }
        }
    }
}

struct DocsWatchDetails: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    var close: (() -> Void)? = nil
    @State private var problem: String?
    @State private var stopping = false
    @State private var accepting = false
    @State private var comparing = false
    @State private var prepared = false

    var body: some View {
        List {
            if let watch = store.channel.docsWatch, watch.id == id {
                Section {
                    Text(verbatim: watch.baseline.name).font(.headline)
                    if let link = watch.baseline.documentation?.link {
                        Link(link.absoluteString, destination: link)
                    }
                    if store.state.owner != watch.owner {
                        Text("Paused after an account change. Stop this check and choose the excerpt again.")
                    } else if store.docsChecks[id] != nil {
                        ProgressView("Checking OpenAI Docs…")
                    } else {
                        Text(
                            watch.notice
                                ?? (watch.outcome == .matched ? "Text matches" : "Saved for comparison"))
                    }
                    LabeledContent(
                        watch.outcome == .saved ? "Saved" : "Last attempt", value: watch.attempted.formatted()
                    )
                    if watch.pending == nil && watch.owner == store.state.owner {
                        LabeledContent("Next visit after", value: watch.next.formatted())
                    }
                } footer: {
                    Text(
                        watch.onAppReturn == true
                            ? "Blot checks this public page when you open the app, even in another channel. Once a day at most. No plan usage."
                            : "Blot checks this public page when you open this channel. Once a day at most. No plan usage."
                    )
                }
                if let incoming = watch.pending, watch.owner == store.state.owner {
                    differences(watch, incoming)
                } else {
                    Section("Watching") { AttachmentContent(file: watch.baseline) }
                }
                Section {
                    Button("Stop checking", role: .destructive) { stopping = true }
                        .confirmationDialog(
                            "Stop and remove these saved check copies?", isPresented: $stopping,
                            titleVisibility: .visible
                        ) {
                            Button("Stop checking", role: .destructive) { apply(.stop, watch) }
                        } message: {
                            Text("Drafts and conversation history stay in this channel.")
                        }
                }
            }
        }
        .navigationTitle("OpenAI Docs").navigationBarTitleDisplayMode(.inline)
        .alert("Docs check", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }))
        {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private func differences(_ watch: DocsWatch, _ incoming: Passage) -> some View {
        Section {
            if let change = PageComparison.Change(watch.baseline.text, incoming.text) {
                Text("Before").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Text(verbatim: change.before).textSelection(.enabled)
                Text("Now").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Text(verbatim: change.after).textSelection(.enabled)
            } else {
                Text("The text matches, but the page coverage changed.")
            }
            DisclosureGroup("Saved copy") { AttachmentContent(file: watch.baseline) }
            DisclosureGroup("Latest copy") { AttachmentContent(file: incoming) }
        } header: {
            Text("First difference")
        } footer: {
            Text("Edits earlier on the page can shift numbered excerpts. Checks pause while you review.")
        }
        Section {
            if let pair = TextComparison(.watch(watch), in: store.channel, owner: store.state.owner) {
                Button("Ask about changes", systemImage: "text.bubble") { comparing = true }
                    .sheet(
                        isPresented: $comparing,
                        onDismiss: {
                            guard prepared else { return }
                            prepared = false
                            if let close { close() } else { dismiss() }
                        }
                    ) {
                        NavigationStack {
                            TextComparisonReview(pair: pair) {
                                prepared = true
                                comparing = false
                            }
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Cancel") { comparing = false }
                                }
                            }
                        }
                    }
            }
            Button("Attach latest to draft", systemImage: "paperclip") { apply(.attach, watch) }
                .disabled(!store.channel.acceptsShare || watch.owner != store.state.owner)
            Button("Use latest for future checks") { accepting = true }
                .confirmationDialog(
                    "Replace the saved copy and resume checking?", isPresented: $accepting,
                    titleVisibility: .visible
                ) {
                    Button("Replace saved copy") { apply(.accept, watch) }
                }
        } footer: {
            Text(
                "Attaching adds the latest text and source to your draft. Only sending your message shares them with ChatGPT."
            )
        }
    }

    private func apply(_ action: Store.DocsAction, _ watch: DocsWatch) {
        do {
            try store.changeDocsWatch(
                action, channel: watch.channel, owner: store.state.owner, expected: watch)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
