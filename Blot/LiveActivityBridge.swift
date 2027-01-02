#if os(iOS)
    import ActivityKit
    import UIKit
    import WidgetKit

    @MainActor final class LiveSurfaceController {
        private var lastActivityState: LiveAssignmentState?
        private var lastSnapshot: WidgetSnapshot?
        private var activitySync: Task<Void, Never>?
        private var needsActivitySync = false

        var preview: Bool {
            #if DEBUG
                ProcessInfo.processInfo.arguments.contains("--widget-preview")
            #else
                false
            #endif
        }

        func sync(store: Store, state: Workspace) {
            guard UIApplication.shared.isProtectedDataAvailable else {
                endLiveActivities()
                return
            }
            guard
                preview
                    || (!store.tour && !store.sourceTour
                        && ProcessInfo.processInfo.environment["BLOT_UI_TEST"] == nil)
            else { return }
            sync(workspace: state, preview: preview)
        }

        func sync(workspace: Workspace, now: Date = .now, preview: Bool = false) {
            let snapshot = preview ? WidgetSnapshot.preview : WidgetSnapshot(workspace: workspace, now: now)
            if snapshot != lastSnapshot, !snapshot.hasSameContent(as: lastSnapshot) {
                do {
                    try SurfaceStorage().write(snapshot)
                    lastSnapshot = snapshot
                    WidgetCenter.shared.reloadAllTimelines()
                } catch {}
            }

            let assignment =
                preview ? LiveAssignmentState.preview : LiveAssignmentState(workspace: workspace, now: now)
            scheduleActivitySync(assignment)
        }

        func endLiveActivities() {
            scheduleActivitySync(nil)
        }

        private func scheduleActivitySync(_ assignment: LiveAssignmentState?) {
            lastActivityState = assignment
            needsActivitySync = true
            guard activitySync == nil else { return }
            activitySync = Task {
                while needsActivitySync {
                    needsActivitySync = false
                    await reconcile(lastActivityState)
                }
                activitySync = nil
            }
        }

        private func reconcile(_ assignment: LiveAssignmentState?) async {
            var current: Activity<BlotAssignmentAttributes>?
            for activity in Activity<BlotAssignmentAttributes>.activities {
                if let assignment, activity.attributes.assignmentID == assignment.assignmentID,
                    activity.attributes.channelID == assignment.channelID, current == nil
                {
                    current = activity
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            guard let assignment, assignment == lastActivityState else { return }
            let state = BlotAssignmentAttributes.ContentState(
                channelName: assignment.channelName, title: assignment.title, status: assignment.status,
                workerCount: assignment.workerCount, deepLink: assignment.deepLink,
                updatedAt: assignment.updatedAt)
            let content = ActivityContent(state: state, staleDate: .now.addingTimeInterval(60))
            if let current {
                if current.content.state != state { await current.update(content) }
            } else if UIApplication.shared.applicationState == .active,
                ActivityAuthorizationInfo().areActivitiesEnabled
            {
                let attributes = BlotAssignmentAttributes(
                    assignmentID: assignment.assignmentID, channelID: assignment.channelID)
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
        }
    }

    extension WidgetSnapshot {
        fileprivate func hasSameContent(as other: Self?) -> Bool {
            guard let other else { return false }
            return needsYouCount == other.needsYouCount && needsYouHeadline == other.needsYouHeadline
                && needsYouChannel == other.needsYouChannel && needsYouLink == other.needsYouLink
                && lastAnswer == other.lastAnswer && upcomingFollowUp == other.upcomingFollowUp
        }
    }
#endif
