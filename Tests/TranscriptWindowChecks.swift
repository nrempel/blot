import Foundation

func checkTranscriptWindow() {
    checkDecisionFollowing()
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

    window = TranscriptWindow(turns, around: turns[100].id)
    window.update(from: turns.count, in: appended)
    assert(window.range(in: appended) == 80..<120)
    window.update(from: turns.count, in: appended, sentDraft: true)
    assert(window.range(in: appended) == 461..<501)

    window = TranscriptWindow(turns)
    window.expandEarlier()
    var shortened = turns
    shortened.remove(at: 480)
    window.update(from: turns.count, in: shortened)
    let visible = shortened[window.range(in: shortened)]
    assert(visible.count == 80)
    assert(visible.contains { $0.id == turns[420].id })
    assert(visible.last?.id == turns.last?.id)
    window.update(from: shortened.count, in: [])
    assert(window.range(in: []) == 0..<0)
}

private func checkDecisionFollowing() {
    let turn = UUID()
    func sample(_ id: UUID, decision: Bool, remaining: CGFloat, height: CGFloat = 800) -> TranscriptViewport {
        TranscriptViewport(
            stream: StreamViewport(
                assignment: id, bytes: 20, running: !decision, height: height, remaining: remaining),
            hasDecision: decision, expanded: false, endIsVisible: remaining <= 1)
    }
    let working = sample(turn, decision: false, remaining: 0)
    let reading = sample(turn, decision: false, remaining: 200)
    let decision = sample(turn, decision: true, remaining: 100, height: 900)
    let expanded = TranscriptViewport(
        stream: decision.stream, hasDecision: true, expanded: true, endIsVisible: false)
    let firstLayout = sample(turn, decision: true, remaining: 0)
    let expandedWorking = TranscriptViewport(
        stream: working.stream, hasDecision: false, expanded: true, endIsVisible: true)
    assert(expanded.shouldFollow(from: expandedWorking, following: false, scrolling: false, voiceOver: false))
    let expandedDecision = TranscriptViewport(
        stream: firstLayout.stream, hasDecision: true, expanded: true, endIsVisible: true)
    assert(
        !expanded.shouldFollow(from: expandedDecision, following: true, scrolling: false, voiceOver: false))
    assert(!expanded.shouldFollow(from: firstLayout, following: true, scrolling: false, voiceOver: false))
    let other = sample(UUID(), decision: false, remaining: 0)
    assert(decision.shouldFollow(from: working, following: false, scrolling: false, voiceOver: false))
    assert(decision.shouldFollow(from: firstLayout, following: true, scrolling: false, voiceOver: false))
    assert(!decision.shouldFollow(from: decision, following: true, scrolling: false, voiceOver: false))
    assert(!decision.shouldFollow(from: reading, following: false, scrolling: false, voiceOver: false))
    assert(!decision.shouldFollow(from: other, following: false, scrolling: false, voiceOver: false))
    assert(!decision.shouldFollow(from: working, following: true, scrolling: true, voiceOver: false))
    assert(!decision.shouldFollow(from: working, following: true, scrolling: false, voiceOver: true))
}
