import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// A headerless pipe table — one whose first line is the delimiter row, with no
/// header line above it — is a lenient Markdown extension. In the editor it is a
/// frozen, in-place-editable grid drawn with no header band; on HTML export it
/// renders as a table with an empty header. Generated Markdown commonly emits
/// this shape. These tests pin that structural edits never write a header line
/// back to the source (it stays headerless byte-for-byte).
final class MarkdownHeaderlessTableTests: XCTestCase {
    private let source = """
    |---|---|---|
    | Text typed into an input | `action(type, value=data.X)` | Hardcoded string in BT |
    | Which item to pick from a group | `action(select, value=data.X)` on group selector | Fixed selector for one item |
    | How many times to click a button | `while_loop` + `extract` comparing `bb.*` to `data.*` | N hardcoded click nodes |
    | Which state to navigate to | `while_loop` + `extract` + condition | Fixed number of "next" clicks |
    | Whether to take a branch | `if` or `selector` with condition | Always/never executing |
    | Multiple items to process in order | `for_loop` over `data.*` list | Copy-pasted repeated nodes |
    """

    func testRendersAsTableWithEmptyHeader() {
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertTrue(html.contains("<table>"), "headerless table should render as <table>, got: \(html)")
        XCTAssertTrue(
            html.contains("<thead><tr><th></th><th></th><th></th></tr></thead>"),
            "expected three empty header cells, got: \(html)"
        )
    }

    func testRendersEveryDataRow() {
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertEqual(
            html.components(separatedBy: "<tr>").count - 1,
            7, // 1 header + 6 data
            "expected one header row and six data rows, got: \(html)"
        )
        XCTAssertTrue(html.contains("Hardcoded string in BT"))
        XCTAssertTrue(html.contains("Copy-pasted repeated nodes"))
        XCTAssertTrue(
            html.contains("<code spellcheck=\"false\">while_loop</code>"),
            "cell inline markdown should render"
        )
    }

    func testAlignmentCarriesFromDelimiter() {
        let aligned = """
        |:---|:---:|---:|
        | a | b | c |
        """
        let html = MarkdownHTMLExporter.htmlBody(from: aligned)
        XCTAssertTrue(html.contains("text-align:left"))
        XCTAssertTrue(html.contains("text-align:center"))
        XCTAssertTrue(html.contains("text-align:right"))
    }

    func testParserEmitsSeparatorThenDataRows() {
        let parsed = MarkdownParser().parse(source)
        let tableRows = parsed.blocks.filter {
            $0.kind == .tableSeparatorRow || $0.kind == .tableDataRow || $0.kind == .tableHeaderRow
        }
        XCTAssertEqual(
            tableRows.filter { $0.kind == .tableHeaderRow }.count,
            0,
            "headerless table has no header block"
        )
        XCTAssertEqual(tableRows.filter { $0.kind == .tableSeparatorRow }.count, 1)
        XCTAssertEqual(tableRows.filter { $0.kind == .tableDataRow }.count, 6)
    }

    func testEditorGridSynthesizesEmptyHeader() {
        // The grid path parses with allowHeaderless; cells[0] is the synthesized
        // empty header, cells[1] the separator, cells[2...] the data rows.
        let table = MarkdownTableEditor.parseTableBlock(
            text: source, cursorLocation: 0, allowHeaderless: true
        )
        XCTAssertNotNil(table)
        XCTAssertEqual(table?.cells.first, ["", "", ""])
        XCTAssertEqual(table?.cells.count, 8) // empty header + separator + 6 data
        XCTAssertEqual(table?.isHeaderless, true, "the block flags itself headerless")
    }

