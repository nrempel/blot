import SwiftUI

/// Keep the original mark at text sizes. Stamp once when a real answer finishes.
struct Ink: View {
    let finished: Bool
    init(finished: Bool = false) { self.finished = finished }
    @State private var stamp = 0
    @ScaledMetric private var height: CGFloat = 17
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image("Ink").resizable().scaledToFit().frame(height: height)
            .phaseAnimator([1.0, 1.32, 0.94], trigger: stamp) { mark, size in
                mark.scaleEffect(size).rotationEffect(.degrees((size - 1) * 30))
            } animation: { _ in
                .spring(duration: 0.24, bounce: 0.3)
            }
            .onChange(of: finished) { _, done in if done && !reduceMotion { stamp += 1 } }
            .accessibilityHidden(true)
    }
}

/// The point bends independently of the base, like the end of a brush stroke.
private struct Drop: Shape {
    var curl: CGFloat
    var animatableData: CGFloat {
        get { curl }
        set { curl = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 68 + curl, y: 6))
        path.addCurve(
            to: CGPoint(x: 86, y: 61),
            control1: CGPoint(x: 70 + curl, y: 30), control2: CGPoint(x: 87, y: 38))
        path.addCurve(
            to: CGPoint(x: 46, y: 96),
            control1: CGPoint(x: 85, y: 82), control2: CGPoint(x: 70, y: 97))
        path.addCurve(
            to: CGPoint(x: 10, y: 60),
            control1: CGPoint(x: 23, y: 95), control2: CGPoint(x: 8, y: 82))
        path.addCurve(
            to: CGPoint(x: 61 + curl, y: 3),
            control1: CGPoint(x: 12, y: 32), control2: CGPoint(x: 43 + curl, y: 23))
        path.addQuadCurve(to: CGPoint(x: 68 + curl, y: 6), control: CGPoint(x: 67 + curl, y: -3))
        path.closeSubpath()
        return path.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY)
                .scaledBy(x: rect.width / 100, y: rect.height / 100))
    }
}

private struct Glint: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for point in [
            CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.midX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.midX, y: rect.minY),
        ] {
            p.addQuadCurve(to: point, control: center)
        }
        return p
    }
}

/// No idle timer. A glance follows the composer, and a tap makes Blot hop.
struct InkCompanion: View {
    let writing: Bool
    let upcoming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0
    private enum Pose: CaseIterable { case still, windup, airborne, landing, settle }

    var body: some View {
        Button {
            taps += 1
        } label: {
            PhaseAnimator(Pose.allCases, trigger: reduceMotion ? 0 : taps) { pose in
                portrait(pose)
            } animation: { pose in
                switch pose {
                case .windup: .easeInOut(duration: 0.12)
                case .airborne: .easeOut(duration: 0.24)
                case .landing: .easeIn(duration: 0.19)
                case .settle: .spring(duration: 0.32, bounce: 0.46)
                case .still: nil
                }
            }
            .frame(width: 118, height: 104)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Blot")
        .accessibilityIdentifier("ink-companion")
        .accessibilityHint(reduceMotion ? "Make Blot wink" : "Make Blot jump")
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private func portrait(_ pose: Pose) -> some View {
        let up = pose == .airborne
        let flat = pose == .windup || pose == .landing
        let wink = flat || (reduceMotion && !taps.isMultiple(of: 2))
        let turn = !reduceMotion && writing
        return ZStack {
            Ellipse().fill(.primary.opacity(up ? 0.05 : 0.11))
                .frame(width: up ? 34 : 63, height: 7).offset(x: -11, y: 44)
            Circle().frame(width: 10, height: 10).offset(x: up ? -52 : -43, y: up ? -39 : -15)
            Circle().frame(width: 4, height: 4).offset(x: up ? -40 : -32, y: up ? -58 : -28)
            ZStack {
                Drop(curl: flat ? -17 : (turn ? 6 : 0))
                Capsule().frame(width: 5, height: 14).rotationEffect(.degrees(36))
                    .offset(x: -21, y: -2).blendMode(.destinationOut)
                HStack(spacing: 10) {
                    Capsule().frame(width: 5, height: flat ? 2 : 10)
                    Capsule().frame(width: wink ? 9 : 5, height: wink ? 2 : 10)
                }.offset(x: turn ? 10 : 5, y: turn ? 17 : 10).blendMode(.destinationOut)
            }
            .frame(width: 88, height: 88).compositingGroup()
            .scaleEffect(x: flat ? 1.18 : (up ? 0.91 : 1), y: flat ? 0.75 : (up ? 1.09 : 1), anchor: .bottom)
            .rotationEffect(.degrees(up ? (taps.isMultiple(of: 2) ? -17 : 18) : (turn ? 9 : 0)))
            .offset(x: -8, y: up ? -26 : 3)
            Glint().frame(width: up ? 22 : 14, height: up ? 30 : 20)
                .offset(x: up ? 46 : 37, y: up ? -41 : -19)
            Glint().frame(width: 8, height: 11)
                .offset(x: 51, y: up ? -16 : -4).opacity(up || upcoming ? 1 : 0)
        }.foregroundStyle(.primary)
            .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.28), value: writing)
    }
}

