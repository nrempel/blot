import Foundation

func checkTranscriptWindow() {
    let turns = (0..<500).map { Turn(prompt: "Request \($0)", workers: []) }
    var window = TranscriptWindow(turns)
    assert(window.range(in: turns) == 460..<500)
    window.expandEarlier()
    assert(window.range(in: turns) == 420..<500)
    window.include(turnID: turns[435].id, in: turns)
    assert(window.range(in: turns) == 420..<500)
    window.include(turnID: turns[100].id, in: turns)
    assert(window.range(in: turns) == 80..<120)
    window.expandLater(in: turns)
    assert(window.range(in: turns) == 80..<160)
    window.include(turnID: UUID(), in: turns)
    assert(window.range(in: turns) == 80..<160)
    assert(TranscriptWindow(turns, around: turns[0].id).range(in: turns) == 0..<40)
    assert(TranscriptWindow(turns, around: turns[499].id).range(in: turns) == 460..<500)
    let short = Array(turns.prefix(6))
    window.update(from: turns.count, in: short)
    assert(window.range(in: short) == 0..<6)
    assert(TranscriptWindow([]).range(in: []) == 0..<0)
    window = TranscriptWindow(turns)
    let appended = turns + [Turn(prompt: "Newest", workers: [])]
    window.update(from: turns.count, in: appended)
    assert(window.range(in: appended) == 461..<501)
}