    func testHeaderlessRowIndexIsCellsRelative() {
        // With the caret on the first data row, `rowIndex` addresses `cells`
        // directly (accounting for the synthetic header) rather than the real
        // source line — so editing commands can index `cells[rowIndex]`.
        let ns = source as NSString
        let firstDataCaret = ns.range(of: "Text typed into an input").location
        let table = MarkdownTableEditor.parseTableBlock(
            text: source, cursorLocation: firstDataCaret, allowHeaderless: true
        )
        XCTAssertEqual(table?.rowIndex, 2, "first data row is cells[2] (synthetic header 0, separator 1)")
        XCTAssertEqual(table?.cells[table?.rowIndex ?? 0].first, "Text typed into an input")
    }

    func testEditingPathAcceptsHeaderlessTableWithAllowHeaderless() {
        // The editing calculators now pass allowHeaderless, so a headerless table
        // parses for in-place editing. The plain default still rejects it (the
        // model's headed contract), which the grid/dedup guards rely on.
        XCTAssertNil(MarkdownTableEditor.parseTableBlock(text: source, cursorLocation: 0))
        XCTAssertNotNil(MarkdownTableEditor.parseTableBlock(text: source, cursorLocation: 0, allowHeaderless: true))
    }

    // MARK: Editor grid plan

    func testGridPlanInstallsAttachmentOnSeparatorAndCoversDataRows() {
        let renderer = MarkdownAttributeRenderer()
        let parsed = renderer.parse(source)
        // Caret outside the table → concealed → grid built.
        let policy = MarkupVisibilityPolicy(activeRanges: [])
        let plan = renderer.tableGridPlan(
            blocks: parsed.blocks,
            source: source,
            visibilityPolicy: policy,
            restrictedTo: nil
        )

        let separator = parsed.blocks.first { $0.kind == .tableSeparatorRow }
        XCTAssertNotNil(separator)
        XCTAssertNotNil(
            plan.attachmentByHeaderLocation[separator!.sourceRange.location],
            "headerless separator should carry the grid attachment"
        )
        for dataRow in parsed.blocks where dataRow.kind == .tableDataRow {
            XCTAssertTrue(
                plan.coveredRowLocations.contains(dataRow.sourceRange.location),
                "each data row should be covered by the grid"
            )
        }
    }

    func testGridPlanDoesNotDoubleProcessHeadedTable() {
        // A standard headed table must anchor its grid only on the header row,
        // never also on the separator (the double-processing guard).
        let headed = """
        | A | B |
        | --- | --- |
        | 1 | 2 |
        """
        let renderer = MarkdownAttributeRenderer()
        let parsed = renderer.parse(headed)
        let plan = renderer.tableGridPlan(
            blocks: parsed.blocks,
            source: headed,
            visibilityPolicy: MarkupVisibilityPolicy(activeRanges: []),
            restrictedTo: nil
        )
        XCTAssertEqual(plan.attachmentByHeaderLocation.count, 1, "exactly one grid anchor for a headed table")
        let header = parsed.blocks.first { $0.kind == .tableHeaderRow }
        XCTAssertNotNil(plan.attachmentByHeaderLocation[header!.sourceRange.location])
    }

    // MARK: Structural edits keep the table headerless

    /// A two-column, two-row headerless table used by the structural-edit round
    /// trips below. All fixtures are table-only so `cursorLocation: 0` (the
    /// separator line) parses the whole table.
    private let smallHeaderless = "|---|---|\n| a | b |\n| c | d |"

    private func applied(_ edit: MarkdownBlockEdit, to text: String) -> String {
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return mutable as String
    }

    private func caret(_ needle: String, in text: String) -> NSRange {
        NSRange(location: (text as NSString).range(of: needle).location, length: 0)
    }

    /// The critical source-fidelity property: after an edit the first line of the
    /// table is still a separator (a headerless parse must synthesize a header),
    /// and a headed parse fails — no header line was silently written to the file.
    private func assertStillHeaderless(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(
            MarkdownTableEditor.parseTableBlock(text: text, cursorLocation: 0),
            "a real header line was silently added: \(text)", file: file, line: line
        )
        let table = MarkdownTableEditor.parseTableBlock(text: text, cursorLocation: 0, allowHeaderless: true)
        XCTAssertEqual(table?.isHeaderless, true, "table is no longer headerless: \(text)", file: file, line: line)
    }

