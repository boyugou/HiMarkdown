import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An input-method composition owns a marked range inside the text storage. An
/// edit the app performs itself (a toolbar or menu command, a checkbox click)
/// must accept that composition first; otherwise the input context and the
/// storage disagree about what is still being composed.
final class MarkdownTextViewContainerCompositionTests: XCTestCase {
    @MainActor
    func testPinyinUsesTheSizeOfTheTextBeingEditedBeforeCommit() throws {
        for (marked, sourceMode) in [
            ("# ‸", false), ("# 春天‸", false), ("### A‸B", false), ("Plan‸", false),
            ("**Bo‸ld**", false), ("- [ ] Read‸", false), ("~~~swift\n123‸\n~~~", false),
            ("# Text‸", true)
        ] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            let source = marked.replacingOccurrences(of: "‸", with: "")
            let start = (marked as NSString).range(of: "‸").location
            let selection = NSRange(location: start, length: 0)
            container.sourceCodeMode = sourceMode
            container.updateText(source)
            view.setSelectedRange(selection)
            container.applyMarkdownRendering(preservingSelection: true)
            try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
            let storage = try XCTUnwrap(view.textStorage)
            func size(at index: Int) throws -> CGFloat {
                try XCTUnwrap(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont).pointSize
            }
            let expectedSize = try size(at: start - 1)
            let here = NSRange(location: NSNotFound, length: 0)
            let row = view.firstRect(forCharacterRange: selection, actualRange: nil)
            for candidate in ["n", "ni", "ni'hao"] {
                let attributed = NSAttributedString(
                    string: candidate, attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue]
                )
                view.setMarkedText(
                    attributed, selectedRange: NSRange(location: attributed.length, length: 0), replacementRange: here
                )
                XCTAssertEqual(view.markedRange(), NSRange(location: start, length: attributed.length), marked)
                XCTAssertEqual(try size(at: start), expectedSize, accuracy: 0.1, marked)
                let actual = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
                XCTAssertEqual(row.maxY, actual.maxY, accuracy: 1, marked)
            }
            view.insertText("你好", replacementRange: here)
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertFalse(view.hasMarkedText())
            XCTAssertEqual(view.string, marked.replacingOccurrences(of: "‸", with: "你好"))
            XCTAssertEqual(try size(at: start), expectedSize, accuracy: 0.1, marked)
            view.undoManager?.undo()
            XCTAssertEqual(view.string, source)
        }
    }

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
    func testHeadingCandidateReplacementSurvivesRenderingUndoAndRedo() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.updateText("# ")
        let insertion = NSRange(location: 2, length: 0)
        view.setSelectedRange(insertion)
        for candidate in ["n", "ni", "你好"] {
            view.setMarkedText(
                candidate,
                selectedRange: NSRange(location: candidate.utf16.count, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0)
            )
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertTrue(view.hasMarkedText())
            XCTAssertEqual(view.string, "# " + candidate)
            XCTAssertEqual(view.markedRange(), NSRange(location: 2, length: candidate.utf16.count))
        }
        view.insertText("你好", replacementRange: NSRange(location: NSNotFound, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.string, "# 你好")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 4, length: 0))
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(view.string, "# ")
        undo.redo()
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(view.string, "# 你好")
        XCTAssertFalse(view.hasMarkedText())
    }

    /// AppKit does not report marked text as a change, so the document has the
    /// text from before. An update of the window must not bring that back.
    @MainActor
    func testTheTextFromBeforeDoesNotReplaceACompositionInPlainText() {
        let container = containerComposing(in: "Second ", at: 7)
        container.updateTextDeferringRender("Second ")
        XCTAssertEqual(container.textView.string, "Second ni")
        XCTAssertTrue(container.textView.hasMarkedText())

        container.updateTextDeferringRender("Changed by another app")
        XCTAssertEqual(container.textView.string, "Changed by another app", "other text is no echo")
    }

    @MainActor
    func testSameTextDocumentSwitchEndsTheOutgoingComposition() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let session = UUID()
        container.installDocumentSession(session)
        container.updateText("")
        let view = container.textView
        view.setMarkedText(
            "ni",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: 0, length: 0)
        )
        container.installDocumentSession(session)
        XCTAssertTrue(view.hasMarkedText())
        container.installDocumentSession(UUID())
        container.updateTextDeferringRender("ni")
        XCTAssertFalse(view.hasMarkedText())
        view.insertText("好", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, "好ni")
        container.installDocumentSession(session)
        container.updateTextDeferringRender("ni")
        XCTAssertEqual(view.string, "ni")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0))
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
