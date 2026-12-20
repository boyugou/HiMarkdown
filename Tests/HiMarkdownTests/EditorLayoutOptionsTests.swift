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
    func testCenteredLayoutExpandsColumnElasticlyForWideWindows() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_200, height: 800))

        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))

        XCTAssertEqual(container.textView.textContainerInset.width, 157.68, accuracy: 0.01)
        XCTAssertEqual(container.textColumnWidth(for: 1_200), 884.64, accuracy: 0.01)
    }

    @MainActor
    func testCenteredLayoutCapsElasticColumnExpansionOnVeryWideWindows() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 2_600, height: 800))

        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))

        // At 2600pt the elastic surplus (2512 - 720 = 1792, * 0.42 = 752.64)
        // exceeds the 520pt cap, so the column is preferred + cap = 1240, proving
        // the expansion is bounded on very wide windows. (A 1900pt window does
        // not reach the cap; see testCenteredLayoutUsesElasticColumnWidthOnWideWindows.)
        XCTAssertEqual(container.textColumnWidth(for: 2_600), 1_240, accuracy: 0.01)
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
    func testNonCenteredLayoutUsesComfortableFixedHorizontalInset() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_200, height: 800))

        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: false,
            usesFullWidth: false
        ))
        XCTAssertEqual(container.textView.textContainerInset.width, 44)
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
