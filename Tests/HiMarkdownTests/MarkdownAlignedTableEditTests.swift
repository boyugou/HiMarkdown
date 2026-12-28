import EditorKit
import XCTest

/// A table whose columns line up in the source keeps lining up. One that is
/// written without padding stays that way.
final class MarkdownAlignedTableEditTests: XCTestCase {
    private let aligned = "| Tree | Height |\n| :--- | -----: |\n| Oak  | 20     |\n| 松树 | 35     |"
    private let compact = "| Tree | Height |\n| :--- | ---: |\n| Oak | 20 |\n| 松树 | 35 |"

    private func apply(_ edit: MarkdownBlockEdit?, to source: String) throws -> String {
        let edit = try XCTUnwrap(edit)
        return (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    private func setCell(_ text: String, row: Int, column: Int, in source: String) throws -> String {
        try apply(MarkdownTableEditor.setCellTextEdit(
            text: source, selectedRange: NSRange(), row: row, column: column, newText: text
        ), to: source)
    }

    func testAnEditedCellWidensItsColumn() throws {
        XCTAssertEqual(
            try setCell("Horse chestnut", row: 2, column: 0, in: aligned),
            "| Tree           | Height |\n| :------------- | -----: |\n| Horse chestnut | 20     |\n| 松树           | 35     |"
        )
        XCTAssertEqual(
            try setCell("Horse chestnut", row: 2, column: 0, in: compact),
            compact.replacingOccurrences(of: "Oak", with: "Horse chestnut")
        )
    }

    func testACellThatFitsItsColumnChangesOnlyItsRow() throws {
        let row = (aligned as NSString).range(of: "| Oak  | 20     |")
        let edit = try XCTUnwrap(MarkdownTableEditor.setCellTextEdit(
            text: aligned, selectedRange: NSRange(), row: 2, column: 1, newText: "7"
        ))
        XCTAssertEqual(edit.replacementRange, row)
        XCTAssertEqual(edit.replacementString, "| Oak  | 7      |")
        let quoted = "> | A   | B   |\n> | --- | --- |\n> | one | two |"
        let inQuote = MarkdownTableEditor.editQuotedTable(
            text: quoted, tableRange: NSRange(location: 0, length: quoted.utf16.count), caret: 2
        ) { source, caret in
            MarkdownTableEditor.setCellTextEdit(text: source, selectedRange: caret, row: 2, column: 1, newText: "2")
        }
        XCTAssertEqual(try apply(inQuote, to: quoted), "> | A   | B   |\n> | --- | --- |\n> | one | 2   |")
    }

    func testANewTableStaysInColumnsWhileItIsFilledIn() throws {
        var source = "|     |     |\n| --- | --- |\n|     |     |"
        source = try setCell("Harbor", row: 0, column: 0, in: source)
        XCTAssertEqual(source, "| Harbor |     |\n| ------ | --- |\n|        |     |")
        source = try setCell("A | B", row: 2, column: 1, in: source)
        XCTAssertEqual(source, "| Harbor |        |\n| ------ | ------ |\n|        | A \\| B |")
        source = try apply(MarkdownTableEditor.appendRowSavingCellEdit(
            text: source, selectedRange: NSRange(), row: 2, column: 1, draft: "8:15"
        ), to: source)
        XCTAssertEqual(source, "| Harbor |      |\n| ------ | ---- |\n|        | 8:15 |\n|        |      |")
    }

    func testRowsAndColumnsKeepTheLayoutOfTheTable() throws {
        let cell = MarkdownTableEditor.StructuralCell(row: 2, column: 0)
        let range = NSRange()
        XCTAssertEqual(
            try apply(MarkdownTableEditor.insertColumnEdit(
                text: aligned, selectedRange: range, after: true, cell: cell
            ), to: aligned),
            "| Tree |     | Height |\n| :--- | --- | -----: |\n| Oak  |     | 20     |\n| 松树 |     | 35     |"
        )
        XCTAssertEqual(
            try apply(MarkdownTableEditor.deleteRowEdit(text: aligned, selectedRange: range, cell: cell), to: aligned),
            "| Tree | Height |\n| :--- | -----: |\n| 松树 | 35     |"
        )
        XCTAssertEqual(
            try apply(MarkdownTableEditor.insertRowEdit(
                text: compact, selectedRange: range, below: true, cell: cell
            ), to: compact),
            "| Tree | Height |\n| :--- | ---: |\n| Oak | 20 |\n|  |  |\n| 松树 | 35 |"
        )
    }

    func testAQuotedTableAndOneWithoutAHeaderKeepLiningUp() throws {
        let quoted = "> | A   | B   |\r\n> | --- | --- |\r\n> | one | two |"
        let edit = MarkdownTableEditor.editQuotedTable(
            text: quoted, tableRange: NSRange(location: 0, length: quoted.utf16.count), caret: 2
        ) { source, caret in
            MarkdownTableEditor.appendRowSavingCellEdit(
                text: source, selectedRange: caret, row: 2, column: 1, draft: "twenty"
            )
        }
        XCTAssertEqual(
            try apply(edit, to: quoted),
            "> | A   | B      |\r\n> | --- | ------ |\r\n> | one | twenty |\r\n> |     |        |"
        )
        XCTAssertEqual(
            try setCell("three", row: 2, column: 1, in: "| --- | --- |\n| one | two |"),
            "| --- | ----- |\n| one | three |"
        )
    }
}
