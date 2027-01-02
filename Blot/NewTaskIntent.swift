#if os(iOS)
    import AppIntents

    /// Opens the composer in the channel used last. It writes no text and sends nothing.
    /// The Action Button and a Control Center control can both run it.
    struct NewTaskIntent: AppIntent {
        static let title: LocalizedStringResource = "New Task in Blot"
        static let description = IntentDescription(
            "Opens Blot with the composer ready in the channel you used last. Nothing is sent.")
        static let supportedModes: IntentModes = .foreground(.immediate)
        static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

        @MainActor func perform() async throws -> some IntentResult {
            if IntentCoordinator.shared.perform(.newTask) == .refused {
                throw Problem("Open Blot to start a task in the current workspace.")
            }
            return .result()
        }
    }
#endif
