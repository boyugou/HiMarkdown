import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An input-method composition owns a marked range inside the text storage. An
/// edit the app performs itself (a toolbar or menu command, a checkbox click)
/// must accept that composition first; otherwise the input context and the
/// storage disagree about what is still being composed.
final class MarkdownTextViewContainerCompositionTests: XCTestCase {
    @MainActor
    func testUndoAndRedoDuringASelectionReplacementNeverApplyOffsetsToProvisionalText() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let text = "Pending"
        container.updateText(text)
        let history = try XCTUnwrap(view.undoManager)
        history.removeAllActions()
        let automatic = NSRange(location: NSNotFound, length: 0)
        view.insertText("😀", replacementRange: NSRange(location: text.utf16.count, length: 0))
        view.breakUndoCoalescing()
        for redo in [false, true] {
            view.selectAll(nil)
            view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: automatic)
            XCTAssertEqual(view.string, "ni")
            if redo { history.redo() } else { history.undo() }
            XCTAssertFalse(view.hasMarkedText())
            XCTAssertNil(view.sourceBeforeComposition)
            XCTAssertEqual(view.string, redo ? "Pending😀" : text)
        }
    }

    @MainActor
    func testCancellingConversionRestoresTheSelectionWithoutDeletingOrPublishingIt() throws {
        for (text, selected, sourceMode) in [
            ("**Moon**", "**Moon**", false), ("**Moon**", "Moon", false),
            ("你好", "你好", false), ("**Moon**", "**Moon**", true),
            ("One\n\n👩🏽‍🚀 two", "\n\n👩🏽‍🚀", true), ("Note 👩🏽‍🚀!", "👩🏽‍🚀", false)
        ] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let container = editor.container
            let view = container.textView
            container.sourceCodeMode = sourceMode
            container.updateText(text)
            let selection = (text as NSString).range(of: selected)
            view.setSelectedRange(selection)
            let undo = try XCTUnwrap(view.undoManager)
            undo.removeAllActions()
            var changes: [String] = []
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { changes.append($0) }))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            let here = NSRange(location: NSNotFound, length: 0)
            for cancelWithInsert in [false, true] {
                view.setMarkedText("n", selectedRange: NSRange(location: 1, length: 0), replacementRange: here)
                view.setMarkedText(
                    "ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: view.markedRange()
                )
                container.updateTextDeferringRender(text)
                XCTAssertTrue(view.hasMarkedText())
                if cancelWithInsert {
                    view.insertText("", replacementRange: view.markedRange())
                } else {
                    view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: here)
                }
                XCTAssertFalse(view.hasMarkedText())
                XCTAssertNil(view.sourceBeforeComposition)
                XCTAssertEqual(view.string, text)
                XCTAssertEqual(view.selectedRange(), selection)
                XCTAssertFalse(undo.canUndo)
                XCTAssertTrue(changes.allSatisfy { $0 == text }, "Autosave saw \(changes)")
            }
        }
    }

    @MainActor
    func testCancellingAfterAPartialConversionDiscardsUnmarkedSyllablesToo() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        let text = "**Moon**"
        editor.container.updateText(text)
        let selection = (text as NSString).range(of: "Moon")
        view.setSelectedRange(selection)
        let undo = try XCTUnwrap(view.undoManager)
        undo.removeAllActions()
        let here = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: here)
        let first = NSRange(location: selection.location, length: 2)
        view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: first)
        XCTAssertEqual(view.string, "**你hao**")
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: here)
        XCTAssertEqual(view.string, text)
        XCTAssertEqual(view.selectedRange(), selection)
        XCTAssertFalse(undo.canUndo)
    }

    @MainActor
    func testAcceptedConversionJoinsListItemsJustLikeTypingOverTheSameLines() throws {
        for (original, sourceMode, expected) in [
            ("- a\n- b\n- c", false, "- a\n- 你c"),
            ("1. a\n2. b\n3. c\n4. d", false, "1. a\n2. 你c\n3. d"),
            ("- a\n- b\n- c", true, "- a\n- 你- c")
        ] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let container = editor.container
            let view = container.textView
            container.sourceCodeMode = sourceMode
            container.updateText(original)
            let selection = (original as NSString).range(of: "b\n")
            view.setSelectedRange(selection)
            let undo = try XCTUnwrap(view.undoManager)
            undo.removeAllActions()
            let here = NSRange(location: NSNotFound, length: 0)
            view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: here)
            view.insertText("你", replacementRange: here)
            XCTAssertEqual(view.string, expected)
            undo.undo()
            XCTAssertEqual(view.string, original)
            XCTAssertEqual(view.selectedRange(), selection)
            XCTAssertFalse(undo.canUndo)
            undo.redo()
            XCTAssertEqual(view.string, expected)
        }
    }

    @MainActor
    func testReconversionCanIncludeANeighborWithoutLosingTheOriginalSelection() throws {
        for (range, expected) in [
            (NSRange(location: 1, length: 3), "A你EF"), (NSRange(location: 0, length: 3), "你DEF"),
            (NSRange(location: 0, length: 4), "你EF")
        ] {
            for cancel in [true, false] {
                let editor = makeMarkdownTextViewFocusedEditor()
                let original = "ABCDEF"
                let view = editor.container.textView
                let selection = NSRange(location: 1, length: 2)
                editor.container.updateText(original)
                view.setSelectedRange(selection)
                let undo = try XCTUnwrap(view.undoManager)
                undo.removeAllActions()
                let here = NSRange(location: NSNotFound, length: 0)
                view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: here)
                view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: range)
                XCTAssertEqual(view.string, expected)
                if cancel {
                    view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: here)
                } else {
                    view.unmarkText()
                    XCTAssertEqual(view.string, expected)
                    undo.undo()
                }
                XCTAssertEqual(view.string, original)
                XCTAssertEqual(view.selectedRange(), selection)
                XCTAssertFalse(undo.canUndo)
            }
        }
    }

    @MainActor
    func testAcceptingTheSameTextLeavesTheCaretAfterItWithoutAddingUndo() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        editor.container.updateText("你好！")
        view.setSelectedRange(NSRange(location: 0, length: 2))
        let undo = try XCTUnwrap(view.undoManager)
        undo.removeAllActions()
        let here = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: here)
        view.insertText("你好", replacementRange: here)
        XCTAssertEqual(view.string, "你好！")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0))
        XCTAssertFalse(undo.canUndo)
    }

    @MainActor
    func testAcceptingAReplacementInsideBoldIsOneEditAndUndoRestoresTheSelection() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        let text = "**Moon**"
        editor.container.updateText(text)
        let selection = (text as NSString).range(of: "Moon")
        view.setSelectedRange(selection)
        let undo = try XCTUnwrap(view.undoManager)
        undo.removeAllActions()
        let here = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("yue", selectedRange: NSRange(location: 3, length: 0), replacementRange: here)
        view.insertText("月", replacementRange: here)
        XCTAssertEqual(view.string, "**月**")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
        undo.undo()
        XCTAssertEqual(view.string, text)
        XCTAssertEqual(view.selectedRange(), selection)
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        XCTAssertEqual(view.string, "**月**")
    }

    @MainActor
    func testPinyinAfterAClosingMarkerUsesTheEnclosingTextStyleEvenAfterAnImmediateJump() throws {
        for marked in [
            "## `code`‸", "**Done**‸", "[Map](./trip.md)‸", "**[Map](./trip.md)‸ now**",
            "### **字**‸", "- [x] **A**‸", "[**Try `x`‸ now**](route.md)",
            "**[Use `x`‸ now](route.md)**", "[A **b**‸ c](url)"
        ] {
            let line = "Above\n\n" + marked
            let offset = (line as NSString).range(of: "‸").location
            let selection = NSRange(location: offset, length: 0)
            for immediate in [true, false] {
                let host = makeMarkdownTextViewFocusedEditor()
                let container = host.container
                let view = container.textView
                container.updateText(line.replacingOccurrences(of: "‸", with: ""))
                view.setSelectedRange(NSRange(location: 0, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                view.setSelectedRange(selection)
                if !immediate { container.applyMarkdownRendering(preservingSelection: true) }
                let expected = container.renderer.render(line.replacingOccurrences(of: "‸", with: "n"), width: 500)
                    .attributes(at: offset, effectiveRange: nil)
                for syllable in ["n", "ni"] {
                    view.setMarkedText(
                        syllable, selectedRange: NSRange(location: syllable.utf16.count, length: 0),
                        replacementRange: NSRange(location: NSNotFound, length: 0)
                    )
                    let actual = container.sourceTextStorage.attributes(at: offset, effectiveRange: nil)
                    XCTAssertEqual(actual[.font] as? NSFont, expected[.font] as? NSFont, marked)
                    XCTAssertEqual(actual[.foregroundColor] as? NSColor, expected[.foregroundColor] as? NSColor, marked)
                }
            }
        }
    }

    @MainActor
    func testPinyinUsesTheSizeOfTheTextBeingEditedBeforeCommit() throws {
        for (marked, sourceMode) in [
            ("# ‸", false), ("## ‸", false), ("# 春天‸", false), ("### A‸B", false), ("Plan‸", false),
            ("**Bo‸ld**", false), ("- [ ] Read‸", false), ("~~~swift\n123‸\n~~~", false),
            ("## `code`‸", false), ("**Done**‸", false), ("Use [map](route.md)‸", false),
            ("Use `co‸de`", false), ("## **Use `code`‸ now**", false),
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
            // A syntax marker may be concealed. Compare the draft with the
            // visible letter at this same position in a fully rendered line.
            let expectedSize: CGFloat
            if sourceMode {
                expectedSize = try size(at: start - 1)
            } else {
                let reference = container.renderer.render(marked.replacingOccurrences(of: "‸", with: "n"), width: 500)
                let font = try XCTUnwrap(reference.attribute(.font, at: start, effectiveRange: nil) as? NSFont)
                expectedSize = font.pointSize
            }
            XCTAssertGreaterThan(expectedSize, 8, marked)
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
            XCTAssertNil(view.sourceBeforeComposition, marked)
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
