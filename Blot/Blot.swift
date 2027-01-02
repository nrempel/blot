import BackgroundTasks
import CoreSpotlight
import SwiftUI

@main
struct BlotApp: App {
    @UIApplicationDelegateAdaptor(ReminderDelegate.self) private var reminders
    @StateObject private var hub = IntentCoordinator.shared.hub
    @StateObject private var github = GitHubConnections.app()
    @StateObject private var sync = SyncController()
    @Environment(\.scenePhase) private var phase
    @State private var presented = false
    @State private var surfaces = LiveSurfaceController()

    var body: some Scene {
        let workspace = hub
        let connections = github
        return WindowGroup {
            let store = hub.current
            Group {
                if store.historyAvailable {
                    Conversation().id(store.account.slot)
                        .environmentObject(hub).environmentObject(store).environmentObject(reminders)
                        .environmentObject(github).tint(.primary)
                        .preferredColorScheme(
                            store.tour && ProcessInfo.processInfo.arguments.contains("--dark-tour")
                                ? .dark : nil
                        )
                        .task(id: presented ? store.account.slot : nil) {
                            // A cold system wake must never start a ChatGPT catalog request.
                            guard presented else { return }
                            if phase == .active { store.refreshShare() }
                            await store.loadAccount()
                            #if DEBUG || targetEnvironment(simulator)
                                if !store.testServerMode,
                                    ProcessInfo.processInfo.arguments.contains("--verify-private-browser")
                                {
                                    await BrowserTickets.shared.removeExpired()
                                }
                            #endif
                            if !Task.isCancelled, phase == .active {
                                store.checkOnReturn(includingOtherChannels: true)
                            }
                        }
                        .onChange(of: store.state.selected) { _, _ in
                            if phase == .active { store.checkOnReturn() }
                        }
                        .onReceive(store.$state) { state in
                            if presented { surfaces.sync(store: store, state: state) }
                        }
                        .onChange(of: GitHubConnections.scope(store), initial: true) { _, _ in
                            github.follow(store)
                        }
                        .onReceive(
                            NotificationCenter.default.publisher(
                                for: UIApplication.protectedDataWillBecomeUnavailableNotification)
                        ) { _ in
                            store.cancelPublicRefresh()
                            if store.responseWindow != nil { store.interrupt() }
                            surfaces.endLiveActivities()
                        }
                        .onChange(of: phase, initial: true) { _, value in
                            if value == .active {
                                // Retry an unreadable list or an unfinished disconnect after unlock.
                                github.reload()
                                github.tidy()
                                github.follow(store)
                                let returning = store.wasInBackground
                                store.enterForeground()
                                if returning { store.checkOnReturn(includingOtherChannels: true) }
                                if returning { Task { await sync.sync() } }
                                if presented { store.refreshShare() }
                                presented = true
                                surfaces.sync(store: store, state: store.state)
                            }
                            if value == .background && presented {
                                store.enterBackground()
                                if !surfaces.preview { surfaces.sync(store: store, state: store.state) }
                                PublicRefresh.schedule(store)
                            } else if value == .inactive && presented {
                                store.save()
                            }
                        }
                } else {
                    HistoryRecovery(hub: hub)
                        .onAppear { surfaces.endLiveActivities() }
                }
            }
            .modifier(IntentScene(store: store))
            .environmentObject(sync).task(id: store.account.slot) { sync.attach(store) }
        }
        .backgroundTask(.appRefresh(PublicRefresh.identifier)) {
            await PublicRefresh.run(workspace, github: connections)
        }
    }
}

private struct IntentScene: ViewModifier {
    @ObservedObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var protectedData = UIApplication.shared.isProtectedDataAvailable
    private let coordinator = IntentCoordinator.shared

    func body(content: Content) -> some View {
        let donations = IntentRouting.spotlightDonations(
            for: store.state,
            allowed: protectedData && store.historyAvailable && !store.identityMismatch
                && !store.usesFictionalIntentWorkspace)
        content
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                    let id = SpotlightChannelDonation.channelID(from: identifier)
                else { return }
                _ = coordinator.perform(.openChannel(id))
            }
            .onChange(of: ObjectIdentifier(store), initial: true) { _, _ in
                if phase == .active { coordinator.resumePendingRoute() }
            }
            .onChange(of: donations, initial: true) { _, items in
                if !store.usesFictionalIntentWorkspace { coordinator.donateChannels(items) }
            }
            .onChange(of: phase, initial: true) { _, scene in
                guard scene == .active else { return }
                protectedData = UIApplication.shared.isProtectedDataAvailable
                coordinator.resumePendingRoute()
                if !store.usesFictionalIntentWorkspace { coordinator.donateChannels(donations) }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            ) { _ in
                protectedData = false
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification)
            ) { _ in
                protectedData = true
                if phase == .active { coordinator.resumePendingRoute() }
            }
            #if DEBUG
                .onAppear { coordinator.showTourRoute() }
            #endif
    }
}

@MainActor enum PublicRefresh {
    static let identifier = (Bundle.main.bundleIdentifier ?? "com.nrempel.blot") + ".public-history"

    static func schedule(_ store: Store) {
        let scheduler = BGTaskScheduler.shared
        guard let date = store.nextPublicRefresh() else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = date
        do {
            try scheduler.submit(request)
        } catch {
            store.issue = "Couldn’t schedule Background App Refresh. Blot can still check when you return."
        }
    }

    static func apply(_ proposal: CheckTiming, to store: Store) {
        do {
            try store.applyTiming(proposal)
            if case .once = proposal.action { return }
            schedule(store)
        } catch { store.issue = error.localizedDescription }
    }

    static func run(_ workspace: WorkspaceHub, github: GitHubConnections) async {
        let store = workspace.current
        guard store.historyAvailable else { return }
        // A cold background wake has no view yet. Bound channels must still be skipped.
        github.follow(store)
        defer { if workspace.current === store { schedule(store) } }
        await store.refreshPublicHistory(available: {
            workspace.current === store && UIApplication.shared.isProtectedDataAvailable
                && UIApplication.shared.backgroundRefreshStatus == .available
                && UIApplication.shared.applicationState == .background
        })
    }
}
