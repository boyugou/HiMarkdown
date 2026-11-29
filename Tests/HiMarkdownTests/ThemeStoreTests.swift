import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ThemeStoreTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var store: ThemeStore!

    override func setUpWithError() throws {
        suite = "theme-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        store = ThemeStore(defaults: defaults)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testStartsWithOnlyBuiltInThemes() {
        XCTAssertEqual(store.allThemes(), EditorTheme.builtInThemes)
        XCTAssertTrue(store.userThemes().isEmpty)
    }

    func testSaveAddsUserThemeAfterBuiltIns() throws {
        let custom = EditorTheme(name: "Mine", colors: [ThemeColorToken.text.rawValue: "#123456"])
        try store.save(custom)
        XCTAssertEqual(store.userThemes(), [custom])
        XCTAssertEqual(store.allThemes().last, custom)
    }

    func testSaveReplacesExistingByID() throws {
        var custom = EditorTheme(name: "Mine")
        try store.save(custom)
        custom.name = "Renamed"
        try store.save(custom)
        XCTAssertEqual(store.userThemes().count, 1)
        XCTAssertEqual(store.userThemes().first?.name, "Renamed")
    }

    func testSaveIgnoresBuiltInThemes() throws {
        try store.save(.sepia)
        XCTAssertTrue(store.userThemes().isEmpty)
    }

    func testDeleteRemovesUserTheme() throws {
        let custom = EditorTheme(name: "Mine")
        try store.save(custom)
        try store.delete(id: custom.id)
        XCTAssertTrue(store.userThemes().isEmpty)
    }

    func testSelectAndReadBack() {
        store.select(EditorTheme.solsticeDark.id)
        XCTAssertEqual(store.selectedTheme(), .solsticeDark)
    }

    func testSelectedFallsBackToSystemWhenMissing() {
        XCTAssertEqual(store.selectedTheme(), .system)
        store.select(UUID())
        XCTAssertEqual(store.selectedTheme(), .system)
    }

    func testSelectedFallsBackAfterDeletingSelectedUserTheme() throws {
        let custom = EditorTheme(name: "Mine")
        try store.save(custom)
        store.select(custom.id)
        XCTAssertEqual(store.selectedTheme(), custom)
        try store.delete(id: custom.id)
        XCTAssertEqual(store.selectedTheme(), .system)
    }

    func testThemeWithIDFindsBuiltInAndUser() throws {
        let custom = EditorTheme(name: "Mine")
        try store.save(custom)
        XCTAssertEqual(store.theme(withID: EditorTheme.sepia.id), .sepia)
        XCTAssertEqual(store.theme(withID: custom.id), custom)
        XCTAssertNil(store.theme(withID: UUID()))
    }

    func testExportProducesImportableJSON() throws {
        let data = try store.exportData(for: .sepia)
        XCTAssertTrue(String(data: data, encoding: .utf8)!.contains("\"name\""))
        let imported = try store.importTheme(from: data)
        XCTAssertEqual(imported.name, "Sepia")
        XCTAssertEqual(imported.colors, EditorTheme.sepia.colors)
    }

    func testImportCreatesEditableUserThemeWithFreshID() throws {
        let data = try store.exportData(for: .sepia)
        let imported = try store.importTheme(from: data)
        XCTAssertFalse(imported.isBuiltIn)
        XCTAssertNotEqual(imported.id, EditorTheme.sepia.id) // fresh id, no collision
        XCTAssertEqual(store.userThemes(), [imported])
    }

    func testExportImportRoundTripsAppearanceAndFonts() throws {
        // A dark theme must keep prefersDarkAppearance through export→import, or
        // it reverts to system-following and mis-renders; fonts must survive too.
        let original = EditorTheme(
            name: "Night",
            isBuiltIn: false,
            prefersDarkAppearance: true,
            bodyFontName: "Charter",
            codeFontName: "Monaco",
            colors: ["background": "#002B36", "text": "#E0E0E0"]
        )
        let imported = try store.importTheme(from: store.exportData(for: original))
        XCTAssertEqual(imported.prefersDarkAppearance, true)
        XCTAssertEqual(imported.bodyFontName, "Charter")
        XCTAssertEqual(imported.codeFontName, "Monaco")
        XCTAssertEqual(imported.colors, original.colors)
        XCTAssertEqual(imported.name, "Night")
        XCTAssertFalse(imported.isBuiltIn)
    }

    func testImportRejectsMalformedJSON() {
        XCTAssertThrowsError(try store.importTheme(from: Data("not json".utf8)))
    }

    func testImportRoundTripOfHandAuthoredTheme() throws {
        let json = """
        { "id": "00000000-0000-0000-0000-0000000000AA", "name": "Agent Theme", \
        "isBuiltIn": false, "colors": { "background": "#101418", "text": "#E0E0E0" } }
        """
        let imported = try store.importTheme(from: Data(json.utf8))
        XCTAssertEqual(imported.name, "Agent Theme")
        XCTAssertEqual(imported.hex(for: .background), "#101418")
        XCTAssertEqual(imported.hex(for: .text), "#E0E0E0")
    }

    func testPersistsAcrossStoreInstances() throws {
        try store.save(EditorTheme(name: "Mine"))
        let reopened = ThemeStore(defaults: defaults)
        XCTAssertEqual(reopened.userThemes().count, 1)
    }

    /// Regression guard: a corrupt stored blob must make writes throw rather
    /// than silently overwriting and erasing every other custom theme.
    func testSaveRefusesToOverwriteCorruptStoreInsteadOfErasingThemes() throws {
        try store.save(EditorTheme(name: "First"))
        try store.save(EditorTheme(name: "Second"))
        XCTAssertEqual(store.userThemes().count, 2)

        // Simulate a corrupt / schema-incompatible persisted blob.
        defaults.set(Data("{ not a theme array }".utf8), forKey: ThemeStore.userThemesKey)

        XCTAssertThrowsError(try store.save(EditorTheme(name: "Third"))) { error in
            XCTAssertEqual(error as? ThemeStoreError, .unreadableStore)
        }
        // The corrupt blob is left intact; the new theme did not clobber it.
        let raw = defaults.data(forKey: ThemeStore.userThemesKey)
        XCTAssertEqual(raw, Data("{ not a theme array }".utf8))
    }

    func testDeleteRefusesToOverwriteCorruptStore() throws {
        try store.save(EditorTheme(name: "First"))
        defaults.set(Data("garbage".utf8), forKey: ThemeStore.userThemesKey)
        XCTAssertThrowsError(try store.delete(id: UUID())) { error in
            XCTAssertEqual(error as? ThemeStoreError, .unreadableStore)
        }
    }
}
