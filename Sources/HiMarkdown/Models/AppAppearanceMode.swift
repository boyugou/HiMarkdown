import AppKit

/// The app's appearance override, persisted under
/// `EditorPreferences.appearanceModeKey`. `.system` (the default) follows the
/// OS; `.light`/`.dark` pin `NSApplication.shared.appearance` regardless of the
/// system setting.
enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L("System")
        case .light: return L("Light")
        case .dark: return L("Dark")
        }
    }

    /// The `NSAppearance` to install, or `nil` to follow the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    /// The stored mode, defaulting to `.system` when unset or unrecognized.
    static func current(in defaults: UserDefaults = .standard) -> AppAppearanceMode {
        AppAppearanceMode(rawValue: defaults.string(forKey: EditorPreferences.appearanceModeKey) ?? "") ?? .system
    }

    /// Applies this mode to the running application.
    @MainActor
    func apply() {
        NSApplication.shared.appearance = nsAppearance
    }

    /// Applies the effective app appearance, resolving the selected theme's
    /// preference against the manual mode. A theme that declares a fixed
    /// appearance (`prefersDarkAppearance != nil`) wins, so its canvas chrome
    /// (sidebar, toolbar, titlebar) and any dynamic system colors it leaves
    /// unset resolve against the side it was designed for. The System theme
    /// declares no preference, so it honors the manual mode (and, in `.system`,
    /// the OS). Called on launch and whenever the theme or the manual mode
    /// changes, so the whole app re-renders consistently.
    @MainActor
    static func applyStored(from defaults: UserDefaults = .standard) {
        let store = ThemeStore(defaults: defaults)
        // In auto-by-appearance mode the appearance must follow the manual mode
        // (System → OS), so the system drives which theme slot is used; the
        // selected theme's own `prefersDarkAppearance` is ignored to avoid
        // pinning the appearance and defeating the day/night switch.
        let prefersDark = store.autoByAppearance ? nil : store.selectedTheme().prefersDarkAppearance
        NSApplication.shared.appearance = resolvedAppearanceName(
            themePrefersDark: prefersDark,
            mode: current(in: defaults)
        )
        .flatMap { NSAppearance(named: $0) }
    }

    /// The `NSAppearance.Name` to install given a theme's appearance preference
    /// and the manual mode, or `nil` to follow the system. A theme that declares
    /// a fixed appearance wins; otherwise the manual mode decides.
    static func resolvedAppearanceName(themePrefersDark: Bool?, mode: AppAppearanceMode) -> NSAppearance.Name? {
        if let themePrefersDark { return themePrefersDark ? .darkAqua : .aqua }
        switch mode {
        case .system: return nil
        case .light: return .aqua
        case .dark: return .darkAqua
        }
    }
}
