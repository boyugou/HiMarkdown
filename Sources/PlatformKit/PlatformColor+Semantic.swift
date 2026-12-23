#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Semantic system colors that the editor theme falls back to when a theme
/// leaves a token unset. AppKit and UIKit name these differently; this bridges
/// them so the theme/renderer resolve to the correct adaptive color on each
/// platform. The macOS values are exactly the `NSColor` semantics used before
/// the cross-platform split, so behavior is unchanged there.
public extension PlatformColor {
    /// Editor canvas background. macOS `textBackgroundColor` / iOS `systemBackground`.
    static var editorBackground: PlatformColor {
        #if canImport(AppKit)
        return .textBackgroundColor
        #else
        return .systemBackground
        #endif
    }

    /// Primary body/label text. macOS `labelColor` / iOS `label`.
    static var primaryLabel: PlatformColor {
        #if canImport(AppKit)
        return .labelColor
        #else
        return .label
        #endif
    }

    /// Secondary text (markup, metadata). The secondary colors of the systems are half transparent
    /// and too faint for text of this size. This one has a contrast of 4.5:1 on the page and on code.
    static let secondaryLabelText = dynamic { isDark in
        isDark ? srgb(red: 0.647, green: 0.647, blue: 0.671) : srgb(red: 0.400, green: 0.400, blue: 0.424)
    }

    /// The system accent / tint. macOS `controlAccentColor` / iOS `tintColor`.
    static var accentControl: PlatformColor {
        #if canImport(AppKit)
        return .controlAccentColor
        #else
        return .tintColor
        #endif
    }

    /// Link text. macOS `linkColor` / iOS `link`.
    static var linkText: PlatformColor {
        #if canImport(AppKit)
        return .linkColor
        #else
        return .link
        #endif
    }

    /// The surface of code blocks and table headers. On the Mac it is the page with 4 percent of
    /// black, or 7 percent of white in the dark; iOS has `secondarySystemBackground`.
    static let codeSurface: PlatformColor = {
        #if canImport(AppKit)
        return dynamic { isDark in
            isDark ? srgb(red: 0.180, green: 0.180, blue: 0.180) : srgb(red: 0.960, green: 0.960, blue: 0.960)
        }
        #else
        return .secondarySystemBackground
        #endif
    }()

    /// A color that resolves per light/dark appearance at draw time, so a color
    /// that should adapt (e.g. a System-theme tint) follows an appearance change
    /// without an explicit re-render. macOS uses `NSColor`'s named dynamic
    /// provider; iOS uses `UIColor`'s trait-based provider. `provider` receives
    /// `isDark` and returns the concrete color for that appearance.
    static func dynamic(_ provider: @escaping (_ isDark: Bool) -> PlatformColor) -> PlatformColor {
        #if canImport(AppKit)
        return NSColor(name: nil) { appearance in
            provider(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        }
        #else
        return UIColor { traits in provider(traits.userInterfaceStyle == .dark) }
        #endif
    }
}
