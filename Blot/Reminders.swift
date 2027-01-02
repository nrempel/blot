import BackgroundTasks
import SwiftUI
import UserNotifications

/// A local nudge has no credentials, automatic run or conversation text.
final class ReminderDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate,
    ObservableObject
{
    @Published var navigation = ReminderNavigation()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else {
            completionHandler()
            return
        }
        let request = response.notification.request
        let tap = ReminderTap(
            identifier: Self.tapIdentifier(request.identifier),
            attempt: request.content.userInfo["attempt"] as? String,
            version: request.content.userInfo["version"].map { $0 as? String ?? "" },
            proactiveKind: request.content.userInfo["kind"] as? String)
        DispatchQueue.main.async {
            if let tap { self.navigation.receive(tap) }
            completionHandler()
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if Self.quietHours.isQuiet(at: .now) {
            completionHandler([])
        } else {
            completionHandler(
                notification.request.content.interruptionLevel == .passive ? [.list] : [.banner, .list])
        }
    }

    @MainActor static var inBackground: Bool {
        UIApplication.shared.applicationState == .background
    }

    static func requestDueAccess() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }

    @MainActor static func addDueAlert(_ id: UUID, schedule: ReminderSchedule) async throws {
        let trigger = UNCalendarNotificationTrigger(dateMatching: schedule.components, repeats: false)
        try await addReminder(id, trigger: trigger)
    }

    static func clearCheck(_ id: UUID) {
        let identifiers = ["check." + id.uuidString]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    static func canPostCheck() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    static func post(_ notice: CheckAlert.Notice) async throws {
        let center = UNUserNotificationCenter.current()
        try Task.checkCancellation()
        guard
            let notification = ProactiveNotification.plan(
                kind: notice.outcome == .changes ? .changeDetected : .checkFailed,
                channelAlerts: .whenSomethingChanges, quietHours: quietHours, at: .now,
                assignmentID: notice.check, causeKey: notice.outcome == .changes ? nil : "public-check")
        else { return }
        try await center.add(
            UNNotificationRequest(
                identifier: notice.identifier, content: content(notification, attempt: notice.rule),
                trigger: nil))
    }

    static func post(_ notice: ResultAlert.Notice) async throws {
        guard
            let notification = ProactiveNotification.plan(
                kind: notice.needsReview ? .needsYou : .resultReady,
                channelAlerts: .whenSomethingChanges, quietHours: quietHours, at: .now,
                assignmentID: notice.turn)
        else { return }
        let center = UNUserNotificationCenter.current()
        let content = Self.content(notification, attempt: notice.attempt)
        content.userInfo["kind"] =
            notice.needsReview
            ? ScheduledProactiveNotification.Kind.needsDecision.rawValue
            : ScheduledProactiveNotification.Kind.workFinished.rawValue
        try await center.add(
            UNNotificationRequest(
                identifier: notification.identifier, content: content,
                trigger: nil))
        center.removePendingNotificationRequests(withIdentifiers: [notice.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [notice.identifier])
    }

    @MainActor static func clear(_ ids: [UUID], includingResults: Bool = false) {
        forgetDeferredReminders(ids)
        var identifiers = ids.flatMap { [$0.uuidString, "reminder." + $0.uuidString] }
        if includingResults {
            identifiers += ids.flatMap { ["result." + $0.uuidString, "assignment." + $0.uuidString] }
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    static func reminderID(_ identifier: String) -> UUID? {
        UUID(uuidString: identifier)
            ?? (identifier.hasPrefix("reminder.") ? UUID(uuidString: String(identifier.dropFirst(9))) : nil)
    }

    static var quietHours: QuietHours {
        UserDefaults.standard.data(forKey: QuietHours.settingsKey)
            .flatMap { try? JSONDecoder().decode(QuietHours.self, from: $0) } ?? QuietHours()
    }

    private static func tapIdentifier(_ identifier: String) -> String {
        if let id = reminderID(identifier) { return id.uuidString }
        return identifier
    }

    static func content(
        _ notification: ProactiveNotification, attempt: UUID? = nil, version: String? = nil
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.interruptionLevel = notification.interruptionLevel == .active ? .active : .passive
        if let attempt { content.userInfo["attempt"] = attempt.uuidString }
        if let version { content.userInfo["version"] = version }
        return content
    }

}

/// Dialogs owned by a row or a pushed screen are invisible to the root
/// navigation stack. Hold a separate token for each visible presentation.
private struct ReminderDeferral: ViewModifier {
    @EnvironmentObject private var reminders: ReminderDelegate
    @State private var id = UUID()
    let active: Bool

    func body(content: Content) -> some View {
        content
            .onAppear {
                if active { reminders.navigation.setPresented(true, for: id) }
            }
            .onChange(of: active) { _, value in
                reminders.navigation.setPresented(value, for: id)
            }
            .onDisappear {
                if active { reminders.navigation.setPresented(false, for: id) }
            }
    }
}

extension View {
    func deferReminderNavigation(while active: Bool) -> some View {
        modifier(ReminderDeferral(active: active))
    }
}

struct ReminderProposalAction: View {
    @EnvironmentObject private var store: Store
    let turn: Turn
    let review: () -> Void
    @AppStorage private var records: Data?

    init(turn: Turn, key: String, review: @escaping () -> Void) {
        self.turn = turn
        self.review = review
        _records = AppStorage(key)
    }

    var body: some View {
        if let saved = SavedReminder.decode(records).first(where: { $0.value.proposalID == turn.id }) {
            if store.channel.turns.contains(where: { $0.id == saved.key }) {
                Text("Reminder set · " + saved.value.schedule.summary)
                Button("Edit", action: review).frame(minHeight: 44)
                    .accessibilityIdentifier("edit-proposal-reminder")
            } else {
                Text("Reminder removed. The original answer is unavailable.")
            }
        } else {
            if RoutineSummary.onlyOnChange(turn.prompt) {
                Text("I can’t check for changes here. I can offer a reminder instead.")
            }
            Button("Review reminder", action: review).frame(minHeight: 44)
                .accessibilityIdentifier("review-local-proposal")
        }
    }
}

struct ReminderSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    let prompt: String
    let channel: String
    let previewOnly: Bool
    private let due: Date?
    private let proposal: RecurringRevisit?
    @State private var savedProposalID: UUID?
    @State private var version: String?
    @State private var what: String
    @State private var date: Date
    @State private var frequency: ReminderSchedule.Frequency
    @State private var zone: TimeZone
    @State private var existing = false
    @State private var loading = true
    @State private var saving = false
    @State private var issue: String?

    init(
        id: UUID, prompt: String, channel: String, previewOnly: Bool, initial: Date? = nil,
        proposal: RecurringRevisit? = nil, generation: UUID? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.channel = channel
        self.previewOnly = previewOnly
        self.proposal = proposal
        due = initial
        let now = Date.now
        _what = State(initialValue: proposal?.requiresSubstitution == true ? "Revisit this answer" : prompt)
        _version = State(initialValue: (generation ?? proposal?.sample.options.first?.generation)?.uuidString)
        _zone = State(initialValue: proposal?.timeZone ?? .current)
        _frequency = State(initialValue: proposal?.frequency ?? .once)
        _date = State(
            initialValue: proposal?.suggestion(after: now, zone: .current)
                ?? max(initial ?? now.addingTimeInterval(3600), now.addingTimeInterval(60)))
    }

    private var available: Bool {
        !previewOnly && !store.tour && !store.sourceTour && !store.locked && !store.identityMismatch
            && !store.away && !store.usesFictionalIntentWorkspace && store.channel.archived != true
            && (proposal == nil || proposal == store.recurringRevisit)
            && store.channel.reminderTarget(id, prompt: prompt, due: due)
    }

    private var schedule: ReminderSchedule {
        ReminderSchedule(date: date, frequency: frequency, zone: zone)
    }

    private var trigger: UNCalendarNotificationTrigger {
        UNCalendarNotificationTrigger(dateMatching: schedule.components, repeats: frequency != .once)
    }

    private var canSave: Bool {
        available && !loading && !saving && !what.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (version == nil || store.reminderReview(id, version: version) != nil)
            && trigger.nextTriggerDate() != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if proposal?.requiresSubstitution == true {
                    Section {
                        Text("I can’t check for changes here. A reminder comes due even if nothing changes.")
                        Text(schedule.summary).font(.headline)
                        Button(schedule.substitutionTitle) { Task { await save() } }
                            .disabled(!canSave)
                    }
                }
                Section {
                    TextField("What", text: $what, axis: .vertical)
                        .lineLimit(1...4)
                    DatePicker(
                        "When", selection: $date,
                        displayedComponents: frequency == .daily ? .hourAndMinute : [.date, .hourAndMinute]
                    )
                    .environment(\.timeZone, zone)
                    if zone != .current {
                        LabeledContent("Time zone", value: zone.identifier)
                    }
                    Picker("Repeat", selection: $frequency) {
                        ForEach(ReminderSchedule.Frequency.allCases, id: \.self) { choice in
                            Text(choice.rawValue).tag(choice)
                        }
                    }
                    .onChange(of: frequency) { previous, current in
                        guard current == .once, date <= .now else { return }
                        date = ReminderSchedule(date: date, frequency: previous, zone: zone).nextDate
                    }
                } footer: {
                    Text("Opens Blot. Doesn't run by itself.")
                }
                .disabled(loading || saving)
                if previewOnly {
                    Text("Tour preview. Reminders are off.").accessibilityIdentifier("preview-only")
                }
                if let version, !previewOnly {
                    if let pinned = store.reminderReview(id, version: version),
                        let selected = pinned.selectedVersion
                    {
                        if proposal == nil {
                            Text("Version \(selected.number) · " + selected.worker.title).foregroundStyle(
                                .secondary)
                        }
                    } else {
                        Text("This version is unavailable.").foregroundStyle(.secondary)
                    }
                }
                if existing {
                    Button("Remove reminder", role: .destructive) {
                        guard available else {
                            issue = "This item changed. Reopen the reminder."
                            return
                        }
                        SavedReminder.set(nil, id: id, key: SavedReminder.key(for: store))
                        ReminderDelegate.clear([id])
                        dismiss()
                    }.disabled(saving)
                }
                if let issue { Text(issue).foregroundStyle(.secondary) }
            }
            .privacySensitive()
            .navigationTitle("Remind me").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                        .accessibilityIdentifier(previewOnly ? "Close" : "reminder-cancel")
                }
                if proposal?.requiresSubstitution != true {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { await save() } }.disabled(!canSave)
                    }
                }
            }
            .interactiveDismissDisabled(saving)
            .task { await load() }
            .onDisappear {
                if let proposal { store.closeReminderReview(proposal) }
            }
        }
    }

    @MainActor private func load() async {
        defer { loading = false }
        guard available else { return }
        let key = SavedReminder.key(for: store)
        if let saved = SavedReminder.load(key)[id] {
            existing = true
            savedProposalID = saved.proposalID
            what = saved.what
            if proposal == nil {
                date = saved.schedule.date
                frequency = saved.schedule.frequency
                zone = saved.schedule.zone
            }
            if version == nil, due == nil { version = saved.version }
            return
        }
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard !Task.isCancelled, available, key == SavedReminder.key(for: store),
            let request = requests.first(where: { ReminderDelegate.reminderID($0.identifier) == id }),
            let original = ReminderDelegate.originalSchedule(of: request)
        else { return }
        existing = true
        if version == nil, due == nil, let oldVersion = request.content.userInfo["version"] {
            version = oldVersion as? String ?? ""
        }
        if proposal == nil {
            date =
                original.frequency == .once
                ? original.date : original.occurrence(from: .now, direction: .forward) ?? original.date
            frequency = original.frequency
            zone = original.zone
        }
    }

    @MainActor private func save() async {
        guard canSave else { return }
        saving = true
        defer { saving = false }
        let key = SavedReminder.key(for: store)
        let value = SavedReminder(
            what: what.trimmingCharacters(in: .whitespacesAndNewlines),
            schedule: schedule, version: version,
            proposalID: proposal == nil ? savedProposalID : store.channel.localProposalDraft?.turn)
        let pending = trigger
        SavedReminder.set(value, id: id, key: key)
        var feedback: String?
        do {
            if try await ReminderDelegate.requestDueAccess() {
                guard !Task.isCancelled, available, key == SavedReminder.key(for: store) else { return }
                try await ReminderDelegate.addReminder(id, trigger: pending, version: value.version)
            } else {
                feedback = "Saved in Blot. Notifications are off."
            }
        } catch {
            feedback = "Saved in Blot. This iPhone couldn’t set the notification."
        }
        guard !Task.isCancelled, key == SavedReminder.key(for: store) else { return }
        guard available else {
            ReminderDelegate.clear([id])
            SavedReminder.set(nil, id: id, key: key)
            issue = "This item changed. The reminder was removed."
            return
        }
        if let feedback {
            ReminderDelegate.clear([id])
            store.issue = feedback
        }
        if let proposal { store.finishRevisitReminder(proposal) }
        dismiss()
    }
}