    func testSetCellTextEditRewritesOnlyThatCellAndStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.setCellTextEdit(
            text: smallHeaderless, selectedRange: caret("a", in: smallHeaderless),
            row: 2, column: 0, newText: "X"
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["X", "b"], "only the target cell changed")
        XCTAssertEqual(table.cells[3], ["c", "d"], "other data row untouched")
    }

    func testInsertRowBelowStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.insertRowEdit(
            text: smallHeaderless, selectedRange: caret("a", in: smallHeaderless), below: true
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells.count, 5, "synthetic header + separator + 3 data rows")
        XCTAssertEqual(table.cells[3], ["", ""], "an empty data row was inserted after the first")
    }

    func testDeleteRowStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.deleteRowEdit(
            text: smallHeaderless, selectedRange: caret("c", in: smallHeaderless)
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells.count, 3, "one data row remains")
        XCTAssertEqual(table.cells[2], ["a", "b"])
    }

    func testDeleteLastDataRowOfHeaderlessTableIsRefused() {
        // A headerless table's minimum form is separator + one data row; deleting
        // the only data row would leave a bare separator that no longer parses as
        // a table, so the command no-ops.
        let oneRow = "|---|---|\n| a | b |"
        XCTAssertNil(MarkdownTableEditor.deleteRowEdit(
            text: oneRow, selectedRange: caret("a", in: oneRow)
        ), "deleting the only data row of a headerless table is refused")
    }

    func testInsertColumnStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.insertColumnEdit(
            text: smallHeaderless, selectedRange: caret("a", in: smallHeaderless), after: true
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["a", "", "b"], "an empty column landed after column 0")
        XCTAssertEqual(table.cells[1].count, 3, "the separator grew to three columns")
    }

    func testDeleteColumnStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.deleteColumnEdit(
            text: smallHeaderless, selectedRange: caret("b", in: smallHeaderless)
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["a"], "column 1 removed")
        XCTAssertEqual(table.cells[3], ["c"])
    }

    func testSetAndClearColumnAlignmentStayHeaderless() throws {
        let centered = try XCTUnwrap(MarkdownTableEditor.setColumnAlignmentEdit(
            text: smallHeaderless, selectedRange: caret("a", in: smallHeaderless), alignment: .center
        ))
        let centeredText = applied(centered, to: smallHeaderless)
        assertStillHeaderless(centeredText)
        let centeredTable = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: centeredText,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(centeredTable.cells[1][0], ":---:", "column 0 separator carries the center marker")

        let cleared = try XCTUnwrap(MarkdownTableEditor.setColumnAlignmentEdit(
            text: centeredText, selectedRange: caret("a", in: centeredText), alignment: .none
        ))
        let clearedText = applied(cleared, to: centeredText)
        assertStillHeaderless(clearedText)
        let clearedTable = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: clearedText,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(clearedTable.cells[1][0], "---", "alignment cleared back to plain dashes")
    }

    func testMoveRowStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.moveRowEdit(
            text: smallHeaderless, selectedRange: caret("a", in: smallHeaderless), up: false
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["c", "d"], "the two data rows swapped")
        XCTAssertEqual(table.cells[3], ["a", "b"])
    }

    func testMoveColumnStaysHeaderless() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.moveColumnEdit(
            text: smallHeaderless, selectedRange: caret("a", in: smallHeaderless), towardFirst: false
        ))
        let result = applied(edit, to: smallHeaderless)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["b", "a"], "columns swapped in every data row")
        XCTAssertEqual(table.cells[3], ["d", "c"])
    }

    func testSortRowsStaysHeaderless() throws {
        let unsorted = "|---|---|\n| b | 2 |\n| a | 1 |"
        let edit = try XCTUnwrap(MarkdownTableEditor.sortRowsEdit(
            text: unsorted, selectedRange: caret("b", in: unsorted), ascending: true
        ))
        let result = applied(edit, to: unsorted)
        assertStillHeaderless(result)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["a", "1"], "rows sorted ascending by column 0")
        XCTAssertEqual(table.cells[3], ["b", "2"])

        let descEdit = try XCTUnwrap(MarkdownTableEditor.sortRowsEdit(
            text: result, selectedRange: caret("a", in: result), ascending: false
        ))
        let descText = applied(descEdit, to: result)
        assertStillHeaderless(descText)
        let descTable = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: descText,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(descTable.cells[2], ["b", "2"], "descending sort reverses the order")
    }

    func testReflowStaysHeaderlessAndPadsColumns() throws {
        let ragged = "|---|---|\n| aaa | b |\n| c | dddd |"
        let edit = try XCTUnwrap(MarkdownTableEditor.reflowEdit(
            text: ragged, selectedRange: caret("aaa", in: ragged)
        ))
        let result = applied(edit, to: ragged)
        assertStillHeaderless(result)
        let firstLine = result.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        XCTAssertTrue(firstLine.contains("---"), "the reflowed first line is a padded separator, not a header")
        XCTAssertFalse(firstLine.contains("aaa"), "no data leaked into a synthesized header line")
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: result,
            cursorLocation: 0,
            allowHeaderless: true
        ))
        XCTAssertEqual(table.cells[2], ["aaa", "b"], "cell content round-trips byte-correctly")
        XCTAssertEqual(table.cells[3], ["c", "dddd"])
    }
}

