import Foundation

/// A failure reading or writing the persisted user themes.
enum ThemeStoreError: LocalizedError, Equatable {
    /// Stored theme data exists but cannot be decoded. Surfaced (instead of
    /// silently overwriting) so a single corrupt blob never erases every other
    /// custom theme on the next save.
    case unreadableStore

    var errorDescription: String? {
        switch self {
        case .unreadableStore:
            return L(
                "The saved themes could not be read, so this change was not applied (to avoid overwriting your other themes). Export any themes you want to keep, then reset the theme store."
            )
        }
    }
}

/// Persists user-created themes and the selected theme, and exposes the full
/// theme list (built-in themes followed by user themes).
///
/// User themes are stored as JSON under `userThemesKey`; the selected theme's
/// id is stored under `selectedIDKey` (the editor reads it via `@AppStorage`).
/// Built-in themes are not persisted. Injectable `UserDefaults` makes the
/// store unit-testable against an isolated suite.
struct ThemeStore {
    static let userThemesKey = "hiMarkdownUserThemes"
    /// Bumped on every user-theme mutation. The Theme menu's Commands
    /// struct observes it via @AppStorage, so creating/deleting a theme in
    /// Settings rebuilds the menu instead of leaving a stale list.
    static let userThemesRevisionKey = "hiMarkdownUserThemesRevision"
    static let selectedIDKey = "hiMarkdownSelectedThemeID"
    /// When true, the active theme is chosen by the current system appearance
    /// (`lightThemeIDKey` / `darkThemeIDKey`) rather than the single `selectedID`.
    static let autoByAppearanceKey = "hiMarkdownAutoThemeByAppearance"
    static let lightThemeIDKey = "hiMarkdownLightThemeID"
    static let darkThemeIDKey = "hiMarkdownDarkThemeID"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var autoByAppearance: Bool { defaults.bool(forKey: Self.autoByAppearanceKey) }

    /// The theme to render given the current appearance. When auto-by-appearance
    /// is off this is the single selected theme; when on, it is the light or dark
    /// slot's theme. Unset slots fall back to Daylight (light) and Midnight
    /// (dark) so enabling the option gives an attractive day/night pairing
    /// out of the box.
    func activeTheme(systemIsDark: Bool) -> EditorTheme {
        guard autoByAppearance else { return selectedTheme() }
        let raw = defaults.string(forKey: systemIsDark ? Self.darkThemeIDKey : Self.lightThemeIDKey) ?? ""
        if let id = UUID(uuidString: raw), let theme = theme(withID: id) {
            return theme
        }
        // Daylight/Midnight are the base day/night pairing out of the box.
        return systemIsDark ? .midnight : .daylight
    }

    /// User-created themes in saved order. Empty when none exist or the stored
    /// data is unreadable — for read-only display. Write paths use
    /// `decodeUserThemes()` so they can refuse to clobber an unreadable store.
    func userThemes() -> [EditorTheme] {
        // `try?` flattens both "no data yet" and a decode failure to nil here;
        // both are an empty list for display. Write paths use decodeUserThemes()
        // directly so they can distinguish a corrupt store and refuse to write.
        (try? decodeUserThemes()) ?? []
    }

    /// Decodes the stored user themes. Returns `nil` when no data is stored yet
    /// (a clean empty state), and throws `ThemeStoreError.unreadableStore` when
    /// data is present but undecodable — so a read-modify-write never silently
    /// overwrites an unreadable blob and erases every existing theme.
    private func decodeUserThemes() throws -> [EditorTheme]? {
        guard let data = defaults.data(forKey: Self.userThemesKey) else { return nil }
        do {
            return try JSONDecoder().decode([EditorTheme].self, from: data)
        } catch {
            throw ThemeStoreError.unreadableStore
        }
    }

    /// Built-in themes followed by user themes.
    func allThemes() -> [EditorTheme] {
        EditorTheme.builtInThemes + userThemes()
    }

    func theme(withID id: UUID) -> EditorTheme? {
        allThemes().first { $0.id == id }
    }

    /// The selected theme, or `.system` when none is selected or the selection
    /// no longer exists (e.g. a deleted user theme).
    func selectedTheme() -> EditorTheme {
        guard let raw = defaults.string(forKey: Self.selectedIDKey),
              let id = UUID(uuidString: raw),
              let theme = theme(withID: id) else {
            return .system
        }
        return theme
    }

    func select(_ id: UUID) {
        defaults.set(id.uuidString, forKey: Self.selectedIDKey)
    }

    /// Inserts a new user theme or replaces an existing one with the same id.
    /// Built-in themes are never written to the user store. Throws
    /// `ThemeStoreError.unreadableStore` rather than overwriting a corrupt store.
    func save(_ theme: EditorTheme) throws {
        guard !theme.isBuiltIn else { return }
        var themes = try decodeUserThemes() ?? []
        if let index = themes.firstIndex(where: { $0.id == theme.id }) {
            themes[index] = theme
        } else {
            themes.append(theme)
        }
        try persist(themes)
    }

    /// Removes a user theme. If it was selected, the selection falls back to
    /// `.system` on the next `selectedTheme()` read. Throws
    /// `ThemeStoreError.unreadableStore` rather than overwriting a corrupt store.
    func delete(id: UUID) throws {
        try persist((try decodeUserThemes() ?? []).filter { $0.id != id })
    }

    /// Encodes a theme as pretty-printed, sorted JSON suitable for sharing or
    /// hand-/agent-authoring. The exported form is exactly what `importTheme`
    /// accepts.
    func exportData(for theme: EditorTheme) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(theme)
    }

    /// Decodes a theme from JSON and saves it as a new editable user theme.
    /// The imported theme is always given a fresh id and `isBuiltIn = false`,
    /// so importing can never collide with or overwrite a built-in theme; every
    /// other field (name, colors, preferred appearance, body/code fonts) is
    /// taken as-is, so `exportData` → `importTheme` round-trips the full theme.
    /// Returns the saved theme.
    @discardableResult
    func importTheme(from data: Data) throws -> EditorTheme {
        let decoded = try JSONDecoder().decode(EditorTheme.self, from: data)
        let imported = EditorTheme(
            name: decoded.name,
            isBuiltIn: false,
            prefersDarkAppearance: decoded.prefersDarkAppearance,
            bodyFontName: decoded.bodyFontName,
            codeFontName: decoded.codeFontName,
            colors: decoded.colors
        )
        try save(imported)
        return imported
    }

    private func persist(_ themes: [EditorTheme]) throws {
        let data = try JSONEncoder().encode(themes)
        defaults.set(data, forKey: Self.userThemesKey)
        defaults.set(defaults.integer(forKey: Self.userThemesRevisionKey) &+ 1, forKey: Self.userThemesRevisionKey)
    }
}