struct ChannelReminders: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var editing: ChannelReminder?
    @State private var pending: [PendingReminder]?
    @State private var saved: [UUID: SavedReminder] = [:]
    @State private var disabled = false
    @State private var revision = UUID()
    let close: () -> Void

    var body: some View {
        List {
            NavigationLink {
                ProactiveSettingsView(channel: store.channel.id)
            } label: {
                Label("Alerts", systemImage: "bell")
            }
            if disabled {
                Label("Notifications are off for Blot in Settings.", systemImage: "bell.slash")
            }
            if let pending {
                let local = saved.map { id, saved in
                    let trigger = UNCalendarNotificationTrigger(
                        dateMatching: saved.schedule.components, repeats: saved.schedule.frequency != .once)
                    let next = trigger.nextTriggerDate() ?? saved.schedule.date
                    return PendingReminder(
                        id: id,
                        schedule: ReminderSchedule(
                            date: next, frequency: saved.schedule.frequency, zone: saved.schedule.zone))
                }
                let localIDs = Set(saved.keys)
                let rows = store.channel.reminders(
                    local + pending.filter { !localIDs.contains($0.id) }, now: .distantPast)
                if rows.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing to remember yet", systemImage: "bell")
                    } description: {
                        Text("Ask Blot: “Remind me Friday to call the plumber.”")
                    } actions: {
                        Button(action: compose) {
                            Label("New reminder", systemImage: "plus").labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.bordered).disabled(!canCompose)
                        .accessibilityIdentifier("new-reminder")
                    }.listRowBackground(Color.clear)
                } else {
                    ForEach(rows) { row in
                        Button {
                            editing = row
                        } label: {
                            reminder(row)
                        }.buttonStyle(.plain)
                    }
                }
            } else {
                ProgressView("Checking this iPhone…")
            }
            RoutineReceiptsSection(channel: store.channel.id)
        }
        .navigationTitle("Reminders").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New reminder", systemImage: "plus", action: compose).disabled(!canCompose)
            }
        }
        .sheet(item: $editing, onDismiss: { revision = UUID() }) { item in
            ReminderSheet(
                id: item.id, prompt: item.prompt, channel: store.channel.name,
                previewOnly: false, initial: item.due)
        }
        .onChange(of: phase) { _, next in if next == .active { revision = UUID() } }
        .task(id: revision) {
            await refresh()
            while !Task.isCancelled, let first = pending?.map({ $0.schedule.date }).min() {
                // Once an alert fires, ask iOS for the next occurrence of repeating alerts.
                let wait = max(1, min(86400, first.timeIntervalSinceNow + 1))
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                await refresh()
            }
        }
        .refreshable { await refresh() }
    }

    private var canCompose: Bool {
        store.canChangeDraft && store.channel.archived != true && store.draft.isEmpty
            && store.channel.target == nil && store.channel.carriesOnlyText
    }

    /// Starts a reminder request in the composer. Nothing is sent or scheduled.
    private func compose() {
        guard canCompose else { return }
        store.draft = "Remind me "
        close()
        dismiss()
    }

    private func reminder(_ row: ChannelReminder) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Label(
                    row.schedule.frequency.rawValue,
                    systemImage: row.schedule.frequency == .once ? "bell" : "repeat"
                )
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(saved[row.id]?.what ?? row.prompt).font(.body.weight(.medium)).lineLimit(3)
                Text(row.schedule.date, format: .dateTime.weekday().month().day().hour().minute())
                    .environment(\.timeZone, row.schedule.zone)
                if row.schedule.zone != .current {
                    Text(row.schedule.zone.identifier).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.multilineTextAlignment(.leading).padding(.vertical, 12).contentShape(Rectangle())
            .accessibilityElement(children: .combine).accessibilityHint("Change or remove reminder")
    }

    @MainActor private func refresh() async {
        guard !store.tour && !store.sourceTour else { return }
        let marker = revision
        let key = SavedReminder.key(for: store)
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        guard !Task.isCancelled, marker == revision, key == SavedReminder.key(for: store) else { return }
        saved = SavedReminder.load(key)
        disabled = settings.authorizationStatus == .denied
        pending = requests.compactMap { request in
            guard let id = ReminderDelegate.reminderID(request.identifier),
                let original = ReminderDelegate.originalSchedule(of: request),
                let next = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            else { return nil }
            return PendingReminder(
                id: id,
                schedule: ReminderSchedule(date: next, frequency: original.frequency, zone: original.zone))
        }
    }
}

