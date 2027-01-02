import SwiftUI
import UserNotifications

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
    @State private var alerts = ChannelAlerts.inBlotOnly
    @State private var hours = QuietHours()
    @State private var notice: String?

    var body: some View {
        Section {
            Picker("Alerts", selection: Binding(get: { alerts }, set: changeAlerts)) {
                ForEach(ChannelAlerts.allCases, id: \.self) { choice in
                    Text(choice.label).tag(choice)
                }
            }
        } footer: {
            Text(notice ?? "Updates and receipts stay in Blot even when notifications are off.")
        }
        .disabled(store.identityMismatch || store.locked)
        Section {
            Toggle(
                "Quiet hours",
                isOn: Binding(
                    get: { hours.enabled },
                    set: { enabled in
                        hours.enabled = enabled
                        saveQuietHours()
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
            alerts = store.channelAlerts(for: channel)
            hours = store.quietHours
        }
    }

    private func changeAlerts(_ selection: ChannelAlerts) {
        store.setChannelAlerts(selection, for: channel)
        alerts = store.channelAlerts(for: channel)
        notice = nil
        guard alerts == selection, selection != .inBlotOnly, !store.usesFictionalIntentWorkspace else {
            return
        }
        Task {
            let allowed = (try? await ReminderDelegate.requestDueAccess()) == true
            guard alerts == selection, !allowed else { return }
            notice = "Notifications are off. Your updates still appear in Blot."
        }
    }

    private func saveQuietHours() {
        store.quietHours = hours
        guard !store.usesFictionalIntentWorkspace else { return }
        Task { await ReminderDelegate.enforceQuietHours() }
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
                saveQuietHours()
            })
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
    private static let originalScheduleKey = "originalSchedule"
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
        let center = UNUserNotificationCenter.current()
        let hours = quietHours
        try await scheduleReminder(id, original: original, version: version, hours: hours, center: center)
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
        var deferred = deferredReminders
        for request in requests {
            guard let id = reminderID(request.identifier), let original = originalSchedule(of: request)
            else { continue }
            deferred[id.uuidString] = nil
            let hours = quietHours
            do {
                try await scheduleReminder(
                    id, original: original, version: request.content.userInfo["version"] as? String,
                    hours: hours, center: center, replacing: request)
            } catch {
                if let trigger = request.trigger as? UNCalendarNotificationTrigger,
                    let date = trigger.nextTriggerDate(), quietHours.isQuiet(at: date)
                {
                    center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                }
            }
        }
        for (key, info) in deferred where deferredReminders[key] != nil {
            guard let id = UUID(uuidString: key), let original = originalSchedule(in: info) else { continue }
            try? await scheduleReminder(
                id, original: original, version: info["version"] as? String, hours: quietHours, center: center
            )
        }
    }

    @MainActor private static func scheduleReminder(
        _ id: UUID, original: ReminderSchedule, version: String?, hours: QuietHours,
        center: UNUserNotificationCenter, replacing request: UNNotificationRequest? = nil
    ) async throws {
        let pending = (request?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
        guard let (due, delivery) = hours.reminderDelivery(for: original, after: .now, pending: pending),
            let notification = ProactiveNotification.reminder(id: id, quietHours: hours, at: delivery)
        else {
            if let request {
                center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                return
            }
            throw Problem("Blot couldn’t move this alert outside quiet hours.")
        }
        let zone = delivery == due ? original.zone : .current
        let shifted = ReminderSchedule(date: delivery, frequency: original.frequency, zone: zone)
        let recurring = UNCalendarNotificationTrigger(
            dateMatching: shifted.components, repeats: original.frequency != .once)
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
        let identifier = request?.identifier ?? notification.identifier
        if let old = request?.trigger as? UNCalendarNotificationTrigger,
            old.repeats == trigger.repeats, old.dateComponents == trigger.dateComponents,
            request?.content.userInfo[originalScheduleKey] != nil
        {
            return
        }
        try await center.add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        let key = id.uuidString
        var info: [String: Any] = [originalScheduleKey: data]
        info["version"] = version
        deferredReminders[key] = original.frequency != .once && !trigger.repeats ? info : nil
    }
}
