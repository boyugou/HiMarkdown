import XCTest
import MarkdownCore
@testable import HiMarkdowniOS

/// Verifies the toolbar heading control cycles the caret line through
/// paragraph -> H1 -> H2 -> H3 -> paragraph, so every common level is reachable
/// from one button while the source stays a real Markdown edit.
@MainActor
final class MarkdownHeadingCycleTests: XCTestCase {
    private func makeController(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        return controller
    }

    func testCyclesParagraphThroughHeadingsAndBack() {
        let controller = makeController("Title")
        XCTAssertEqual(controller.currentHeadingLevel, 0)

        controller.cycleHeading()
        XCTAssertEqual(controller.source, "# Title")
        XCTAssertEqual(controller.currentHeadingLevel, 1)

        controller.cycleHeading()
        XCTAssertEqual(controller.source, "## Title")
        XCTAssertEqual(controller.currentHeadingLevel, 2)

        controller.cycleHeading()
        XCTAssertEqual(controller.source, "### Title")
        XCTAssertEqual(controller.currentHeadingLevel, 3)

        // H3 wraps back to a plain paragraph.
        controller.cycleHeading()
        XCTAssertEqual(controller.source, "Title")
        XCTAssertEqual(controller.currentHeadingLevel, 0)
    }

    func testCycleStartingFromExistingHeadingContinues() {
        let controller = makeController("## Heading")
        XCTAssertEqual(controller.currentHeadingLevel, 2)
        controller.cycleHeading()
        XCTAssertEqual(controller.source, "### Heading")
    }
}
