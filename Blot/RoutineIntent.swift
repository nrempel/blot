#if os(iOS)
    import AppIntents
    import Foundation
    import UIKit

    struct RoutineEntity: AppEntity {
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Routine"
        static let defaultQuery = RoutineEntityQuery()

        let id: UUID
        let name: String
        let channelID: UUID
        let channel: String
        var displayRepresentation: DisplayRepresentation {
            DisplayRepresentation(title: "\(name)", subtitle: "\(channel)")
        }

        init(_ routine: IntentRoutine) {
            id = routine.id
            name = routine.name
            channelID = routine.channelID
            channel = routine.channel
        }
    }

    struct RoutineEntityQuery: EntityStringQuery {
        @MainActor func entities(for identifiers: [UUID]) async throws -> [RoutineEntity] {
            let routines = IntentCoordinator.shared.routines()
            return identifiers.compactMap { id in routines.first { $0.id == id }.map(RoutineEntity.init) }
        }

        @MainActor func entities(matching string: String) async throws -> [RoutineEntity] {
            IntentCoordinator.shared.routines(matching: string).map(RoutineEntity.init)
        }

        @MainActor func suggestedEntities() async throws -> [RoutineEntity] {
            IntentCoordinator.shared.routines().map(RoutineEntity.init)
        }
    }

    extension IntentCoordinator {
        func routines(matching query: String = "") -> [IntentRoutine] {
            let store = hub.current
            guard UIApplication.shared.isProtectedDataAvailable, store.historyAvailable,
                !store.identityMismatch, !store.usesFictionalIntentWorkspace
            else { return [] }
            return IntentRouting.routines(in: store.state, matching: query)
        }

        /// Right after launch Blot may still be loading the account and its models. Give a routine
        /// that is allowed to send a short moment before it falls back to a draft.
        /// A cancelled intent throws here, before anything is drafted or sent.
        func waitUntilReady(toSend routine: UUID, in channelID: UUID) async throws {
            let store = hub.current
            guard UIApplication.shared.isProtectedDataAvailable, store.historyAvailable,
                store.state.channels.first(where: { $0.id == channelID })?.routines?
                    .first(where: { $0.id == routine })?.shortcutsMaySend == true
            else { return }
            for _ in 0..<16 where !store.canRequest {
                try await Task.sleep(for: .milliseconds(250))
            }
        }

        /// The saved record for the run Shortcuts just asked for, if one was kept.
        func lastRun(of routine: UUID, in channelID: UUID) -> (RoutineRun, Channel)? {
            guard let channel = hub.current.state.channels.first(where: { $0.id == channelID }),
                let run = channel.routineRuns?.last(where: { $0.routine == routine })
            else { return nil }
            return (run, channel)
        }
    }

    /// The handoff for Shortcuts personal automations: time of day, Focus, arriving, leaving and the rest.
    /// It opens Blot and asks for the device to be unlocked, then starts the saved routine in its channel.
    struct RunRoutineIntent: AppIntent {
        static let title: LocalizedStringResource = "Run a Blot Routine"
        static let description = IntentDescription(
            "Starts a routine you saved in a Blot channel. Blot opens, and sends it only if you allowed that for the routine."
        )
        static let supportedModes: IntentModes = .foreground(.immediate)
        static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

        @Parameter(title: "Routine") var routine: RoutineEntity

        @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
            let coordinator = IntentCoordinator.shared
            try await coordinator.waitUntilReady(toSend: routine.id, in: routine.channelID)
            try Task.checkCancellation()
            let before = coordinator.lastRun(of: routine.id, in: routine.channelID)?.0.id
            switch coordinator.perform(.runRoutine(channelID: routine.channelID, routineID: routine.id)) {
            case .opened:
                guard let (run, channel) = coordinator.lastRun(of: routine.id, in: routine.channelID),
                    run.id != before
                else {
                    return .result(
                        dialog: "Needs you. Open Blot to check the routine. Nothing was confirmed.")
                }
                return .result(dialog: "\(run.dialog(in: channel))")
            case .awaitingUnlock:
                return .result(
                    dialog: "Needs you. Unlock and open Blot to start the routine. Nothing was sent.")
            case .refused:
                return .result(
                    dialog: "Couldn’t start the routine. Check that it and its channel still exist in Blot.")
            }
        }
    }
#endif
