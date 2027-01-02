import Foundation

enum ComposerLine {
    case replyTarget, accountNotice, attachments, suggestion, plan

    static func resolve(
        replyTarget: Bool, accountNotice: Bool, attachments: Bool, suggestion: Bool, plan: Bool
    ) -> Self? {
        if replyTarget { return .replyTarget }
        if accountNotice { return .accountNotice }
        if attachments { return .attachments }
        if suggestion { return .suggestion }
        if plan { return .plan }
        return nil
    }
}

extension Channel {
    var recipientLabel: String? {
        guard let recipient else { return nil }
        guard
            workers.contains(where: {
                $0.id != recipient.id && $0.title.caseInsensitiveCompare(recipient.title) == .orderedSame
            })
        else { return recipient.title }
        for (index, turn) in turns.enumerated() {
            guard let slot = turn.workers.firstIndex(where: { $0.id == recipient.id }) else { continue }
            let assignment = turn.workers.count == 1 ? "#\(index + 1)" : "#\(index + 1).\(slot + 1)"
            let source = [recipient.repo, recipient.passage?.source?.link?.host ?? recipient.passage?.name]
                .compactMap { $0 }.joined(separator: " · ")
            return recipient.title + " · " + assignment + (source.isEmpty ? "" : " · " + source)
        }
        return recipient.title
    }

    var composerSendLabel: String {
        recipientLabel.map { "Send to " + $0 } ?? "Send"
    }

    var composerStopAnswer: Worker? {
        guard target == nil else { return nil }
        return turns.reversed().lazy.compactMap { $0.workers.first }.first {
            $0.specialist == nil && $0.isWriting
        }
    }
}
