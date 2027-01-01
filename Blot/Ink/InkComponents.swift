import SwiftUI

struct BrushLine: View {
    var label: String?
    @Environment(\.inkContrast) private var contrast

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                stroke
                if let label { caption(label) }
            }
            VStack(alignment: .leading, spacing: 6) {
                if let label { caption(label) }
                stroke
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? "Where you stopped reading")
    }

    private var stroke: some View {
        BrushStroke()
            .fill(InkColor.primary.opacity(contrast == .increased ? 0.9 : 0.65))
            .frame(minWidth: 24, idealHeight: 4, maxHeight: 4)
    }

    private func caption(_ label: String) -> some View {
        Text(label)
            .font(.inkMeta)
            .foregroundStyle(InkColor.secondary)
    }
}

private struct BrushStroke: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        return Path { path in
            path.move(to: CGPoint(x: 0, y: h * 0.62))
            path.addQuadCurve(to: CGPoint(x: w * 0.56, y: h * 0.16), control: CGPoint(x: w * 0.2, y: 0))
            path.addQuadCurve(to: CGPoint(x: w, y: h * 0.49), control: CGPoint(x: w * 0.82, y: h * 0.08))
            path.addQuadCurve(
                to: CGPoint(x: w * 0.54, y: h * 0.79), control: CGPoint(x: w * 0.83, y: h * 0.91))
            path.addQuadCurve(to: CGPoint(x: 0, y: h * 0.62), control: CGPoint(x: w * 0.29, y: h))
            path.closeSubpath()
        }
    }
}

struct InkStatusRow: View {
    let status: InkStatus
    let fact: String
    var age: String?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(status.label).font(.inkStatus)
                Text(fact).font(.inkBody)
                if let age {
                    Text(age).font(.inkMeta).foregroundStyle(InkColor.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: status.symbolName)
                .font(.inkStatus)
                .accessibilityHidden(true)
        }
        .foregroundStyle(InkColor.primary)
        .accessibilityElement(children: .combine)
    }
}

struct InkWorkingIndicator: View {
    let lastConfirmed: Date?
    @State private var expiredConfirmation: Date?
    @Environment(\.inkReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var wetness: InkWetness {
        let now = Date.now
        if let lastConfirmed, expiredConfirmation == lastConfirmed {
            return .dry(age: max(InkWetness.dryingTime, now.timeIntervalSince(lastConfirmed)))
        }
        return InkWetness.evaluate(lastConfirmed: lastConfirmed, now: now)
    }

    var body: some View {
        switch wetness {
        case .wet:
            if let lastConfirmed {
                beads(moving: !reduceMotion && scenePhase == .active)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Activity confirmed")
                    .task(id: lastConfirmed) {
                        let deadline = lastConfirmed.addingTimeInterval(InkWetness.dryingTime)
                        do {
                            try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                            try Task.checkCancellation()
                            expiredConfirmation = lastConfirmed
                        } catch {}
                    }
            }
        case .dry(let age):
            HStack(spacing: 8) {
                beads(moving: false)
                Text(InkWetness.ageLabel(age))
                    .font(.inkMeta)
            }
            .foregroundStyle(InkColor.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                age.map { "Last confirmed \(InkWetness.ageLabel($0))" } ?? "No confirmed activity")
        }
    }

    private func beads(moving: Bool) -> some View {
        HStack(spacing: 4) {
            if moving {
                bead(phase: 0)
                    .phaseAnimator([0, 1, 2, 3]) { _, phase in
                        bead(phase: phase)
                    } animation: { _ in
                        InkMotion.animation(.standard, reduceMotion: reduceMotion)
                    }
            } else {
                bead(phase: 3)
            }
        }
        .frame(minHeight: 17)
    }

    private func bead(phase: Int) -> some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<3) { index in
                Image(systemName: "drop.fill")
                    .font(.system(size: 8))
                    .offset(y: phase == index ? -3 : 0)
                    .accessibilityHidden(true)
            }
        }
    }
}
