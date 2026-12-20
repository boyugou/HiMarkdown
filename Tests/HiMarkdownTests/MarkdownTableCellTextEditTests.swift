import Foundation
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The source-edit core of WYSIWYG table editing: replacing one cell's text in
/// the pipe source (with reflow), preserving structure and escaping pipes.
final class MarkdownTableCellTextEditTests: XCTestCase {
    private let table = "| A | B |\n| --- | --- |\n| 1 | 2 |"

    func testCommitPreservesTheEditedUnicodeRepresentation() throws {
        let input = table.replacingOccurrences(of: "1", with: "é")
        let updated = try XCTUnwrap(apply(input, cursor: 0, row: 2, column: 0, newText: "e\u{301}"))
        let cell = try XCTUnwrap(cellValue(updated, cursor: 0, row: 2, column: 0))
        XCTAssertEqual(Array(cell.utf8), Array("e\u{301}".utf8))
    }

    func testEditingNeighborKeepsSupplementaryScalarsInTheFile() throws {
        let name = "\u{20000}\u{1F469}\u{1F3FD}\u{200D}\u{1F4BB}"
        let source = "| Name | Status |\n| --- | --- |\n| " + name + " | old |"
        let result = try XCTUnwrap(apply(source, cursor: 0, row: 2, column: 1, newText: "new"))
        XCTAssertEqual(Array(result.utf8), Array(source.replacingOccurrences(of: "old", with: "new").utf8))
    }

