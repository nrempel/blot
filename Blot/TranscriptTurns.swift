import SwiftUI

struct TranscriptTurns: View, Equatable {
    let channelID: UUID
    let turns: ArraySlice<Turn>
    let hiddenBefore: Int
    let hiddenAfter: Int
    let writes: [WriteProposal]
    let unplacedWrites: [WriteProposal]
    let expanded: Set<UUID>
    let composerStopWorker: UUID?
    let unreadStart: UUID?
    let sourceItems: [AttentionItem]
    let openAttention: (AttentionItem.Target) -> Void
    let keep: (BriefItem) -> Void
    let followUp: (AnswerCapture) -> Void
    let remind: (Turn) -> Void
    let showSource: (ResultLink) -> Void
    let edit: (Worker) -> Void
    let toggleExpanded: (UUID, Bool) -> Void
    let showAnswer: (AttentionItem.Target, Bool) -> Void
    let reply: (Worker) -> Void
    let reviewLocal: (Turn) -> Void
    let expandEarlier: () -> Void
    let expandLater: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.channelID == rhs.channelID, lhs.expanded == rhs.expanded,
            lhs.composerStopWorker == rhs.composerStopWorker,
            lhs.writes == rhs.writes, lhs.unplacedWrites == rhs.unplacedWrites,
            lhs.turns.count == rhs.turns.count,
            lhs.hiddenBefore == rhs.hiddenBefore, lhs.hiddenAfter == rhs.hiddenAfter,
            lhs.unreadStart == rhs.unreadStart,
            lhs.sourceItems.elementsEqual(
                rhs.sourceItems,
                by: {
                    $0.id == $1.id && $0.title == $1.title && $0.detail == $1.detail && $0.kind == $1.kind
                })
        else { return false }
        if lhs.turns.isEmpty { return true }
        let sameBuffer = lhs.turns.withUnsafeBufferPointer { a in
            rhs.turns.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress }
        }
        return sameBuffer || lhs.turns == rhs.turns
    }

    /// The decisions that belong under one request, or the ones with no request left to sit under.
    private func reviews(_ items: [WriteProposal]) -> some View {
        ForEach(items) { item in
            WriteReview(item: item).padding(.horizontal, 20).id(item.id)
        }
    }

    private func loadMore(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.inkStatus)
            .frame(minHeight: 44)
            .padding(.horizontal, 20)
    }

    @ViewBuilder private func stack<Rows: View>(@ViewBuilder rows: () -> Rows) -> some View {
        // A multiline draft can push short lazy content offscreen. Keep the first
        // exchange and follow-up mounted, but never lay out full pages eagerly.
        if turns.count <= 2 {
            VStack(alignment: .leading, spacing: 26, content: rows).scrollTargetLayout()
        } else {
            LazyVStack(alignment: .leading, spacing: 26, content: rows).scrollTargetLayout()
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        stack {
            if hiddenBefore > 0 { loadMore("Show earlier messages", action: expandEarlier) }
            ForEach(turns) { turn in
                if unreadStart == turn.id {
                    BrushLine(label: "Since you left").padding(.horizontal, 20)
                }
                Assignment(
                    turn: turn,
                    composerStopWorker: composerStopWorker,
                    keep: keep,
                    followUp: followUp,
                    remind: { remind(turn) },
                    showSource: showSource,
                    edit: edit,
                    expanded: Binding(
                        get: { expanded.contains(turn.id) },
                        set: { toggleExpanded(turn.id, $0) }),
                    showAnswer: showAnswer,
                    reply: reply
                )
                .showingComposerProposal(turn) { reviewLocal(turn) }
                .padding(.horizontal, 20)
                .id(turn.id)
                if !writes.isEmpty { reviews(writes.filter { $0.origin == turn.id }) }
            }
            if hiddenAfter > 0 { loadMore("Show later messages", action: expandLater) }
            reviews(unplacedWrites)
            ForEach(sourceItems) { item in
                Button {
                    openAttention(item.id)
                } label: {
                    InkStatusRow(
                        status: item.kind == .ready ? .ready : .needsYou,
                        fact: item.displayText.primary
                    )
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .id(item.id.cardID)
            }
            // The trailing spacer and stack spacing can displace consent above a short keyboard viewport.
            if !typeSize.isAccessibilitySize || turns.last?.needsDecision?.pendingTool?.query == nil {
                Color.clear.frame(height: 16)
            }
        }.padding(.top, 16)
    }
}