struct ResultAlertButton: View {
    @EnvironmentObject private var store: Store
    let turn: Turn
    @State private var requesting = false
    var body: some View {
        let choice = store.assignmentAlerts
        Group {
            if let active = store.resultAlerts[turn.id] {
                Button("Cancel result alert", systemImage: "bell.slash") {
                    store.cancelResultAlert(turn.id)
                }
                .accessibilityValue(
                    active.timing == .needsAttention ? "When it needs me" : "When something changes")
            } else if let alert = ResultAlert(channel: store.channel, turn: turn) {
                if choice == .inBlotOnly {
                    NavigationLink {
                        ProactiveSettingsView(channel: alert.channel)
                    } label: {
                        Label("Alerts", systemImage: "bell")
                    }
                } else {
                    Button("Alert me for this assignment", systemImage: "bell") {
                        request(alert, choice: choice)
                    }
                    .disabled(requesting)
                    .deferReminderNavigation(while: requesting)
                }
            }
        }
    }

    private func request(_ selection: ResultAlert, choice: ChannelAlerts) {
        requesting = true
        Task {
            defer { requesting = false }
            var alert = selection
            alert.timing = choice == .whenItNeedsMe ? .needsAttention : .completion
            await store.enableResultAlert(alert) {
                let allowed = try await ReminderDelegate.requestDueAccess()
                return allowed && store.channel.id == alert.channel && store.assignmentAlerts == choice
            }
        }
    }
}

