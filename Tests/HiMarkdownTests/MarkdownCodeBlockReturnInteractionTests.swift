import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownCodeBlockReturnInteractionTests: XCTestCase {
    @MainActor
    func testSequentialReturnsExitFencedCodeBlockThroughTextViewPath() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        container.updateText("```\n123\n```")
        textView.setSelectedRange(NSRange(location: 7, length: 0))

        textView.insertNewline(nil)
        XCTAssertEqual(textView.string, "```\n123\n\n```")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))

        textView.insertNewline(nil)
        XCTAssertEqual(textView.string, "```\n123\n\n```\n")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 0))
    }
}
