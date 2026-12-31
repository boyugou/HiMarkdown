import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownQuotedTableEditingTests: XCTestCase {
    private func editor(for source: String, theme: EditorTheme = .daylight) throws -> MarkdownTextViewFocusedEditor {
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.layoutIfNeeded()
        let container = host.container
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: theme)
        )
        let view = container.textView
        container.updateText(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        return host
    }

    private func field(in view: MarkdownTextView, carrier: Int, row: Int, column: Int) async throws -> NSTextView {
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: row, displayColumn: column))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        return try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
    }

    private func captureIfRequested(source: String, carrier: Int) async throws {
        guard let path = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_TABLE_CELLS"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for theme: EditorTheme in [.daylight, .midnight] {
            let host = try editor(for: source, theme: theme)
            let view = host.container.textView
            // Let the initial in-window layout finish before opening the cell,
            // as it normally does before a pointer event.
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            let input = try await field(in: view, carrier: carrier, row: 1, column: 1)
            let active = try XCTUnwrap(view.activeTableCellField)
            let current = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: carrier,
                displayRow: 1,
                displayColumn: 1
            ))
            XCTAssertEqual(active.frame, current.cellFrame)
            XCTAssertTrue(active.frame.contains(view.convert(input.visibleRect, from: input)))
            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect
            let rect = NSRect(x: 0, y: 0, width: view.bounds.width, height: min(view.bounds.height, grid.maxY + 50))
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
            view.cacheDisplay(in: rect, to: image)
            try XCTUnwrap(image.representation(using: .png, properties: [:]))
                .write(
                    to: directory.appendingPathComponent("quoted-" + theme.name.lowercased() + ".png"),
                    options: .atomic
                )
            view.dismissTableCellEditor(commit: false)
        }
    }

    func testEditingNestedQuoteCellKeepsItsOriginalPrefixesAndLineEndings() async throws {
        let source = "Before\r\n\r\n> > | Key | Note |\r\n>>| --- | ---: |\n >> | 茶 | brew<br />now |\r\n\r\nAfter"
        let host = try editor(for: source)
        let view = host.container.textView
        let carrier = (source as NSString).range(of: "| Key").location
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
        let layout = try XCTUnwrap(
            (view.textStorage?.attribute(
                .hiMarkdownBlockImageGlyph,
                at: carrier,
                effectiveRange: nil
            )
                as? MarkdownBlockImageGlyph)?.tableLayout
        )
        let cell = try XCTUnwrap(layout.cellRect(row: 1, column: 1))
        let scale = grid.rect.width / layout.totalWidth
        let point = NSPoint(x: grid.rect.minX + cell.midX * scale, y: grid.rect.minY + cell.midY * scale)
        XCTAssertTrue(view.handleTableCellClick(at: point))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(input.string, "brew\nnow")
        input.insertText("茶|new", replacementRange: NSRange(location: 0, length: 4))
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let edited = source.replacingOccurrences(of: "brew<br />now", with: "茶\\|new<br />now")
        XCTAssertEqual(view.string, edited)
        XCTAssertNotNil(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
        XCTAssertTrue(host.window.firstResponder === view)
        view.undoManager?.undo()
        XCTAssertEqual(view.string, source)
        view.undoManager?.redo()
        XCTAssertEqual(view.string, edited)
        try await captureIfRequested(source: source, carrier: carrier)
    }

    func testTabFromTheLastVirtualCellAppendsWithoutReserializingAHeaderlessQuote() async throws {
        let source = ">>|---|---|\r\n> > | one |\n\nAfter"
        let host = try editor(for: source)
        let view = host.container.textView
        let input = try await field(in: view, carrier: 2, row: 0, column: 1)
        XCTAssertEqual(input.string, "")
        XCTAssertTrue(view.tableToolbar?.isHidden ?? true)
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))
        let appended = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(appended.editContext?.displayRow, 1)
        XCTAssertEqual(appended.editContext?.column, 0)
        XCTAssertEqual(view.string, ">>|---|---|\r\n> > | one |\n> > |    |    |\n\nAfter")
    }

    func testToolbarMovesQuotedRowsWithTheirOriginalPrefixAndEnding() async throws {
        let source = "Before\n\n> > | Key | Value |\r\n>>| --- | --- |\n >>| first | 1 |\r\n> > | second | 2 |\n\nAfter"
        let host = try editor(for: source)
        let view = host.container.textView
        let carrier = (source as NSString).range(of: "| Key").location
        _ = try await field(in: view, carrier: carrier, row: 2, column: 0)
        try moveActiveRowUp(in: view)
        XCTAssertEqual(
            view.string,
            "Before\n\n> > | Key | Value |\r\n>>| --- | --- |\n> > | second | 2 |\n >>| first | 1 |\r\n\nAfter"
        )
    }

    private func moveActiveRowUp(in view: MarkdownTextView) throws {
        let toolbar = try XCTUnwrap(view.tableToolbar)
        XCTAssertFalse(toolbar.isHidden)
        let menu = toolbar.makeActionsMenu()
        let item = try XCTUnwrap(menu.items.first { ($0.representedObject as? String) == "table-move-row-up" })
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }

    func testToolbarReopensTheMovedCellInAnIsolatedQuote() async throws {
        let source = "> | Key |\n> | --- |\n> | first |\n> | second |"
        let host = try editor(for: source)
        let view = host.container.textView
        _ = try await field(in: view, carrier: 2, row: 2, column: 0)
        try moveActiveRowUp(in: view)
        let active = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(active.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(active.editContext?.displayRow, 1)
        XCTAssertEqual(input.string, "second")
        input.insertText("new ", replacementRange: NSRange(location: NSNotFound, length: 0))
        host.container.saveCurrentTableCell()
        XCTAssertEqual(view.string, "> | Key |\n> | --- |\n> | new second |\n> | first |")
        try moveActiveRowUp(in: view)
        let unchanged = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(unchanged.editContext?.displayRow, 1)
        XCTAssertTrue(host.window.firstResponder === unchanged.currentEditor())
    }

    func testFinishingAQuotedCellSkipsThePreviousGridOnTheWayToProse() async throws {
        let first = "| Key |\n| --- |\n| first |\n\n"
        let source = first + "> | Key |\n> | --- |\n> | second |\n\nAfter"
        let host = try editor(for: source)
        let view = host.container.textView
        let input = try await field(in: view, carrier: first.utf16.count + 2, row: 1, column: 0)
        input.insertText("new ", replacementRange: NSRange(location: 0, length: 0))
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertTrue(host.window.firstResponder === view)
        let after = (view.string as NSString).range(of: "After").location
        XCTAssertEqual(view.selectedRange(), NSRange(location: after, length: 0))
        view.insertText("Next ", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, first + "> | Key |\n> | --- |\n> | new second |\n\nNext After")
    }

    func testReturnContinuesBelowAnIsolatedQuotedGrid() async throws {
        let source = "> | Key |\n> | --- |\n> | value |"
        let host = try editor(for: source)
        let view = host.container.textView
        let input = try await field(in: view, carrier: 2, row: 1, column: 0)
        input.insertText(" draft", replacementRange: NSRange(location: 5, length: 0))
        input.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(input.string, "value")
        XCTAssertEqual(view.string, source)
        XCTAssertTrue(host.window.firstResponder === input)

        input.insertText(" saved", replacementRange: NSRange(location: 5, length: 0))
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let saved = source.replacingOccurrences(of: "value", with: "value saved") + "\n\n"
        XCTAssertEqual(view.string, saved)
        XCTAssertTrue(host.window.firstResponder === view)
        XCTAssertNil(view.activeTableCellField)
        XCTAssertNotNil(view.blockImageGlyphDrawRect(forCarrierAt: 2))
        view.setSelectedRange((saved as NSString).range(of: "value saved"))
        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNil(
            view.blockImageGlyphDrawRect(forCarrierAt: 2),
            "simulate a literal table revealed by Find before Undo"
        )
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, source)
        let restored = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === restored)
        XCTAssertTrue(restored.tryToPerform(NSSelectorFromString("redo:"), with: nil))
        XCTAssertEqual(view.string, saved)
        XCTAssertTrue(host.window.firstResponder === view)
        XCTAssertEqual(view.selectedRange(), NSRange(location: saved.utf16.count, length: 0))
        view.insertText("Outside the quote", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, saved + "Outside the quote")
    }

    func testUndoOfTerminalReturnRestoresAnEditableHeaderlessCell() async throws {
        let source = "| --- | --- |\n| ragged |"
        let host = try editor(for: source)
        let view = host.container.textView
        let input = try await field(in: view, carrier: 0, row: 0, column: 1)
        XCTAssertEqual(input.string, "")
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(view.string, source + "\n\n")

        try XCTUnwrap(view.undoManager).undo()

        let cell = try XCTUnwrap(view.activeTableCellField)
        let restored = try XCTUnwrap(cell.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === restored)
        XCTAssertEqual(cell.editContext?.column, 1)
        restored.insertText("new", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(restored.string, "new")
        XCTAssertEqual(view.string, source)
    }

    func testNarrowingPastTheGridLimitCommitsTheQuotedDraft() async throws {
        let prefix = String(repeating: ">", count: 18) + " "
        let source = ["| Item | Status |", "| --- | --- |", "| One | Ready |"]
            .map { prefix + $0 }.joined(separator: "\r\n") + "\r\n\r\nAfter"
        let host = try editor(for: source)
        host.window.setContentSize(NSSize(width: 820, height: 480))
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        let view = host.container.textView
        let carrier = prefix.utf16.count
        let input = try await field(in: view, carrier: carrier, row: 1, column: 1)
        input.insertText("Reviewed", replacementRange: NSRange(location: 0, length: 5))

        host.window.setContentSize(NSSize(width: 246, height: 480))
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }

        XCTAssertNil(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
        XCTAssertNil(view.activeTableCellField)
        XCTAssertEqual(Array(view.string.utf8), Array(source.replacingOccurrences(of: "Ready", with: "Reviewed").utf8))
        host.container.ensureFullDocumentLayout()
        let after = try XCTUnwrap(view.glyphRect(forCharacterRange: (view.string as NSString).range(of: "After")))
        XCTAssertGreaterThan(after.width, 0)
        // Even if every character wraps, three short rows cannot fill a long document.
        XCTAssertLessThan(after.maxY, CGFloat(view.string.utf16.count) * view.pageMetrics.bodySize * 2)
    }

    func testQuotedRowInsertionAndDeletionKeepTheOtherRowsEnvelopes() throws {
        let quoted = "> > | H |\r\n>>| --- |\n >>| first |\r\n>> | second |\n> > | third |"
        let source = quoted + "\n\nAfter"
        let caret = (source as NSString).range(of: "second").location
        let table = NSRange(location: 0, length: quoted.utf16.count)
        let insertion = try XCTUnwrap(MarkdownTableEditor.editQuotedTable(
            text: source,
            tableRange: table,
            caret: caret
        ) {
            MarkdownTableEditor.insertRowEdit(text: $0, selectedRange: $1, below: true)
        })
        let inserted = (source as NSString).replacingCharacters(
            in: insertion.replacementRange,
            with: insertion.replacementString
        )
        XCTAssertEqual(
            inserted,
            "> > | H |\r\n>>| --- |\n >>| first |\r\n>> | second |\n>> |  |\n> > | third |\n\nAfter"
        )
        XCTAssertEqual(
            (inserted as NSString).substring(to: insertion.selectedRangeAfterEdit.location).suffix(5),
            ">> | "
        )

        let deletion = try XCTUnwrap(
            MarkdownTableEditor
                .editQuotedTable(text: source, tableRange: table, caret: caret) {
                    MarkdownTableEditor.deleteRowEdit(text: $0, selectedRange: $1)
                }
        )
        let deleted = (source as NSString).replacingCharacters(
            in: deletion.replacementRange,
            with: deletion.replacementString
        )
        XCTAssertEqual(deleted, "> > | H |\r\n>>| --- |\n >>| first |\r\n> > | third |\n\nAfter")
        XCTAssertEqual(
            (deleted as NSString).substring(with: NSRange(
                location: deletion.selectedRangeAfterEdit.location,
                length: 5
            )),
            "third"
        )
    }
}
