import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableSourceReturnTests: XCTestCase {
    private func openSource(_ source: String, at needle: String, offset: Int = 0) -> MarkdownTextViewFocusedEditor {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        container.sourceCodeMode = true
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        container.ensureFullDocumentLayout()
        let range = (source as NSString).range(of: needle)
        precondition(range.location != NSNotFound)
        container.textView.setSelectedRange(NSRange(location: range.location + offset, length: 0))
        return host
    }

    func testSourceToGridKeepsTheExactCellAndNextTabDestination() throws {
        for prefix in ["", "> > "] {
            for header in [true, false] {
                let rows = (header ? ["| Site | Date | Note |"] : [])
                    + ["|---|---|---|", "| Dune | Fri | Rain |", "| Bay | 河\\|湾🦭<br />Thu | Coast |"]
                var source = rows.map { prefix + $0 }.joined(separator: "\r\n") + "\r\n\r\nAfter"
                let original = source
                let host = openSource(source, at: "Thu", offset: 2)
                let container = host.container
                let view = container.textView
                let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
                view.delegate = coordinator
                defer { withExtendedLifetime(coordinator) {} }
                container.sourceCodeMode = false
                let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor, source)
                XCTAssertEqual(input.owningCell?.editContext?.displayRow, header ? 2 : 1)
                XCTAssertEqual(input.owningCell?.editContext?.column, 1)
                XCTAssertEqual(input.string, "河|湾🦭\nThu")
                XCTAssertEqual(input.selectedRange(), NSRange(location: "河|湾🦭\nTh".utf16.count, length: 0))
                XCTAssertEqual(view.string, original)
                input.insertText("!", replacementRange: input.selectedRange())
                input.doCommand(by: #selector(NSResponder.insertTab(_:)))
                let next = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
                XCTAssertEqual(next.string, "Coast")
                XCTAssertEqual(next.selectedRange(), NSRange(location: 5, length: 0))
                XCTAssertEqual(source, original.replacingOccurrences(of: "Thu", with: "Th!u"))
                container.sourceCodeMode = true
                XCTAssertEqual(
                    view.selectedRange(),
                    NSRange(location: NSMaxRange((source as NSString).range(of: "Coast")), length: 0)
                )
            }
        }
    }

    func testImmediatelyReturningAfterACharacterRetainsTheUpdatedOffset() throws {
        var source = "| Site | Date |\n|---|---|\n|Bay|Thu|\n|Dune|Fri|"
        let host = openSource(source, at: "Thu", offset: 1)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.insertText("海", replacementRange: view.selectedRange())
        host.container.sourceCodeMode = false
        let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        XCTAssertEqual(input.string, "T海hu")
        XCTAssertEqual(input.selectedRange(), NSRange(location: 2, length: 0))
        host.container.sourceCodeMode = true
        XCTAssertEqual(view.selectedRange().location, (source as NSString).range(of: "hu").location)
        XCTAssertEqual(source, "| Site | Date |\n|---|---|\n|Bay|T海hu|\n|Dune|Fri|")
    }

    func testSourceUndoCanBeRedoneImmediatelyAfterReturningToTheGrid() throws {
        let original = "| Site | Date |\n|---|---|\n|Bay|Thu|\n|Dune|Fri|"
        var source = original
        let host = openSource(source, at: "Thu", offset: 2)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.sourceCodeMode = false
        let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        input.insertText("记录", replacementRange: input.selectedRange())
        host.container.sourceCodeMode = true
        let edited = original.replacingOccurrences(of: "Thu", with: "Th记录u")
        XCTAssertEqual(source, edited)
        try XCTUnwrap(view.undoManager).undo()
        XCTAssertEqual(source, original)
        host.container.sourceCodeMode = false
        let restored = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        restored.redoDraft(nil)
        XCTAssertEqual(source, edited)
        XCTAssertEqual(view.string, edited)
    }

    func testDashesInADataRowAreStillAnEditableCell() throws {
        for prefix in ["", "> "] {
            let source = prefix + "| A | B |\n" + prefix + "|---|---|\n" + prefix + "| - | - |"
            let host = openSource(source, at: "- | - |", offset: 5)
            host.container.sourceCodeMode = false
            let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor, source)
            XCTAssertEqual(input.string, "-")
            XCTAssertEqual(input.owningCell?.editContext?.displayRow, 1)
            XCTAssertEqual(input.owningCell?.editContext?.column, 1)
            XCTAssertEqual(input.selectedRange(), NSRange(location: 1, length: 0))
        }
    }

    func testSwitchBeforeHighlightingANewSeparatorKeepsItEditable() {
        for prefix in ["", "> "] {
            var source = prefix + "| A | B |\n" + prefix + "|---||\n" + prefix + "|x|y|"
            let host = openSource(source, at: "||", offset: 1)
            let view = host.container.textView
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            view.insertText("-", replacementRange: view.selectedRange())
            let caret = view.selectedRange()
            host.container.sourceCodeMode = false
            XCTAssertNil(view.activeTableCellField)
            XCTAssertNotNil(view.tableBlock(containing: caret.location, markedBy: .hiMarkdownLiteralTable), source)
            XCTAssertEqual(view.selectedRange(), caret)
            XCTAssertEqual(view.string, prefix + "| A | B |\n" + prefix + "|---|-|\n" + prefix + "|x|y|")
        }
    }

    func testSyntaxWithoutAFieldPositionRemainsEditableAsSource() throws {
        let source = "| Site | Date |\n|---|---|\n|Bay\\|East|Thu<br>pm|"
        for marker in ["---", "\\|", "<br>", " Site"] {
            let host = openSource(source, at: marker, offset: marker == " Site" ? 0 : 1)
            let view = host.container.textView
            let caret = view.selectedRange()
            host.container.sourceCodeMode = false
            XCTAssertNil(view.activeTableCellField, marker)
            XCTAssertEqual(view.selectedRange(), caret)
            XCTAssertNotNil(view.tableBlock(containing: caret.location, markedBy: .hiMarkdownLiteralTable), marker)
            XCTAssertEqual(view.string, source)
        }
    }

    func testSwitchingWhileReadingOrSelectingDoesNotStartCellEditing() {
        let source = "| Site | Date |\n|---|---|\n|Bay|Thu|"
        let host = openSource(source, at: "Thu")
        let view = host.container.textView
        let range = (source as NSString).range(of: "Thu")
        view.setSelectedRange(range)
        host.container.sourceCodeMode = false
        XCTAssertNil(view.activeTableCellField)
        XCTAssertEqual(view.selectedRange(), range)
        host.container.sourceCodeMode = true
        view.setSelectedRange(NSRange(location: range.location, length: 0))
        host.window.makeFirstResponder(nil)
        host.container.sourceCodeMode = false
        XCTAssertNil(view.activeTableCellField)
        XCTAssertFalse(host.window.firstResponder === view)
    }

    func testEveryFieldCaretSurvivesSourceProjection() {
        for raw in ["a\\|b", "桥\\\\西<br/>Wet", "a\\\\\\\\<br>B", "<br />a<br>", "e\u{301}🦭",
                    "x `<br>` <br> \\<br>"] {
            let draft = MarkdownTableModel.editingText(forSourceCell: raw)
            for index in Array(draft.indices) + [draft.endIndex] {
                let offset = index.utf16Offset(in: draft)
                let projected = MarkdownTableModel.sourceOffset(forEditingOffset: offset, in: raw, draft: draft)
                XCTAssertEqual(MarkdownTableModel.editingOffset(forSourceOffset: projected, in: raw), offset, raw)
            }
        }
    }
}
