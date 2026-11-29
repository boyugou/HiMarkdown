import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorPreferencesTests: XCTestCase {
    func testPreferenceKeysStayStableForExistingUsers() {
        XCTAssertEqual(EditorPreferences.fontSizeKey, "editorFontSize")
        XCTAssertEqual(EditorPreferences.lineHeightKey, "lineHeightMultiple")
        XCTAssertEqual(EditorPreferences.outlineVisibleKey, "hiMarkdownShowOutline")
        XCTAssertEqual(EditorPreferences.copyPlainTextByDefaultKey, "hiMarkdownCopyPlainTextByDefault")
        XCTAssertEqual(EditorPreferences.exportDefaultFolderKey, "hiMarkdownExportDefaultFolder")
    }

    func testDefaultPreferencesMatchRenderSettingsDefaults() {
        XCTAssertEqual(EditorPreferences.defaultFontSize, EditorRenderSettings.default.bodyFontSize)
        XCTAssertEqual(EditorPreferences.defaultLineHeight, EditorRenderSettings.default.lineHeightMultiple)
        XCTAssertFalse(EditorPreferences.defaultCopyPlainTextByDefault)
        XCTAssertEqual(EditorPreferences.defaultExportDefaultFolder, .automatic)
    }

    func testEditorResetKeysIncludeCopyPlainTextDefault() {
        XCTAssertTrue(EditorPreferences.editorResetKeys.contains(EditorPreferences.copyPlainTextByDefaultKey))
    }

    func testNewFileDefaultFolderKeyStaysStableForExistingUsers() {
        XCTAssertEqual(EditorPreferences.newFileDefaultFolderPathKey, "hiMarkdownNewFileDefaultFolderPath")
    }

    func testNewFileDefaultFolderDefaultsToAutomatic() {
        let suiteName = "EditorPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(EditorPreferences.defaultNewFileDefaultFolderPath, "")
        XCTAssertNil(EditorPreferences.newFileDefaultFolderPath(in: defaults))
    }

    func testNewFileDefaultFolderRoundTripsAChosenPath() {
        let suiteName = "EditorPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("/Users/example/Notes", forKey: EditorPreferences.newFileDefaultFolderPathKey)
        XCTAssertEqual(EditorPreferences.newFileDefaultFolderPath(in: defaults), "/Users/example/Notes")

        // A blank or whitespace-only value reads as automatic (nil).
        defaults.set("   ", forKey: EditorPreferences.newFileDefaultFolderPathKey)
        XCTAssertNil(EditorPreferences.newFileDefaultFolderPath(in: defaults))
    }

    func testGeneralResetClearsNewFileDefaultFolder() {
        let suiteName = "EditorPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("/Users/example/Notes", forKey: EditorPreferences.newFileDefaultFolderPathKey)
        XCTAssertTrue(EditorPreferences.generalResetKeys.contains(EditorPreferences.newFileDefaultFolderPathKey))

        EditorPreferences.resetKeys(EditorPreferences.generalResetKeys, in: defaults)
        XCTAssertNil(EditorPreferences.newFileDefaultFolderPath(in: defaults))
    }

    func testExportDefaultFolderPreferenceFallsBackToAutomatic() {
        let suiteName = "EditorPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(EditorPreferences.exportDefaultFolder(in: defaults), .automatic)
        defaults.set(ExportDefaultFolder.askEveryTime.rawValue, forKey: EditorPreferences.exportDefaultFolderKey)
        XCTAssertEqual(EditorPreferences.exportDefaultFolder(in: defaults), .askEveryTime)
        defaults.set("bad", forKey: EditorPreferences.exportDefaultFolderKey)
        XCTAssertEqual(EditorPreferences.exportDefaultFolder(in: defaults), .automatic)
    }

    func testPreferencesBuildClampedRenderSettings() {
        // Clamped against EditorRenderSettings.scaledFontSizeRange (13...60),
        // not the narrower fontSizeRange (13...28) the macOS slider UI uses —
        // the wider ceiling exists for iOS's Dynamic-Type-scaled effective
        // size, which this indirect call site inherits too.
        let settings = EditorPreferences.settings(fontSize: 99, lineHeight: 0.1)

        XCTAssertEqual(settings.bodyFontSize, 60)
        XCTAssertEqual(settings.lineHeightMultiple, 1.0)
    }

    func testPreferencesBuildRenderSettingsWithCodeBlockTheme() {
        let settings = EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, codeBlockTheme: .dark)

        XCTAssertEqual(settings.codeBlockTheme, .dark)
    }

    func testPreferencesBuildRenderSettingsWithCodeLineNumbers() {
        let settings = EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, showsCodeBlockLineNumbers: true)

        XCTAssertTrue(settings.showsCodeBlockLineNumbers)
    }

    func testPreferencesBuildRenderSettingsWithCodeLineWrapping() {
        let settings = EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, wrapsCodeBlockLines: false)

        XCTAssertFalse(settings.wrapsCodeBlockLines)
    }

    func testSanitizedDefaultCodeBlockLanguageAcceptsKnownLanguageAliases() {
        XCTAssertEqual(EditorPreferences.sanitizedCodeBlockLanguage(" Swift "), "swift")
        XCTAssertEqual(EditorPreferences.sanitizedCodeBlockLanguage("JS"), "js")
    }

    func testSanitizedDefaultCodeBlockLanguageRejectsUnknownOrMultitokenValues() {
        XCTAssertEqual(EditorPreferences.sanitizedCodeBlockLanguage(""), "")
        XCTAssertEqual(EditorPreferences.sanitizedCodeBlockLanguage("swift linenos"), "")
        XCTAssertEqual(EditorPreferences.sanitizedCodeBlockLanguage("unknown-language"), "")
    }

    func testPreferenceDisplayValuesAreStableForSettingsUI() {
        XCTAssertEqual(EditorPreferences.displayFontSize(17.4), "17 pt")
        XCTAssertEqual(EditorPreferences.displayFontSize(17.5), "18 pt")
        XCTAssertEqual(EditorPreferences.displayLineHeight(1.2), "1.20x")
        XCTAssertEqual(EditorPreferences.displayLineHeight(1.256), "1.26x")
    }
}
