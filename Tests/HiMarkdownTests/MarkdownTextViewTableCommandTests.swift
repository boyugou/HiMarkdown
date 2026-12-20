import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewTableCommandTests: XCTestCase {
    @MainActor
    func testTableTabNavigationDoesNotCollapseMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "| A | B |"
        let selections = [
            NSValue(range: NSRange(location: 2, length: 1)),
            NSValue(range: NSRange(location: 6, length: 1))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyTableTabNavigation(isBackward: false))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testTableNewRowCommandDoesNotInsertWhenMultipleSelectionsExist() {
        let container = MarkdownTextViewContainer()
        let source = "| A | B |"
        let selections = [
            NSValue(range: NSRange(location: 2, length: 1)),
            NSValue(range: NSRange(location: 6, length: 1))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyTableNewRowEdit())
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testTableNewRowCommandDoesNotCapturePipeParagraph() {
        let container = MarkdownTextViewContainer()
        let source = "Use | A | B as plain text"
        let caret = (source as NSString).range(of: "A").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))

        XCTAssertFalse(container.applyTableNewRowEdit())
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: caret, length: 0))
    }

    @MainActor
    func testCommandReturnDoesNotCapturePipeParagraphAsTable() {
        let container = MarkdownTextViewContainer()
        var source = "Use | A | B as plain text"
        let caret = (source as NSString).range(of: "A").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: caret, length: 0))
    }

    @MainActor
    func testReturnInsideTableFallsBackToNativeEditing() {
        let container = MarkdownTextViewContainer()
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        let caret = (source as NSString).range(of: "C").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))

        XCTAssertFalse(container.applyReturnEdit(in: container.textView.selectedRange()))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: caret, length: 0))
    }

    @MainActor
    func testInsertNewlineCommandInsideTableIsNotCapturedByStructuredReturn() {
        let container = MarkdownTextViewContainer()
        var source = "| A | B |\n| --- | --- |\n| C | D |"
        let caret = (source as NSString).range(of: "C").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        XCTAssertFalse(coordinator.textView(container.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: caret, length: 0))
    }
}
