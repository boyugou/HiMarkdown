import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorLayoutOptionsTests: XCTestCase {
    func testDefaultLayoutOptionsMatchGeneralPreferenceDefaults() {
        XCTAssertEqual(
            EditorLayoutOptions.default,
            EditorLayoutOptions(
                preferredLineWidth: EditorPreferences.defaultEditorWidth,
                centersTextColumn: EditorPreferences.defaultCenterEditor,
                usesFullWidth: EditorPreferences.defaultFullWidthEditor
            )
        )
    }

    @MainActor
    func testTheColumnHasTheChosenWidthInEveryWiderWindow() {
        for windowWidth: CGFloat in [900, 1_200, 2_600] {
            for centered in [true, false] {
                let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: windowWidth, height: 800))
                container.applyLayoutOptions(EditorLayoutOptions(
                    preferredLineWidth: 720, centersTextColumn: centered, usesFullWidth: false
                ))
                XCTAssertEqual(container.textColumnWidth(for: windowWidth), 720, accuracy: 0.01)
                XCTAssertEqual(
                    container.textView.textContainerOrigin.x, centered ? (windowWidth - 720) / 2 : 44, accuracy: 0.01
                )
            }
        }
    }

    @MainActor
    func testCenteredLayoutUsesAvailableWidthBelowPreferredColumn() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 640, height: 800))

        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))

        XCTAssertEqual(container.textView.textContainerInset.width, 44, accuracy: 0.01)
        XCTAssertEqual(container.textColumnWidth(for: 640), 552, accuracy: 0.01)
    }

    @MainActor
    func testFullWidthLayoutUsesComfortableFixedInsetEvenWhenCentered() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_200, height: 800))

        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: true
        ))

        XCTAssertEqual(container.textView.textContainerInset.width, 44)
    }
}
