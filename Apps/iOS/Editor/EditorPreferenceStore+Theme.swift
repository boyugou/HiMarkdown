import Foundation
import MarkdownRender
import UIKit

/// Theme selection for the iOS reader: which built-in editor theme the renderer
/// uses, persisted alongside the other reader preferences. The macOS app carries
/// a full theme store (user themes, day/night auto-pairing); iOS exposes only the
/// built-in set — a deliberate subset, like the rest of `EditorPreferenceStore`.
extension EditorPreferenceStore {
    private static let selectedThemeIDKey = "himarkdown.selectedThemeID"

    /// The built-in theme the reader selected, defaulting to `.system` (the
    /// adaptive, unthemed appearance) when nothing is stored or the stored id no
    /// longer matches a built-in.
    static var selectedTheme: EditorTheme {
        get {
            guard let raw = UserDefaults.standard.string(forKey: selectedThemeIDKey),
                  let id = UUID(uuidString: raw),
                  let theme = EditorTheme.builtInThemes.first(where: { $0.id == id }) else {
                return .system
            }
            return theme
        }
        set { UserDefaults.standard.set(newValue.id.uuidString, forKey: selectedThemeIDKey) }
    }

    /// Render settings reflecting the stored body size AND selected theme, so the
    /// editor renders prose, code, and accent cues in the chosen palette.
    ///
    /// `traitCollection`, when given, composes the stored slider value with
    /// Dynamic Type scaling (`UIFontMetrics(forTextStyle: .body)`) so a larger
    /// system text-size setting is reflected in the editor, the same way the
    /// slider itself already re-renders the whole surface uniformly — headings,
    /// spacing, and every rasterized overlay all derive from this one base size.
    /// Pass `nil` only where no live trait context exists yet (e.g. a stored-
    /// property initializer, before the owning view controller is in a view
    /// hierarchy); callers with a trait collection should always pass it.
    static func themedRenderSettings(scaledFor traitCollection: UITraitCollection? = nil) -> EditorRenderSettings {
        let contrast = traitCollection?.accessibilityContrast ?? .unspecified
        let increaseContrast = contrast == .unspecified
            ? UIAccessibility.isDarkerSystemColorsEnabled
            : contrast == .high
        let base = bodyFontSize
        let effectiveBodyFontSize = traitCollection.map { scaledBodyFontSize(base, compatibleWith: $0) } ?? base
        return EditorRenderSettings(
            bodyFontSize: effectiveBodyFontSize,
            lineHeightMultiple: EditorRenderSettings.default.lineHeightMultiple,
            bodyFontName: selectedTheme.bodyFontName,
            codeFontName: selectedTheme.codeFontName,
            palette: ThemePalette(
                theme: selectedTheme,
                contrastBoost: increaseContrast
            ),
            loadsRemoteImages: loadRemoteImages
        )
    }

    static func scaledBodyFontSize(_ size: Double, compatibleWith traitCollection: UITraitCollection) -> Double {
        Double(UIFontMetrics(forTextStyle: .body).scaledValue(for: CGFloat(size), compatibleWith: traitCollection))
    }

    /// The interface style the editor's chrome (nav bar, keyboard) should adopt so
    /// it matches the theme's content: a theme that forces light/dark pins the UI
    /// to that side; the adaptive System theme follows the device.
    static var selectedThemeInterfaceStyle: UIUserInterfaceStyle {
        switch selectedTheme.prefersDarkAppearance {
        case .some(true): return .dark
        case .some(false): return .light
        case .none: return .unspecified
        }
    }
}
