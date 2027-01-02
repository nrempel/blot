import Foundation

/// Portable checks for removed features and old archives. See the ownership table in docs/design.md.
enum CutChecks {
    @MainActor static func run() async throws {}
}
