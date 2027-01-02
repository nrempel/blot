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
            identifier: request.identifier, attempt: request.content.userInfo["attempt"] as? String,
            version: request.content.userInfo["version"].map { $0 as? String ?? "" })
        DispatchQueue.main.async {
            if let tap { self.navigation.receive(tap) }
            completionHandler()
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    @MainActor static var inBackground: Bool {
        UIApplication.shared.applicationState == .background
    }

    static func requestDueAccess() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }

    static func addDueAlert(_ id: UUID, schedule: ReminderSchedule) async throws {
        let trigger = UNCalendarNotificationTrigger(dateMatching: schedule.components, repeats: false)
        guard trigger.nextTriggerDate() != nil else {
            throw Problem("Choose a future minute in the brief.")
        }
        let content = UNMutableNotificationContent()
        content.body = "Open Blot to revisit a request."
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id.uuidString, content: content, trigger: trigger))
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
        let content = UNMutableNotificationContent()
        content.body = notice.message
        content.userInfo = ["attempt": notice.rule.uuidString]
        try await center.add(
            UNNotificationRequest(identifier: notice.identifier, content: content, trigger: nil))
    }

    static func post(_ notice: ResultAlert.Notice) async throws {
        let content = UNMutableNotificationContent()
        content.body = notice.message
        content.userInfo = ["attempt": notice.attempt.uuidString]
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: notice.identifier, content: content, trigger: nil))
    }

    static func clear(_ ids: [UUID], includingResults: Bool = false) {
        var identifiers = ids.map(\.uuidString)
        if includingResults { identifiers += ids.map { "result." + $0.uuidString } }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    static func postProactive(_ notice: ProactiveNotification, owner: UUID? = nil) async throws {
        let content = UNMutableNotificationContent()
        content.body = notice.body
        content.interruptionLevel = notice.isPassive ? .passive : .active
        var info = notice.userInfo
        if let owner { info["owner"] = owner.uuidString }
        content.userInfo = info
        let trigger: UNNotificationTrigger?
        if let parts = notice.calendarComponents() {
            let calendarTrigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            guard calendarTrigger.nextTriggerDate() != nil else { return }
            trigger = calendarTrigger
        } else {
            trigger = nil
        }
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: notice.identifier, content: content, trigger: trigger))
    }

    static func cancelProactive(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    static func pendingProactiveIdentifiers(
        for owner: UUID?, channels: Set<UUID>
    ) async -> Set<String> {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let expectedOwner = owner?.uuidString
        return Set(
            requests.compactMap { request -> String? in
                guard request.identifier.hasPrefix("proactive.") else { return nil }
                let requestOwner = request.content.userInfo["owner"] as? String
                if requestOwner == expectedOwner { return request.identifier }
                if requestOwner == nil,
                    let channelRaw = request.content.userInfo["channel"] as? String,
                    let channelID = UUID(uuidString: channelRaw),
                    channels.contains(channelID)
                {
                    return request.identifier
                }
                return nil
            }
        )
    }

    static func pendingManualReminderIDs() async -> Set<UUID> {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().compactMap {
            UUID(uuidString: $0.identifier)
        }
        let delivered = await center.deliveredNotifications().compactMap {
            UUID(uuidString: $0.request.identifier)
        }
        return Set(pending).union(delivered)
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

extension UNCalendarNotificationTrigger {
    fileprivate var reminderFrequency: ReminderSchedule.Frequency {
        .init(repeats: repeats, components: dateComponents)
    }
}

struct ReminderSheet: View {
    @EnvironmentObject private var store: Store
    private let due: Date?
    private let proposal: RecurringRevisit?
    @State private var version: String?
    private var pinned: Revisit? {
        guard let version else { return nil }
        return store.reminderReview(id, version: version)
    }
    private var canSchedule: Bool { available && (version == nil || pinned != nil) }
    private var available: Bool {
        !previewOnly && !store.tour && !store.sourceTour
            && (proposal == nil || proposal == store.recurringRevisit)
            && store.channel.reminderTarget(id, prompt: prompt, due: due)
    }
    let id: UUID
    let prompt: String

    init(
        id: UUID, prompt: String, channel: String, previewOnly: Bool, initial: Date? = nil,
        proposal: RecurringRevisit? = nil, generation: UUID? = nil
    ) {
        self.proposal = proposal
        _version = State(initialValue: (generation ?? proposal?.sample.options.first?.generation)?.uuidString)
        due = initial
        self.id = id
        self.prompt = prompt
        self.channel = channel
        self.previewOnly = previewOnly
        let now = Date()
        let suggested = proposal?.suggestion(after: now, zone: .current)
        _zone = State(initialValue: proposal?.timeZone ?? .current)
        _frequency = State(initialValue: proposal?.frequency ?? .once)
        _day = State(initialValue: proposal?.weekday)
        _date = State(
            initialValue: suggested
                ?? max(initial ?? now.addingTimeInterval(3600), now.addingTimeInterval(60)))
    }
    let channel: String
    let previewOnly: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date().addingTimeInterval(3600)
    @State private var frequency = ReminderSchedule.Frequency.once
    @State private var zone = TimeZone.current
    @State private var day: Int?
    @State private var existing: Date?
    @State private var issue: String?
    @State private var saving = false
    @State private var loading = true

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.locale = .current
        value.timeZone = zone
        return value
    }

    private var trigger: UNCalendarNotificationTrigger {
        var parts = ReminderSchedule(date: date, frequency: frequency, zone: zone).components
        if frequency == .weekly, let day { parts.weekday = day }
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: frequency != .once)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(channel) {
                    if let pinned, let selected = pinned.selectedVersion {
                        Label(
                            "Version \(selected.number) · " + selected.worker.title, systemImage: "bookmark"
                        )
                        .font(.subheadline.weight(.medium))
                        Text(verbatim: pinned.text(for: selected.worker))
                        DisclosureGroup(proposal == nil ? "Saved answer" : "Last answer") {
                            Text(verbatim: selected.answer.text).textSelection(.enabled)
                        }
                        if let repo = selected.worker.repo {
                            Label(repo, systemImage: "doc.text.magnifyingglass")
                        }
                        Text(
                            "The reminder keeps these instructions even if you revise the answer later. Open it to choose fresh sources. Nothing runs automatically."
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    } else if version != nil, !previewOnly {
                        Text(
                            "This version is unavailable. Check the original request or remove the reminder.")
                    } else {
                        Text(prompt)
                        Text(
                            "Only a reminder. Open Blot to review the result or ask again. Nothing runs automatically."
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let proposal {
                    routine(proposal)
                }
                Section {
                    Picker("Repeat", selection: $frequency) {
                        ForEach(ReminderSchedule.Frequency.allCases, id: \.self) { choice in
                            Text(choice.rawValue).tag(choice)
                        }
                    }.pickerStyle(.segmented)
                    if frequency == .weekly {
                        Picker(
                            "Every",
                            selection: Binding(
                                get: { day ?? calendar.component(.weekday, from: date) },
                                set: { day = $0 }
                            )
                        ) {
                            ForEach(0..<7, id: \.self) { offset in
                                let index = (calendar.firstWeekday - 1 + offset) % 7
                                Text(calendar.weekdaySymbols[index]).tag(index + 1)
                            }
                        }
                    }
                    if frequency != .once {
                        DatePicker("At", selection: $date, displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, zone)
                        if let next = trigger.nextTriggerDate() {
                            LabeledContent("Next reminder") {
                                Text(next, format: .dateTime.weekday().month().day().hour().minute())
                                    .environment(\.timeZone, zone)
                            }
                        }
                    } else {
                        DatePicker("Remind me", selection: $date, in: Date.now...)
                            .environment(\.timeZone, zone)
                    }
                    LabeledContent("Time zone", value: zone.identifier)
                    if zone != TimeZone.current, let next = trigger.nextTriggerDate() {
                        LabeledContent("On this iPhone") {
                            Text(next, format: .dateTime.weekday().month().day().hour().minute().timeZone())
                                .environment(\.timeZone, TimeZone.current)
                        }
                    }
                } footer: {
                    if frequency == .daily {
                        Text("You’ll get a reminder every day, even if nothing changed.")
                    } else if frequency == .weekly {
                        Text("You’ll get a reminder every week, even if nothing changed.")
                    }
                    Text("On this iPhone, the notification says “Open Blot to revisit a request.”")
                }
                .disabled(loading || saving)
                Section {
                    if previewOnly {
                        Text("Tour preview. Reminders are off.").accessibilityIdentifier("preview-only")
                    } else {
                        Button(label) {
                            saving = true
                            Task { await schedule() }
                        }.disabled(loading || saving || !canSchedule || trigger.nextTriggerDate() == nil)
                    }
                    if let existing {
                        LabeledContent("Currently scheduled") {
                            Text(existing, format: .dateTime.month().day().hour().minute().timeZone())
                                .environment(\.timeZone, zone)
                        }
                        if version != nil {
                            Text("Updating replaces the existing reminder for this request.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("Remove reminder", role: .destructive) {
                            guard available else {
                                issue = "This item changed. Reopen the reminder."
                                return
                            }
                            ReminderDelegate.clear([id])
                            dismiss()
                        }.disabled(saving)
                    }
                    if let issue { Text(issue).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Remind me").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() }.disabled(saving) }
            .interactiveDismissDisabled(saving)
            .task {
                defer { loading = false }
                guard available else { return }
                let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
                if let request = requests.first(where: { $0.identifier == id.uuidString }),
                    let trigger = request.trigger as? UNCalendarNotificationTrigger,
                    let scheduled = trigger.nextTriggerDate()
                {
                    existing = scheduled
                    if version == nil, due == nil, let saved = request.content.userInfo["version"] {
                        version = saved as? String ?? ""
                    }
                    if proposal == nil {
                        date = scheduled
                        frequency = trigger.reminderFrequency
                        if frequency != .once {
                            day = trigger.dateComponents.weekday
                            zone = trigger.dateComponents.timeZone ?? .current
                        }
                    }
                }
            }
        }
    }

    private var label: String {
        if existing != nil { return "Update reminder" }
        return proposal == nil ? "Set reminder" : "Remind me to run this"
    }

    private func routine(_ proposal: RecurringRevisit) -> some View {
        let summary = RoutineSummary(
            channel: channel, repo: proposal.sample.options.first?.repo, draft: proposal.draft,
            frequency: frequency)
        return Section {
            fact("Source", summary.source)
            fact("Scope", summary.scope)
            fact("Destination", summary.destination)
            VStack(alignment: .leading, spacing: 2) {
                Text("Next run").font(.subheadline.weight(.semibold))
                if let next = trigger.nextTriggerDate() {
                    Text(RoutineSummary.nextRun(next, in: zone))
                } else {
                    Text("Choose a future time.")
                }
            }
            .font(.subheadline).environment(\.timeZone, zone).accessibilityElement(children: .combine)
            fact("Interrupts you", summary.interruption)
            fact("Still needs a tap", summary.tap)
        } header: {
            Text("Routine")
        } footer: {
            Text(RoutineSummary.unattended)
        }
    }

    private func fact(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(text).font(.subheadline)
        }.accessibilityElement(children: .combine)
    }

    @MainActor private func schedule() async {
        defer { saving = false }
        guard canSchedule else {
            issue = "This item changed. Reopen the reminder."
            return
        }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert]) else {
                issue = "To receive reminders, allow notifications for Blot in Settings."
                return
            }
            guard canSchedule else {
                issue = "This item changed. Reopen the reminder."
                return
            }
            let content = UNMutableNotificationContent()
            content.body = "Open Blot to revisit a request."
            if let version { content.userInfo = ["version": version] }
            let requestTrigger = trigger
            guard requestTrigger.nextTriggerDate() != nil else {
                issue = "Choose a future minute."
                return
            }
            try await center.add(
                UNNotificationRequest(
                    identifier: id.uuidString, content: content, trigger: requestTrigger))
            // Completion or deletion may have cleared an earlier request while
            // iOS was still accepting this one. Never leave an orphaned repeat.
            switch store.state.reminderDestination(id) {
            case .completed, .unavailable:
                ReminderDelegate.clear([id])
                issue = "This item changed. The reminder was removed."
            case .request, .followUp:
                if let proposal { store.finishRevisitReminder(proposal) }
                dismiss()
            }
        } catch { issue = "Couldn’t schedule this reminder. Check notification settings." }
    }
}

struct ChannelReminders: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var editing: ChannelReminder?
    @State private var pending: [PendingReminder]?
    @State private var disabled = false
    @State private var revision = UUID()

    var body: some View {
        List {
            if disabled {
                Label("Notifications are off for Blot in Settings.", systemImage: "bell.slash")
            }
            if let pending {
                let rows = store.channel.reminders(pending, now: .now)
                if rows.isEmpty {
                    ContentUnavailableView(
                        "No upcoming reminders", systemImage: "bell",
                        description: Text(
                            "Set an alert on a follow-up in the channel brief or expand a completed request to revisit it later."
                        )
                    ).listRowBackground(Color.clear)
                } else {
                    ForEach(rows) { row in
                        Button {
                            editing = row
                        } label: {
                            reminder(row)
                        }.buttonStyle(.plain)
                    }
                }
                Text("Reminders only open a request or follow-up when you tap. Nothing runs automatically.")
                    .font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
            } else {
                ProgressView("Checking this iPhone…")
            }
        }
        .navigationTitle("Reminders").navigationBarTitleDisplayMode(.inline)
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

    private func reminder(_ row: ChannelReminder) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Label(
                    row.schedule.frequency.rawValue,
                    systemImage: row.schedule.frequency == .once ? "bell" : "repeat"
                )
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(row.prompt).font(.body.weight(.medium)).lineLimit(3)
                Text(row.schedule.date, format: .dateTime.weekday().month().day().hour().minute())
                    .environment(\.timeZone, row.schedule.zone)
                Text(row.schedule.zone.identifier).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.multilineTextAlignment(.leading).padding(.vertical, 12).contentShape(Rectangle())
            .accessibilityElement(children: .combine).accessibilityHint("Change or remove reminder")
    }

    @MainActor private func refresh() async {
        guard !store.tour && !store.sourceTour else { return }
        let marker = revision
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        guard !Task.isCancelled, marker == revision else { return }
        disabled = settings.authorizationStatus == .denied
        pending = requests.compactMap { request in
            guard let id = UUID(uuidString: request.identifier),
                let trigger = request.trigger as? UNCalendarNotificationTrigger,
                let next = trigger.nextTriggerDate()
            else { return nil }
            let zone = trigger.repeats ? (trigger.dateComponents.timeZone ?? .current) : TimeZone.current
            return PendingReminder(
                id: id,
                schedule: ReminderSchedule(date: next, frequency: trigger.reminderFrequency, zone: zone))
        }
    }
}

/// The notification is optional and scoped to this set of running attempts.
struct ResultAlertButton: View {
    @EnvironmentObject private var store: Store
    let turn: Turn
    @State private var confirming: ResultAlert?
    @State private var requesting = false

    var body: some View {
        if let active = store.resultAlerts[turn.id] {
            Button("Cancel result alert", systemImage: "bell.slash") {
                store.cancelResultAlert(turn.id)
            }
            .accessibilityValue(active.timing == .needsAttention ? "Only if needed" : "When all finish")
        } else if let alert = ResultAlert(channel: store.channel, turn: turn) {
            Button("Alert me in other channels", systemImage: "bell") {
                confirming = alert
            }
            .disabled(requesting)
            .deferReminderNavigation(while: confirming != nil || requesting)
            .alert(
                "When should Blot alert you?",
                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                presenting: confirming
            ) { selection in
                Button("Only if needed") { request(selection, timing: .needsAttention) }
                Button("When all finish") { request(selection, timing: .completion) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(
                    "Get one private alert at the first blocker or partial answer, or wait for all tasks to end. Alerts work while you’re in another channel. Leaving Blot cancels this alert."
                )
            }
        }
    }

    private func request(_ selection: ResultAlert, timing: ResultAlert.Timing) {
        requesting = true
        Task {
            defer { requesting = false }
            var alert = selection
            alert.timing = timing
            await store.enableResultAlert(alert) {
                try await ReminderDelegate.requestDueAccess()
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
    @EnvironmentObject private var store: Store
    let channel: UUID
    let permission: ReturnCheck
    @State private var phrase = ""
    @State private var requesting = false
    @State private var failure: String?

    var body: some View {
        Section {
            if let alert = permission.alert {
                Label(
                    alert.phrase.isEmpty ? "Any new commit" : "Title contains “" + alert.phrase + "”",
                    systemImage: "bell")
                Toggle(
                    "Also alert for failed or partial checks",
                    isOn: Binding(
                        get: { alert.includeProblems == true },
                        set: { enabled in
                            if let rule = CheckAlert(
                                alert.phrase, includeProblems: enabled,
                                fileUnmatched: alert.fileUnmatched == true)
                            {
                                change(rule)
                            }
                        }
                    )
                )
                .accessibilityHint("Includes checks that couldn’t verify your title filter.")
                .accessibilityIdentifier("alert-check-problems")
                if !alert.phrase.isEmpty {
                    Toggle(
                        "Save nonmatching checks quietly",
                        isOn: Binding(
                            get: { alert.fileUnmatched == true },
                            set: { enabled in
                                if let rule = CheckAlert(
                                    alert.phrase, includeProblems: alert.includeProblems == true,
                                    fileUnmatched: enabled)
                                {
                                    change(rule)
                                }
                            }
                        )
                    )
                    .accessibilityIdentifier("file-unmatched-checks")
                    Text(
                        "If no new titles match, keep the commits in Saved checks and continue checking. Partial checks and unclear titles still need review."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Turn off change alerts") { change(nil) }
            } else if store.channel.muteResults == true {
                Label("This channel is muted", systemImage: "bell.slash")
            } else {
                DisclosureGroup {
                    TextField("Title contains (optional)", text: $phrase)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(
                        "Leave blank for any new commit. Matching happens on this iPhone. Notifications hide the details."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if let filter = CheckAlert(phrase) {
                        Button(
                            filter.phrase.isEmpty ? "Alert for any new commit" : "Alert for matching titles"
                        ) {
                            change(filter)
                        }
                    } else {
                        Text("Enter up to 80 characters on one line or clear the field.").font(.footnote)
                    }
                } label: {
                    Label("Alert me to changes", systemImage: "bell")
                }
            }
            if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
        } footer: {
            Text(
                permission.alert?.includeProblems == true
                    ? "While you’re away from this channel, a failed or partial check can alert you even without a title match. Notifications hide the details."
                    : "Blot alerts you only when you’re away from this channel. Incomplete checks stay in Needs you."
            )
        }
        .disabled(requesting || store.identityMismatch || store.channel.archived == true)
        .deferReminderNavigation(while: requesting)
    }

    private func change(_ alert: CheckAlert?) {
        guard !requesting else { return }
        requesting = true
        failure = nil
        Task {
            defer { requesting = false }
            do {
                try await store.setCheckAlert(alert, permission: permission, in: channel) {
                    try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                }
                phrase = ""
            } catch {
                failure = error.localizedDescription
            }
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

struct WeeklyStartReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let proposal: WeeklyStart
    let skip: () -> Void
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(proposal.repo, systemImage: "point.3.connected.trianglepath.dotted")
                    if let sample = proposal.sample, let worker = sample.options.first {
                        DisclosureGroup("Last answer") {
                            Text(verbatim: sample.text(for: worker))
                            Text(verbatim: worker.answer).textSelection(.enabled)
                        }
                        Text("Blot links this version so you can reuse its instructions when changes arrive.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Label(proposal.weekly.summary, systemImage: "calendar")
                    LabeledContent(
                        "First eligible",
                        value: proposal.weekly.first.formatted(
                            .dateTime.weekday().month().day().hour().minute().timeZone()))
                    LabeledContent("Destination", value: "Saved checks in " + proposal.name)
                    Text("Shows here only for new commits or a check that couldn’t finish.")
                        .font(.subheadline)
                } header: {
                    Text(verbatim: proposal.name).textCase(nil)
                } footer: {
                    Text(
                        "Your iPhone checks when you visit this channel after the scheduled time. A missed week catches up on your next visit."
                    )
                }
                Section {
                    LabeledContent(
                        "Continue from",
                        value: proposal.prior.through.formatted(
                            .dateTime.month().day().year().hour().minute().timeZone()))
                    if let end = proposal.prior.nextReviewedStart {
                        LabeledContent(
                            "Fill gap through",
                            value: end.formatted(
                                .dateTime.month().day().year().hour().minute().timeZone()))
                    }
                    Text(
                        "GitHub receives this public repository and dates for up to 40 default branch commits per check. Blot shows new commits and incomplete checks here. Unchanged results go quietly to Saved checks."
                    )
                } footer: {
                    Text(
                        "This checks commits only. No ChatGPT request, background access or notifications. Existing reminders stay separate."
                    )
                }
                Section {
                    Button("Start weekly checks") {
                        do {
                            try store.startWeekly(proposal)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }
                    Button(proposal.sample == nil ? "Use chat instead" : "Switch to reminder") {
                        skip()
                        dismiss()
                    }
                } footer: {
                    Text(
                        "Change or stop checks under the channel title. To edit the time now, cancel and change your message."
                    )
                }
                if let issue { Text(issue) }
            }
            .privacySensitive()
            .navigationTitle("Weekly changes").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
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
                if let permission = store.channel.onReturn, permission.onAppReturn == true {
                    CheckAlertSettings(channel: channel, permission: permission).id(permission.id)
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
                entry.result.record,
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
