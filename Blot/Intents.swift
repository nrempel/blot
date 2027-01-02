#if os(iOS)
    import AppIntents
    import Combine
    import CoreSpotlight
    import Foundation
    import UIKit
    import UniformTypeIdentifiers

    @MainActor final class IntentCoordinator: ObservableObject {
        static let shared = IntentCoordinator()
        lazy var hub = WorkspaceHub()
        @Published var openNeedsYou = false
        @Published var openedChannel = false
        @Published var proactiveRoute: ProactiveRoute?
        @Published var composing = false
        private var pendingRoute: (route: IntentRoute, slot: AccountSlot)?
        private lazy var index = CSSearchableIndex(
            name: SpotlightChannelDonation.domain, protectionClass: .complete)
        private var desiredDonations = [SpotlightChannelDonation]()
        private var indexedDonations: [SpotlightChannelDonation]?
        private var updatingIndex = false

        private var availableWorkspace: Workspace? {
            let store = hub.current
            guard UIApplication.shared.isProtectedDataAvailable, store.historyAvailable,
                !store.identityMismatch, !store.usesFictionalIntentWorkspace
            else { return nil }
            return store.state
        }

        func channels(matching query: String = "") -> [IntentChannel] {
            guard let workspace = availableWorkspace else { return [] }
            return IntentRouting.suggestedChannels(in: workspace, matching: query)
        }

        func needsMeSummary() -> String {
            guard let workspace = availableWorkspace else { return "Open Blot to check what needs you." }
            return IntentRouting.needsMeSummary(for: workspace)
        }

        enum Outcome {
            case opened, awaitingUnlock, refused
        }

        func perform(_ route: IntentRoute) -> Outcome {
            let store = hub.current
            guard !store.usesFictionalIntentWorkspace, !store.identityMismatch else { return .refused }
            guard UIApplication.shared.isProtectedDataAvailable, store.historyAvailable else {
                pendingRoute = (route, store.account.slot)
                return .awaitingUnlock
            }
            pendingRoute = nil
            return apply(route, to: store)
        }

        private func apply(_ route: IntentRoute, to store: Store) -> Outcome {
            if case .proactive(let tap) = route {
                guard store.historyAvailable, !store.identityMismatch else { return .refused }
                proactiveRoute = IntentRouting.applyProactive(tap, to: store)
                return .opened
            }
            guard IntentRouting.apply(route, to: store) else { return .refused }
            if route == .whatNeedsMe {
                openNeedsYou = true
            } else {
                composing = route.startsComposing
                openedChannel = true
            }
            return .opened
        }

        #if DEBUG
            func showTourRoute() {
                guard hub.current.tour else { return }
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--intent-draft-tour"),
                    let channel = hub.current.state.channels.first(where: { $0.name == "Travel" })
                {
                    _ = apply(
                        .askChannel(channelID: channel.id, prompt: "Find trains to the coast."),
                        to: hub.current)
                } else if arguments.contains("--intent-needs-tour") {
                    _ = apply(.whatNeedsMe, to: hub.current)
                } else if arguments.contains("--intent-task-tour") {
                    _ = apply(.newTask, to: hub.current)
                }
            }
        #endif

        func resumePendingRoute() {
            guard let pendingRoute else { return }
            guard pendingRoute.slot == hub.current.account.slot else {
                self.pendingRoute = nil
                return
            }
            let outcome = perform(pendingRoute.route)
            if outcome == .refused {
                self.pendingRoute = nil
                hub.current.issue = "Couldn’t open the shortcut. Check the channel and its draft in Blot."
            }
        }

        func donateChannels(_ donations: [SpotlightChannelDonation]) {
            if indexedDonations == nil || desiredDonations != donations {
                BlotShortcuts.updateAppShortcutParameters()
            }
            guard CSSearchableIndex.isIndexingAvailable() else { return }
            desiredDonations = donations
            guard !updatingIndex, indexedDonations != donations else { return }
            updatingIndex = true

            Task {
                defer { updatingIndex = false }
                while indexedDonations != desiredDonations {
                    let snapshot = desiredDonations
                    do {
                        try await index.deleteSearchableItems(withDomainIdentifiers: [
                            SpotlightChannelDonation.domain
                        ])
                        indexedDonations = []
                        guard snapshot == desiredDonations else { continue }
                        if !snapshot.isEmpty {
                            let items = snapshot.map { donation in
                                let attributes = CSSearchableItemAttributeSet(contentType: .text)
                                attributes.title = donation.title
                                attributes.contentDescription = donation.contentDescription
                                let item = CSSearchableItem(
                                    uniqueIdentifier: donation.identifier,
                                    domainIdentifier: donation.domainIdentifier, attributeSet: attributes)
                                item.expirationDate = .distantFuture
                                return item
                            }
                            try await index.indexSearchableItems(items)
                            indexedDonations = snapshot
                        }
                    } catch {
                        indexedDonations = nil
                        if snapshot == desiredDonations { return }
                    }
                }
            }
        }
    }

    struct ChannelEntity: AppEntity {
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Channel"
        static let defaultQuery = ChannelEntityQuery()

        let id: UUID
        let name: String
        var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

        init(_ channel: IntentChannel) {
            id = channel.id
            name = channel.name
        }
    }

    struct ChannelEntityQuery: EntityStringQuery {
        @MainActor func entities(for identifiers: [UUID]) async throws -> [ChannelEntity] {
            let channels = IntentCoordinator.shared.channels()
            return identifiers.compactMap { id in channels.first { $0.id == id }.map(ChannelEntity.init) }
        }

        @MainActor func entities(matching string: String) async throws -> [ChannelEntity] {
            IntentCoordinator.shared.channels(matching: string).map(ChannelEntity.init)
        }

        @MainActor func suggestedEntities() async throws -> [ChannelEntity] {
            IntentCoordinator.shared.channels().map(ChannelEntity.init)
        }
    }

    struct AskBlotInChannelIntent: AppIntent {
        static let title: LocalizedStringResource = "Ask Blot in Channel"
        static let supportedModes: IntentModes = .foreground(.immediate)
        static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

        @Parameter(title: "Channel") var channel: ChannelEntity
        @Parameter(title: "Prompt") var prompt: String

        @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
            switch IntentCoordinator.shared.perform(.askChannel(channelID: channel.id, prompt: prompt)) {
            case .opened:
                if prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return .result(dialog: "Opened the channel in Blot.")
                }
                return .result(dialog: "Review your draft and send it in Blot.")
            case .awaitingUnlock:
                return .result(dialog: "Unlock and open Blot to review your draft.")
            case .refused:
                return .result(dialog: "Couldn’t fill the draft. Check the channel and its composer in Blot.")
            }
        }
    }

    struct OpenChannelIntent: AppIntent {
        static let title: LocalizedStringResource = "Open Channel"
        static let supportedModes: IntentModes = .foreground(.immediate)
        static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

        @Parameter(title: "Channel") var channel: ChannelEntity

        @MainActor func perform() async throws -> some IntentResult {
            if IntentCoordinator.shared.perform(.openChannel(channel.id)) == .refused {
                throw Problem("This channel is unavailable in the current Blot workspace.")
            }
            return .result()
        }
    }

    struct WhatNeedsMeIntent: AppIntent {
        static let title: LocalizedStringResource = "What Needs Me"
        static let supportedModes: IntentModes = .foreground(.immediate)
        static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

        @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
            let coordinator = IntentCoordinator.shared
            let outcome = coordinator.perform(.whatNeedsMe)
            let summary =
                outcome == .opened ? coordinator.needsMeSummary() : "Open Blot to check what needs you."
            return .result(dialog: IntentDialog(stringLiteral: summary))
        }
    }

    struct BlotShortcuts: AppShortcutsProvider {
        static var appShortcuts: [AppShortcut] {
            AppShortcut(
                intent: AskBlotInChannelIntent(),
                phrases: [
                    "Ask \(.applicationName) in \(\.$channel)",
                    "Draft in \(\.$channel) with \(.applicationName)",
                ], shortTitle: "Ask in Channel", systemImageName: "square.and.pencil")
            AppShortcut(
                intent: NewTaskIntent(),
                phrases: [
                    "New task in \(.applicationName)",
                    "Start a task in \(.applicationName)",
                ], shortTitle: "New Task", systemImageName: "plus.bubble")
            AppShortcut(
                intent: OpenChannelIntent(),
                phrases: [
                    "Open \(\.$channel) in \(.applicationName)",
                    "Open channel in \(.applicationName)",
                ], shortTitle: "Open Channel", systemImageName: "bubble.left")
            AppShortcut(
                intent: WhatNeedsMeIntent(),
                phrases: [
                    "What needs me in \(.applicationName)",
                    "Check what needs me in \(.applicationName)",
                ], shortTitle: "What Needs Me", systemImageName: "tray")
            AppShortcut(
                intent: RunRoutineIntent(),
                phrases: [
                    "Run a \(.applicationName) routine",
                    "Run \(\.$routine) in \(.applicationName)",
                ], shortTitle: "Run Routine", systemImageName: "bolt")
        }
    }
#endif
