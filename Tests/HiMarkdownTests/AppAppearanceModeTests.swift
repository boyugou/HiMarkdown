import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AppAppearanceModeTests: XCTestCase {
    func testNSAppearanceMapping() {
        XCTAssertNil(AppAppearanceMode.system.nsAppearance)
        XCTAssertEqual(AppAppearanceMode.light.nsAppearance?.name, .aqua)
        XCTAssertEqual(AppAppearanceMode.dark.nsAppearance?.name, .darkAqua)
    }

    func testCurrentDefaultsToSystem() {
        let defaults = UserDefaults(suiteName: "appearance-\(UUID().uuidString)")!
        XCTAssertEqual(AppAppearanceMode.current(in: defaults), .system)
    }

    func testCurrentReadsStoredRawValue() {
        let suite = "appearance-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("dark", forKey: EditorPreferences.appearanceModeKey)
        XCTAssertEqual(AppAppearanceMode.current(in: defaults), .dark)
    }

    func testUnknownRawValueResolvesToSystem() {
        let suite = "appearance-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("rainbow", forKey: EditorPreferences.appearanceModeKey)
        XCTAssertEqual(AppAppearanceMode.current(in: defaults), .system)
    }

    @MainActor
    func testApplySetsApplicationAppearance() {
        let original = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = original }
        AppAppearanceMode.dark.apply()
        XCTAssertEqual(NSApplication.shared.appearance?.name, .darkAqua)
        AppAppearanceMode.light.apply()
        XCTAssertEqual(NSApplication.shared.appearance?.name, .aqua)
        AppAppearanceMode.system.apply()
        XCTAssertNil(NSApplication.shared.appearance)
    }
}