/// Opened by a scheduled reminder or from a selected version in work history.
struct RevisitSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let review: Revisit
    let prepared: (String?) -> Void
    @State private var selected: UUID?
    @State private var drafts: [UUID: String] = [:]
    @State private var includeSample = false
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            Form {
                if review.options.count > 1 {
                    Section("Which instructions?") {
                        ForEach(review.options) { worker in
                            Button {
                                selected = worker.id
                            } label: {
                                HStack {
                                    Text(worker.title)
                                    Spacer()
                                    if selected == worker.id { Image(systemName: "checkmark") }
                                }
                            }.accessibilityValue(selected == worker.id ? "Selected" : "")
                        }
                    }
                }
                if let worker = review.options.first(where: { review.options.count == 1 || $0.id == selected }
                ) {
                    let text = drafts[worker.id] ?? review.text(for: worker)
                    let repo = worker.repo.flatMap { $0 == store.channel.repo ? $0 : nil }
                    let version = review.selectedVersion
                    Section {
                        Text(verbatim: version?.answer.text ?? worker.answer).lineLimit(5).foregroundStyle(
                            .secondary)
                        if version == nil { Button("Open original request") { dismiss() } }
                    } header: {
                        if let version {
                            Text("Version \(version.number) · " + review.name)
                        } else {
                            Text("Last result · " + review.name)
                        }
                    }
                    Section {
                        TextField(
                            "Instructions",
                            text: Binding(
                                get: { drafts[worker.id] ?? review.text(for: worker) },
                                set: { drafts[worker.id] = $0 }
                            ), axis: .vertical
                        ).lineLimit(2...12)
                    } header: {
                        Text("New draft")
                    } footer: {
                        Text(
                            "Check dates and choose fresh sources before sending. Nothing has run."
                        )
                    }
                    if let link = review.sampleLink,
                        let sample = store.state.reviewed(link, in: review.channel)
                    {
                        Section {
                            Toggle("Use this format", isOn: $includeSample)
                                .accessibilityIdentifier("use-version-format")
                            if includeSample {
                                DisclosureGroup("Text to include") {
                                    Text(verbatim: sample.excerpt).textSelection(.enabled)
                                }
                                if sample.truncated {
                                    Text("Only the first 6,000 characters are included.").font(.footnote)
                                }
                            }
                        } footer: {
                            Text(
                                "If enabled, OpenAI receives the excerpt when you send. It may contain private details. Blot skips this request in recent context while the example is attached."
                            )
                        }
                    }
                    let saving = store.draftToSave(in: review.channel)
                    if store.canRevisit || saving != nil {
                        Section {
                            if let saving {
                                Label("Set aside the current draft", systemImage: "tray.and.arrow.down")
                                Text(saving.text).lineLimit(3).foregroundStyle(.secondary)
                                Text("Find it under + → Saved drafts in this channel.").font(.footnote)
                            }
                            if let repo {
                                Button(
                                    saving == nil
                                        ? "Review fresh commits" : "Save draft and review fresh commits"
                                ) {
                                    prepare(worker, text, repo, saving)
                                }
                            }
                            Button(saving == nil ? "Use as draft" : "Save draft and use these instructions") {
                                prepare(worker, text, nil, saving)
                            }
                        } footer: {
                            if let repo {
                                Text(
                                    "Review the dates for " + repo
                                        + " before contacting GitHub. You choose what to send to ChatGPT.")
                            } else {
                                Text("Review the draft and current channel context before sending.")
                            }
                        }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } else {
                        Text("This channel has unfinished work in the composer. Your draft is safe.")
                    }
                    if let issue { Text(issue).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Revisit request").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    private func prepare(_ worker: Worker, _ text: String, _ repo: String?, _ saving: DraftToSave?) {
        do {
            try store.prepareAgain(
                review, worker: worker, text: text, saving: saving, includeSample: includeSample)
            prepared(repo)
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}

/// Keep authorization separate from permission to fetch public history.
struct CheckAlertSettings: View {
    let channel: UUID
    let permission: ReturnCheck

    var body: some View {
        NavigationLink {
            ProactiveSettingsView(channel: channel)
        } label: {
            Label("Alerts", systemImage: "bell")
        }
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

private struct CheckFrequency: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let channel: UUID
    let permission: ReturnCheck
    @State private var previewedAt = Date()
    @State private var weekly: Bool
    @State private var day: Int
    @State private var clock: Date
    @State private var zone: TimeZone
    @State private var issue: String?

    init(channel: UUID, permission: ReturnCheck) {
        self.channel = channel
        self.permission = permission
        let rule = permission.weekly
        _weekly = State(initialValue: rule != nil)
        _day = State(initialValue: rule?.weekday ?? 6)
        let minutes = (rule?.hour ?? 9) * 60 + (rule?.minute ?? 0)
        _clock = State(initialValue: Date(timeIntervalSinceReferenceDate: Double(minutes * 60)))
        _zone = State(initialValue: rule.flatMap { TimeZone(identifier: $0.zone) } ?? .current)
    }

    private var rule: WeeklyCheck? {
        guard weekly else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return WeeklyCheck(
            weekday: day, hour: calendar.component(.hour, from: clock),
            minute: calendar.component(.minute, from: clock), zone: zone, after: previewedAt)
    }

    private var changed: Bool {
        guard let old = permission.weekly, let rule else { return weekly != (permission.weekly != nil) }
        return old.weekday != rule.weekday || old.hour != rule.hour || old.minute != rule.minute
            || old.zone != rule.zone
    }

    private var next: Date? {
        var proposed = permission
        if changed { proposed.weekly = rule }
        return proposed.next
    }

    var body: some View {
        Form {
            Section {
                Picker("Frequency", selection: $weekly) {
                    Text("Daily").tag(false)
                    Text("Weekly").tag(true)
                }.pickerStyle(.segmented)
                if weekly {
                    Picker("Day", selection: $day) {
                        ForEach(1...7, id: \.self) { index in
                            Text(Calendar(identifier: .gregorian).weekdaySymbols[index - 1]).tag(index)
                        }
                    }
                    DatePicker("Time", selection: $clock, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, .gmt)
                    LabeledContent("Time zone", value: zone.identifier)
                    if zone.identifier != TimeZone.current.identifier {
                        Button("Use my current time zone") { zone = .current }
                    }
                }
            } header: {
                Text(permission.repo)
            } footer: {
                Text(
                    weekly
                        ? "The time stays in this zone when you travel. A late check keeps the next week on schedule."
                        : "Allow a check every 24 hours.")
            }
            Section {
                if let next, next > Date.now {
                    LabeledContent("Eligible from") {
                        Text(next, format: .dateTime.weekday().month().day().hour().minute().timeZone())
                    }
                } else {
                    Label("Next opportunity", systemImage: "clock")
                }
                Text(
                    permission.background == true
                        ? "Blot checks when you return or when iOS allows background work."
                        : (permission.onAppReturn == true
                            ? "Blot checks when you return to the app."
                            : "Blot checks when you visit this channel."))
            } footer: {
                Text(
                    "Checks stay at least 24 hours apart. Pauses and alerts stay the same. GitHub receives the public repository and dates. Nothing goes to ChatGPT."
                )
            }
            if let issue { Text(issue) }
        }
        .navigationTitle("Check frequency").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        try store.applyTiming(
                            CheckTiming(
                                channel: channel, permission: permission, action: .frequency(rule), draft: nil
                            ))
                        PublicRefresh.schedule(store)
                        dismiss()
                    } catch {
                        previewedAt = Date()
                        issue = error.localizedDescription
                    }
                }.disabled(!changed || (weekly && rule == nil))
            }
        }
    }
}

