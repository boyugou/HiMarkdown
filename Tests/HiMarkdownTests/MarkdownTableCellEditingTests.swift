import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// WYSIWYG table cell editing: a click on a concealed table's rendered grid
/// resolves to the right source cell, and committing rewrites just that cell.
@MainActor
final class MarkdownTableCellEditingTests: XCTestCase {
    private let table = """
    | Name | Score |
    |:-----|------:|
    | Alpha | 10 |
    | Beta | 200 |
    """

    private func laidOutEditor(caretOutsideTable: Bool) throws -> MarkdownTextView {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(
            location: caretOutsideTable
                ? 0
                : (source as NSString).range(of: "| Name").location + 2,
            length: 0
        ))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        return textView
    }

    func testTableCellHitTestingDoesNotScanEveryBlockImageGlyph() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+TableCellEditing.swift")
        let contextStart = try XCTUnwrap(source.range(of: "func tableCellEditContext"))
        let makeContextStart = try XCTUnwrap(source.range(of: "func makeTableCellContext"))
        let contextBody = source[contextStart.lowerBound..<makeContextStart.lowerBound]
        let gridStart = try XCTUnwrap(source.range(of: "private func tableGrid"))
        let makeContextBody = source[makeContextStart.lowerBound..<gridStart.lowerBound]

        XCTAssertTrue(contextBody.contains("let hitRect = NSRect"))
        XCTAssertTrue(contextBody.contains("blockImageGlyphDrawRects(in: hitRect)"))
        XCTAssertFalse(contextBody.contains("blockImageGlyphDrawRects()"))
        XCTAssertTrue(makeContextBody.contains("blockImageGlyphDrawRect(forCarrierAt: carrierLocation)"))
        XCTAssertFalse(makeContextBody.contains("blockImageGlyphDrawRects().first"))
    }

    func testClickRefreshesGridAfterUnpaintedSourceEdit() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.updateText(table)
        container.layoutSubtreeIfNeeded()
        let original = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        let point = NSPoint(x: original.cellFrame.midX, y: original.cellFrame.midY)
        XCTAssertEqual(view.tableCellEditContext(at: point)?.initialText, "10")
        let score = (table as NSString).range(of: "10")

        container.sourceTextStorage.replaceCharacters(in: score, with: "11")
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)
        XCTAssertNil(view.tableCellEditContext(at: point), "hover must not open or render stale table data")
        XCTAssertNil(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))

        let handled = view.handleTableCellClick(at: point)
        let updated = view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1)
        XCTAssertTrue(handled, "Clicked \(point), updated cell frame \(String(describing: updated?.cellFrame))")
        XCTAssertEqual(container.lastRenderedTextVersion, container.textVersion)
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertEqual(view.activeTableCellField?.editContext?.initialText, "11")
        XCTAssertEqual(view.activeTableCellField?.editContext?.alignment, .right)
        XCTAssertEqual(view.string, (table as NSString).replacingCharacters(in: score, with: "11"))
    }

    func testGridBecomesCurrentWhenEditsRestoreOriginalSourceBeforeRendering() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let storage = container.sourceTextStorage
        container.updateText(table)
        let score = (table as NSString).range(of: "10")

        storage.beginEditing()
        storage.replaceCharacters(in: score, with: "11")
        XCTAssertFalse(container.textView.hasCurrentTableGridSource)
        storage.endEditing()
        storage.replaceCharacters(in: score, with: "10")
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)

        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(container.lastRenderedTextVersion, container.textVersion)
        let context = container.textView.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1)
        XCTAssertEqual(context?.initialText, "10")
    }

    func testRenderedCellFollowsCarrierShiftAfterEditingAboveTable() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let prefix = "Intro.\n\n"
        container.updateText(prefix + table)
        let originalCarrier = prefix.utf16.count
        let originalGlyph = try XCTUnwrap(container.sourceTextStorage.attribute(
            .hiMarkdownBlockImageGlyph,
            at: originalCarrier,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        let inserted = "Another paragraph.\n\n"
        container.sourceTextStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: inserted)
        container.applyMarkdownRendering(preservingSelection: true)

        let carrier = originalCarrier + inserted.utf16.count
        let shiftedGlyph = try XCTUnwrap(container.sourceTextStorage.attribute(
            .hiMarkdownBlockImageGlyph,
            at: carrier,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        XCTAssertEqual(originalGlyph.tableCells?.sourceText(row: 3, column: 0), "Beta")
        XCTAssertEqual(shiftedGlyph.tableCells?.sourceText(row: 3, column: 0), "Beta")
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: carrier, displayRow: 2, displayColumn: 0))
        let point = NSPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)
        XCTAssertEqual(view.tableCellEditContext(at: point)?.carrierLocation, carrier)
        XCTAssertEqual(view.tableCellEditContext(at: point)?.initialText, "Beta")
        XCTAssertEqual(cell.sourceRow, 3)
    }

    func testTableToolbarUsesCarrierLookupInsteadOfAllGlyphRects() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+TableToolbar.swift")
        let rectStart = try XCTUnwrap(source.range(of: "private func activeTableScreenRect"))
        let installedStart = try XCTUnwrap(source.range(of: "private func installedTableToolbar"))
        let rectBody = source[rectStart.lowerBound..<installedStart.lowerBound]

        XCTAssertTrue(rectBody.contains("blockImageGlyphDrawRect(forCarrierAt: tableRange.location)"))
        XCTAssertFalse(rectBody.contains("blockImageGlyphDrawRects().first"))
    }

    func testTableToolbarUsesCachedTableRangeInsteadOfParsingOnSelectionUpdates() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+TableToolbar.swift")
        let updateStart = try XCTUnwrap(source.range(of: "func updateTableToolbar()"))
        let activeStart = try XCTUnwrap(source.range(of: "private var activeTableRange"))
        let updateBody = source[updateStart.lowerBound..<activeStart.lowerBound]
        XCTAssertTrue(updateBody.contains("let tableRange = activeTableRange"))
        XCTAssertFalse(
            updateBody.contains("parseTableBlock"),
            "table toolbar selection updates should not parse the table once to find a carrier and a second time to position the toolbar"
        )

        let rectStart = try XCTUnwrap(source.range(of: "private func activeTableScreenRect"))
        let activeBody = source[activeStart.lowerBound..<rectStart.lowerBound]
        XCTAssertTrue(activeBody.contains("return markdownContainer?.tableContextRange(at: context.carrierLocation)"))
        XCTAssertTrue(activeBody.contains("return markdownContainer?.tableContextRange(at: caret)"))
        XCTAssertFalse(activeBody.contains("parseTableBlock"))
    }

    func testTableAfterHeadingKeepsTheHeadingDividerGap() throws {
        let source = "## Section Four\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let headingGlyphs = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: 0, length: 2), actualCharacterRange: nil
        )
        let headingMaxY = layoutManager.boundingRect(forGlyphRange: headingGlyphs, in: textContainer).maxY
            + textView.textContainerOrigin.y
        let grid = try XCTUnwrap(textView.blockImageGlyphDrawRects().first)

        // The grid must start clearly below the heading text, leaving room for
        // the heading divider rule and its spacing gap. Anchoring the image to
        // the carrier's oversized glyph bounding rect (the old bug) let it
        // balloon up to within a fraction of a point of the heading text,
        // painting over the divider and collapsing the gap.
        XCTAssertGreaterThan(
            grid.rect.minY - headingMaxY,
            8,
            "a table immediately after a heading must not overlap the heading divider/spacing gap"
        )
    }

    func testDisplayRowMapsToSourceRowSkippingSeparator() {
        XCTAssertEqual(MarkdownTableEditor.sourceRowIndex(forDisplayRow: 0), 0, "header")
        XCTAssertEqual(MarkdownTableEditor.sourceRowIndex(forDisplayRow: 1), 2, "first data row skips the separator")
        XCTAssertEqual(MarkdownTableEditor.sourceRowIndex(forDisplayRow: 2), 3)
    }

    func testStructuralCommandWhileEditingACellTargetsThatCell() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText("Intro.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\nAfter.")
        textView.setSelectedRange(NSRange(location: 0, length: 0)) // caret OUTSIDE the table
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let lm = try XCTUnwrap(textView.layoutManager)
        let tc = try XCTUnwrap(textView.textContainer)
        lm.ensureLayout(for: tc)

        // Open the header's second cell ("B", column 1) in the rendered grid.
        let grid = try XCTUnwrap(textView.blockImageGlyphDrawRects().first)
        let point = NSPoint(x: grid.rect.maxX - 20, y: grid.rect.minY + 10)
        let context = try XCTUnwrap(textView.tableCellEditContext(at: point))
        XCTAssertEqual(context.column, 1, "precondition: clicked the second column")
        XCTAssertTrue(textView.handleTableCellClick(at: point))
        let installed = expectation(description: "cell field installed")
        DispatchQueue.main.async { installed.fulfill() }
        wait(for: [installed], timeout: 10)
        XCTAssertNotNil(textView.activeTableCellField, "the cell editor opened")

        // Insert a column to the LEFT of the active cell (column 1). Routing to
        // the caret (location 0) would instead insert at column 0.
        editor.container.insertTableColumnLeft()

        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: textView.string,
            cursorLocation: (textView.string as NSString).range(of: "| A").location
        ))
        XCTAssertEqual(
            table.cells[0],
            ["A", "", "B"],
            "the new empty column lands between A and B, i.e. at the active cell's column"
        )
    }

    func testCellCursorLocationRoundTripsThroughTheForwardMapping() throws {
        let text = "| Name | Score |\n|:-----|------:|\n| Alpha | 10 |\n| Beta | 200 |"
        // Every real cell (skipping the separator row) must map to a source
        // location that the forward parser resolves back to the same row/column.
        for (row, column) in [(0, 0), (0, 1), (2, 0), (2, 1), (3, 0), (3, 1)] {
            let location = try XCTUnwrap(
                MarkdownTableEditor.cellCursorLocation(text: text, containing: 0, row: row, column: column),
                "no location for (\(row), \(column))"
            )
            let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(text: text, cursorLocation: location))
            XCTAssertEqual(table.rowIndex, row, "row round-trip for (\(row), \(column))")
            XCTAssertEqual(table.columnIndex, column, "column round-trip for (\(row), \(column))")
        }
    }

    func testCellCursorLocationLandsInsideTheCellText() throws {
        let text = "| Name | Score |\n|:-----|------:|\n| Alpha | 10 |\n| Beta | 200 |"
        let location = try XCTUnwrap(
            MarkdownTableEditor.cellCursorLocation(text: text, containing: 0, row: 2, column: 1)
        )
        // Row 2 column 1 is "10"; the location should sit at its first character.
        let ns = text as NSString
        XCTAssertEqual(ns.substring(with: NSRange(location: location, length: 2)), "10")
    }

    func testClickOnHeaderCellResolvesToSourceCell() throws {
        let textView = try laidOutEditor(caretOutsideTable: true)
        let grid = try XCTUnwrap(textView.blockImageGlyphDrawRects().first)
        // Top-left of the grid is the header's first cell.
        let point = NSPoint(x: grid.rect.minX + 12, y: grid.rect.minY + 12)
        let context = try XCTUnwrap(textView.tableCellEditContext(at: point))
        XCTAssertEqual(context.sourceRow, 0)
        XCTAssertEqual(context.column, 0)
        XCTAssertEqual(context.initialText, "Name")
        XCTAssertTrue(
            grid.rect.contains(NSPoint(x: context.cellFrame.midX, y: context.cellFrame.midY)),
            "the resolved cell frame sits within the drawn grid"
        )
    }

    func testCommittingACellEditRewritesOnlyThatCell() throws {
        let textView = try laidOutEditor(caretOutsideTable: true)
        let carrier = (textView.string as NSString).range(of: "| Name").location
        textView.applyTableCellEdit(carrierLocation: carrier, sourceRow: 0, column: 0, newText: "Player")

        XCTAssertTrue(textView.string.contains("Player"), "the header cell now reads Player")
        XCTAssertFalse(textView.string.contains("| Name |"), "the old header text is gone")
        XCTAssertTrue(textView.string.contains("Alpha"), "data rows are untouched")
        XCTAssertTrue(textView.string.contains("200"))

        // The caret lands outside the table so the grid stays rendered instead
        // of revealing source.
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(text: textView.string, cursorLocation: carrier))
        let caret = textView.selectedRange().location
        XCTAssertFalse(NSLocationInRange(caret, table.blockRange), "caret should be outside the rewritten table block")
    }

    func testClearingTheOnlyHeaderCellKeepsItsGridAndReopensTheSameCell() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        func headerHeight() throws -> CGFloat {
            let grid = try XCTUnwrap(view.textStorage?.attribute(
                .hiMarkdownBlockImageGlyph,
                at: 0,
                effectiveRange: nil
            ) as? MarkdownBlockImageGlyph)
            return try XCTUnwrap(grid.tableLayout?.rowHeights.first)
        }
        container.updateText("| Name | |\n|---|---|\n| Example | Ready |")
        let header = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 0, displayColumn: 0))
        let heightBefore = try headerHeight()
        XCTAssertTrue(view.handleTableCellClick(at: NSPoint(x: header.cellFrame.midX, y: header.cellFrame.midY)))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.selectAll(nil)
        input.insertText("", replacementRange: input.selectedRange())
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

        XCTAssertEqual(view.blockImageGlyphDrawRects().count, 1)
        let newHeader = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 0, displayColumn: 0))
        XCTAssertTrue(newHeader.isHeader)
        XCTAssertEqual(newHeader.initialText, "")
        let body = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertEqual(body.initialText, "Example")
        XCTAssertEqual(try headerHeight(), heightBefore, accuracy: 1)
    }

    func testRaggedHeaderlessGridExposesTheColumnsDeclaredByItsSeparator() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.updateText("|---|:---|\n| |")

        let empty = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 0, displayColumn: 1))
        XCTAssertEqual(empty.columnCount, 2)
        XCTAssertEqual(empty.initialText, "")
        view.applyTableCellEdit(carrierLocation: 0, sourceRow: empty.sourceRow, column: 1, newText: "Filled")

        let filled = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 0, displayColumn: 1))
        XCTAssertEqual(filled.columnCount, 2)
        XCTAssertEqual(filled.initialText, "Filled")
        XCTAssertTrue(view.string.hasPrefix("|---|:---|\n"))
    }

    func testClickingAnotherCellAfterAMultilineEditUsesItsNewFrameAndSourceOffset() async throws {
        let second = "| Label | Value |\n| --- | --- |\n| Other | Keep |"
        let source = "Intro.\n\n" + table + "\n\n" + second + "\n\nAfter."
        let firstCarrier = (source as NSString).range(of: table).location
        for targetTable in [table, second] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.updateText(source)
            host.container.applyMarkdownRendering(preservingSelection: true)
            host.window.layoutIfNeeded()
            // Let the first in-window layout settle before synthesizing clicks.
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            host.container.forceVisibleTextLayout()
            let start = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: firstCarrier,
                displayRow: 1,
                displayColumn: 0
            ))
            XCTAssertTrue(view.handleTableCellClick(at: NSPoint(x: start.cellFrame.midX, y: start.cellFrame.midY)))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            let field = try XCTUnwrap(view.activeTableCellField)
            let draft = targetTable == table ? "Alpha\n路线" : "Alpha" + String(repeating: "\n路线", count: 24)
            field.stringValue = draft
            let carrier = (source as NSString).range(of: targetTable).location
            let row = targetTable == table ? 2 : 1
            let target = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: carrier,
                displayRow: row,
                displayColumn: 0
            ))
            XCTAssertTrue(view.handleTableCellClick(at: NSPoint(
                x: target.cellFrame.minX + 4,
                y: target.cellFrame.midY
            )))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            // AppKit may reconcile its scroll-view frame on the first display
            // pass after focus changes. Compare both frames after that pass.
            host.window.layoutIfNeeded()
            host.container.forceVisibleTextLayout()
            host.container.applyMarkdownRendering(preservingSelection: true)
            let next = try XCTUnwrap(view.activeTableCellField)
            let updatedCarrier = targetTable == table
                ? firstCarrier
                : (view.string as NSString).range(of: second).location
            let updated = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: updatedCarrier,
                displayRow: row,
                displayColumn: 0
            ))
            XCTAssertEqual(next.frame, updated.cellFrame)
            XCTAssertEqual(next.editContext?.carrierLocation, updatedCarrier)
            XCTAssertEqual(next.stringValue, target.initialText)
            XCTAssertTrue(
                view.visibleRect.intersects(next.frame),
                "the clicked cell stays reachable after the previous row grows"
            )
            next.stringValue = "Edited"
            view.dismissTableCellEditor(commit: true)
            let saved = source.replacingOccurrences(
                of: "Alpha",
                with: draft.replacingOccurrences(of: "\n", with: "<br>")
            )
            .replacingOccurrences(of: target.initialText, with: "Edited")
            XCTAssertEqual(view.string, saved)
        }
    }

    func testEditingUndoingAndSavingABorderlessTablePreservesOriginalFileBytes() async throws {
        let source = "Intro\r\n\r\n姓名|状态\r\n:---|---:\n𠀀👩🏽‍💻 cafe\u{301}\\|备注|  old<BR />note  \r\n\r\nAfter"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        let bom = Data([0xEF, 0xBB, 0xBF])
        try (bom + Data(source.utf8)).write(to: url)
        let files = MarkdownFileService()
        var document = try files.load(url)
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.updateText(document.text)
        host.container.applyMarkdownRendering(preservingSelection: true)
        let carrier = (source as NSString).range(of: "姓名").location
        let context = try XCTUnwrap(view.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))
        XCTAssertTrue(view.handleTableCellClick(at: NSPoint(x: context.cellFrame.midX, y: context.cellFrame.midY)))
        // The field takes focus on the main queue after the click completes.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        let field = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(field.stringValue, "old\nnote")
        field.stringValue = "完成\nnote"
        view.dismissTableCellEditor(commit: true)
        let expected = source.replacingOccurrences(of: "old", with: "完成")
        XCTAssertEqual(Data(view.string.utf8), Data(expected.utf8))
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(Data(view.string.utf8), Data(source.utf8))
        XCTAssertEqual(view.selectedRange().length, 0, "Typing after undo must not overwrite a table row")
        undo.redo()
        XCTAssertEqual(view.selectedRange().length, 0)
        document.text = view.string
        try files.save(&document, to: url)
        XCTAssertEqual(try Data(contentsOf: url), bom + Data(expected.utf8))
    }

    func testCommittingACellEditKeepsGridRenderedForTheNextClick() throws {
        let textView = try laidOutEditor(caretOutsideTable: true)
        let carrier = (textView.string as NSString).range(of: "| Name").location
        textView.applyTableCellEdit(carrierLocation: carrier, sourceRow: 0, column: 0, newText: "Player")

        // The commit invalidates the old grid glyph.
        // The synchronous re-render must reinstall it immediately; otherwise an
        // immediately following click on another cell finds no glyph, falls
        // through to a default caret inside the table, and the grid collapses to
        // raw pipe source.
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let grid = try XCTUnwrap(
            textView.blockImageGlyphDrawRects().first,
            "the table grid glyph must be reinstalled synchronously after a cell commit"
        )
        let otherCell = NSPoint(x: grid.rect.minX + 12, y: grid.rect.maxY - 12)
        XCTAssertNotNil(
            textView.tableCellEditContext(at: otherCell),
            "a click on another cell must still resolve to the table, not fall through to raw source"
        )
    }

    func testTabPastLastCellAppendsARowAndKeepsTheGrid() throws {
        let textView = try laidOutEditor(caretOutsideTable: true)
        let carrier = (textView.string as NSString).range(of: "| Name").location
        // The bottom-right display cell (display row 2 = the "Beta/200" data row).
        let lastCell = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 2,
            displayColumn: 1
        ))
        let field = MarkdownTableCellField(frame: lastCell.cellFrame)
        field.configure(host: textView, context: lastCell)
        textView.addSubview(field)

        let rowsBefore = textView.string.split(separator: "\n").filter { $0.contains("|") }.count
        textView.navigateTableCellEditor(.forward)

        let rowsAfter = textView.string.split(separator: "\n").filter { $0.contains("|") }.count
        XCTAssertEqual(rowsAfter, rowsBefore + 1, "Tab past the last cell appends one new table row")

        // The table still parses (the appended row is well-formed) and the grid
        // stays rendered rather than reverting to source.
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(text: textView.string, cursorLocation: carrier))
        XCTAssertEqual(table.cells.count, 5, "header + separator + 3 data rows after the append")
        XCTAssertEqual(table.cells.last, ["", ""], "the appended row is empty across both columns")
    }

    func testArrowDownPastTheLastRowKeepsTheEditorOpen() throws {
        let textView = try laidOutEditor(caretOutsideTable: true)
        let carrier = (textView.string as NSString).range(of: "| Name").location
        // Bottom-right display cell (display row 2 = the last data row).
        let lastCell = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 2,
            displayColumn: 1
        ))
        let field = MarkdownTableCellField(frame: lastCell.cellFrame)
        field.configure(host: textView, context: lastCell)
        textView.addSubview(field)

        // Arrow-down from the last row is at the grid's bottom edge: it stops there
        // (the editor stays open, the source is untouched) rather than moving off.
        let before = textView.string
        textView.navigateTableCellEditorToRow(TableCellVerticalArrival(column: nil, forward: true))
        XCTAssertNotNil(textView.activeTableCellField, "arrow-down at the bottom edge keeps the cell editor open")
        XCTAssertEqual(textView.string, before, "no movement means no edit to the source")
    }

    func testTabNavigationWrapsAcrossRowsAndStopsAtEnd() {
        // 3 display rows (header + 2 data), 2 columns.
        func ctx(_ row: Int, _ col: Int) -> TableCellEditContext {
            TableCellEditContext(
                carrierLocation: 0,
                sourceRow: 0,
                column: col,
                displayRow: row,
                columnCount: 2,
                displayRowCount: 3,
                cellFrame: .zero,
                initialText: "",
                cellScale: 1,
                isHeader: row == 0,
                alignment: .left
            )
        }
        XCTAssertEqual(ctx(0, 0).adjacentCell(.forward).map { [$0.displayRow, $0.displayColumn] }, [0, 1])
        XCTAssertEqual(
            ctx(0, 1).adjacentCell(.forward).map { [$0.displayRow, $0.displayColumn] },
            [1, 0],
            "wraps to next row"
        )
        XCTAssertNil(ctx(2, 1).adjacentCell(.forward), "no neighbor past the last cell")

        XCTAssertEqual(ctx(0, 1).adjacentCell(.backward).map { [$0.displayRow, $0.displayColumn] }, [0, 0])
        XCTAssertEqual(
            ctx(1, 0).adjacentCell(.backward).map { [$0.displayRow, $0.displayColumn] },
            [0, 1],
            "wraps to prior row's last column"
        )
        XCTAssertNil(ctx(0, 0).adjacentCell(.backward), "no neighbor before the first cell")
    }

    func testMakeContextForSpecificCellResolvesTextAndRow() throws {
        let textView = try laidOutEditor(caretOutsideTable: true)
        let carrier = (textView.string as NSString).range(of: "| Name").location
        // Display row 1 = first data row [Alpha, 10]; column 1 = "10".
        let context = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))
        XCTAssertEqual(context.sourceRow, 2, "display row 1 maps past the separator to source row 2")
        XCTAssertEqual(context.column, 1)
        XCTAssertEqual(context.initialText, "10")
        XCTAssertEqual(context.columnCount, 2)
        XCTAssertEqual(context.displayRowCount, 3)
    }

    func testMakeContextResolvesColumnAlignmentFromTheSeparatorRow() throws {
        // The fixture table's separator (`|:-----|------:|`) marks Name left,
        // Score right. The field's text alignment must match the grid image's
        // (MarkdownTableImageRenderer's own mapping) or the text visibly jumps
        // to the left the instant the in-place editor opens over a non-left
        // cell.
        let textView = try laidOutEditor(caretOutsideTable: true)
        let carrier = (textView.string as NSString).range(of: "| Name").location
        let nameColumn = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 0
        ))
        let scoreColumn = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))
        XCTAssertEqual(nameColumn.alignment, .left)
        XCTAssertEqual(scoreColumn.alignment, .right)
    }

    func testMakeContextResolvesCenterColumnAlignment() throws {
        let source = "Intro paragraph.\n\n| Name | Mid |\n|:-----|:---:|\n| Alpha | X |\n\nAfter."
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let carrier = (source as NSString).range(of: "| Name").location
        let context = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))
        XCTAssertEqual(context.alignment, .center)
    }

    func testMakeContextForMissingTrailingCellKeepsTheRenderedBlankCellEditable() throws {
        let source = "Intro paragraph.\n\n| Name | Score |\n|:-----|------:|\n| Alpha |\n\nAfter."
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let carrier = (source as NSString).range(of: "| Name").location
        let context = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))

        XCTAssertEqual(context.sourceRow, 2)
        XCTAssertEqual(context.column, 1)
        XCTAssertEqual(context.initialText, "")
        XCTAssertGreaterThan(context.cellFrame.width, 0)
    }

    func testCaretInsideTableStillRendersGridGlyph() throws {
        // Frozen-presentation: a caret inside the table does not reveal source.
        // The grid glyph stays, so a click resolves to a cell to edit in place.
        let textView = try laidOutEditor(caretOutsideTable: false)
        XCTAssertFalse(textView.blockImageGlyphDrawRects().isEmpty)
    }

    func testCommittingACellEditPreservesTheScrollOrigin() throws {
        // The post-commit caret lands just before the table block, not where the
        // user is looking. `apply` must hold the scroll origin so committing a
        // cell low in a long document doesn't yank the viewport.
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+TableCellEditing.swift")
        let applyStart = try XCTUnwrap(source.range(of: "func applyTableCellEdit"))
        let visibleStart = try XCTUnwrap(source.range(of: "func visibleCaretLocationBeforeBlock"))
        let applyBody = source[applyStart.lowerBound..<visibleStart.lowerBound]
        XCTAssertTrue(
            applyBody.contains("preservesScrollOrigin: true"),
            "a cell commit must pin the scroll origin so the viewport doesn't jump"
        )
    }

    func testOpeningACellEditorPlacesACaretWithoutSelectingAllText() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        let context = TableCellEditContext(
            carrierLocation: 0,
            sourceRow: 2,
            column: 1,
            displayRow: 1,
            columnCount: 2,
            displayRowCount: 3,
            cellFrame: NSRect(x: 10, y: 20, width: 100, height: 30),
            initialText: "Score",
            cellScale: 1,
            isHeader: false,
            alignment: .left
        )
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: textView, context: context)
        textView.addSubview(field)
        editor.window.makeFirstResponder(field)

        // Default focus selects the whole cell text; placeCaret must replace that
        // with a zero-length caret (here at the text end for a nil focus point).
        field.placeCaret(forFocusPoint: nil, in: textView)
        let fieldEditor = try? XCTUnwrap(field.currentEditor() as? NSTextView)
        let selection = try? XCTUnwrap(fieldEditor).selectedRange()
        XCTAssertEqual(selection?.length, 0, "opening a cell must not select all of its text")
        XCTAssertEqual(
            selection?.location,
            (context.initialText as NSString).length,
            "with no click point the caret lands at the end of the cell text"
        )
    }

    func testCellEditorDrawsItsKeyboardFocusAndExposesAnAccessibilityLabel() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        let context = TableCellEditContext(
            carrierLocation: 0,
            sourceRow: 2,
            column: 1,
            displayRow: 1,
            columnCount: 2,
            displayRowCount: 3,
            cellFrame: NSRect(x: 10, y: 20, width: 100, height: 30),
            initialText: "10",
            cellScale: 1,
            isHeader: false,
            alignment: .left
        )
        let field = MarkdownTableCellField(frame: context.cellFrame)

        field.configure(host: textView, context: context)
        textView.addSubview(field)
        XCTAssertTrue(editor.window.makeFirstResponder(field))
        XCTAssertTrue(editor.window.firstResponder === field.currentEditor())
        XCTAssertEqual(field.accessibilityLabel(), "Edit table cell")

        let bitmap = try XCTUnwrap(field.bitmapImageRepForCachingDisplay(in: field.bounds))
        field.cacheDisplay(in: field.bounds, to: bitmap)
        let stroke = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: 0)?.usingColorSpace(.sRGB))
        let accent = try XCTUnwrap(editor.container.renderSettings.palette.color(.accent).usingColorSpace(.sRGB))
        let fill = try XCTUnwrap(
            bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?
                .usingColorSpace(.sRGB)
        )
        func colorDistance(from edge: NSColor, to color: NSColor) -> CGFloat {
            abs(edge.redComponent - color.redComponent) + abs(edge.greenComponent - color.greenComponent)
                + abs(edge.blueComponent - color.blueComponent)
        }
        XCTAssertLessThan(colorDistance(from: stroke, to: accent), colorDistance(from: stroke, to: fill))
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}

