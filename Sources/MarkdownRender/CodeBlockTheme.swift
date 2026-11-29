import Foundation
import PlatformKit
import MarkdownCore

/// Code block color theme selection persisted by the Appearance tab.
///
/// Stored in `UserDefaults` as the raw string under
/// `EditorPreferences.codeBlockThemeKey` and fed into `EditorRenderSettings`.
public enum CodeBlockTheme: String, CaseIterable, Identifiable, Sendable {
    case light
    case dark
    case auto

    public var id: String { rawValue }

    /// Localized display name. Takes a `localize` closure (rather than calling
    /// the app's global `L`) so this type carries no app dependency and can live
    /// in the renderer package; the app passes its localizer.
    public func displayName(localize: (String) -> String = { $0 }) -> String {
        switch self {
        case .light: return localize("Light")
        case .dark: return localize("Dark")
        case .auto: return localize("Auto")
        }
    }
}
