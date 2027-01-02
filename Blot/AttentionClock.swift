import SwiftUI

// A TimelineView around navigation nests the task cards' timelines and keeps
// SwiftUI laying out the transcript continuously, even after Stop.
struct AttentionClock<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var tick = Date.now
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        content(max(tick, .now))
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    let now = Date.now
                    tick = now
                    guard let minute = Calendar.current.dateInterval(of: .minute, for: now) else { return }
                    try? await Task.sleep(for: .seconds(minute.end.timeIntervalSince(now)))
                }
            }
    }
}
