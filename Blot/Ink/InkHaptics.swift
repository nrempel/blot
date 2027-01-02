import SwiftUI

enum InkHaptic: Hashable {
    case messageAccepted, stopConfirmed, decisionRecorded, needsYou, companionTapped, dictationEmpty
    case composerAddOpened

    var feedback: SensoryFeedback {
        switch self {
        case .messageAccepted, .companionTapped, .dictationEmpty, .composerAddOpened: .impact(weight: .light)
        case .stopConfirmed: .impact(weight: .medium)
        case .decisionRecorded: .success
        case .needsYou: .warning
        }
    }
}

extension View {
    func inkHaptic<Trigger: Equatable>(_ haptic: InkHaptic, trigger: Trigger) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger)
    }
}
