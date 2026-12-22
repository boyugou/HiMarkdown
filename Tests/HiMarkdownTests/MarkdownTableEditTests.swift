import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTableEditTests: XCTestCase {
    // MARK: - Tab forward navigation

    func testTabMovesToNextCellInTableRow() {
        // Cursor after first `|`
        let source = "| A | B | C |"
        let selectedRange = NSRange(location: 2, length: 0)  // after "| "

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: false
        )

        guard case .moveCursor(let newRange) = result else {
            XCTFail("Expected moveCursor")
            return
        }
        // Second cell starts after "| A | " — at offset 6
        XCTAssertEqual(newRange.location, 6)
    }

    func testTabSkipsEscapedPipeWithinCell() {
        // First cell content is `A\|B` (a literal pipe). Tab from inside it must
        // jump to the SECOND cell (`C`), not stop at the escaped pipe.
        let source = "| A\\|B | C |"
        // chars: |(0) ' '(1) A(2) \(3) |(4 escaped) B(5) ' '(6) |(7) ' '(8) C(9)
        let selectedRange = NSRange(location: 2, length: 0)  // on "A"
        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: false
        )
        guard case .moveCursor(let newRange) = result else {
            XCTFail("Expected moveCursor")
            return
        }
        XCTAssertEqual(newRange.location, 9, "Tab should skip the escaped pipe and land on the second cell")
    }

    func testTabFromLastCellAppendsNewRow() {
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        // Cursor after the last `|` on last data row
        let selectedRange = NSRange(location: source.count, length: 0)

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: false
        )

        guard case .insertEdit(let edit) = result else {
            XCTFail("Expected insertEdit, got \(String(describing: result))")
            return
        }
        XCTAssertTrue(edit.replacementString.hasPrefix("\n"))
        XCTAssertTrue(edit.replacementString.contains("|"))
    }

    func testTabFromLastCellAppendsNewRowUsingCRLF() {
        let source = "| A | B |\r\n| --- | --- |\r\n| C | D |"
        let selectedRange = NSRange(location: (source as NSString).length, length: 0)

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: false
        )

        guard case .insertEdit(let edit) = result else {
            XCTFail("Expected insertEdit, got \(String(describing: result))")
            return
        }
        XCTAssertTrue(edit.replacementString.hasPrefix("\r\n"))
        XCTAssertFalse(edit.replacementString.hasPrefix("\n"))

        // The caret must land at the first cell's content, just past "| ". The
        // offset is a UTF-16 count, so the CRLF newline must contribute 2, not
        // 1 (its Character count) — otherwise the caret lands one unit short.
        let edited = (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        let caret = edit.selectedRangeAfterEdit.location
        XCTAssertEqual((edited as NSString).substring(with: NSRange(location: caret - 2, length: 2)), "| ")
    }

    func testTabDoesNotTriggerOutsideTableRow() {
        let source = "Just a paragraph"
        let selectedRange = NSRange(location: 5, length: 0)

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: false
        )

        XCTAssertNil(result)
    }

    func testTabNavigationRejectsNegativeSelectionLocation() {
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        let result = MarkdownTableEditor.tabNavigation(
            text: source,
            selectedRange: NSRange(location: -1, length: 0),
            isBackward: false
        )

        XCTAssertNil(result)
    }

    // MARK: - Shift-Tab backward navigation

    func testShiftTabMovesToPreviousCellInTableRow() {
        let source = "| A | B | C |"
        // Cursor in third cell (offset 10)
        let selectedRange = NSRange(location: 10, length: 0)

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: true
        )

        guard case .moveCursor(let newRange) = result else {
            XCTFail("Expected moveCursor")
            return
        }
        // Previous cell content starts after offset 1 (first `|`) + space
        XCTAssertLessThan(newRange.location, 10)
    }

    func testShiftTabAtFirstCellReturnsNil() {
        let source = "| A | B |"
        // Cursor at the very start of the first cell content (offset 2)
        let selectedRange = NSRange(location: 2, length: 0)

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: true
        )

        XCTAssertNil(result)
    }

    // MARK: - New row structure

    func testAppendedRowHasCorrectColumnCount() {
        let source = "| A | B | C |\n| - | - | - |\n| 1 | 2 | 3 |"
        let selectedRange = NSRange(location: source.count, length: 0)

        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: selectedRange, isBackward: false
        )

        guard case .insertEdit(let edit) = result else {
            XCTFail("Expected insertEdit")
            return
        }
        let newRow = edit.replacementString
        let pipeCount = newRow.filter { $0 == "|" }.count
        // A 3-column row has 4 pipes
        XCTAssertEqual(pipeCount, 4)
    }

    // MARK: - Insert row

    func testInsertRowBelowDataRow() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        // Cursor in the data row.
        let selectedRange = NSRange(location: (source as NSString).range(of: "1").location, length: 0)

        let edit = MarkdownTableEditor.insertRowEdit(text: source, selectedRange: selectedRange, below: true)
        let result = applied(source, edit)

        let rows = result.split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(rows.count, 4)
        // New row has the same column count (3 pipes for 2 columns).
        XCTAssertEqual(rows[3].filter { $0 == "|" }.count, 3)
        // Cursor lands inside the new (last) row.
        XCTAssertGreaterThanOrEqual(
            edit!.selectedRangeAfterEdit.location,
            (result as NSString).range(of: "\n", options: .backwards).location
        )
    }

    func testInsertRowOutsideTableReturnsNil() {
        let source = "Just a paragraph"
        let selectedRange = NSRange(location: 5, length: 0)
        XCTAssertNil(MarkdownTableEditor.insertRowEdit(text: source, selectedRange: selectedRange, below: true))
    }

    func testInsertRowAboveHeaderIsNoOp() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let selectedRange = NSRange(location: 2, length: 0)  // in header cell A
        XCTAssertNil(MarkdownTableEditor.insertRowEdit(text: source, selectedRange: selectedRange, below: false))
    }

    func testInsertRowBelowHeaderInsertsTheFirstDataRow() throws {
        // "Below" a header cell means the first data row; a nil here left the
        // toolbar silently dead and Tab unable to grow a header-only table.
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let selectedRange = NSRange(location: 2, length: 0)  // in header cell A
        let edit = try XCTUnwrap(MarkdownTableEditor.insertRowEdit(
            text: source,
            selectedRange: selectedRange,
            below: true
        ))
        let result = (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(result, "| A | B |\n| --- | --- |\n|  |  |\n| 1 | 2 |")
    }

    func testTabGrowsAHeaderOnlyTable() throws {
        let source = "| A | B |\n| --- | --- |"
        let selectedRange = NSRange(location: 2, length: 0)
        let edit = try XCTUnwrap(MarkdownTableEditor.insertRowEdit(
            text: source,
            selectedRange: selectedRange,
            below: true
        ))
        let result = (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(result, "| A | B |\n| --- | --- |\n|  |  |")
    }

    // MARK: - Insert column

    func testInsertColumnRightAddsCellToEveryRow() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let selectedRange = NSRange(location: 2, length: 0)  // in column A

        let edit = MarkdownTableEditor.insertColumnEdit(text: source, selectedRange: selectedRange, after: true)
        let result = applied(source, edit)
        let rows = result.split(separator: "\n", omittingEmptySubsequences: false)

        // Every row now has 4 pipes (3 columns).
        for row in rows {
            XCTAssertEqual(row.filter { $0 == "|" }.count, 4)
        }
        // Separator row gains a `---` cell.
        XCTAssertTrue(rows[1].contains("---"))
    }

    // MARK: - Delete row

    func testDeleteRowOnDataRowRemovesIt() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
        let selectedRange = NSRange(location: (source as NSString).range(of: "1").location, length: 0)

        let edit = MarkdownTableEditor.deleteRowEdit(text: source, selectedRange: selectedRange)
        let result = applied(source, edit)
        let rows = result.split(separator: "\n", omittingEmptySubsequences: false)

        XCTAssertEqual(rows.count, 3)
        XCTAssertFalse(result.contains("| 1 |"))
        XCTAssertTrue(result.contains("3"))
    }

    func testDeleteRowOnHeaderOrSeparatorIsNoOp() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let headerRange = NSRange(location: 2, length: 0)
        let separatorRange = NSRange(location: (source as NSString).range(of: "---").location, length: 0)
        XCTAssertNil(MarkdownTableEditor.deleteRowEdit(text: source, selectedRange: headerRange))
        XCTAssertNil(MarkdownTableEditor.deleteRowEdit(text: source, selectedRange: separatorRange))
    }

    // MARK: - Delete column

    func testDeleteColumnRemovesItFromAllRows() {
        let source = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        // Cursor in column B (second cell of header).
        let selectedRange = NSRange(location: (source as NSString).range(of: "B").location, length: 0)

        let edit = MarkdownTableEditor.deleteColumnEdit(text: source, selectedRange: selectedRange)
        let result = applied(source, edit)
        let rows = result.split(separator: "\n", omittingEmptySubsequences: false)

        for row in rows {
            XCTAssertEqual(row.filter { $0 == "|" }.count, 3)  // 2 columns
        }
        XCTAssertFalse(result.contains("B"))
        XCTAssertFalse(result.contains("2"))
    }

    func testColumnEditTargetsCorrectCellWithEscapedPipeToTheLeft() {
        // The first cell contains an escaped pipe (`a\|b`). A column command
        // with the caret in the MIDDLE cell must operate on that cell — the
        // escaped pipe must not be miscounted as a separator and shift the column.
        let source = "| a\\|b | mid | last |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        let cursor = NSRange(location: (source as NSString).range(of: "mid").location, length: 0)
        let result = applied(source, MarkdownTableEditor.deleteColumnEdit(text: source, selectedRange: cursor))
        XCTAssertFalse(result.contains("mid"), result)
        XCTAssertTrue(result.contains("last"), result)
        XCTAssertTrue(result.contains("a\\|b"), result)
    }

    func testAppendedRowMatchesColumnCountWithEscapedPipe() {
        // A row with an escaped pipe has 2 columns; Tab-append must not count the
        // `\|` as a separator and produce a 3-column row.
        let source = "| a\\|b | c |\n| --- | --- |\n| 1 | 2 |"
        let result = MarkdownTableEditor.tabNavigation(
            text: source, selectedRange: NSRange(location: source.count, length: 0), isBackward: false
        )
        guard case .insertEdit(let edit) = result else { return XCTFail("Expected insertEdit") }
        XCTAssertEqual(edit.replacementString.filter { $0 == "|" }.count, 3)  // 2 columns => 3 pipes
    }

    func testDeleteColumnSingleColumnTableIsNoOp() {
        let source = "| A |\n| --- |\n| 1 |"
        let selectedRange = NSRange(location: 2, length: 0)
        XCTAssertNil(MarkdownTableEditor.deleteColumnEdit(text: source, selectedRange: selectedRange))
    }

    // MARK: - Column-count round trip

    func testThreeColumnTableRoundTripsColumnCount() {
        var source = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |"

        func columnCount(_ text: String) -> Int {
            let firstLine = text.split(separator: "\n")[0]
            return firstLine.filter { $0 == "|" }.count - 1
        }

        XCTAssertEqual(columnCount(source), 3)

        // Insert column right of the first column -> 4 columns.
        source = applied(source, MarkdownTableEditor.insertColumnEdit(
            text: source, selectedRange: NSRange(location: 2, length: 0), after: true
        ))
        XCTAssertEqual(columnCount(source), 4)

        // Delete the inserted (second) column -> back to 3. Place the cursor just
        // after the second pipe of the header row, i.e. inside column index 1.
        let header = source.split(separator: "\n")[0] as NSString
        var pipeCount = 0
        var secondPipe = 0
        for i in 0..<header.length where header.substring(with: NSRange(location: i, length: 1)) == "|" {
            pipeCount += 1
            if pipeCount == 2 { secondPipe = i; break }
        }
        source = applied(source, MarkdownTableEditor.deleteColumnEdit(
            text: source, selectedRange: NSRange(location: secondPipe + 1, length: 0)
        ))
        XCTAssertEqual(columnCount(source), 3)

        // Insert a row below the first data row, still 3 columns.
        let dataLoc = (source as NSString).range(of: "1").location
        source = applied(source, MarkdownTableEditor.insertRowEdit(
            text: source, selectedRange: NSRange(location: dataLoc, length: 0), below: true
        ))
        XCTAssertEqual(columnCount(source), 3)
        XCTAssertEqual(source.split(separator: "\n", omittingEmptySubsequences: false).count, 4)
    }

    // MARK: - Column alignment

    func testAlignColumnLeftSetsLeftMarkerInSeparator() {
        let source = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        let cursor = NSRange(location: (source as NSString).range(of: "A").location, length: 0)
        let edit = MarkdownTableEditor.setColumnAlignmentEdit(text: source, selectedRange: cursor, alignment: .left)
        XCTAssertEqual(applied(source, edit), "| A | B | C |\n| :--- | --- | --- |\n| 1 | 2 | 3 |")
    }

    func testAlignColumnCenterAndRightTargetCursorColumn() {
        let source = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        let bCursor = NSRange(location: (source as NSString).range(of: "B").location, length: 0)
        XCTAssertEqual(
            applied(
                source,
                MarkdownTableEditor.setColumnAlignmentEdit(text: source, selectedRange: bCursor, alignment: .center)
            ),
            "| A | B | C |\n| --- | :---: | --- |\n| 1 | 2 | 3 |"
        )
        let cCursor = NSRange(location: (source as NSString).range(of: "C").location, length: 0)
        XCTAssertEqual(
            applied(
                source,
                MarkdownTableEditor.setColumnAlignmentEdit(text: source, selectedRange: cCursor, alignment: .right)
            ),
            "| A | B | C |\n| --- | --- | ---: |\n| 1 | 2 | 3 |"
        )
    }

    func testClearColumnAlignmentRestoresPlainSeparator() {
        let source = "| A | B |\n| :---: | ---: |\n| 1 | 2 |"
        let cursor = NSRange(location: (source as NSString).range(of: "A").location, length: 0)
        let edit = MarkdownTableEditor.setColumnAlignmentEdit(text: source, selectedRange: cursor, alignment: .none)
        XCTAssertEqual(applied(source, edit), "| A | B |\n| --- | ---: |\n| 1 | 2 |")
    }

    func testAlignColumnFromDataRowUsesThatColumn() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let cursor = NSRange(location: (source as NSString).range(of: "2").location, length: 0)
        let edit = MarkdownTableEditor.setColumnAlignmentEdit(text: source, selectedRange: cursor, alignment: .right)
        XCTAssertEqual(applied(source, edit), "| A | B |\n| --- | ---: |\n| 1 | 2 |")
    }

    func testAlignColumnOutsideTableReturnsNil() {
        XCTAssertNil(MarkdownTableEditor.setColumnAlignmentEdit(
            text: "plain paragraph",
            selectedRange: NSRange(location: 3, length: 0),
            alignment: .left
        ))
    }

    // MARK: - Reflow / format

    func testReflowPadsColumnsToUniformWidth() {
        let source = "| Name | Age |\n|---|---|\n| Alexander | 3 |\n| Bo | 27 |"
        let cursor = NSRange(location: (source as NSString).range(of: "Name").location, length: 0)
        let edit = MarkdownTableEditor.reflowEdit(text: source, selectedRange: cursor)
        XCTAssertEqual(
            applied(source, edit),
            "| Name      | Age |\n| --------- | --- |\n| Alexander | 3   |\n| Bo        | 27  |"
        )
    }

    func testReflowAlignsCJKByDisplayWidth() {
        // "名字" is 4 display columns (2 wide chars); "Bo" is 2. The column pads
        // to display width 4 so the borders line up in a monospaced font.
        let source = "| 名字 | Age |\n|---|---|\n| Bo | 3 |"
        let cursor = NSRange(location: (source as NSString).range(of: "Age").location, length: 0)
        let edit = MarkdownTableEditor.reflowEdit(text: source, selectedRange: cursor)
        XCTAssertEqual(
            applied(source, edit),
            "| 名字 | Age |\n| ---- | --- |\n| Bo   | 3   |"
        )
    }

    func testDisplayWidthCountsWideCharactersAsTwo() {
        XCTAssertEqual(MarkdownTableEditor.displayWidth("ab"), 2)
        XCTAssertEqual(MarkdownTableEditor.displayWidth("名字"), 4)
        XCTAssertEqual(MarkdownTableEditor.displayWidth("a名"), 3)
    }

    func testReflowPreservesColumnAlignmentMarkers() {
        let source = "| A | B | C |\n| :--- | :---: | ---: |\n| xxxx | y | zzz |"
        let cursor = NSRange(location: (source as NSString).range(of: "y").location, length: 0)
        let edit = MarkdownTableEditor.reflowEdit(text: source, selectedRange: cursor)
        XCTAssertEqual(
            applied(source, edit),
            "| A    | B   | C   |\n| :--- | :-: | --: |\n| xxxx | y   | zzz |"
        )
    }

    func testReflowIsIdempotentOnAlignedTable() {
        let source = "| A   | B   |\n| --- | --- |\n| 11  | 22  |"
        let cursor = NSRange(location: (source as NSString).range(of: "A").location, length: 0)
        let edit = MarkdownTableEditor.reflowEdit(text: source, selectedRange: cursor)
        XCTAssertEqual(applied(source, edit), source)
    }

    func testReflowOutsideTableReturnsNil() {
        XCTAssertNil(MarkdownTableEditor.reflowEdit(
            text: "not a table",
            selectedRange: NSRange(location: 2, length: 0)
        ))
    }

    // MARK: - Sort by column

    func testSortNumericColumnAscendingUsesNumericOrder() {
        let source = "| Name | Age |\n| --- | --- |\n| Bo | 27 |\n| Al | 3 |\n| Cy | 100 |"
        let cursor = NSRange(location: (source as NSString).range(of: "Age").location, length: 0)
        let edit = MarkdownTableEditor.sortRowsEdit(text: source, selectedRange: cursor, ascending: true)
        XCTAssertEqual(
            applied(source, edit),
            "| Name | Age |\n| --- | --- |\n| Al | 3 |\n| Bo | 27 |\n| Cy | 100 |"
        )
    }

    func testSortNumericColumnDescending() {
        let source = "| Name | Age |\n| --- | --- |\n| Bo | 27 |\n| Al | 3 |\n| Cy | 100 |"
        let cursor = NSRange(location: (source as NSString).range(of: "Age").location, length: 0)
        let edit = MarkdownTableEditor.sortRowsEdit(text: source, selectedRange: cursor, ascending: false)
        XCTAssertEqual(
            applied(source, edit),
            "| Name | Age |\n| --- | --- |\n| Cy | 100 |\n| Bo | 27 |\n| Al | 3 |"
        )
    }

    func testSortTextColumnIsLexicographic() {
        let source = "| Name | Age |\n| --- | --- |\n| Cy | 1 |\n| Al | 2 |\n| Bo | 3 |"
        let cursor = NSRange(location: (source as NSString).range(of: "Name").location, length: 0)
        let edit = MarkdownTableEditor.sortRowsEdit(text: source, selectedRange: cursor, ascending: true)
        XCTAssertEqual(
            applied(source, edit),
            "| Name | Age |\n| --- | --- |\n| Al | 2 |\n| Bo | 3 |\n| Cy | 1 |"
        )
    }

    func testSortWithFewerThanTwoDataRowsReturnsNil() {
        let source = "| A | B |\n| --- | --- |\n| x | 1 |"
        let cursor = NSRange(location: (source as NSString).range(of: "A").location, length: 0)
        XCTAssertNil(MarkdownTableEditor.sortRowsEdit(text: source, selectedRange: cursor, ascending: true))
    }

    // MARK: - Helpers

    // MARK: - Move row / column

    private let moveSource = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"

    func testMoveRowUpSwapsWithRowAbove() {
        // Cursor in the last data row (3 | 4); moving up swaps it above (1 | 2).
        let range = NSRange(location: (moveSource as NSString).range(of: "3").location, length: 0)
        let result = applied(
            moveSource,
            MarkdownTableEditor.moveRowEdit(text: moveSource, selectedRange: range, up: true)
        )
        XCTAssertEqual(result, "| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |")
    }

    func testMoveRowDownSwapsWithRowBelow() {
        let range = NSRange(location: (moveSource as NSString).range(of: "1").location, length: 0)
        let result = applied(
            moveSource,
            MarkdownTableEditor.moveRowEdit(text: moveSource, selectedRange: range, up: false)
        )
        XCTAssertEqual(result, "| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |")
    }

    func testMoveRowUpFromFirstDataRowIsNoOp() {
        // The first data row can't move into the separator/header.
        let range = NSRange(location: (moveSource as NSString).range(of: "1").location, length: 0)
        XCTAssertNil(MarkdownTableEditor.moveRowEdit(text: moveSource, selectedRange: range, up: true))
    }

    func testMoveRowOnHeaderIsNoOp() {
        let range = NSRange(location: (moveSource as NSString).range(of: "A").location, length: 0)
        XCTAssertNil(MarkdownTableEditor.moveRowEdit(text: moveSource, selectedRange: range, up: false))
    }

    func testMoveColumnSwapsAcrossAllRows() {
        // Cursor in column B; moving left swaps columns A and B everywhere.
        let range = NSRange(location: (moveSource as NSString).range(of: "B").location, length: 0)
        let result = applied(
            moveSource,
            MarkdownTableEditor.moveColumnEdit(text: moveSource, selectedRange: range, towardFirst: true)
        )
        XCTAssertEqual(result, "| B | A |\n| --- | --- |\n| 2 | 1 |\n| 4 | 3 |")
    }

    func testMoveColumnLeftFromFirstColumnIsNoOp() {
        let range = NSRange(location: (moveSource as NSString).range(of: "A").location, length: 0)
        XCTAssertNil(MarkdownTableEditor.moveColumnEdit(text: moveSource, selectedRange: range, towardFirst: true))
    }

    /// Applies a block edit to source text, returning the resulting string. Fails the
    /// test if the edit is nil.
    private func applied(
        _ source: String,
        _ edit: MarkdownBlockEdit?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        guard let edit else {
            XCTFail("Expected a non-nil edit", file: file, line: line)
            return source
        }
        let mutable = NSMutableString(string: source)
        mutable.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return mutable as String
    }
}
