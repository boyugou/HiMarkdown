import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableRowShortcutTests: XCTestCase {
    private let table = "| Site | Date |\n|---|---|\n|Bay|Thu|\n|Dune|Fri|"
    private let blank = "|    |    |"

    private func pressReturn(
        _ window: NSWindow, modifiers: NSEvent.ModifierFlags = .command, keypad: Bool = false
    ) throws -> Bool {
        let key = keypad ? "\u{3}" : "\r"
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: keypad ? 76 : 36
        ))
        return AppDelegate.routeEditorKey(event) == nil
    }

    func testChangingACellAndInsertingInTheMiddleAreOneReversibleEdit() throws {
        for prefix in ["", ">> "] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            let source = prefix + table.replacingOccurrences(of: "\n", with: "\r\n" + prefix) + "\r\n\r\nAfter"
            var document = source
            var writes: [String] = []
            let delegate = MarkdownEditorCoordinator(text: Binding(
                get: { document },
                set: { document = $0; writes.append($0) }
            ))
            view.delegate = delegate
            defer { withExtendedLifetime(delegate) {} }
            host.container.updateText(source)
            host.container.applyMarkdownRendering(preservingSelection: true)
            view.moveCellEditor(
                toDisplayRow: 1,
                displayColumn: 1,
                carrierLocation: prefix.utf16.count,
                caretAtStart: true
            )
            let editor = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
            editor.insertText("茶🍵|午", replacementRange: NSRange(location: 0, length: 3))
            let expected = source.replacingOccurrences(of: "Thu|", with: "茶🍵\\|午|\r\n" + prefix + blank)
            XCTAssertTrue(try pressReturn(host.window))
            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            XCTAssertEqual(writes, [expected])

            func checkField(_ row: Int, _ column: Int, _ text: String) throws {
                let field = try XCTUnwrap(view.activeTableCellField)
                XCTAssertEqual(field.editContext?.displayRow, row)
                XCTAssertEqual(field.editContext?.column, column)
                XCTAssertTrue(host.window.firstResponder === field.currentEditor())
                XCTAssertEqual(field.currentEditor()?.string, text)
            }
            try checkField(2, 0, "")
            XCTAssertTrue(host.window.firstResponder?.tryToPerform(NSSelectorFromString("undo:"), with: nil) == true)
            XCTAssertEqual(Array(view.string.utf8), Array(source.utf8))
            try checkField(1, 1, "Thu")
            XCTAssertTrue(host.window.firstResponder?.tryToPerform(NSSelectorFromString("redo:"), with: nil) == true)
            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            try checkField(2, 0, "")
        }
    }

    func testSourceShortcutInsertsAfterDelimiterOrCurrentRowAndKeepsTheInsertionLineVisible() throws {
        for target in ["Site", "---", "Bay", "Fri"] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.sourceCodeMode = true
            host.container.updateText(table)
            let source = table as NSString
            let offset = source.range(of: target).location
            view.setSelectedRange(NSRange(location: offset, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertTrue(try pressReturn(host.window, modifiers: [.command, .numericPad], keypad: true))
            let previous = ["Site", "---"].contains(target) ? "|---|---|" : target == "Bay" ? "|Bay|Thu|" : "|Dune|Fri|"
            XCTAssertEqual(view.string, table.replacingOccurrences(of: previous, with: previous + "\n" + blank))
            XCTAssertEqual(
                view.selectedRange(),
                NSRange(location: NSMaxRange(source.range(of: previous)) + 3, length: 0)
            )
        }
    }

    func testShortcutBeforeTheFirstRenderKeepsTheJustTypedTableEditable() throws {
        for prefix in ["", "> > "] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            var source = ""
            let delegate = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
            view.delegate = delegate
            defer { withExtendedLifetime(delegate) {} }
            let header = prefix + "|A|B|\n" + prefix + "|---|---|"
            let here = NSRange(location: NSNotFound, length: 0)
            // Return continues the quote prefix.
            for character in prefix + "|A|B|\n|---|---|" {
                if character == "\n" { view.insertNewline(nil) }
                else { view.insertText(String(character), replacementRange: here) }
            }
            XCTAssertEqual(view.string, header)
            XCTAssertTrue(try pressReturn(host.window))
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertNil(view.frozenTableBlock(containing: 0))
            view.insertText("明天", replacementRange: here)
            XCTAssertEqual(view.string, header + "\n" + prefix + "| 明天   |    |")
        }
    }

    func testShortcutsLeaveOtherRespondersLinksFencesAndCompositionAlone() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        for source in ["[Notes](Notes.md)", "One | two", "```text\n" + table + "\n```"] {
            host.container.updateText(source)
            view.setSelectedRange(NSRange(location: min(28, source.utf16.count - 2), length: 0))
            XCTAssertFalse(try pressReturn(host.window))
            XCTAssertEqual(view.string, source)
        }
        host.container.updateText(table)
        host.container.applyMarkdownRendering(preservingSelection: true)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertFalse(try pressReturn(host.window))
        view.moveCellEditor(toDisplayRow: 0, displayColumn: 0, carrierLocation: 0, caretAtStart: true)
        let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        for modifiers: NSEvent.ModifierFlags in [[], .option, .shift, [.command, .shift]] {
            XCTAssertFalse(try pressReturn(host.window, modifiers: modifiers))
        }
        input.setMarkedText(
            "bei",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: 0, length: 4)
        )
        XCTAssertFalse(try pressReturn(host.window))
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertEqual(view.string, table)
    }

    func testCodeSamplesInSourceModeDoNotBecomeTables() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.sourceCodeMode = true
        for fenced in [
            "~~~\n" + table + "\n~~~",
            "> ~~~\n> " + table.replacingOccurrences(of: "\n", with: "\n> ") + "\n> ~~~"
        ] {
            container.updateText(fenced)
            let whereToType = (fenced as NSString).range(of: "Bay")
            view.setSelectedRange(NSRange(location: whereToType.location, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertFalse(container.isTableContextAvailable(at: whereToType.location))
            XCTAssertFalse(try pressReturn(host.window))
            container.insertTableRowBelow()
            XCTAssertEqual(view.string, fenced)
        }
    }

    func testTheRowsOfAnAlignedTableStayAlignedInSourceMode() throws {
        for prefix in ["", "> > "] {
            let host = makeMarkdownTextViewFocusedEditor()
            host.container.sourceCodeMode = true
            let rows = ["| Site | Date |", "| ---- | ---- |", "| Bay  | Thu  |", "| Dune | Fri  |"]
            let source = prefix + rows.joined(separator: "\r\n" + prefix)
            let view = host.container.textView
            host.container.updateText(source)
            view.setSelectedRange(NSRange(location: (source as NSString).range(of: "Thu").location, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertTrue(try pressReturn(host.window))
            let added = "|      |      |"
            let expected = source.replacingOccurrences(of: rows[2], with: rows[2] + "\r\n" + prefix + added)
            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            let start = (expected as NSString).range(of: added).location
            XCTAssertTrue((start + 1...start + 7).contains(view.selectedRange().location))
        }
    }

    func testTheMenuAndShortcutsDoNotInsertAtTheCaretOutsideTheGrid() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.updateText(table)
        host.container.applyMarkdownRendering(preservingSelection: true)
        for edge in [0, table.utf16.count] {
            view.setSelectedRange(NSRange(location: edge, length: 0))
            view.updateTableToolbar()
            XCTAssertFalse(host.container.tableContextAvailable)
            XCTAssertFalse(try pressReturn(host.window))
            XCTAssertFalse(host.container.applyTableNewRowEdit())
            host.container.insertTableRowBelow()
            XCTAssertEqual(view.string, table)
        }
    }

    func testSourceUndoAndRedoReturnToTheOriginalCellThenToTheNewRow() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.updateText(table)
        host.container.applyMarkdownRendering(preservingSelection: true)
        view.moveCellEditor(toDisplayRow: 1, displayColumn: 1, carrierLocation: 0, caretAtStart: false)
        XCTAssertTrue(try pressReturn(host.window))
        host.container.sourceCodeMode = true
        try XCTUnwrap(view.undoManager).undo()
        XCTAssertEqual(view.string, table)
        XCTAssertEqual(view.selectedRange().location, NSMaxRange((table as NSString).range(of: "Thu")))
        try XCTUnwrap(view.undoManager).redo()
        XCTAssertEqual(view.selectedRange().location, (view.string as NSString).range(of: blank).location + 2)
    }

    func testMenuAdvertisesOneOwnerForCommandReturn() throws {
        let commands = AppCommandDefinition.inlineFormattingCommands + AppCommandDefinition.tableCommands
        for editing in [true, false] {
            let owners = commands.filter { $0.menuShortcut(editingTable: editing)?.description == "command+return" }
            XCTAssertEqual(owners.map(\.id), [editing ? "table-insert-row-below" : "open-link"])
        }
    }
}
