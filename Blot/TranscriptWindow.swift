import Foundation

struct TranscriptWindow: Equatable {
    static let pageSize = 40

    private var bounds: Range<Int>

    init(_ turns: [Turn], around id: UUID? = nil) {
        let lastStart = max(0, turns.count - Self.pageSize)
        let start =
            id.flatMap { id in turns.firstIndex { $0.id == id } }
            .map { min(lastStart, max(0, $0 - Self.pageSize / 2)) } ?? lastStart
        bounds = start..<min(turns.count, start + Self.pageSize)
    }

    func range(in turns: [Turn]) -> Range<Int> {
        let end = min(bounds.upperBound, turns.count)
        return min(bounds.lowerBound, end)..<end
    }

    mutating func expandEarlier(by count: Int = Self.pageSize) {
        bounds = (bounds.lowerBound - min(bounds.lowerBound, max(0, count)))..<bounds.upperBound
    }

    mutating func expandLater(in turns: [Turn]) {
        let range = range(in: turns)
        bounds = range.lowerBound..<(range.upperBound + min(Self.pageSize, turns.count - range.upperBound))
    }

    mutating func include(turnID: UUID, in turns: [Turn]) {
        guard !turns[range(in: turns)].contains(where: { $0.id == turnID }),
            turns.contains(where: { $0.id == turnID })
        else { return }
        self = Self(turns, around: turnID)
    }

    mutating func update(from previousCount: Int, in turns: [Turn], sentDraft: Bool = false) {
        if turns.count < previousCount {
            let count = min(bounds.count, turns.count)
            let start = min(bounds.lowerBound, turns.count - count)
            bounds = start..<(start + count)
        } else if sentDraft || bounds.upperBound >= previousCount || bounds.lowerBound >= turns.count {
            self = Self(turns)
        }
    }
}
