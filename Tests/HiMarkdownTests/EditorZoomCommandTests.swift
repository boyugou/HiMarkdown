import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorZoomCommandTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "EditorZoomCommandTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testZoomInUsesDocumentedDefaultWhenNoPreferenceExists() {
        EditorZoomCommand.apply(.zoomIn, in: defaults)

        XCTAssertEqual(defaults.double(forKey: EditorPreferences.fontSizeKey), EditorPreferences.defaultFontSize + 1)
    }

    func testZoomOutStepsExistingPreferenceDown() {
        defaults.set(20.0, forKey: EditorPreferences.fontSizeKey)

        EditorZoomCommand.apply(.zoomOut, in: defaults)

        XCTAssertEqual(defaults.double(forKey: EditorPreferences.fontSizeKey), 19)
    }

    func testActualSizeRemovesStoredFontSizePreference() {
        defaults.set(24.0, forKey: EditorPreferences.fontSizeKey)

        EditorZoomCommand.apply(.actualSize, in: defaults)

        XCTAssertNil(defaults.object(forKey: EditorPreferences.fontSizeKey))
    }
}
