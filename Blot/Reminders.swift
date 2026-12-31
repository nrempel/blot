import SwiftUI
import UserNotifications

/// A local nudge has no credentials, automatic run or conversation text.
final class ReminderDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate,
    ObservableObject
{
    @Published var destination: UUID?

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
        let identifier = response.notification.request.identifier
        DispatchQueue.main.async {
            self.destination = UUID(uuidString: identifier)
            completionHandler()
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    static func clear(_ ids: [UUID]) {
        let identifiers = ids.map(\.uuidString)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

struct ReminderSheet: View {
    let turn: Turn
    let channel: String
    let previewOnly: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date().addingTimeInterval(3600)
    @State private var existing: Date?
    @State private var issue: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section(channel) {
                    Text(turn.prompt)
                    Text(
                        "Only a reminder. Open Blot to review the result or ask again. Nothing runs automatically."
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                }
                Section {
                    DatePicker("Remind me", selection: $date, in: Date.now...)
                    Text(TimeZone.current.identifier).foregroundStyle(.secondary)
                } footer: {
                    Text("On this iPhone, the notification says “Open Blot to revisit a request.”")
                }
                Section {
                    if previewOnly {
                        Text("Tour preview. Reminders are off.").accessibilityIdentifier("preview-only")
                    } else {
                        Button(existing == nil ? "Set reminder" : "Update reminder") {
                            saving = true
                            Task { await schedule() }
                        }.disabled(saving || date <= Date())
                    }
                    if let existing {
                        Text("Scheduled for " + existing.formatted())
                        Button("Remove reminder", role: .destructive) {
                            ReminderDelegate.clear([turn.id])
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
                guard !previewOnly else { return }
                let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
                if let request = requests.first(where: { $0.identifier == turn.id.uuidString }),
                    let trigger = request.trigger as? UNCalendarNotificationTrigger,
                    let scheduled = trigger.nextTriggerDate()
                {
                    date = scheduled
                    existing = scheduled
                }
            }
        }
    }

    @MainActor private func schedule() async {
        defer { saving = false }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert]) else {
                issue = "To receive reminders, allow notifications for Blot in Settings."
                return
            }
            let content = UNMutableNotificationContent()
            content.body = "Open Blot to revisit a request."
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            let parts = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .timeZone, .calendar], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            guard trigger.nextTriggerDate() != nil else {
                issue = "Choose a future minute."
                return
            }
            try await center.add(
                UNNotificationRequest(identifier: turn.id.uuidString, content: content, trigger: trigger))
            dismiss()
        } catch { issue = "Couldn’t schedule this reminder. Check notification settings." }
    }
}
