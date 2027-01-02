import SwiftUI

/// Single per-channel alert choice (docs/design.md D7).
/// Permission is requested only when the user first turns on alerts for a channel.
struct ProactiveUpdatesSettings: View {
    @EnvironmentObject private var store: Store
    let channelID: UUID
    @State private var requesting = false
    @State private var failure: String?

    private var channel: Channel? {
        store.state.channels.first(where: { $0.id == channelID })
    }

    private var current: ChannelAlerts {
        channel?.alerts ?? .inBlotOnly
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
                ForEach(ChannelAlerts.allCases, id: \.self) { choice in
                    Button {
                        select(choice)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.label)
                                    .foregroundStyle(.primary)
                                Text(choice.detail)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if current == choice {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.primary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(archived || requesting || store.identityMismatch)
                    .accessibilityIdentifier(identifier(for: choice))
                    .accessibilityAddTraits(current == choice ? [.isSelected] : [])
                }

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
                        "Result updates are muted for this channel, so only Needs you items alert. Alert text stays fixed and private, and uses iPhone Focus for quiet times."
                    )
                } else {
                    Text(
                        "Alert text stays fixed and private with no message content. Blot asks for notification permission only when you first turn on alerts, and respects iPhone Focus."
                    )
                }
            }
        }
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
        .deferReminderNavigation(while: requesting)
    }

    private func identifier(for choice: ChannelAlerts) -> String {
        switch choice {
        case .inBlotOnly: return "alerts-in-blot-only"
        case .whenItNeedsMe: return "alerts-when-needs-me"
        case .whenSomethingChanges: return "alerts-when-changes"
        }
    }

    private func select(_ choice: ChannelAlerts) {
        guard !requesting, choice != current else { return }
        requesting = true
        failure = nil
        Task {
            defer { requesting = false }
            do {
                try await store.setChannelAlerts(choice, in: channelID) {
                    try await ReminderDelegate.requestDueAccess()
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
