import SwiftUI

struct InkGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.inkReduceTransparency) private var reduceTransparency
    @Environment(\.inkContrast) private var contrast
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        if !reduceTransparency {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(InkColor.surface, in: shape)
                .overlay {
                    shape.strokeBorder(
                        InkColor.primary.opacity(contrast == .increased ? 0.55 : 0.22),
                        lineWidth: (contrast == .increased ? 2 : 1) / displayScale
                    )
                    .allowsHitTesting(false)
                }
        }
    }
}

extension View {
    func inkGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(InkGlassSurface(shape: shape))
    }
}

struct InkGlassContainer<Content: View>: View {
    @Environment(\.inkReduceTransparency) private var reduceTransparency
    var spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    var body: some View {
        if !reduceTransparency {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

struct InkPrimaryButtonStyle: ButtonStyle {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.inkReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.inkStatus)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minWidth: 44, maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
            .foregroundStyle(InkColor.paper)
            .background {
                // A tall capsule curves into the first and last lines of a wrapped label.
                if typeSize.isAccessibilitySize {
                    RoundedRectangle(cornerRadius: 16).fill(InkColor.primary)
                } else {
                    Capsule().fill(InkColor.primary)
                }
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.55)
            .animation(
                InkMotion.animation(.quick, reduceMotion: reduceMotion),
                value: configuration.isPressed)
    }
}
