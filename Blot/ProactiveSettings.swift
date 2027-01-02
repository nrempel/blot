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
                Text("Quiet hours silence new alerts. Reminders due during quiet hours move to the end.")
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
    @MainActor static func enforceQuietHours() async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        for request in requests {
            guard reminderID(request.identifier) != nil,
                let trigger = request.trigger as? UNCalendarNotificationTrigger,
                let date = trigger.nextTriggerDate(),
                let delivery = quietHours.reminderDelivery(after: date), delivery != date
            else { continue }
            do {
                try await center.add(
                    UNNotificationRequest(
                        identifier: request.identifier, content: request.content,
                        trigger: reminderTrigger(for: delivery, matching: trigger)))
            } catch {
                center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
            }
        }
    }

    static func reminderTrigger(for date: Date, matching original: UNCalendarNotificationTrigger)
        -> UNCalendarNotificationTrigger
    {
        let frequency = ReminderSchedule.Frequency(
            repeats: original.repeats, components: original.dateComponents)
        let schedule = ReminderSchedule(date: date, frequency: frequency, zone: .current)
        return UNCalendarNotificationTrigger(dateMatching: schedule.components, repeats: original.repeats)
    }
}
