import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewMathReturnTests: XCTestCase {
    @MainActor
    func testReturnCommandExitsEmptyDisplayMathBlock() {
        let container = MarkdownTextViewContainer()
        container.updateText("$$\nE = mc^2\n\n$$")
        container.textView.setSelectedRange(NSRange(location: 12, length: 0))

        XCTAssertTrue(container.applyReturnEdit(in: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, "$$\nE = mc^2\n\n$$\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 16, length: 0))
    }

    @MainActor
    func testReturnCommandClosesAndExitsUnclosedDisplayMathBlock() {
        let container = MarkdownTextViewContainer()
        container.updateText("$$\nE = mc^2\n\n")
        container.textView.setSelectedRange(NSRange(location: 12, length: 0))

        XCTAssertTrue(container.applyReturnEdit(in: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, "$$\nE = mc^2\n\n$$\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 16, length: 0))
    }
}
