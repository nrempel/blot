import SwiftUI
import UserNotifications

struct ChannelReminders: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @Environment(\.inkReduceMotion) private var reduceMotion
    @Environment(\.inkContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var adding: Bool
    @State private var text = ""
    @State private var when: ReminderWhen?
    @State private var saved: [UUID: SavedReminder] = [:]
    @State private var legacy: [UUID: SavedReminder] = [:]
    @State private var disabled = false
    @State private var editing: UUID?
    @State private var quietSettings = false
    @State private var busy = false
    @State private var requestingAlerts = false
    @State private var notice: String?
    @State private var stamp = 0
    @State private var now = Date.now

    private var canChange: Bool {
        !store.locked && !store.identityMismatch && !store.away && store.channel.archived != true
    }

    private var liveNotifications: Bool { !store.usesFictionalIntentWorkspace && !store.sourceTour }

    private var secondaryInk: Color { InkColor.primary.opacity(contrast == .increased ? 0.9 : 0.66) }

    private var parsed: ReminderQuickParser.Draft { ReminderQuickParser.parse(text, now: now) }

    private var quickSchedule: ReminderSchedule? {
        if let when { return when.schedule(after: now, calendar: .current) }
        if parsed.hasDate { return parsed.schedule }
        return ReminderWhen.tomorrow.schedule(after: now, calendar: .current)
    }

    private var canAdd: Bool {
        canChange && !busy && !parsed.title.isEmpty && parsed.title.count <= 600
            && quickSchedule.map { $0.date > now } == true
    }

    private var records: [UUID: SavedReminder] { saved.merging(legacy) { value, _ in value } }

    private var rows: [ChannelReminder] {
        let pending = records.map { id, value in
            let date =
                value.snoozedUntil.flatMap { $0 > now ? $0 : nil } ?? value.schedule.nextDate(after: now)
            return PendingReminder(
                id: id,
                schedule: ReminderSchedule(
                    date: date, frequency: value.schedule.frequency, zone: value.schedule.zone))
        }
        return store.channel.reminders(pending, now: .distantPast)
    }

    var body: some View {
        let reminders = rows
        let ideas = ReminderSuggestion.recent(in: store.channel, rows: reminders, now: now)
        List {
            if let notice {
                Label(notice, systemImage: "info.circle")
            }
            if disabled {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Notifications off · Settings", systemImage: "bell.slash")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("reminders-notification-settings")
            }
            ForEach(ReminderGroup.allCases) { group in
                let matches = reminders.filter { ReminderGroup(schedule: $0.schedule, now: now) == group }
                if !matches.isEmpty {
                    Section(group.rawValue) {
                        ForEach(matches) { row in
                            if let record = records[row.id] { reminder(row, record: record) }
                        }
                    }
                }
            }
            if !ideas.isEmpty {
                Section {
                    ForEach(ideas) { idea in
                        Button {
                            create(title: idea.title, schedule: idea.schedule, source: idea.source)
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle").accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(idea.title).font(.inkTitle)
                                    Text(dateLabel(idea.schedule)).font(.inkMeta).foregroundStyle(
                                        secondaryInk)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds this reminder")
                        .accessibilityIdentifier("reminders-suggestion")
                        .disabled(!canChange || busy)
                    }
                } header: {
                    Text(ideas.first?.source == nil ? "A little nudge" : "From this channel")
                        .foregroundStyle(secondaryInk)
                }
            }
            RoutineReceiptsSection(channel: store.channel.id)
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .top, spacing: 0) { quickAdd }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { alertsMenu } }
        .navigationDestination(isPresented: $quietSettings) {
            Form { QuietHoursSection() }
                .navigationTitle("Quiet hours").navigationBarTitleDisplayMode(.inline)
        }
        .inkHaptic(.decisionRecorded, trigger: stamp)
        .deferReminderNavigation(while: busy || requestingAlerts)
        .privacySensitive()
        .task(id: SavedReminder.key(for: store)) {
            await refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                now = .now
            }
        }
        .onChange(of: phase) { _, next in
            if next == .active { Task { await refresh() } }
        }
        .refreshable { await refresh() }
    }

    private var quickAdd: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField(
                    "New reminder", text: $text,
                    prompt: Text(typeSize.isAccessibilitySize ? "Remind me…" : "Call the plumber Friday")
                        .foregroundStyle(secondaryInk)
                )
                .focused($adding)
                .frame(minHeight: 44)
                .submitLabel(.done)
                .onSubmit(addDraft)
                .accessibilityLabel("New reminder")
                .accessibilityHint("Include a date or choose a time below")
                .accessibilityIdentifier("reminders-quick-add")
                Button(action: addDraft) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(canAdd ? InkColor.paper : secondaryInk)
                        .background(
                            canAdd ? InkColor.primary : InkColor.wash(contrast: contrast), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canAdd)
                .accessibilityLabel("Add reminder")
                .accessibilityIdentifier("reminders-add-button")
            }
            .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 4)
            .inkGlass(in: RoundedRectangle(cornerRadius: 26))
            if typeSize.isAccessibilitySize {
                ScrollView(.horizontal) { chips(ReminderWhen.allCases) }
                    .scrollIndicators(.hidden)
            } else {
                ViewThatFits(in: .horizontal) {
                    chips(ReminderWhen.allCases)
                    VStack(alignment: .leading, spacing: 4) {
                        chips([.tonight, .tomorrow])
                        chips([.weekend, .friday])
                    }
                }
            }
            if !text.isEmpty {
                let schedule = quickSchedule
                let future = schedule.flatMap { $0.date > now ? dateLabel($0) : nil }
                Label(
                    future ?? "Choose a future time",
                    systemImage: schedule?.frequency == .weekly || schedule?.frequency == .daily
                        ? "repeat" : "clock"
                )
                .font(.inkMeta)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(InkColor.paper)
        .disabled(!canChange)
    }

    private func chips(_ choices: [ReminderWhen]) -> some View {
        HStack(spacing: 8) {
            ForEach(choices) { choice in
                Button {
                    when = when == choice ? nil : choice
                } label: {
                    Text(choice.label)
                        .font(.inkStatus)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .foregroundStyle(when == choice ? InkColor.paper : InkColor.primary)
                        .background(
                            when == choice ? InkColor.primary : InkColor.wash(contrast: contrast),
                            in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(when == choice ? .isSelected : [])
                .accessibilityIdentifier("reminders-chip-" + choice.id)
            }
        }
    }

    private var alertsMenu: some View {
        let channel = store.channel
        let alerts = store.channelAlerts(for: channel.id)
        let muted = channel.muteResults == true
        return Menu {
            ForEach(ChannelAlerts.allCases, id: \.self) { choice in
                alertChoice(choice.label, selected: choice == alerts && !muted) {
                    changeAlerts(choice, muted: false)
                }
            }
            alertChoice("Muted", selected: muted && !alerts.isEnabled) {
                changeAlerts(.inBlotOnly, muted: true)
            }
            Menu("Quiet hours", systemImage: "moon") {
                QuietHoursToggle(
                    enabled: Binding(
                        get: { store.quietHours.enabled },
                        set: {
                            var hours = store.quietHours
                            hours.enabled = $0
                            store.updateQuietHours(hours)
                        }))
                Button("Edit hours", systemImage: "clock") { quietSettings = true }
            }
        } label: {
            Label("Alerts", systemImage: disabled ? "bell.slash" : "bell")
        }
        .accessibilityIdentifier("reminders-alerts-menu")
        .disabled(!canChange || requestingAlerts)
    }

    private func alertChoice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func changeAlerts(_ choice: ChannelAlerts, muted: Bool) {
        let channel = store.channel
        guard choice != store.channelAlerts(for: channel.id) || muted != (channel.muteResults == true) else {
            return
        }
        requestingAlerts = true
        notice = nil
        Task {
            defer { requestingAlerts = false }
            do {
                try await store.setChannelAlerts(choice, in: channel.id, muted: muted) {
                    try await ReminderDelegate.requestDueAccess()
                }
            } catch {
                notice = error.localizedDescription
            }
            await refresh()
        }
    }

    @ViewBuilder private func reminder(_ row: ChannelReminder, record: SavedReminder) -> some View {
        Button {
            withAnimation(InkMotion.animation(.quick, reduceMotion: reduceMotion)) {
                editing = editing == row.id ? nil : row.id
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: row.schedule.frequency == .once ? "clock" : "repeat")
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.what).font(.inkTitle)
                    Text(dateLabel(row.schedule)).font(.inkMeta).foregroundStyle(secondaryInk)
                    if row.schedule.frequency == .once && row.schedule.date <= now {
                        Text("Overdue").font(.inkMeta).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: editing == row.id ? "chevron.up" : "chevron.down")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(editing == row.id ? "Closes the editor" : "Edits reminder")
        .accessibilityIdentifier("reminders-row")
        .accessibilityAction(named: Text("Complete")) { complete(row, record: record) }
        .accessibilityAction(named: Text("Snooze one hour")) { snooze(row, record: record) }
        .accessibilityAction(named: Text("Delete")) { remove(row, record: record, complete: false) }
        .contextMenu {
            Button("Complete", systemImage: "checkmark") { complete(row, record: record) }
            Button("Snooze one hour", systemImage: "clock") { snooze(row, record: record) }
            Button("Edit", systemImage: "pencil") { editing = row.id }
            Button("Delete", systemImage: "trash", role: .destructive) {
                remove(row, record: record, complete: false)
            }
        }
        .swipeActions(edge: .leading) {
            Button("Complete", systemImage: "checkmark") { complete(row, record: record) }
                .tint(InkColor.primary.opacity(0.75))
        }
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) {
                remove(row, record: record, complete: false)
            }
            Button("Snooze", systemImage: "clock") { snooze(row, record: record) }
                .tint(InkColor.primary.opacity(0.75))
        }
        .disabled(!canChange || busy)

        if editing == row.id {
            let initial = record.editSchedule(after: now)
            ChannelReminderEditor(
                title: record.what, schedule: initial,
                save: { title, schedule in
                    let edited = record.applyingEdit(title: title, schedule: schedule, from: initial)
                    revise(
                        row, record: record, title: title, schedule: edited.schedule,
                        snoozedUntil: edited.snoozedUntil)
                },
                remove: { remove(row, record: record, complete: false) }
            )
            .disabled(!canChange || busy)
        }
    }

    private func dateLabel(_ schedule: ReminderSchedule) -> String {
        let format = Date.FormatStyle(timeZone: schedule.zone).weekday(.abbreviated).month(.abbreviated)
            .day().hour().minute()
        let zoned = schedule.zone == .current ? format : format.timeZone()
        let date = schedule.date.formatted(zoned)
        return schedule.frequency == .once ? date : schedule.frequency.rawValue + " · " + date
    }

    private func addDraft() {
        now = .now
        guard canAdd, let schedule = quickSchedule else { return }
        if create(title: parsed.title, schedule: schedule) {
            text = ""
            when = nil
            adding = false
        }
    }

    @discardableResult private func create(title: String, schedule: ReminderSchedule, source: UUID? = nil)
        -> Bool
    {
        guard canChange, !busy, schedule.date > .now else { return false }
        let channel = store.channel.id
        var item = BriefItem(kind: .commitment, text: title, source: source)
        schedule.applyToFollowUp(&item)
        notice = nil
        guard store.reviseBrief(in: channel, replacing: nil, with: item) else {
            notice = "Couldn’t save the reminder."
            return false
        }
        persist(
            SavedReminder(what: title, schedule: schedule, version: nil, createdInReminders: true),
            id: item.id)
        return true
    }

    private func snooze(_ row: ChannelReminder, record: SavedReminder) {
        let hour = Date.now.addingTimeInterval(3600)
        let until = Calendar.current.dateInterval(of: .minute, for: hour)?.start ?? hour
        if record.schedule.frequency == .once {
            let schedule = ReminderSchedule(date: until, frequency: .once, zone: record.schedule.zone)
            revise(row, record: record, title: record.what, schedule: schedule)
        } else {
            revise(row, record: record, title: record.what, schedule: record.schedule, snoozedUntil: until)
        }
    }

    private func complete(_ row: ChannelReminder, record: SavedReminder) {
        guard canChange, !busy, store.channel.reminderTarget(row.id, prompt: row.prompt, due: row.due) else {
            return
        }
        if record.createdInReminders == true,
            let item = store.channel.upcoming.first(where: { $0.reminderID == row.id })
        {
            guard item.recurrence != nil else {
                remove(row, record: record, complete: true)
                return
            }
            let existing = Set(store.channel.upcoming.map(\.id))
            let timestamp = Date.now
            var completed = item
            completed.done = true
            guard store.reviseBrief(in: store.channel.id, replacing: item, with: completed, now: timestamp)
            else {
                notice = "Couldn’t complete the reminder."
                return
            }
            withAnimation(InkMotion.animation(.stamp, reduceMotion: reduceMotion)) {
                saved[row.id] = nil
                legacy[row.id] = nil
                if liveNotifications {
                    saved = SavedReminder.load(SavedReminder.key(for: store))
                } else if let next = store.channel.upcoming.first(where: { !existing.contains($0.id) }) {
                    saved[next.reminderID] = record.successor(for: next)
                }
                editing = nil
                notice = nil
                stamp += 1
            }
        } else if let next = record.schedule.nextAfterCompletion(at: .now) {
            let schedule = ReminderSchedule(
                date: next, frequency: record.schedule.frequency, zone: record.schedule.zone)
            revise(row, record: record, title: record.what, schedule: schedule)
        } else {
            remove(row, record: record, complete: true)
        }
    }

    private func revise(
        _ row: ChannelReminder, record: SavedReminder, title: String, schedule: ReminderSchedule,
        snoozedUntil: Date? = nil
    ) {
        guard canChange, !busy, store.channel.reminderTarget(row.id, prompt: row.prompt, due: row.due) else {
            return
        }
        var id = row.id
        if record.createdInReminders == true,
            let item = store.channel.upcoming.first(where: { $0.reminderID == row.id })
        {
            var value = item
            value.text = title
            if schedule != record.schedule || (value.recurrence == nil && schedule.frequency != .once) {
                schedule.applyToFollowUp(&value)
            }
            guard store.reviseBrief(in: store.channel.id, replacing: item, with: value),
                let updated = store.channel.upcoming.first(where: { $0.id == item.id })
            else {
                notice = "Couldn’t save the reminder."
                return
            }
            id = updated.reminderID
        }
        if id != row.id { discardRecord(row.id) }
        persist(
            SavedReminder(
                what: title, schedule: schedule, version: record.version, proposalID: record.proposalID,
                createdInReminders: record.createdInReminders, snoozedUntil: snoozedUntil), id: id)
    }

    private func remove(_ row: ChannelReminder, record: SavedReminder, complete: Bool) {
        guard canChange, !busy, store.channel.reminderTarget(row.id, prompt: row.prompt, due: row.due) else {
            return
        }
        if let item = store.channel.upcoming.first(where: { $0.reminderID == row.id }),
            complete || record.createdInReminders == true
        {
            var completed = item
            completed.done = true
            guard store.reviseBrief(in: store.channel.id, replacing: item, with: complete ? completed : nil)
            else {
                notice = "Couldn’t remove the reminder."
                return
            }
        }
        if liveNotifications { ReminderDelegate.clear([row.id]) }
        withAnimation(InkMotion.animation(.stamp, reduceMotion: reduceMotion)) {
            discardRecord(row.id)
            editing = nil
            notice = nil
            stamp += 1
        }
    }

    private func discardRecord(_ id: UUID) {
        if liveNotifications { SavedReminder.set(nil, id: id, key: SavedReminder.key(for: store)) }
        saved[id] = nil
        legacy[id] = nil
    }

    private func persist(_ record: SavedReminder, id: UUID) {
        let key = SavedReminder.key(for: store)
        if liveNotifications { SavedReminder.set(record, id: id, key: key) }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.15)) {
            saved[id] = record
            editing = nil
            notice = nil
            stamp += 1
        }
        guard liveNotifications else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let allowed = try await ReminderDelegate.requestDueAccess()
                guard key == SavedReminder.key(for: store), !store.locked, !store.identityMismatch,
                    rows.contains(where: { $0.id == id })
                else { return }
                if allowed {
                    try await ReminderDelegate.addReminder(
                        id, schedule: record.schedule, version: record.version,
                        snoozedUntil: record.snoozedUntil)
                    guard key == SavedReminder.key(for: store), rows.contains(where: { $0.id == id }) else {
                        ReminderDelegate.clear([id])
                        return
                    }
                } else {
                    ReminderDelegate.clear([id])
                    notice = "Saved in Blot. Notifications are off."
                }
            } catch {
                guard key == SavedReminder.key(for: store) else { return }
                ReminderDelegate.clear([id])
                notice = "Saved in Blot. Couldn’t set the notification."
            }
            await refresh()
        }
    }

    private func refresh() async {
        now = .now
        guard liveNotifications else { return }
        let key = SavedReminder.key(for: store)
        saved = SavedReminder.load(key)
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        guard !Task.isCancelled, key == SavedReminder.key(for: store) else { return }
        disabled = settings.authorizationStatus == .denied
        let targets = Dictionary(
            store.channel.turns.map { ($0.id, $0.prompt) }
                + store.channel.upcoming.map { ($0.reminderID, $0.text) },
            uniquingKeysWith: { _, item in item })
        legacy = requests.reduce(into: [:]) { records, request in
            guard !ReminderNotificationID.isSnooze(request.identifier),
                let id = ReminderDelegate.reminderID(request.identifier), let title = targets[id],
                let schedule = ReminderDelegate.originalSchedule(of: request)
            else { return }
            let version = request.content.userInfo["version"].map { $0 as? String ?? "" }
            records[id] = SavedReminder(what: title, schedule: schedule, version: version)
        }
    }
}

