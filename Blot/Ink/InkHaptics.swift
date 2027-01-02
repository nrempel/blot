import SwiftUI

enum InkHaptic: Hashable {
    case messageAccepted, answerFinished, stopConfirmed, decisionRecorded, taskResolved
    case created, channelSwitch, refresh, needsYou, companionTapped
    case voiceActivity, selection

    var feedback: SensoryFeedback {
        switch self {
        case .messageAccepted, .answerFinished, .refresh, .companionTapped: .impact(weight: .light)
        case .stopConfirmed: .impact(weight: .medium)
        case .decisionRecorded, .taskResolved, .created: .success
        case .channelSwitch, .selection: .selection
        case .voiceActivity: .impact(weight: .light, intensity: 0.55)
        case .needsYou: .warning
        }
    }
}

extension EnvironmentValues {
    @Entry var inkFeedbackVisible = true
}

extension View {
    func inkConversationFeedback(sent: UUID?, created: Int, channel: UUID?, landed: UUID?) -> some View {
        self.inkHaptic(.messageAccepted, trigger: sent)
            .inkHaptic(.created, trigger: created)
            .inkHaptic(.channelSwitch, trigger: channel) { old, new in
                old != nil && new != nil && new != landed
            }
    }

    func inkHaptic<Trigger: Equatable>(_ haptic: InkHaptic, trigger: Trigger) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger)
    }

    func inkHaptic<Trigger: Equatable>(
        _ haptic: InkHaptic, trigger: Trigger, when condition: @escaping (Trigger, Trigger) -> Bool
    ) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger, condition: condition)
    }
}
