import SwiftUI

/// Shareable monochrome capability chip reused by Accounts and Connections.
struct InkCapabilityChip: View {
    let title: String
    var emphasized = false
    @Environment(\.inkContrast) private var contrast

    var body: some View {
        Text(title)
            .font(.inkMeta)
            .foregroundStyle(emphasized ? InkColor.primary : InkColor.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(
                        InkColor.primary.opacity(
                            emphasized ? (contrast == .increased ? 0.16 : 0.1) : 0.05))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        InkColor.primary.opacity(
                            contrast == .increased ? 0.55 : (emphasized ? 0.25 : 0.14)),
                        lineWidth: contrast == .increased ? 1.25 : 0.75)
            )
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Wraps capability chips across lines cleanly on iPhone SE and AX5 without clipping.
struct InkCapabilityChipRow: View {
    let titles: [String]
    var emphasized = false
    var activeTitles: Set<String>? = nil

    var body: some View {
        InkFlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(titles, id: \.self) { title in
                let isActive = activeTitles?.contains(title) ?? emphasized
                InkCapabilityChip(title: title, emphasized: isActive)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titles.joined(separator: ", "))
    }
}

/// Shareable Connect / Add key pill button with a guaranteed 44pt hit target.
struct InkConnectPill: View {
    let title: String
    var systemImage: String?
    var prominent = false
    let action: () -> Void
    @Environment(\.inkContrast) private var contrast

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.inkStatus)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(prominent ? InkColor.paper : InkColor.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(
                Capsule()
                    .fill(prominent ? InkColor.primary : InkColor.surface)
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        InkColor.primary.opacity(
                            prominent ? 0 : (contrast == .increased ? 0.75 : 0.28)),
                        lineWidth: contrast == .increased ? 1.5 : 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.borderless)
    }
}

/// Shareable validation success indicator that respects Reduce Motion and Increase Contrast.
struct InkValidationSuccessBadge: View {
    let title: String
    var subtitle: String?
    @Environment(\.inkReduceMotion) private var reduceMotion
    @Environment(\.inkContrast) private var contrast
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(InkColor.primary.opacity(contrast == .increased ? 0.18 : 0.1))
                    .frame(width: 36, height: 36)
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(InkColor.primary)
                    .symbolEffect(.bounce, value: appeared && !reduceMotion)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.inkStatus)
                    .foregroundStyle(InkColor.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.inkMeta)
                        .foregroundStyle(InkColor.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .onAppear {
            if !appeared { appeared = true }
        }
    }
}

/// Horizontal wrapping layout for chips and compact pills at any Dynamic Type size.
struct InkFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var lineWidth: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var widest: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if lineWidth > 0 && lineWidth + spacing + size.width > maxWidth {
                totalHeight += lineHeight + lineSpacing
                widest = max(widest, lineWidth)
                lineWidth = size.width
                lineHeight = size.height
            } else {
                lineWidth = lineWidth == 0 ? size.width : lineWidth + spacing + size.width
                lineHeight = max(lineHeight, size.height)
            }
        }
        totalHeight += lineHeight
        widest = max(widest, lineWidth)
        return CGSize(width: proposal.width ?? widest, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            view.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