/// In-editor interaction for a headerless table: it is a frozen grid whose data
/// cells are clicked and Tab-navigated in place, never reverting to raw pipe
/// source. Regression cover for the report that clicking a headerless table
/// snapped the whole table into raw pipe-source display.
@MainActor
final class MarkdownHeaderlessTableEditingTests: XCTestCase {
    // First line is the delimiter row — a headerless table with two data rows.
    private let table = "|:-----|------:|\n| Alpha | 10 |\n| Beta | 200 |"

    private func laidOutEditor() throws -> MarkdownTextView {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: 0, length: 0)) // caret outside the table
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        return textView
    }

    private func inTableLocation(_ needle: String, in textView: MarkdownTextView) -> Int {
        (textView.string as NSString).range(of: needle).location
    }

    func testClickingAHeaderlessDataCellOpensInPlaceEditorNotSourceReveal() throws {
        let textView = try laidOutEditor()
        let grid = try XCTUnwrap(
            textView.blockImageGlyphDrawRects().first,
            "the headerless table renders as a frozen grid"
        )
        // Top-left of a headerless grid is the FIRST DATA cell (no header band).
        let point = NSPoint(x: grid.rect.minX + 12, y: grid.rect.minY + 12)
        let context = try XCTUnwrap(
            textView.tableCellEditContext(at: point),
            "clicking a headerless grid must resolve to a cell, not fall through to raw source"
        )
        XCTAssertEqual(context.sourceRow, 2, "display row 0 maps to the first data row (cells[2])")
        XCTAssertFalse(context.isHeader, "a headerless grid has no header cell")
        XCTAssertEqual(context.initialText, "Alpha")
        XCTAssertTrue(textView.handleTableCellClick(at: point), "the click was handled as a cell edit")
    }

    func testClickingHeaderlessCellNeverPlacesBareCaretInRawSource() throws {
        // The exact user complaint: clicking a headerless table snapped it into
        // raw pipe source. Every click across the grid must resolve to a cell.
        let textView = try laidOutEditor()
        let grid = try XCTUnwrap(textView.blockImageGlyphDrawRects().first)
        for fraction in [0.2, 0.5, 0.8] as [CGFloat] {
            let point = NSPoint(
                x: grid.rect.minX + grid.rect.width * fraction,
                y: grid.rect.minY + grid.rect.height * fraction
            )
            XCTAssertNotNil(
                textView.tableCellEditContext(at: point),
                "a click inside the headerless grid must resolve to a cell, never a bare caret in pipe source"
            )
        }
    }

    func testCommittingAHeaderlessCellKeepsGridFrozenAndSourceHeaderless() throws {
        let textView = try laidOutEditor()
        let inTable = inTableLocation("Alpha", in: textView)
        textView.applyTableCellEdit(carrierLocation: inTable, sourceRow: 2, column: 0, newText: "Gamma")

        XCTAssertTrue(textView.string.contains("Gamma"), "the edited cell now reads Gamma")
        XCTAssertFalse(textView.string.contains("Alpha"), "the old cell text is gone")
        XCTAssertTrue(textView.string.contains("Beta"), "the other data row is untouched")

        // Source stays headerless: a headed parse fails, a headerless parse holds.
        let probe = inTableLocation("Gamma", in: textView)
        XCTAssertNil(
            MarkdownTableEditor.parseTableBlock(text: textView.string, cursorLocation: probe),
            "no header line was silently added"
        )
        let parsed = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: textView.string,
            cursorLocation: probe,
            allowHeaderless: true
        ))
        XCTAssertTrue(parsed.isHeaderless)

        // The grid is re-installed synchronously so the next click resolves.
        let lm = try XCTUnwrap(textView.layoutManager)
        let tc = try XCTUnwrap(textView.textContainer)
        lm.ensureLayout(for: tc)
        XCTAssertFalse(
            textView.blockImageGlyphDrawRects().isEmpty,
            "the grid stays frozen after a headerless cell commit"
        )
    }

    func testTabPastLastCellAppendsARowAndStaysHeaderless() throws {
        let textView = try laidOutEditor()
        let carrier = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: textView.string, cursorLocation: inTableLocation("Alpha", in: textView), allowHeaderless: true
        )).blockRange.location
        // Two data rows → display rows 0 and 1; the last cell is (1, 1).
        let lastCell = try XCTUnwrap(textView.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))
        XCTAssertEqual(lastCell.displayRowCount, 2, "a headerless grid shows only its data rows")
        let field = MarkdownTableCellField(frame: lastCell.cellFrame)
        field.configure(host: textView, context: lastCell)
        textView.addSubview(field)

        let rowsBefore = textView.string.split(separator: "\n").filter { $0.contains("|") }.count
        textView.navigateTableCellEditor(.forward)
        let rowsAfter = textView.string.split(separator: "\n").filter { $0.contains("|") }.count
        XCTAssertEqual(rowsAfter, rowsBefore + 1, "Tab past the last cell appends one new table row")

        let probe = inTableLocation("Beta", in: textView)
        XCTAssertNil(
            MarkdownTableEditor.parseTableBlock(text: textView.string, cursorLocation: probe),
            "the appended row did not turn the table headed"
        )
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: textView.string,
            cursorLocation: probe,
            allowHeaderless: true
        ))
        XCTAssertTrue(table.isHeaderless)
        XCTAssertEqual(table.cells.count, 5, "synthetic header + separator + 3 data rows after the append")
        XCTAssertEqual(table.cells.last, ["", ""], "the appended row is empty across both columns")
    }

    func testCaretInsideAHeaderlessTableKeepsTheGridFrozen() throws {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        // Caret strictly inside the table (in the first data cell).
        textView.setSelectedRange(NSRange(location: (source as NSString).range(of: "Alpha").location, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let lm = try XCTUnwrap(textView.layoutManager)
        let tc = try XCTUnwrap(textView.textContainer)
        lm.ensureLayout(for: tc)
        XCTAssertFalse(
            textView.blockImageGlyphDrawRects().isEmpty,
            "a caret inside a headerless table does not reveal pipe source"
        )
        XCTAssertEqual(textView.string, source, "source fidelity preserved")
    }
}
