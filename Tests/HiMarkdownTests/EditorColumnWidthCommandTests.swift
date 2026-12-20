import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorColumnWidthCommandTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "EditorColumnWidthCommandTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testNarrowUsesDocumentedDefaultWhenNoPreferenceExists() {
        EditorColumnWidthCommand.apply(.narrow, in: defaults)

        XCTAssertEqual(
            defaults.double(forKey: EditorPreferences.editorWidthKey),
            EditorPreferences.defaultEditorWidth - 40
        )
    }

    func testWidenStepsExistingPreferenceUp() {
        defaults.set(680.0, forKey: EditorPreferences.editorWidthKey)

        EditorColumnWidthCommand.apply(.widen, in: defaults)

        XCTAssertEqual(defaults.double(forKey: EditorPreferences.editorWidthKey), 720)
    }

    func testColumnWidthCommandsClampToDocumentedRange() {
        defaults.set(EditorPreferences.editorWidthRange.lowerBound, forKey: EditorPreferences.editorWidthKey)
        EditorColumnWidthCommand.apply(.narrow, in: defaults)
        XCTAssertEqual(
            defaults.double(forKey: EditorPreferences.editorWidthKey),
            EditorPreferences.editorWidthRange.lowerBound
        )

        defaults.set(EditorPreferences.editorWidthRange.upperBound, forKey: EditorPreferences.editorWidthKey)
        EditorColumnWidthCommand.apply(.widen, in: defaults)
        XCTAssertEqual(
            defaults.double(forKey: EditorPreferences.editorWidthKey),
            EditorPreferences.editorWidthRange.upperBound
        )
    }

    func testResetRemovesStoredColumnWidthPreference() {
        defaults.set(920.0, forKey: EditorPreferences.editorWidthKey)

        EditorColumnWidthCommand.apply(.reset, in: defaults)

        XCTAssertNil(defaults.object(forKey: EditorPreferences.editorWidthKey))
    }
}
