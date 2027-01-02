import SwiftUI

struct InkSealPress: View {
    let name: String
    let trigger: Int

    var body: some View {
        Text(name)
            .font(.system(.headline, design: .rounded))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .overlay { Capsule().strokeBorder(InkColor.primary) }
            .accessibilityLabel("Channel seal: \(name)")
            .inkPress(trigger: trigger)
    }
}

struct InkCountDrop: View {
    let count: Int
    @Environment(\.inkReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var height = 30.0

    var body: some View {
        Group {
            if count > 0 {
                Text(count, format: .number)
                    .font(.inkStatus.monospacedDigit())
                    .padding(.horizontal, 11)
                    .padding(.top, 4)
                    .frame(minWidth: height, minHeight: height)
                    .foregroundStyle(InkColor.paper)
                    .background(InkColor.primary, in: InkDropSilhouette())
                    .accessibilityLabel("\(count) need your attention")
            } else {
                Image(systemName: "drop")
                    .font(.inkStatus)
                    .frame(minWidth: height, minHeight: height)
                    .accessibilityLabel("Nothing needs your attention")
            }
        }
        .animation(InkMotion.animation(.quick, reduceMotion: reduceMotion), value: count)
    }
}

struct InkReceiptStamp: View {
    enum Decision {
        case approved, declined

        var label: String {
            switch self {
            case .approved: "Approved"
            case .declined: "Declined"
            }
        }
    }

    let decision: Decision
    let date: Date
    let trigger: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(decision.label, systemImage: decision == .approved ? "checkmark" : "minus")
                .font(.inkStatus)
            Text(date, format: .dateTime.hour().minute())
                .font(.inkMeta)
                .foregroundStyle(InkColor.secondary)
        }
        .padding(10)
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(InkColor.secondary) }
        .accessibilityElement(children: .combine)
        .inkPress(trigger: trigger)
    }
}

struct InkNap: View {
    let trigger: Int
    @ScaledMetric(relativeTo: .subheadline) private var markSize = 28.0

    var body: some View {
        Label {
            Text("All caught up").font(.inkStatus)
        } icon: {
            InkDropSilhouette()
                .fill(InkColor.primary)
                .overlay(alignment: .bottom) {
                    HStack(spacing: markSize * 0.08) {
                        Capsule().frame(width: markSize * 0.17, height: markSize * 0.05)
                        Capsule().frame(width: markSize * 0.17, height: markSize * 0.05)
                    }
                    .padding(.bottom, markSize * 0.26)
                    .blendMode(.destinationOut)
                }
                .compositingGroup()
                .frame(width: markSize, height: markSize)
                .accessibilityHidden(true)
        }
        .inkPress(trigger: trigger, motion: .gentle)
    }
}

private struct InkDropSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        return Path { path in
            path.move(to: CGPoint(x: w * 0.61, y: 0))
            path.addCurve(
                to: CGPoint(x: w * 0.51, y: h),
                control1: CGPoint(x: w * 1.19, y: h * 0.71),
                control2: CGPoint(x: w * 1.16, y: h))
            path.addCurve(
                to: CGPoint(x: w * 0.61, y: 0),
                control1: CGPoint(x: -w * 0.28, y: h),
                control2: CGPoint(x: -w * 0.08, y: h * 0.42))
            path.closeSubpath()
        }
    }
}

private struct InkPress: ViewModifier {
    let trigger: Int
    let motion: InkMotion
    @Environment(\.inkReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.phaseAnimator([1.0, 0.93, 1.02], trigger: trigger) { view, scale in
                view.scaleEffect(scale)
            } animation: { _ in
                InkMotion.animation(motion, reduceMotion: reduceMotion)
            }
        }
    }
}

extension View {
    fileprivate func inkPress(trigger: Int, motion: InkMotion = .stamp) -> some View {
        modifier(InkPress(trigger: trigger, motion: motion))
    }

    func inkMessageLift(active: Bool, consume: @escaping () -> Bool) -> some View {
        modifier(InkEntrance(active: active, rise: 8, motion: .standard, consume: consume))
    }

    func inkEmptyState(active: Bool = true) -> some View {
        modifier(InkEntrance(active: active, rise: 6, motion: .gentle, consume: { true }))
    }

    func inkFirstTokenAppear(hasContent: Bool) -> some View {
        modifier(
            InkSettle(trigger: hasContent, start: 0.86, scale: 0.99, motion: .standard) { _, new in new })
    }

    func inkChannelFade<Trigger: Equatable>(trigger: Trigger) -> some View {
        modifier(InkSettle(trigger: trigger, start: 0.86, scale: 1, motion: .quick) { _, _ in true })
    }
}

extension Image {
    func inkSymbolBounce<Trigger: Equatable>(trigger: Trigger) -> some View {
        InkSymbolBounce(symbol: self, trigger: trigger)
    }
}

private struct InkSymbolBounce<Trigger: Equatable>: View {
    let symbol: Image
    let trigger: Trigger
    @Environment(\.inkReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            symbol
        } else {
            symbol.symbolEffect(.bounce, options: .speed(2), value: trigger)
        }
    }
}

private struct InkEntrance: ViewModifier {
    let active: Bool
    let rise: CGFloat
    let motion: InkMotion
    let consume: () -> Bool
    @Environment(\.inkReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var animate = true

    func body(content: Content) -> some View {
        let settled = appeared || !active || reduceMotion
        content.animation(
            InkMotion.animation(motion, reduceMotion: reduceMotion || !animate)
        ) { view in
            view.opacity(settled ? 1 : 0.84).offset(y: settled ? 0 : rise)
        }
        .onAppear {
            guard !appeared else { return }
            if active { animate = consume() }
            appeared = true
        }
    }
}

private struct InkSettle<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let start: Double
    let scale: CGFloat
    let motion: InkMotion
    let shouldPlay: (Trigger, Trigger) -> Bool
    @Environment(\.inkReduceMotion) private var reduceMotion
    @State private var pulse = 0

    func body(content: Content) -> some View {
        if !reduceMotion {
            content.keyframeAnimator(initialValue: 1.0, trigger: pulse) { view, progress in
                view.opacity(start + (1 - start) * progress)
                    .scaleEffect(scale + (1 - scale) * progress, anchor: .topLeading)
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(1, duration: motion.duration)
            }
            .onChange(of: trigger) { previous, current in
                if shouldPlay(previous, current) { pulse += 1 }
            }
        } else {
            content
        }
    }

}
