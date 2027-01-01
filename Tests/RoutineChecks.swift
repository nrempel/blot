import Foundation

/// Portable checks for routines and alerts. See the ownership table in docs/design.md.
enum RoutineChecks {
    @MainActor static func run() async throws {}
}
