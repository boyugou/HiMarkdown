import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Auto-by-appearance theme resolution: the active theme follows the system
/// appearance via the light/dark slots, and the app appearance follows the
/// manual mode (not a theme's own preference) so the day/night switch isn't
/// pinned.
final class ThemeAutoAppearanceTests: XCTestCase {
    private func store() -> (ThemeStore, UserDefaults) {
        let suite = UserDefaults(suiteName: "theme-auto-\(UUID().uuidString)")!
        return (ThemeStore(defaults: suite), suite)
    }

    func testOffUsesSingleSelection() {
        let (store, defaults) = store()
        defaults.set(EditorTheme.sepia.id.uuidString, forKey: ThemeStore.selectedIDKey)
        XCTAssertEqual(store.activeTheme(systemIsDark: false).id, EditorTheme.sepia.id)
        XCTAssertEqual(
            store.activeTheme(systemIsDark: true).id,
            EditorTheme.sepia.id,
            "selection ignores appearance when auto is off"
        )
    }

    func testOnPicksSlotByAppearance() {
        let (store, defaults) = store()
        defaults.set(true, forKey: ThemeStore.autoByAppearanceKey)
        defaults.set(EditorTheme.sepia.id.uuidString, forKey: ThemeStore.lightThemeIDKey)
        defaults.set(EditorTheme.solsticeDark.id.uuidString, forKey: ThemeStore.darkThemeIDKey)
        XCTAssertEqual(store.activeTheme(systemIsDark: false).id, EditorTheme.sepia.id)
        XCTAssertEqual(store.activeTheme(systemIsDark: true).id, EditorTheme.solsticeDark.id)
    }

    func testOnUnsetSlotsFallBackSensibly() {
        // Unset auto slots fall back to the Daylight/Midnight base pairing.
        let (store, defaults) = store()
        defaults.set(true, forKey: ThemeStore.autoByAppearanceKey)
        XCTAssertEqual(store.activeTheme(systemIsDark: false).id, EditorTheme.daylight.id)
        XCTAssertEqual(store.activeTheme(systemIsDark: true).id, EditorTheme.midnight.id)
    }

    func testAppearanceFollowsManualModeNotThemeWhenAuto() {
        // With auto on, a dark-preferring selected theme must NOT pin the app
        // appearance — the system (manual mode) drives it, so the slot switch works.
        XCTAssertNil(
            AppAppearanceMode.resolvedAppearanceName(themePrefersDark: nil, mode: .system),
            "auto mode passes themePrefersDark: nil so System mode follows the OS"
        )
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: nil, mode: .light), .aqua)
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: nil, mode: .dark), .darkAqua)
    }
}
