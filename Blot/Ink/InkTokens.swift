import SwiftUI

enum InkColor {
    static let primary = Color.primary
    static let secondary = Color.secondary
    static let surface = Color(uiColor: .secondarySystemBackground)
    static let paper = Color(uiColor: .systemBackground)
    static let destructive = Color.red

    static func wash(contrast: ColorSchemeContrast) -> Color {
        primary.opacity(contrast == .increased ? 0.09 : 0.045)
    }
}

extension Font {
    static let inkDisplay = Font.system(.largeTitle, design: .serif).weight(.semibold)
    static let inkRole = Font.system(.title2, design: .serif)
    static let inkTitle = Font.headline
    static let inkBody = Font.body
    static let inkStatus = Font.subheadline.weight(.medium)
    static let inkMeta = Font.footnote.monospacedDigit()
}

enum InkMotion {
    case quick, standard, gentle, stamp

    var duration: Double {
        switch self {
        case .quick: 0.15
        case .standard: 0.22
        case .gentle: 0.35
        case .stamp: 0.26
        }
    }

    static func animation(_ motion: Self, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return switch motion {
        case .quick: .easeOut(duration: motion.duration)
        case .standard, .gentle: .easeInOut(duration: motion.duration)
        case .stamp: .smooth(duration: motion.duration)
        }
    }
}

extension EnvironmentValues {
    var inkReduceMotion: Bool {
        #if DEBUG
            accessibilityReduceMotion || inkGalleryReduceMotion
        #else
            accessibilityReduceMotion
        #endif
    }

    var inkReduceTransparency: Bool {
        #if DEBUG
            accessibilityReduceTransparency || inkGalleryReduceTransparency
        #else
            accessibilityReduceTransparency
        #endif
    }

    var inkContrast: ColorSchemeContrast {
        #if DEBUG
            inkGalleryIncreaseContrast ? .increased : colorSchemeContrast
        #else
            colorSchemeContrast
        #endif
    }
}

#if DEBUG
    extension EnvironmentValues {
        @Entry var inkGalleryReduceMotion = false
        @Entry var inkGalleryReduceTransparency = false
        @Entry var inkGalleryIncreaseContrast = false
    }
#endif