/// Interaction-matrix regressions: an open cell field across document
/// swaps, foreign storage mutations, and the close-path commit seam.
@MainActor
final class MarkdownTableCellFieldLifecycleTests: XCTestCase {
    private func makeEditorWithOpenField(text: String = "| A | B |\n| --- | --- |\n| 1 | 2 |")
        -> (window: NSWindow, container: MarkdownTextViewContainer, field: MarkdownTableCellField) {
        let container = MarkdownTextViewContainer()
        container.updateText(text)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = container.scrollView
        let field = MarkdownTableCellField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
        let context = TableCellEditContext(
            carrierLocation: 0, sourceRow: 0, column: 0, displayRow: 0,
            columnCount: 2, displayRowCount: 2,
            cellFrame: NSRect(x: 0, y: 0, width: 80, height: 20),
            initialText: "", cellScale: 1, isHeader: false, alignment: .left
        )
        field.configure(host: container.textView, context: context)
        container.textView.addSubview(field)
        window.makeFirstResponder(field)
        return (window, container, field)
    }

    func testDocumentSwapCancelsTheOpenFieldWithoutCommitting() {
        let (window, container, field) = makeEditorWithOpenField()
        field.stringValue = "stale"
        _ = window

        container.updateText("replacement document\n")

        XCTAssertNil(container.textView.activeTableCellField, "the swap closes the field")
        XCTAssertEqual(
            container.textView.string,
            "replacement document\n",
            "the stale cell text must not commit into the new document"
        )
    }

