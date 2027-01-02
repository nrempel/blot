import Foundation

/// Portable checks for the composer. See the ownership table in docs/design.md.
enum ComposerChecks {
    @MainActor static func run() async throws {}
}
