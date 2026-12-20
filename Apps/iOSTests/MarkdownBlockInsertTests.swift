import XCTest
@testable import HiMarkdowniOS

/// Verifies the block-insert toolbar commands produce real Markdown source
/// (the new code-block and math-block toolbar buttons route straight to these),
/// keeping textStorage equal to the source through the programmatic edit.
@MainActor
final class MarkdownBlockInsertTests: XCTestCase {
    private func makeController(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        controller.textView.selectedRange = NSRange(location: (source as NSString).length, length: 0)
        return controller
    }

    func testInsertCodeBlockAddsAFence() {
        let controller = makeController("intro\n")
        controller.insertCodeBlock()
        XCTAssertTrue(
            controller.source.contains("```"),
            "expected a fenced code block; got \(controller.source.debugDescription)"
        )
        XCTAssertEqual(controller.textView.textStorage.string, controller.source)
    }

    func testInsertMathBlockAddsDollarFence() {
        let controller = makeController("intro\n")
        controller.insertMathBlock()
        XCTAssertTrue(
            controller.source.contains("$$"),
            "expected a display-math block; got \(controller.source.debugDescription)"
        )
        XCTAssertEqual(controller.textView.textStorage.string, controller.source)
    }
}
