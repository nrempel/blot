import SwiftUI

struct InkGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.inkReduceTransparency) private var reduceTransparency
    @Environment(\.inkContrast) private var contrast
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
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
        if #available(iOS 26, *), !reduceTransparency {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

struct InkPrimaryButtonStyle: ButtonStyle {
    @Environment(\.inkReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.inkStatus)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(InkColor.paper)
            .background(InkColor.primary, in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.55)
            .animation(
                InkMotion.animation(.quick, reduceMotion: reduceMotion),
                value: configuration.isPressed)
    }
}