    func testForeignStorageEditDisarmsAndDismissesTheField() {
        let (window, container, field) = makeEditorWithOpenField()
        field.stringValue = "typed"
        _ = window

        // A mutation not originating from the field (Replace All, image
        // drop): apply an unrelated insertion at the document start.
        container.apply(
            replacementString: "intro\n\n",
            replacementRange: NSRange(location: 0, length: 0),
            selectedRangeAfterEdit: NSRange(location: 0, length: 0)
        )
        // The disarm is synchronous; removal lands next turn.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertNil(container.textView.activeTableCellField)
        XCTAssertFalse(
            container.textView.string.contains("typed"),
            "the stale field must not commit through shifted offsets"
        )
        XCTAssertTrue(container.textView.string.hasPrefix("intro"))
    }

    func testCommitPendingCellEditsNotificationCommitsTheField() {
        // makeEditorWithOpenField already focused the field; focusing again
        // would cycle endEditing and consume the one-shot commit.
        let (window, container, field) = makeEditorWithOpenField()
        _ = window
        field.stringValue = "saved"
        field.currentEditor()?.string = "saved"

        NotificationCenter.default.post(name: .commitHiMarkdownPendingEditorEdits, object: nil)

        XCTAssertNil(container.textView.activeTableCellField)
        XCTAssertTrue(
            container.textView.string.contains("| saved | B |"),
            "the pending cell text reaches the document before close decisions: \(container.textView.string)"
        )
    }

