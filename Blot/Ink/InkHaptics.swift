import SwiftUI

enum InkHaptic: Hashable {
    case messageAccepted, stopConfirmed, decisionRecorded, needsYou, companionTapped

    var feedback: SensoryFeedback {
        switch self {
        case .messageAccepted, .companionTapped: .impact(weight: .light)
        case .stopConfirmed: .impact(weight: .medium)
        case .decisionRecorded: .success
        case .needsYou: .warning
        }
    }
}

enum InkHaptics {
    static let key = "blot.haptics.enabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

extension View {
    func inkHaptic<Trigger: Equatable>(_ haptic: InkHaptic, trigger: Trigger) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger) { _, _ in
            InkHaptics.enabled
        }
    }
}
