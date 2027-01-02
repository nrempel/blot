import SwiftUI
import UserNotifications

struct ProactiveUpdatesSettings: View {
    let channelID: UUID

    var body: some View { ProactiveSettingsView(channel: channelID) }
}

struct ProactiveSettingsView: View {
    let channel: UUID

    var body: some View {
        Form { ChannelAlertsSection(channel: channel) }
            .navigationTitle("Alerts").navigationBarTitleDisplayMode(.inline)
    }
}

struct ChannelAlertsSection: View {
    @EnvironmentObject private var store: Store
    let channel: UUID
    @State private var requesting = false
    @State private var notice: String?

    private var alerts: ChannelAlerts { store.channelAlerts(for: channel) }
    private var muted: Bool {
        store.state.channels.first { $0.id == channel }?.muteResults == true
    }

    var body: some View {
        Section {
            ForEach(ChannelAlerts.allCases, id: \.self) { choice in
                row(choice.label, selected: choice == alerts && !muted) { changeAlerts(choice) }
                    .accessibilityIdentifier(identifier(for: choice))
            }
            row("Muted", selected: muted && !alerts.isEnabled) { changeAlerts(.inBlotOnly, mute: true) }
                .accessibilityIdentifier("alerts-muted")
        } footer: {
            if let notice {
                Text(notice)
            } else if muted && alerts.isEnabled {
                Text(
                    "Results are muted, but you can still get alerts for decisions and reminders. Choose Muted to turn off channel alerts."
                )
            } else if muted {
                Text(
                    "No channel alerts, and finished results stay out of Needs you. Decisions and reminders still show in Blot."
                )
            } else {
                Text("Updates and receipts stay in Blot even when notifications are off.")
            }
        }
        .disabled(requesting || store.identityMismatch || store.locked)
        .deferReminderNavigation(while: requesting)
        QuietHoursSection()
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func changeAlerts(_ selection: ChannelAlerts, mute: Bool = false) {
        guard !requesting, selection != alerts || muted != mute else { return }
        requesting = true
        notice = nil
        Task {
            defer { requesting = false }
            do {
                try await store.setChannelAlerts(selection, in: channel, muted: mute) {
                    try await ReminderDelegate.requestDueAccess()
                }
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    private func identifier(for choice: ChannelAlerts) -> String {
        switch choice {
        case .inBlotOnly: "alerts-in-blot-only"
        case .whenItNeedsMe: "alerts-when-needs-me"
        case .whenSomethingChanges: "alerts-when-changes"
        }
    }
}

struct QuietHoursSection: View {
    @EnvironmentObject private var store: Store
    @State private var hours = QuietHours()

    var body: some View {
        Section {
            QuietHoursToggle(
                enabled: Binding(
                    get: { hours.enabled },
                    set: { enabled in
                        hours.enabled = enabled
                        store.updateQuietHours(hours)
                    }))
            if hours.enabled {
                DatePicker("Start", selection: time(start: true), displayedComponents: .hourAndMinute)
                DatePicker("End", selection: time(start: false), displayedComponents: .hourAndMinute)
            }
        } footer: {
            if hours.enabled {
                Text(
                    "Reminders due during quiet hours move to the end. Some repeats resume when you reopen Blot."
                )
            }
        }
        .disabled(store.identityMismatch || store.locked)
        .onAppear {
            hours = store.quietHours
        }
    }

    private func time(start: Bool) -> Binding<Date> {
        let calendar = Calendar.current
        let hour = start ? hours.startHour : hours.endHour
        let minute = start ? hours.startMinute : hours.endMinute
        return Binding(
            get: { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now },
            set: { value in
                let parts = calendar.dateComponents([.hour, .minute], from: value)
                guard let hour = parts.hour, let minute = parts.minute else { return }
                if start {
                    hours.startHour = hour
                    hours.startMinute = minute
                } else {
                    hours.endHour = hour
                    hours.endMinute = minute
                }
                store.updateQuietHours(hours)
            })
    }
}

struct QuietHoursToggle: View {
    @Binding var enabled: Bool

    var body: some View { Toggle("Quiet hours", isOn: $enabled) }
}

extension Store {
    func updateQuietHours(_ hours: QuietHours) {
        quietHours = hours
        guard !usesFictionalIntentWorkspace, !sourceTour else { return }
        Task {
            await ReminderDelegate.enforceQuietHours()
            await reconcileProactiveUpdates()
        }
    }
}

struct RoutineReceiptsSection: View {
    @EnvironmentObject private var store: Store
    let channel: UUID

    var body: some View {
        let receipts = store.recentReceipts(in: channel)
        if !receipts.isEmpty {
            Section("Recent runs") {
                ForEach(receipts) { receipt in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(receipt.label)
                        if let detail = receipt.detail {
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}

extension ReminderDelegate {
    static func postProactive(_ notice: ScheduledProactiveNotification, owner: UUID? = nil) async throws {
        let content = Self.content(notice.payload)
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
        center.removeDeliveredNotifications(
            withIdentifiers: identifiers.filter { !$0.hasPrefix("assignment.") })
    }

    static func pendingProactiveIdentifiers(
        for owner: UUID?, channels: Set<UUID>
    ) async -> Set<String> {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let expectedOwner = owner?.uuidString
        return Set(
            requests.compactMap { request -> String? in
                guard
                    request.identifier.hasPrefix("proactive.")
                        || (request.identifier.hasPrefix("assignment.")
                            && request.content.userInfo["channel"] != nil)
                else { return nil }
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
            reminderID($0.identifier)
        }
        let delivered = await center.deliveredNotifications().compactMap {
            reminderID($0.request.identifier)
        }
        return Set(pending).union(delivered)
    }

    private static let originalScheduleKey = "originalSchedule"
    private static let snoozedUntilKey = "snoozedUntil"
    private static let deferredRemindersKey = "Blot.Reminders.Deferred"
    @MainActor private static var reconcilingReminders = false
    @MainActor private static var reconcileAgain = false

    @MainActor private static var deferredReminders: [String: [String: Any]] {
        get {
            UserDefaults.standard.dictionary(forKey: deferredRemindersKey) as? [String: [String: Any]] ?? [:]
        }
        set { UserDefaults.standard.set(newValue, forKey: deferredRemindersKey) }
    }

    @MainActor static func forgetDeferredReminders(_ ids: [UUID]) {
        for id in ids { deferredReminders[id.uuidString] = nil }
    }

    private static func originalSchedule(in info: [AnyHashable: Any]) -> ReminderSchedule? {
        guard let data = info[originalScheduleKey] as? Data else { return nil }
        return try? JSONDecoder().decode(ReminderSchedule.self, from: data)
    }

    static func originalSchedule(of request: UNNotificationRequest) -> ReminderSchedule? {
        if let schedule = originalSchedule(in: request.content.userInfo) { return schedule }
        guard let trigger = request.trigger as? UNCalendarNotificationTrigger,
            let next = trigger.nextTriggerDate()
        else { return nil }
        return ReminderSchedule(
            date: next, frequency: .init(repeats: trigger.repeats, components: trigger.dateComponents),
            zone: trigger.repeats ? trigger.dateComponents.timeZone ?? .current : .current)
    }

    @MainActor static func addReminder(
        _ id: UUID, trigger: UNCalendarNotificationTrigger, version: String? = nil
    ) async throws {
        guard let next = trigger.nextTriggerDate() else {
            throw Problem("Choose a future minute in the brief.")
        }
        let original = ReminderSchedule(
            date: next, frequency: .init(repeats: trigger.repeats, components: trigger.dateComponents),
            zone: trigger.repeats ? trigger.dateComponents.timeZone ?? .current : .current)
        try await addReminder(id, schedule: original, version: version)
    }

    @MainActor static func addReminder(
        _ id: UUID, schedule: ReminderSchedule, version: String?, snoozedUntil: Date? = nil
    ) async throws {
        let center = UNUserNotificationCenter.current()
        let hours = quietHours
        let snoozeID = ReminderNotificationID.snooze(id)
        if let snoozedUntil,
            schedule.canDeliverSnoozeSeparately(until: snoozedUntil, after: .now, hours: hours)
        {
            try await scheduleReminder(id, original: schedule, version: version, hours: hours, center: center)
            let snooze = ReminderSchedule(date: snoozedUntil, frequency: .once, zone: schedule.zone)
            try await scheduleReminder(
                id, original: snooze, version: version, hours: hours, center: center, identifier: snoozeID)
        } else {
            try await scheduleReminder(
                id, original: schedule, version: version, hours: hours, center: center,
                snoozedUntil: snoozedUntil)
            center.removePendingNotificationRequests(withIdentifiers: [snoozeID])
            center.removeDeliveredNotifications(withIdentifiers: [snoozeID])
        }
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        if hours != quietHours { await enforceQuietHours() }
    }

    @MainActor static func enforceQuietHours() async {
        guard !reconcilingReminders else {
            reconcileAgain = true
            return
        }
        reconcilingReminders = true
        repeat {
            reconcileAgain = false
            await reconcileReminders()
        } while reconcileAgain
        reconcilingReminders = false
    }

    @MainActor private static func reconcileReminders() async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let separate = Dictionary(
            requests.filter { ReminderNotificationID.isSnooze($0.identifier) }.map { ($0.identifier, $0) },
            uniquingKeysWith: { first, _ in first })
        var mergedSnoozes = Set<String>()
        var deferred = deferredReminders
        for request in requests where !ReminderNotificationID.isSnooze(request.identifier) {
            guard let id = reminderID(request.identifier), let original = originalSchedule(of: request)
            else { continue }
            deferred[id.uuidString] = nil
            let hours = quietHours
            let sibling = ReminderNotificationID.snooze(id)
            let snooze = separate[sibling].flatMap { originalSchedule(of: $0)?.date }
            let merge =
                snooze.map { !original.canDeliverSnoozeSeparately(until: $0, after: .now, hours: hours) }
                ?? false
            do {
                try await scheduleReminder(
                    id, original: original, version: request.content.userInfo["version"] as? String,
                    hours: hours, center: center, replacing: request,
                    snoozedUntil: merge ? snooze : request.content.userInfo[snoozedUntilKey] as? Date)
                if merge {
                    center.removePendingNotificationRequests(withIdentifiers: [sibling])
                    mergedSnoozes.insert(sibling)
                }
            } catch {
                if let trigger = request.trigger as? UNCalendarNotificationTrigger,
                    let date = trigger.nextTriggerDate(), quietHours.isQuiet(at: date)
                {
                    center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                }
            }
        }
        for (identifier, request) in separate where !mergedSnoozes.contains(identifier) {
            guard let id = reminderID(identifier), let schedule = originalSchedule(of: request) else {
                continue
            }
            try? await scheduleReminder(
                id, original: schedule, version: request.content.userInfo["version"] as? String,
                hours: quietHours, center: center, replacing: request)
        }
        for (key, info) in deferred where deferredReminders[key] != nil {
            guard let id = UUID(uuidString: key), let original = originalSchedule(in: info) else { continue }
            try? await scheduleReminder(
                id, original: original, version: info["version"] as? String, hours: quietHours,
                center: center,
                snoozedUntil: info[snoozedUntilKey] as? Date
            )
        }
    }

    @MainActor private static func scheduleReminder(
        _ id: UUID, original: ReminderSchedule, version: String?, hours: QuietHours,
        center: UNUserNotificationCenter, replacing request: UNNotificationRequest? = nil,
        snoozedUntil: Date? = nil, identifier override: String? = nil
    ) async throws {
        let pending = (request?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
        let now = Date.now
        let snooze = snoozedUntil.flatMap { hours.reminderDelivery(after: $0) }.map { $0 > now } == true
        let effective =
            if snooze, let snoozedUntil {
                ReminderSchedule(date: snoozedUntil, frequency: .once, zone: original.zone)
            } else {
                original
            }
        guard let (due, delivery) = hours.reminderDelivery(for: effective, after: now, pending: pending),
            let notification = ProactiveNotification.reminder(id: id, quietHours: hours, at: delivery)
        else {
            if let request {
                center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                return
            }
            throw Problem("Blot couldn’t move this alert outside quiet hours.")
        }
        let zone = delivery == due ? original.zone : .current
        let shifted = ReminderSchedule(date: delivery, frequency: effective.frequency, zone: zone)
        let recurring = UNCalendarNotificationTrigger(
            dateMatching: shifted.components, repeats: effective.frequency != .once)
        let trigger: UNCalendarNotificationTrigger
        if recurring.nextTriggerDate() == delivery {
            trigger = recurring
        } else {
            // Calendar repeats have no start date; pin the first delivery instead of firing early.
            let first = ReminderSchedule(date: delivery, frequency: .once, zone: .current)
            trigger = UNCalendarNotificationTrigger(dateMatching: first.components, repeats: false)
        }
        let content = Self.content(notification, version: version)
        let data = try JSONEncoder().encode(original)
        content.userInfo[originalScheduleKey] = data
        if snooze { content.userInfo[snoozedUntilKey] = snoozedUntil }
        let identifier = override ?? request?.identifier ?? notification.identifier
        if let old = request?.trigger as? UNCalendarNotificationTrigger,
            old.repeats == trigger.repeats, old.dateComponents == trigger.dateComponents,
            request.flatMap({ originalSchedule(in: $0.content.userInfo) }) == original,
            request?.content.userInfo[snoozedUntilKey] as? Date == (snooze ? snoozedUntil : nil)
        {
            return
        }
        try await center.add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        guard !ReminderNotificationID.isSnooze(identifier) else { return }
        let key = id.uuidString
        var info: [String: Any] = [originalScheduleKey: data]
        info["version"] = version
        if snooze { info[snoozedUntilKey] = snoozedUntil }
        deferredReminders[key] = original.frequency != .once && !trigger.repeats ? info : nil
    }
}
