import SwiftUI

/// Per-channel proactive notification settings and workspace quiet hours.
/// Permission is requested only when the user first turns on an update.
struct ProactiveUpdatesSettings: View {
    @EnvironmentObject private var store: Store
    let channelID: UUID
    @State private var requesting = false
    @State private var failure: String?

    private var channel: Channel? {
        store.state.channels.first(where: { $0.id == channelID })
    }

    private var settings: ChannelNotifications {
        channel?.notifications ?? ChannelNotifications()
    }

    private var quietHours: QuietHours {
        store.state.quietHours ?? QuietHours()
    }

    private var muted: Bool {
        channel?.muteResults == true
    }

    private var archived: Bool {
        channel?.archived == true
    }

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Assigned work finishes",
                    isOn: Binding(
                        get: { settings.workFinished },
                        set: { value in
                            var next = settings
                            next.workFinished = value
                            update(next)
                        }
                    )
                )
                .disabled(muted || archived || requesting || store.identityMismatch)
                .accessibilityIdentifier("proactive-work-finished")

                Toggle(
                    "Needs a decision",
                    isOn: Binding(
                        get: { settings.needsDecision },
                        set: { value in
                            var next = settings
                            next.needsDecision = value
                            update(next)
                        }
                    )
                )
                .disabled(archived || requesting || store.identityMismatch)
                .accessibilityIdentifier("proactive-needs-decision")

                Toggle(
                    "Reminders and routines due",
                    isOn: Binding(
                        get: { settings.dueReminders },
                        set: { value in
                            var next = settings
                            next.dueReminders = value
                            update(next)
                        }
                    )
                )
                .disabled(archived || requesting || store.identityMismatch)
                .accessibilityIdentifier("proactive-due-reminders")

                if let failure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("proactive-error")
                }
            } header: {
                Text(channel?.name ?? "This channel")
            } footer: {
                if store.tour || store.sourceTour {
                    Text("Tour preview. Local notifications are off.")
                } else if muted {
                    Text(
                        "Result updates are muted for this channel. Unmute to enable finished-work alerts. Notifications stay private and never include secrets or message text."
                    )
                } else {
                    Text(
                        "Notifications stay private on this iPhone and never include secrets or message text. Blot asks for notification permission only when you first turn on an update."
                    )
                }
            }

            Section {
                Toggle(
                    "Quiet hours",
                    isOn: Binding(
                        get: { quietHours.enabled },
                        set: { enabled in
                            var next = quietHours
                            next.enabled = enabled
                            if next.timeZoneIdentifier == nil {
                                next.timeZoneIdentifier = TimeZone.current.identifier
                            }
                            store.setQuietHours(next)
                        }
                    )
                )
                .disabled(store.identityMismatch)
                .accessibilityIdentifier("proactive-quiet-hours")

                if quietHours.enabled {
                    DatePicker(
                        "Starts",
                        selection: Binding(
                            get: { quietHours.date(forMinutes: quietHours.startMinutes) },
                            set: { date in
                                var next = quietHours
                                next.startMinutes = QuietHours.minutes(
                                    from: date, timeZone: quietHours.timeZone)
                                store.setQuietHours(next)
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .environment(\.timeZone, quietHours.timeZone)

                    DatePicker(
                        "Ends",
                        selection: Binding(
                            get: { quietHours.date(forMinutes: quietHours.endMinutes) },
                            set: { date in
                                var next = quietHours
                                next.endMinutes = QuietHours.minutes(
                                    from: date, timeZone: quietHours.timeZone)
                                store.setQuietHours(next)
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .environment(\.timeZone, quietHours.timeZone)

                    LabeledContent("Time zone", value: quietHours.timeZone.identifier)
                }
            } header: {
                Text("Quiet hours (all channels)")
            } footer: {
                Text(
                    "During quiet hours, proactive updates wait until quiet hours end. Tapping a notification opens the exact channel and item."
                )
            }
        }
        .navigationTitle("Proactive updates")
        .navigationBarTitleDisplayMode(.inline)
        .deferReminderNavigation(while: requesting)
    }

    private func update(_ next: ChannelNotifications) {
        guard !requesting else { return }
        requesting = true
        failure = nil
        Task {
            defer { requesting = false }
            do {
                try await store.setChannelNotifications(next, in: channelID) {
                    try await ReminderDelegate.requestDueAccess()
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