private struct ChannelReminderEditor: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var title: String
    @State private var date: Date
    @State private var frequency: ReminderSchedule.Frequency
    let zone: TimeZone
    let save: (String, ReminderSchedule) -> Void
    let remove: () -> Void

    init(
        title: String, schedule: ReminderSchedule, save: @escaping (String, ReminderSchedule) -> Void,
        remove: @escaping () -> Void
    ) {
        _title = State(initialValue: title)
        _date = State(initialValue: schedule.date > .now ? schedule.date : Date.now.addingTimeInterval(60))
        _frequency = State(initialValue: schedule.frequency)
        zone = schedule.zone
        self.save = save
        self.remove = remove
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("What", text: $title, axis: .vertical)
                .lineLimit(1...4)
                .frame(minHeight: 44)
                .accessibilityIdentifier("reminders-edit-title")
            ViewThatFits(in: .horizontal) {
                DatePicker(
                    "When", selection: $date, in: Date.now..., displayedComponents: [.date, .hourAndMinute]
                )
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) {
                    DatePicker("Date", selection: $date, in: Date.now..., displayedComponents: .date)
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                }
            }
            .environment(\.timeZone, zone)
            .frame(minHeight: 44)
            Picker("Repeat", selection: $frequency) {
                ForEach(ReminderSchedule.Frequency.allCases, id: \.self) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .frame(minHeight: 44, alignment: .leading)
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Button("Save") {
                    let minute = Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
                    save(
                        title.trimmingCharacters(in: .whitespacesAndNewlines),
                        ReminderSchedule(date: minute, frequency: frequency, zone: zone))
                }
                .buttonStyle(InkPrimaryButtonStyle())
                .disabled(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 600
                        || date <= .now
                )
                .accessibilityIdentifier("reminders-edit-save")
                Button("Remove", role: .destructive, action: remove)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 8)
    }
}