    func testFinishingOneWindowsTabLeavesOtherWindowsCellEditing() throws {
        let first = makeEditorWithOpenField()
        let second = makeEditorWithOpenField()
        let firstInput = try XCTUnwrap(first.field.currentEditor() as? NSTextView)
        firstInput.insertText("First window", replacementRange: firstInput.selectedRange())
        let secondInput = try XCTUnwrap(second.field.currentEditor() as? NSTextView)
        secondInput.insertText("Other draft", replacementRange: secondInput.selectedRange())

        NotificationCenter.default.post(name: .commitHiMarkdownPendingEditorEdits, object: first.window)

        XCTAssertNil(first.container.textView.activeTableCellField)
        XCTAssertTrue(first.container.textView.string.hasPrefix("| First window |"))
        XCTAssertTrue(second.container.textView.activeTableCellField === second.field)
        XCTAssertEqual(secondInput.string, "Other draft")
        XCTAssertTrue(second.container.textView.string.hasPrefix("| A |"))
    }
}

/// Drop-index redirection over concealed constructs, and grid-mode caret
/// parking after toolbar structural ops.
@MainActor
final class MarkdownConcealedBlockDropTests: XCTestCase {
    private func laidOutTableEditor() -> (container: MarkdownTextViewContainer, tableRange: NSRange) {
        let container = MarkdownTextViewContainer()
        let text = "Intro.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\nAfter."
        container.updateText(text)
        container.textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        container.textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let ns = text as NSString
        let start = ns.range(of: "| A").location
        let end = NSMaxRange(ns.range(of: "| 1 | 2 |\n"))
        return (container, NSRange(location: start, length: end - start))
    }

