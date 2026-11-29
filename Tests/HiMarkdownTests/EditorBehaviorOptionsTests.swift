import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorBehaviorOptionsTests: XCTestCase {
    func testDefaultBehaviorOptionsMatchEditorPreferenceDefaults() {
        XCTAssertEqual(
            EditorBehaviorOptions.default,
            EditorBehaviorOptions(
                sourceCodeMode: EditorPreferences.defaultSourceCodeMode,
                typewriterMode: EditorPreferences.defaultTypewriterMode,
                focusMode: EditorPreferences.defaultFocusMode,
                activeLineHighlight: EditorPreferences.defaultActiveLineHighlight
            )
        )
    }

    @MainActor
    func testContainerAppliesBehaviorOptionsTogether() {
        let container = MarkdownTextViewContainer()
        let options = EditorBehaviorOptions(
            sourceCodeMode: true,
            typewriterMode: true,
            focusMode: true,
            activeLineHighlight: false
        )

        container.applyBehaviorOptions(options)

        XCTAssertTrue(container.sourceCodeMode)
        XCTAssertTrue(container.typewriterMode)
        XCTAssertTrue(container.focusMode)
        XCTAssertFalse(container.activeLineHighlightEnabled)
    }
}
