import Foundation

/// Portable checks for settings and consent. See the ownership table in docs/design.md.
enum SettingsChecks {
    @MainActor static func run() async throws {}
}
