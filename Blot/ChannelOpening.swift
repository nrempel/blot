import SwiftUI

struct ChannelOpening: View {
    let channel: Channel
    let general: Bool
    let writing: Bool
    let signedIn: Bool
    let animateLanding: Bool
    let start: (String) -> Void

    @Environment(\.inkReduceMotion) private var reduceMotion
    @State private var landing = false
    @State private var selections = 0

    private struct Starter {
        let title: String
        let icon: String
        let draft: String
    }

    private static let generalStarters: [Starter] = [
        .init(title: "Plan a trip", icon: "airplane", draft: "Help me plan a trip to "),
        .init(title: "Sort out this week", icon: "calendar", draft: "Help me sort out this week. "),
        .init(
            title: "Read a letter or bill for me", icon: "doc.text.viewfinder",
            draft: "Read this letter or bill for me. "),
    ]

    private static let channelStarters: [Starter] = [
        .init(title: "What’s due this week?", icon: "calendar", draft: "What’s due this week?"),
        .init(title: "Remind me about…", icon: "bell", draft: "Remind me about "),
        .init(title: "Help me plan…", icon: "checklist", draft: "Help me plan "),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if general {
                InkCompanion(writing: writing, upcoming: channel.upcoming.first != nil)
                Text("What’s on your *mind?*").font(.inkDisplay)
                    .accessibilityAddTraits(.isHeader)
                if showStarters {
                    Text("Start anywhere.").foregroundStyle(.secondary)
                }
            } else {
                landingSeal
                Text(channel.name).font(.inkRole)
                    .accessibilityAddTraits(.isHeader)
                if let role = channel.openingRole {
                    Text(role.text).foregroundStyle(.secondary).accessibilityIdentifier("channel-role")
                    if !role.shared, channel.upcoming.first == nil {
                        Label("Only on this iPhone", systemImage: "lock").font(.footnote).foregroundStyle(
                            .secondary)
                    }
                } else if channel.upcoming.first == nil {
                    Text("What should we tackle first?").foregroundStyle(.secondary)
                }
                if let next = channel.upcoming.first {
                    Text(openingFact(next)).foregroundStyle(.secondary)
                }
            }
            if showStarters {
                VStack(spacing: 8) {
                    ForEach(general ? Self.generalStarters : Self.channelStarters, id: \.title) { starter in
                        starterCard(starter)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 24)
        .inkEmptyState(active: !animateLanding)
        .inkHaptic(.selection, trigger: selections)
    }

    private var showStarters: Bool {
        signedIn && channel.emptyComposer && channel.archived != true
    }

    private var landingSeal: some View {
        ChannelSeal(id: channel.id, name: channel.name, size: 60, icon: channel.icon)
            .phaseAnimator([0.0, 1.0], trigger: landing) { seal, phase in
                seal.scaleEffect(1 + 0.12 * phase)
                    .offset(y: -6 * phase)
            } animation: { phase in
                phase == 1 ? .easeOut(duration: 0.1) : .spring(duration: 0.25, bounce: 0.36)
            }
            .task(id: animateLanding) {
                if animateLanding && !reduceMotion { landing = true }
            }
    }

    private func starterCard(_ starter: Starter) -> some View {
        Button {
            selections += 1
            start(starter.draft)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: starter.icon)
                    .font(.system(size: 18, weight: .medium)).accessibilityHidden(true)
                Text(starter.title).font(.inkStatus).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 44)
            .modifier(ChannelWash(shape: RoundedRectangle(cornerRadius: 14)))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Adds to your draft without sending")
    }

    private func openingFact(_ item: BriefItem) -> String {
        guard let due = item.due else { return item.text }
        return due.formatted(.relative(presentation: .named)) + " · " + item.text
    }
}
