import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownCommandRoutingTests: XCTestCase {
    @MainActor
    func testCommandReturnRoutePreservesTableRowPriority() {
        let container = MarkdownTextViewContainer()
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        let caret = (source as NSString).range(of: "C").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))

        XCTAssertTrue(container.handleCommandReturnCommand(selectedRange: container.singleSelectedRange()))
        XCTAssertEqual(container.textView.string, "| A | B |\n| --- | --- |\n| C | D |\n|    |    |")
    }

    @MainActor
    func testDirectReturnRouteDoesNotReenterWhileApplyingStructuredEdit() {
        let container = MarkdownTextViewContainer()
        let source = "- item"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        container.isApplyingStructuredEdit = true
        defer { container.isApplyingStructuredEdit = false }

        XCTAssertFalse(container.handleDirectReturnCommand(selectedRange: container.textView.selectedRange()))
        XCTAssertEqual(container.textView.string, source)
    }

    @MainActor
    func testDirectTabRouteOnlyHandlesMultilineCodeSelection() {
        let container = MarkdownTextViewContainer()
        let source = "```\na\nb\n```"
        let selection = (source as NSString).range(of: "a\nb")
        container.updateText(source)
        container.textView.setSelectedRange(selection)

        XCTAssertFalse(container.handleDirectTabCommand(selectionSpansMultipleLines: false))
        XCTAssertTrue(container.handleDirectTabCommand(selectionSpansMultipleLines: true))
        XCTAssertEqual(container.textView.string, "```\n  a\n  b\n```")
    }
}
