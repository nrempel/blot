import BackgroundTasks
import CoreSpotlight
import SwiftUI

@main
struct BlotApp: App {
    @UIApplicationDelegateAdaptor(ReminderDelegate.self) private var reminders
    @StateObject private var hub = IntentCoordinator.shared.hub
    @StateObject private var github = GitHubConnections.app()
    @StateObject private var sync = SyncController()
    @StateObject private var providers = ProviderAccountCenter.app()
    @Environment(\.scenePhase) private var phase
    @State private var presented = false
    @State private var surfaces = LiveSurfaceController()

    private var surfacePreview: Bool {
        #if DEBUG
            ProcessInfo.processInfo.arguments.contains("--widget-preview")
        #else
            false
        #endif
    }

    private func syncSurfaces(_ store: Store, state: Workspace) {
        guard UIApplication.shared.isProtectedDataAvailable else {
            surfaces.endLiveActivities()
            return
        }
        guard
            surfacePreview
                || (!store.tour && !store.sourceTour
                    && ProcessInfo.processInfo.environment["BLOT_UI_TEST"] == nil)
        else { return }
        surfaces.sync(workspace: state, preview: surfacePreview)
    }

    var body: some Scene {
        let workspace = hub
        let connections = github
        return WindowGroup {
            let store = hub.current
            let _ = store.prepareComputer()
            Group {
                if store.historyAvailable {
                    Conversation().id(store.account.slot)
                        .environmentObject(hub).environmentObject(store).environmentObject(reminders)
                        .environmentObject(github).tint(.primary)
                        .preferredColorScheme(
                            store.tour && ProcessInfo.processInfo.arguments.contains("--dark-tour")
                                ? .dark : nil
                        )
                        .task(id: ObjectIdentifier(store)) { await store.restoreLocalAccount() }
                        .task(id: presented ? store.account.slot : nil) {
                            // A cold system wake must never start a ChatGPT catalog request.
                            guard presented else { return }
                            // Ask GitHub again to revoke sign-ins it did not confirm revoking.
                            if !store.tour { Task { await GitHubWriteAccess.device?.settle() } }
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
                            if presented { syncSurfaces(store, state: state) }
                        }
                        .onChange(of: GitHubConnections.scope(store), initial: true) { _, _ in
                            github.follow(store)
                        }
                        .onReceive(
                            NotificationCenter.default.publisher(
                                for: UIApplication.protectedDataWillBecomeUnavailableNotification)
                        ) { _ in
                            store.cancelPublicRefresh()
                            if store.hasContinuedWork { store.interrupt() }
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
                                store.computers?.resume()
                                if !store.sourceTour && !store.usesFictionalIntentWorkspace {
                                    Task { await ReminderDelegate.enforceQuietHours() }
                                }
                                Task { await store.writes.trackUnfinished() }
                                if returning { store.checkOnReturn(includingOtherChannels: true) }
                                if returning { Task { await sync.sync() } }
                                if presented { store.refreshShare() }
                                presented = true
                                syncSurfaces(store, state: store.state)
                            }
                            if value == .background && presented {
                                store.enterBackground()
                                store.computers?.suspend()
                                if !surfacePreview { syncSurfaces(store, state: store.state) }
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
            .environmentObject(sync).environmentObject(providers)
            .task(id: store.account.slot) {
                sync.attach(store)
                providers.bind(computers: store.computers)
            }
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