    func testEditingOneCellPreservesOtherSourceBytesAndMixedLineEndings() throws {
        let note = "姓名| 注释  |进度\r\n:---|---:|---\r\n\u{20000}\u{1F469}\u{200D}\u{1F4BB} |  cafe\u{301}\\|研究  |old\n末行 |  备注 | 1\r\n\r\n正文"
        let result = try XCTUnwrap(apply(note, cursor: 0, row: 2, column: 2, newText: "完成"))
        XCTAssertEqual(Array(result.utf8), Array(note.replacingOccurrences(of: "old", with: "完成").utf8))
        let cells = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: note, cursorLocation: 0)?.cells)
        XCTAssertEqual(Array(cells[2][0].utf8), Array("\u{20000}\u{1F469}\u{200D}\u{1F4BB}".utf8))
    }

    func testOrdinaryCellEditTargetsOnlyItsContentRange() throws {
        let source = "A | B\r\n--- | :---\r\n👩🏽‍💻 \\| draft |  old  "
        let edit = try XCTUnwrap(MarkdownTableEditor.setCellTextEdit(
            text: source, selectedRange: NSRange(location: 0, length: 0), row: 2, column: 1, newText: "new"
        ))
        let content = (source as NSString).range(of: "old")
        XCTAssertEqual(edit.replacementRange, content)
        XCTAssertEqual(edit.replacementString, "new")
        XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: content.location, length: 0))
    }

    func testCellRangeUsesRowFallbackAcrossComposedCharacters() throws {
        let prefix = "A|B\n---|---\n"
        for (row, value) in [("a|\u{301}b", "new"), ("a|b", "\u{301}new")] {
            let edit = try XCTUnwrap(MarkdownTableEditor.setCellTextEdit(
                text: prefix + row, selectedRange: NSRange(location: 0, length: 0), row: 2, column: 1, newText: value
            ))
            XCTAssertEqual(edit.replacementRange, NSRange(location: prefix.utf16.count, length: row.utf16.count))
            XCTAssertEqual(edit.replacementString, "a|" + value)
            let expectedCaret = prefix.utf16.count + (value.hasPrefix("\u{301}") ? 3 : 2)
            XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: expectedCaret, length: 0))
        }
    }

    func testClearingTheLastNonemptyCellKeepsTheTableIdentity() throws {
        for (source, row, column, headerless) in [
            ("| Name | |\n|---|---|\n| One | Two |", 0, 0, false),
            ("|---|---|\n| One | |", 2, 0, true)
        ] {
            let edited = try XCTUnwrap(apply(source, cursor: 0, row: row, column: column, newText: ""))
            let document = MarkdownParser().parse(edited)
            XCTAssertEqual(document.blocks.contains { $0.kind == .tableHeaderRow }, !headerless)
            XCTAssertTrue(document.blocks.contains { $0.kind == .tableDataRow })
            let model = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
                text: edited,
                cursorLocation: 0,
                allowHeaderless: true
            ))
            XCTAssertEqual(model.isHeaderless, headerless)
            XCTAssertEqual(model.cells[row], ["", ""])
        }
    }

    func testBorderlessColumnsRoundTripBetweenCaretAndCommands() throws {
        let note = "A | B | C\r\n--- | --- | ---\r\n一\\|二 | \u{20000} | cafe\u{301}"
        for (column, value) in ["一", "\u{20000}", "cafe"].enumerated() {
            let position = (note as NSString).range(of: value, options: .literal).location
            let model = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: note, cursorLocation: position))
            XCTAssertEqual(model.columnIndex, column)
            XCTAssertEqual(
                MarkdownTableEditor.cellCursorLocation(text: note, containing: 0, row: 2, column: column),
                position
            )
            XCTAssertEqual(model.newline, "\r\n")
        }
    }

    func testCellEditorRoundTripsAuthoredHardBreaksAndLeavesCodeLiteral() throws {
        let source = "A|B\r\n---|---\r\n**x<BR />y** and `<br>`|neighbor"
        let cell = "**x<BR />y** and `<br>`"
        let visible = "**x\ny** and `<br>`"
        XCTAssertEqual(MarkdownTableModel.editingText(forSourceCell: cell), visible)
        XCTAssertNil(apply(source, cursor: 0, row: 2, column: 0, newText: visible))
        let result = try XCTUnwrap(apply(source, cursor: 0, row: 2, column: 0, newText: visible + "\n新行"))
        let row = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: result, cursorLocation: 0)?.cells.last)
        XCTAssertEqual(row.count, 2)
        XCTAssertEqual(MarkdownTableModel.editingText(forSourceCell: row[0]), visible + "\n新行")
        XCTAssertEqual(row[0], cell + "<br>新行")
        XCTAssertTrue(result.hasSuffix("|neighbor"))
    }

    func testEditingMultilineTextKeepsAuthoredBreakSpellings() throws {
        let original = "one<BR />two<br/>three"
        let source = "A|B\n---|---\n" + original + "|neighbor"
        for (typed, encoded) in [
            ("updated\ntwo\nthree", "updated<BR />two<br/>three"),
            ("new\none\ntwo\nthree", "new<br>one<BR />two<br/>three"),
            ("one\nthree", "one<BR />three")
        ] {
            let result = try XCTUnwrap(apply(source, cursor: 0, row: 2, column: 0, newText: typed))
            XCTAssertEqual(result, "A|B\n---|---\n" + encoded + "|neighbor")
        }
    }

    func testEditableLineEndingInBackslashesKeepsItsLiteralValueAndLineBreak() throws {
        for count in 1...3 {
            let text = "path" + String(repeating: "\\", count: count) + "\nnext"
            let cell = MarkdownTableModel.sourceCell(forEditingText: text)
            XCTAssertEqual(MarkdownTableModel.editingText(forSourceCell: cell), text)
            let table = "Key|Value\n---|---\nk|" + cell
            XCTAssertEqual(MarkdownClipboardCommands.plainText(from: table), "Key\tValue\nk\t\"" + text + "\"")
        }
    }

    func testCompactAndBorderlessCellsKeepTheirColumnsWhenEdited() throws {
        let prefix = "A|B\n---|---\n"
        for (row, column, value, expected) in [
            ("|", 0, "a", "| a |"), ("a|b", 0, "", "||b"), ("a|b", 1, "", "a||"),
            ("a|b", 0, "path\\", "path\\ |b"), ("  a|b", 0, "# H", "  |# H|b"),
            ("a|b", 1, "a\u{2028}b", "a|a<br>b")
        ] {
            let edited = try XCTUnwrap(apply(prefix + row, cursor: 0, row: 2, column: column, newText: value))
            XCTAssertEqual(edited, prefix + expected)
            XCTAssertEqual(
                MarkdownTableModel.parseTableBlock(text: edited, cursorLocation: 0)?.cells[2].count,
                row == "|"
                    ? 1
                    : 2
            )
        }
    }

    func testEditingAVirtualHeaderExtendsTheMatchingSeparator() throws {
        let source = "A|B\r\n:--|--:\r\n1|2|3|4"
        let edited = try XCTUnwrap(apply(source, cursor: 0, row: 0, column: 3, newText: "Fourth"))
        XCTAssertEqual(edited, "A|B |  | Fourth\r\n:--|--: | --- | ---\r\n1|2|3|4")
        XCTAssertEqual(
            MarkdownTableModel.parseTableBlock(text: edited, cursorLocation: 0)?.cells[0],
            ["A", "B", "", "Fourth"]
        )
    }

    func testPipeInPrecedingProseStaysOutsideTheTable() throws {
        let source = "x | y | z\nA|B\n---|---\na|b"
        XCTAssertNil(MarkdownTableModel.parseTableBlock(text: source, cursorLocation: 0))
        let location = (source as NSString).range(of: "A|B").location
        let table = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: source, cursorLocation: location))
        XCTAssertEqual(table.blockRange.location, location)
        XCTAssertEqual(table.cells.first, ["A", "B"])
    }

    private func cellValue(_ source: String, cursor: Int, row: Int, column: Int) -> String? {
        guard let table = MarkdownTableEditor.parseTableBlock(text: source, cursorLocation: cursor),
              row < table.cells.count, column < table.cells[row].count else { return nil }
        return table.cells[row][column].trimmingCharacters(in: .whitespaces)
    }

    private func apply(_ text: String, cursor: Int, row: Int, column: Int, newText: String) -> String? {
        guard let edit = MarkdownTableEditor.setCellTextEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0),
            row: row,
            column: column,
            newText: newText
        ) else {
            return nil
        }
        return (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    func testEditsHeaderCell() {
        let result = try? XCTUnwrap(apply(table, cursor: 2, row: 0, column: 0, newText: "Name"))
        XCTAssertEqual(cellValue(result ?? "", cursor: 2, row: 0, column: 0), "Name")
        XCTAssertEqual(cellValue(result ?? "", cursor: 2, row: 0, column: 1), "B")
    }

    func testEditsDataCell() {
        let result = try? XCTUnwrap(apply(table, cursor: 0, row: 2, column: 1, newText: "99"))
        let dataLocation = (result! as NSString).range(of: "99").location
        XCTAssertEqual(cellValue(result ?? "", cursor: dataLocation, row: 2, column: 1), "99")
    }

    func testEscapesPipeInCellValue() {
        let result = apply(table, cursor: 0, row: 2, column: 0, newText: "a|b")
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.contains(#"a\|b"#), "a raw pipe must be escaped so it doesn't split the row")
    }

    func testEditingMissingTrailingCellPadsTheSourceRow() {
        let ragged = "| A | B |\n| --- | --- |\n| 1 |"
        let result = apply(ragged, cursor: 0, row: 2, column: 1, newText: "2")

        XCTAssertEqual(cellValue(result ?? "", cursor: 0, row: 2, column: 0), "1")
        XCTAssertEqual(cellValue(result ?? "", cursor: 0, row: 2, column: 1), "2")
    }

    func testRejectsSeparatorRow() {
        XCTAssertNil(MarkdownTableEditor.setCellTextEdit(
            text: table,
            selectedRange: NSRange(location: 0, length: 0),
            row: 1,
            column: 0,
            newText: "x"
        ))
    }

    func testRejectsOutOfRangeCell() {
        XCTAssertNil(MarkdownTableEditor.setCellTextEdit(
            text: table,
            selectedRange: NSRange(location: 0, length: 0),
            row: 0,
            column: 9,
            newText: "x"
        ))
    }
}
