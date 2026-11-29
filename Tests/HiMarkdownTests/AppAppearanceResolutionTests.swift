import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The effective app appearance resolves a theme's fixed-appearance preference
/// against the manual appearance mode: a theme that declares one wins, so its
/// chrome and unset dynamic colors render on the intended side.
final class AppAppearanceResolutionTests: XCTestCase {
    func testThemePreferenceOverridesManualMode() {
        // A dark theme stays dark even when the manual mode is Light, and vice-versa.
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: true, mode: .light), .darkAqua)
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: false, mode: .dark), .aqua)
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: true, mode: .system), .darkAqua)
    }

    func testSystemThemeFollowsManualMode() {
        XCTAssertNil(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: nil, mode: .system))
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: nil, mode: .light), .aqua)
        XCTAssertEqual(AppAppearanceMode.resolvedAppearanceName(themePrefersDark: nil, mode: .dark), .darkAqua)
    }

    func testBuiltInThemeAppearancePreferences() {
        XCTAssertNil(EditorTheme.system.prefersDarkAppearance, "System follows the OS / manual mode")
        XCTAssertEqual(EditorTheme.solsticeDark.prefersDarkAppearance, true)
        XCTAssertEqual(EditorTheme.solsticeLight.prefersDarkAppearance, false)
        XCTAssertEqual(EditorTheme.sepia.prefersDarkAppearance, false)
        XCTAssertEqual(EditorTheme.highContrast.prefersDarkAppearance, false)
    }
}
