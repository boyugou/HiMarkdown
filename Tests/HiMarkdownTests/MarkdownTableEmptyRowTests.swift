import XCTest
@testable import HiMarkdown
@testable import MarkdownCore
@testable import MarkdownRender

/// An inserted (or cleared-to-empty) `|  |  |` row is a valid empty-cell data
/// row WITHIN a table. The parser's continuation scan and the editing model's
/// extent scan both span it, so inserting a blank row no longer de-tables the
/// row below (which used to drop into paragraphs).
final class MarkdownTableEmptyRowTests: XCTestCase {
    private func apply(_ edit: MarkdownBlockEdit, to source: String) -> String {
        (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    private func kinds(_ source: String) -> [String] {
        MarkdownParser().parse(source).blocks.map { "\($0.kind)" }
    }

    func testInsertRowMidTableKeepsEveryRowInTheTable() throws {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
        let caret = NSRange(location: (source as NSString).range(of: "3").location, length: 0)
        let edit = try XCTUnwrap(MarkdownTableEditor.insertRowEdit(text: source, selectedRange: caret, below: false))
        let result = apply(edit, to: source)
        // Five rows: header, separator, two data, plus the inserted empty data row.
        // None must fall out as a paragraph.
        XCTAssertFalse(kinds(result).contains("paragraph"), "a row de-tabled: \(result)\n\(kinds(result))")
        XCTAssertEqual(
            kinds(result).filter { $0.contains("tableDataRow") }.count,
            3,
            "3 data rows incl. the blank: \(result)"
        )
    }

    func testEditingModelSeesTheWholeTableFromTheEmptyRow() throws {
        // Cursor ON the inserted empty row: the model must still resolve the full
        // table (header + separator + all data), not just the empty line.
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n|  |  |\n| 3 | 4 |"
        let emptyRow = (source as NSString).range(of: "|  |  |").location + 2
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(text: source, cursorLocation: emptyRow))
        XCTAssertEqual(table.cells.count, 5, "header + separator + 3 data rows")
        XCTAssertTrue(
            table.cells[3].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty },
            "row 3 is the empty row"
        )
    }

    func testClearingTheOnlyContentCellDoesNotDeTable() throws {
        // Emptying the single data cell of a one-column table -> `|  |` row, which
        // must remain a table data row, not a literal paragraph.
        let source = "| H |\n| --- |\n| a |"
        let caret = NSRange(location: (source as NSString).range(of: "a").location, length: 0)
        let edit = try XCTUnwrap(MarkdownTableEditor.setCellTextEdit(
            text: source, selectedRange: caret, row: 2, column: 0, newText: ""
        ))
        let result = apply(edit, to: source)
        XCTAssertFalse(kinds(result).contains("paragraph"), "cleared cell de-tabled: \(result)")
    }

    func testStandaloneEmptyPipeRowIsNotATable() {
        // A lone `|  |  |` with no separator must NOT become a table.
        XCTAssertNil(MarkdownTableEditor.parseTableBlock(text: "|  |  |", cursorLocation: 2))
        XCTAssertFalse(kinds("text\n\n|  |  |\n").contains { $0.contains("table") })
    }

    func testBlankLineStillBreaksTheTable() {
        // A blank line (no pipe) terminates the table; a `|  |  |` after it is a
        // separate, non-table line.
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n\n|  |  |"
        XCTAssertEqual(
            kinds(source).filter { $0.contains("tableDataRow") }.count,
            1,
            "only `| 1 | 2 |` is in the table"
        )
    }
}