struct RoutineProposalCard: View {
    @EnvironmentObject private var store: Store
    let proposal: RoutineProposal
    var start: ((RoutineProposal) throws -> Void)? = nil
    var tryOnce: ((RoutineProposal) throws -> ProactiveRoute)? = nil
    var finish: (() -> Void)? = nil
    @State private var changed: RoutineProposal?
    @State private var editedDate: Date?
    @State private var issue: String?

    private var current: RoutineProposal { changed ?? proposal }

    private var timing: (Date, TimeZone)? {
        switch current.routine.trigger {
        case .schedule(let weekly): (weekly.first, TimeZone(identifier: weekly.zone) ?? .current)
        case .manualReminder(let reminder): (reminder.date, reminder.zone)
        default: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(current.routine.title, systemImage: "calendar.badge.clock").font(.headline)
            if let (date, zone) = timing {
                Text(date, format: .dateTime.weekday(.wide).hour().minute())
                    .environment(\.timeZone, zone)
                if zone != .current {
                    Text(zone.identifier).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(current.routine.honestCaption).foregroundStyle(.secondary)
            if current.onlyOnChange {
                switch current.routine.runner {
                case .reminder:
                    Text("A reminder can’t tell whether anything changed.").foregroundStyle(.secondary)
                default:
                    Text("No change makes a receipt, not an alert.").foregroundStyle(.secondary)
                }
            }
            if let editedDate {
                DatePicker(
                    "When",
                    selection: Binding(
                        get: { self.editedDate ?? editedDate }, set: { self.editedDate = $0 }),
                    in: Date.now...
                )
                .environment(\.timeZone, timing?.1 ?? .current)
                Button("Use this time") {
                    guard let update = current.changingTime(to: editedDate) else {
                        issue = "Choose a future time."
                        return
                    }
                    changed = update
                    self.editedDate = nil
                    issue = nil
                }.buttonStyle(.borderless)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { actions }
                    VStack(alignment: .leading, spacing: 12) { actions }
                }
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
    }

    @ViewBuilder private var actions: some View {
        Button("Start") {
            perform {
                if let start { try start(current) } else { try store.startProposal(current) }
            }
        }.buttonStyle(.borderedProminent)
        Button("Change time") { editedDate = timing?.0 }.buttonStyle(.borderless)
            .disabled(timing == nil)
        Button("Try once") {
            perform {
                let route: ProactiveRoute
                if let tryOnce {
                    route = try tryOnce(current)
                } else {
                    route = try store.tryProposalOnce(current)
                }
                if case .open(.assignment(let channel, let turn)) = route, store.channel.id == channel {
                    store.channel.anchor = turn
                }
            }
        }.buttonStyle(.borderless)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            issue = nil
            finish?()
        } catch {
            issue = error.localizedDescription
        }
    }
}

struct WeeklyStartReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let proposal: WeeklyStart

    init(proposal: WeeklyStart, skip _: () -> Void) {
        self.proposal = proposal
    }

    private var inline: RoutineProposal {
        if let sample = proposal.sample, let result = store.proposal(for: sample.id) {
            return result
        }
        return RoutineProposal(
            routine: Routine(
                id: proposal.id, channelID: proposal.id, title: "Weekly public GitHub check",
                trigger: .schedule(.init(proposal.weekly)),
                runner: .publicGitHub(repo: proposal.repo, owner: store.state.owner)),
            instruction: proposal.draft.text, onlyOnChange: RoutineSummary.onlyOnChange(proposal.draft.text))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    RoutineProposalCard(
                        proposal: inline, start: start, tryOnce: tryOnce, finish: { dismiss() })
                } footer: {
                    Text("Checks on your next visit after the scheduled time. No ChatGPT request.")
                    if proposal.sample == nil {
                        Text("A one-time review may also look up linked public pull requests.")
                    }
                }
                Section {
                    LabeledContent("Repository", value: proposal.repo)
                    LabeledContent("Continue from") { Text(proposal.prior.through.formatted()) }
                    if let next = proposal.prior.nextReviewedStart {
                        LabeledContent("Fill gap through") { Text(next.formatted()) }
                    }
                    if let sample = proposal.sample, let worker = sample.options.first {
                        DisclosureGroup("Last answer") {
                            Text(verbatim: worker.answer).textSelection(.enabled)
                        }
                    }
                }
            }
            .privacySensitive()
            .navigationTitle("Weekly changes").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func start(_ preferred: RoutineProposal) throws {
        if proposal.sample != nil {
            try store.startProposal(preferred)
            return
        }
        let now = Date.now
        guard case .schedule(let timing) = preferred.routine.trigger, let schedule = timing.weekly(after: now)
        else { throw Problem("The source, draft or time changed. Review the schedule again.") }
        try store.startWeekly(proposal, schedule: schedule, now: now)
    }