    func testDropIndexInsideFrozenTableRedirectsPastTheBlock() {
        let (container, tableRange) = laidOutTableEditor()
        let inside = tableRange.location + tableRange.length / 2
        let redirected = container.textView.dropIndexRedirectedPastConcealedBlock(inside)
        XCTAssertGreaterThanOrEqual(
            redirected,
            NSMaxRange(tableRange) - 1,
            "the drop lands past the table, not inside its source"
        )
    }

    func testDropIndexInPlainTextIsUntouched() {
        let (container, _) = laidOutTableEditor()
        XCTAssertEqual(container.textView.dropIndexRedirectedPastConcealedBlock(2), 2)
    }

    func testStructuralOpFromGridModeParksTheCaretOutsideTheTable() throws {
        let (container, _) = laidOutTableEditor()
        // Install a cell field (grid-edit mode), then run a toolbar op.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = container.scrollView
        let field = MarkdownTableCellField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
        let carrier = (container.textView.string as NSString).range(of: "| A").location
        field.configure(host: container.textView, context: TableCellEditContext(
            carrierLocation: carrier, sourceRow: 0, column: 0, displayRow: 0,
            columnCount: 2, displayRowCount: 2,
            cellFrame: NSRect(x: 0, y: 0, width: 80, height: 20),
            initialText: "A", cellScale: 1, isHeader: true, alignment: .left
        ))
        container.textView.addSubview(field)
        window.makeFirstResponder(field)

        container.insertTableRowBelow()

        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: container.textView.string,
            cursorLocation: (container.textView.string as NSString).range(of: "| A").location
        ))
        XCTAssertEqual(table.cells.count, 4, "a data row was inserted")
        let caret = container.textView.selectedRange().location
        XCTAssertFalse(
            NSLocationInRange(caret, table.blockRange),
            "the caret parks outside the table so the grid stays concealed"
        )
    }
}

