import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An input-method composition owns a marked range inside the text storage. An
/// edit the app performs itself (a toolbar or menu command, a checkbox click)
/// must accept that composition first; otherwise the input context and the
/// storage disagree about what is still being composed.
final class MarkdownTextViewContainerCompositionTests: XCTestCase {
    @MainActor
    private func containerComposing(in text: String, at location: Int) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.updateText(text)
        container.textView.setSelectedRange(NSRange(location: location, length: 0))
        container.textView.setMarkedText(
            "ni",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: location, length: 0)
        )
        return container
    }

    @MainActor
    func testStructuredEditAcceptsAnOpenCompositionFirst() {
        let container = containerComposing(in: "- [ ] task\n", at: 10)
        XCTAssertTrue(container.textView.hasMarkedText())

        container.apply(
            replacementString: "x",
            replacementRange: NSRange(location: 3, length: 1),
            selectedRangeAfterEdit: NSRange(location: 4, length: 0),
            actionName: "Toggle Task"
        )

        XCTAssertFalse(container.textView.hasMarkedText(), "the composition must be committed, not left open")
        XCTAssertEqual(container.textView.string, "- [x] taskni\n")
    }

    @MainActor
    func testStructuredReplacementsAcceptAnOpenCompositionFirst() {
        let container = containerComposing(in: "alpha beta\n", at: 5)
        XCTAssertTrue(container.textView.hasMarkedText())

        container.applyStructuredReplacements(
            [(range: NSRange(location: 0, length: 5), replacement: "ALPHA")],
            selectedRangeAfterEdit: nil
        )

        XCTAssertFalse(container.textView.hasMarkedText())
        XCTAssertEqual(container.textView.string, "ALPHAni beta\n")
    }

    @MainActor
    func testEditsWithoutACompositionAreUnaffected() {
        let container = MarkdownTextViewContainer()
        container.updateText("- [ ] task\n")

        container.apply(
            replacementString: "x",
            replacementRange: NSRange(location: 3, length: 1),
            selectedRangeAfterEdit: NSRange(location: 4, length: 0),
            actionName: "Toggle Task"
        )

        XCTAssertEqual(container.textView.string, "- [x] task\n")
    }

    @MainActor
    func testDirectReturnLeavesCompositionToTheInputMethod() {
        let container = containerComposing(in: "- item", at: 6)
        let source = container.textView.string

        XCTAssertFalse(container.handleDirectReturnCommand(selectedRange: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, source)
        XCTAssertTrue(container.textView.hasMarkedText())
    }

    @MainActor
    func testDirectCommandReturnLeavesCompositionToTheInputMethod() {
        let container = containerComposing(in: "- item", at: 6)
        let source = container.textView.string

        XCTAssertFalse(container.handleDirectCommandReturnCommand(selectedRange: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, source)
        XCTAssertTrue(container.textView.hasMarkedText())
    }

    @MainActor
    func testDirectBacktabLeavesCompositionToTheInputMethod() {
        let container = containerComposing(in: "  - item", at: 8)
        let source = container.textView.string

        XCTAssertFalse(container.handleDirectBacktabCommand())

        XCTAssertEqual(container.textView.string, source)
        XCTAssertTrue(container.textView.hasMarkedText())
    }

    @MainActor
    func testDirectTabLeavesMultilineCompositionToTheInputMethod() {
        let container = MarkdownTextViewContainer()
        container.updateText("```\nalpha\nbeta\n```")
        container.textView.setMarkedText(
            "alpha\nbeta",
            selectedRange: NSRange(location: 0, length: 10),
            replacementRange: NSRange(location: 4, length: 10)
        )
        let source = container.textView.string
        XCTAssertTrue(container.textView.hasMarkedText())

        XCTAssertFalse(container.handleDirectTabCommand(selectionSpansMultipleLines: true))

        XCTAssertEqual(container.textView.string, source)
        XCTAssertTrue(container.textView.hasMarkedText())
    }
}
