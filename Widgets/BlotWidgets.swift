import ActivityKit
import SwiftUI
import WidgetKit

@main struct BlotWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NeedsYouWidget()
        AssignmentLiveActivity()
    }
}

struct NeedsYouWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NeedsYou", provider: SnapshotProvider()) { entry in
            NeedsYouView(snapshot: entry.snapshot)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Needs you")
        .description("See what needs your attention and the last answer saved by Blot.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

private struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { .init(date: .now, snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let current = entry()
        var entries = [current]
        if let snapshot = current.snapshot, let followUp = snapshot.upcomingFollowUp,
            followUp.activationDate > current.date
        {
            entries.append(
                SnapshotEntry(
                    date: followUp.activationDate,
                    snapshot: snapshot.includingDueFollowUp(at: followUp.activationDate)))
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func entry() -> SnapshotEntry {
        let now = Date.now
        return SnapshotEntry(date: now, snapshot: SurfaceStorage().read()?.includingDueFollowUp(at: now))
    }
}

private struct NeedsYouView: View {
    let snapshot: WidgetSnapshot?
    @Environment(\.widgetFamily) private var family

    private var attentionURL: URL { snapshot?.needsYouLink ?? BlotLink.needsYou.url }

    var body: some View {
        if family == .systemMedium {
            HStack(alignment: .top, spacing: 12) {
                Link(destination: attentionURL) {
                    attention
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                Divider()
                Group {
                    if let answer = snapshot?.lastAnswer {
                        Link(destination: answer.deepLink) { lastAnswer(answer) }
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Last answer").font(.caption).foregroundStyle(.secondary)
                            Text(snapshot == nil ? "Open Blot to refresh" : "No answer yet")
                                .font(.subheadline)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .widgetURL(attentionURL)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                attention
                if snapshot?.needsYouCount == 0, let answer = snapshot?.lastAnswer {
                    lastAnswer(answer)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(
                snapshot?.needsYouCount == 0 ? snapshot?.lastAnswer?.deepLink ?? attentionURL : attentionURL)
        }
    }

    private var attention: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Needs you", systemImage: "circle.dotted")
                .font(.caption).foregroundStyle(.secondary)
            if let snapshot {
                if snapshot.needsYouCount == 0 {
                    Text("All clear").font(.headline)
                } else {
                    Text(snapshot.needsYouCount, format: .number).font(.headline).monospacedDigit()
                        .accessibilityLabel("\(snapshot.needsYouCount) items need your attention")
                    if let headline = snapshot.needsYouHeadline {
                        Text(headline).font(.subheadline).lineLimit(2).privacySensitive()
                    }
                    if let channel = snapshot.needsYouChannel {
                        Text(channel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .privacySensitive()
                    }
                }
            } else {
                Text("Open Blot").font(.headline)
                Text("No updates available").font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
    }

    private func lastAnswer(_ answer: WidgetSnapshot.LastAnswer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Last answer").font(.caption).foregroundStyle(.secondary)
            Text(answer.channelName).font(.caption.weight(.semibold)).lineLimit(1).privacySensitive()
            Text(answer.excerpt).font(.subheadline).lineLimit(family == .systemMedium ? 3 : 2)
                .privacySensitive()
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
    }
}

struct AssignmentLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BlotAssignmentAttributes.self) { context in
            VStack(alignment: .leading, spacing: 5) {
                Label(context.state.channelName, systemImage: "circle.dotted")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).privacySensitive()
                assignment(context)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .accessibilityElement(children: .combine)
            .widgetURL(context.state.deepLink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.channelName).font(.caption.weight(.semibold))
                        .lineLimit(1).privacySensitive()
                        .padding(.leading, 7)
                        .padding(.top, 3)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    workerCount(context)
                        .padding(.trailing, 7)
                        .padding(.top, 3)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    assignment(context)
                }
            } compactLeading: {
                indicator
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "minus").accessibilityLabel("Status unavailable")
                } else {
                    workerCount(context)
                }
            } minimal: {
                indicator
            }
            .widgetURL(context.state.deepLink)
        }
    }

    private var indicator: some View {
        Image(systemName: "circle.dotted").accessibilityLabel("Blot assignment")
    }

    private func workerCount(_ context: ActivityViewContext<BlotAssignmentAttributes>) -> some View {
        Text(context.state.workerCount, format: .number).font(.caption.weight(.semibold)).monospacedDigit()
            .accessibilityLabel("\(context.state.workerCount) workers at the last update")
    }

    private func assignment(_ context: ActivityViewContext<BlotAssignmentAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(context.state.title).font(.headline).lineLimit(2).privacySensitive()
            if context.isStale {
                Text("Open Blot to check status").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(context.state.status).font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(2).privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