    private func tryOnce(_ preferred: RoutineProposal) throws -> ProactiveRoute {
        if proposal.sample != nil { return try store.tryProposalOnce(preferred) }
        let now = Date.now
        guard store.weeklyStart(now: now) == proposal else {
            throw Problem("The source or draft changed. Review the check again.")
        }
        try store.checkRepository(proposal.prior.history(proposal.repo, now: now), in: proposal.id)
        guard let check = store.channel.repositoryCheck else { throw Problem.invalid }
        return .open(.check(channelID: proposal.id, checkID: check.id))
    }
}

struct ReturnCheckSettings: View {
    @EnvironmentObject private var store: Store
    let channel: UUID
    let repo: String

    var body: some View {
        Form {
            if store.channel.id == channel, store.channel.repo == repo {
                Section {
                    Label(repo, systemImage: "point.3.connected.trianglepath.dotted")
                    Toggle(
                        "Check when I return",
                        isOn: Binding(
                            get: { store.channel.onReturn != nil },
                            set: { store.setCheckOnReturn($0, repo: repo, in: channel) }
                        )
                    )
                    .disabled(store.identityMismatch || store.channel.archived == true)
                    if let permission = store.channel.onReturn {
                        if !store.identityMismatch, permission.owner == store.state.owner,
                            let instructions = permission.instructions(in: store.channel)
                        {
                            DisclosureGroup("Original instructions") {
                                Text(verbatim: instructions.text).privacySensitive().textSelection(.enabled)
                                Text("Available when you review changes. Nothing sends automatically.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        NavigationLink {
                            CheckFrequency(channel: channel, permission: permission)
                        } label: {
                            LabeledContent("Frequency", value: permission.weekly?.summary ?? "Daily")
                        }.disabled(
                            store.channel.repositoryCheck?.active == true || store.identityMismatch
                                || store.channel.archived == true)
                        Toggle(
                            "Also when another channel is open",
                            isOn: Binding(
                                get: { store.channel.onReturn?.onAppReturn == true },
                                set: { store.setWorkspaceReturn($0, permission: permission, in: channel) }
                            )
                        )
                        .disabled(store.identityMismatch || store.channel.archived == true)
                        .accessibilityIdentifier("workspace-return")
                    }
                } footer: {
                    Text(
                        store.channel.onReturn?.onAppReturn == true
                            ? "Opening this channel or bringing Blot to the foreground anywhere in this workspace can start a public check. Results stay here. At most once every 24 hours."
                            : "Check public commits when you open this channel or return to Blot here. At most once every 24 hours. Blot must be open."
                    )
                }
                if let permission = store.channel.onReturn {
                    CheckAlertSettings(channel: channel, permission: permission)
                } else {
                    NavigationLink {
                        ProactiveSettingsView(channel: channel)
                    } label: {
                        Label("Alerts", systemImage: "bell")
                    }
                }
                if let permission = store.channel.onReturn, permission.onAppReturn == true {
                    Section {
                        Toggle(
                            "Check in the background",
                            isOn: Binding(
                                get: { store.channel.onReturn?.background == true },
                                set: { enabled in
                                    store.setBackgroundCheck(enabled, permission: permission, in: channel)
                                    PublicRefresh.schedule(store)
                                }
                            )
                        )
                        .disabled(store.identityMismatch || store.channel.archived == true)
                        .accessibilityIdentifier("background-public-check")
                        if UIApplication.shared.backgroundRefreshStatus != .available {
                            Text("Background App Refresh is unavailable. Check Settings and Low Power Mode.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text(
                            "Allow this iPhone to read public commits while you’re away. iOS chooses when, while unlocked. Checks use data and share the same daily limit. No ChatGPT usage."
                        )
                    }
                }
                Section {
                    if let permission = store.channel.onReturn {
                        if let date = permission.pausedUntil, date > Date.now {
                            LabeledContent("Paused until") {
                                Text(date, format: .dateTime.month().day().hour().minute().timeZone())
                            }
                            Button("Resume checks", systemImage: "play") {
                                PublicRefresh.apply(
                                    CheckTiming(
                                        channel: channel, permission: permission, action: .resume, draft: nil),
                                    to: store)
                            }
                        } else {
                            Menu("Pause checks", systemImage: "pause") {
                                ForEach([1, 7, 30], id: \.self) { days in
                                    if let end = Calendar.current.date(
                                        byAdding: .day, value: days, to: Date.now)
                                    {
                                        Button(days == 1 ? "For one day" : "For " + String(days) + " days") {
                                            PublicRefresh.apply(
                                                CheckTiming(
                                                    channel: channel, permission: permission,
                                                    action: .pause(end), draft: nil), to: store)
                                        }
                                    }
                                }
                            }
                        }
                        if let attempted = permission.attempted {
                            LabeledContent(
                                permission.lastInBackground == true
                                    ? "Last attempt in background" : "Last attempt"
                            ) { Text(attempted.formatted()) }
                        }
                        if let next = permission.next, next > Date.now {
                            LabeledContent(
                                permission.background == true ? "Eligible again" : "Next visit after"
                            ) { Text(next.formatted()) }
                        } else if (permission.pausedUntil ?? .distantPast) <= Date.now {
                            Label(
                                permission.background == true
                                    ? "At the next opportunity"
                                    : (permission.onAppReturn == true
                                        ? "When you reopen Blot" : "On your next visit"),
                                systemImage: "arrow.turn.down.left")
                        }
                    }
                    if let prior = store.channel.nextReview(
                        for: repo, now: .now, watching: store.channel.onReturn?.alert)
                    {
                        LabeledContent("Check since") { Text(prior.through.formatted()) }
                        if let next = prior.nextReviewedStart {
                            LabeledContent("Next reviewed period starts") { Text(next.formatted()) }
                        }
                    } else {
                        Text("Waiting for a complete review.")
                    }
                    if store.channel.repositoryCheck != nil || store.channel.includeSource {
                        Text("Finish the current review before the next check.")
                    }
                } footer: {
                    Text(
                        "GitHub receives the public repository name and dates. Blot reads up to 40 default branch commits. Quiet results go to Saved checks. You review changes in this channel. Nothing goes to ChatGPT automatically."
                    )
                }
                RoutineReceiptsSection(channel: channel)
            } else {
                Text("This source has changed.")
            }
        }
        .navigationTitle("Return checks").navigationBarTitleDisplayMode(.inline)
    }
}

struct SavedCheckRow: View {
    let entry: CommitCheck

    var body: some View {
        if let rows = entry.commits, !rows.isEmpty {
            NavigationLink {
                List(rows) { CommitLinks(item: $0) }
                    .navigationTitle(entry.repo)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                summary
            }
        } else {
            summary
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(
                entry.receipt.label,
                systemImage: entry.result == .filtered
                    ? "tray"
                    : entry.result == .unchanged || entry.result == .reviewed
                        ? "checkmark.circle" : "exclamationmark.circle"
            )
            .font(.headline)
            Text(entry.repo)
            Text(
                entry.window.start.formatted() + " – " + entry.window.end.formatted()
            )
            .font(.subheadline).foregroundStyle(.secondary)
            if let detail = entry.result.recordDetail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Saved " + entry.date.formatted())
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
    }
}

@MainActor enum PublicRefresh {
    static let identifier = (Bundle.main.bundleIdentifier ?? "com.nrempel.blot") + ".public-history"

    static func schedule(_ store: Store) {
        let scheduler = BGTaskScheduler.shared
        // Hosted computer work is only checked, never started, in the background.
        let computer = store.computers?.needsRefresh == true ? Date().addingTimeInterval(15 * 60) : nil
        // A scheduled job runs on OpenAI. Blot looks shortly after each expected run.
        let jobs = store.computers?.nextJobCheck
        guard let date = [store.nextPublicRefresh(), computer, jobs].compactMap({ $0 }).min() else {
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
        if UIApplication.shared.isProtectedDataAvailable { await store.computers?.refresh() }
        await store.refreshPublicHistory(available: {
            workspace.current === store && UIApplication.shared.isProtectedDataAvailable
                && UIApplication.shared.backgroundRefreshStatus == .available
                && UIApplication.shared.applicationState == .background
        })
    }
}