/// The foreign-edit cancel must dismiss only the instance it disarmed:
/// Tab navigation replaces the field on a deferred turn, and an
/// unconditional queued dismissal would land after that open and kill the
/// fresh editor.
@MainActor
final class MarkdownCellNavigationSeamTests: XCTestCase {
    private func makeField(host: MarkdownTextView, carrier: Int, column: Int) -> MarkdownTableCellField {
        let field = MarkdownTableCellField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
        field.configure(host: host, context: TableCellEditContext(
            carrierLocation: carrier, sourceRow: 0, column: column, displayRow: 0,
            columnCount: 2, displayRowCount: 2,
            cellFrame: NSRect(x: 0, y: 0, width: 80, height: 20),
            initialText: "", cellScale: 1, isHeader: true, alignment: .left
        ))
        return field
    }

    func testQueuedCancelSparesAReplacementField() {
        let container = MarkdownTextViewContainer()
        container.updateText("| A | B |\n| --- | --- |\n| 1 | 2 |")
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = container.scrollView
        let carrier = 0

        // Field A open; a foreign edit disarms it and queues its dismissal.
        let fieldA = makeField(host: container.textView, carrier: carrier, column: 0)
        container.textView.addSubview(fieldA)
        window.makeFirstResponder(fieldA)
        container.apply(
            replacementString: "x",
            replacementRange: NSRange(location: container.textView.string.utf16.count, length: 0),
            selectedRangeAfterEdit: NSRange(location: 0, length: 0)
        )

        // Simulate Tab's replacement BEFORE the queued cancel drains: A goes,
        // B opens.
        container.textView.dismissTableCellEditor(commit: false)
        let fieldB = makeField(host: container.textView, carrier: carrier, column: 1)
        container.textView.addSubview(fieldB)
        window.makeFirstResponder(fieldB)

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(
            container.textView.activeTableCellField === fieldB,
            "the queued cancel targets only the disarmed instance; the replacement stays open"
        )
    }
}
