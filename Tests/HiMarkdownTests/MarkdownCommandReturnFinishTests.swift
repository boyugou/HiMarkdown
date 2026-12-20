import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownCommandReturnFinishTests: XCTestCase {
    @MainActor
    func testCommandReturnInsideTableStillInsertsNewRow() {
        let container = MarkdownTextViewContainer()
        var source = "| A | B |\n| --- | --- |\n| C | D |"
        let caret = (source as NSString).range(of: "C").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string.components(separatedBy: "\n").count, 4)
        XCTAssertEqual(container.textView.string.components(separatedBy: "\n").last?.filter { $0 == "|" }.count, 3)
    }

    @MainActor
    func testCommandReturnFinishesDisplayMathBlock() {
        let container = MarkdownTextViewContainer()
        var source = "$$\nE = mc^2\n$$\nNext"
        let caret = (source as NSString).range(of: "E =").location
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 15, length: 0))
    }

    @MainActor
    func testDirectCommandReturnFinishesCodeFenceBlock() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "```swift\nlet value = 1\n```\nNext"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 12, length: 0))

        container.textView.insertNewlineIgnoringFieldEditor(nil)

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 27, length: 0))
    }

    @MainActor
    func testDirectCommandReturnFinishesMathBlockAtEndOfFile() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "$$\nE = mc^2\n$$"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))

        container.textView.insertNewlineIgnoringFieldEditor(nil)

        XCTAssertEqual(container.textView.string, "$$\nE = mc^2\n$$\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 15, length: 0))
    }

    @MainActor
    func testDirectCommandReturnFinishesCodeFenceBlockAtEndOfFile() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "```swift\nlet value = 1\n```"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))

        container.textView.insertNewlineIgnoringFieldEditor(nil)

        XCTAssertEqual(container.textView.string, "```swift\nlet value = 1\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 27, length: 0))
    }
}