struct WorkingInk: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { index in
                let bead = Circle().frame(width: 5, height: 5)
                if reduceMotion {
                    bead
                } else {
                    bead.phaseAnimator([0, 1, 2, -1]) { dot, phase in
                        dot.offset(y: phase == index ? -3 : 1).scaleEffect(phase == index ? 1.24 : 1)
                    } animation: { _ in
                        .easeInOut(duration: 0.26)
                    }
                }
            }
        }.frame(height: 18).accessibilityHidden(true)
    }
}

/// Account access has its own control above the composer. An arrow always
/// targets a message or a local action, never sign-in or account recovery.
struct ComposerKey: View {
    let available: Bool
    let enabled: Bool
    let icon: String
    let label: String
    let identifier: String
    let focus: FocusState<Bool>.Binding
    let action: () -> Void

    var body: some View {
        if available {
            Button(action: action) {
                Image(systemName: icon).font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .frame(width: 36, height: 36)
                    .background(Color(uiColor: .label).opacity(enabled ? 1 : 0.22), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!enabled)
                .accessibilityLabel(Text(label))
                .accessibilityIdentifier(identifier)
        } else if focus.wrappedValue {
            Button {
                focus.wrappedValue = false
            } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.body.weight(.medium)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("Dismiss keyboard")
                .accessibilityHint("Leaves your draft here.")
                .accessibilityIdentifier("dismiss-draft-keyboard")
        } else {
            Color.clear.frame(width: 6, height: 1).accessibilityHidden(true)
        }
    }
}

struct WritingSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)
        if opaque {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
                .overlay {
                    shape.strokeBorder(
                        Color.primary.opacity(contrast == .increased ? 0.55 : 0.22),
                        lineWidth: (contrast == .increased ? 2 : 1) / displayScale
                    ).allowsHitTesting(false)
                }
        } else if contrast == .increased {
            content.glassEffect(.regular, in: shape)
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(0.55), lineWidth: 2 / displayScale)
                        .allowsHitTesting(false)
                }
        } else {
            content.glassEffect(.regular, in: shape)
        }
    }
}

/// The same channel leaves the same imperfect impression after a rename.
/// The character is a monogram, never an inferred role or status.
struct ChannelSeal: View {
    let id: UUID
    let name: String
    var size: CGFloat = 36

    var body: some View {
        let seed = id.uuid
        ZStack {
            Impression(lobes: 4 + Int(seed.0 % 6), depth: 0.065 + Double(seed.1 % 8) / 90)
                .rotationEffect(.degrees(Double(seed.2 % 90)))
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.47, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.5).frame(width: size * 0.64)
                .rotationEffect(.degrees(Double(seed.3 % 15) - 7))
                .blendMode(.destinationOut)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size).compositingGroup()
        .accessibilityElement(children: .ignore).accessibilityHidden(true)
    }

    private struct Impression: Shape {
        let lobes: Int
        let depth: Double
        func path(in rect: CGRect) -> Path {
            let count = 96
            var path = Path()
            for i in 0..<count {
                let angle = Double(i) * (2 * Double.pi / Double(count))
                let wave = depth * sin(angle * Double(lobes)) + 0.048 * cos(3 * angle)
                let r = min(rect.width, rect.height) * 0.414 * CGFloat(1 + wave)
                let point = CGPoint(
                    x: rect.midX + r * CGFloat(cos(angle)), y: rect.midY + r * CGFloat(sin(angle)))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }
    }
}
