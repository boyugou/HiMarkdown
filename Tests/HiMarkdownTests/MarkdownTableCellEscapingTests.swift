import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Table cells are stored in source form (escaped `\|` / `\\`), but the
/// in-place editor and rendered grid present display text. A no-op commit must
/// not re-escape and corrupt the source; an edited commit must escape exactly
/// once.
final class MarkdownTableCellEscapingTests: XCTestCase {
    private let table = """
    | A | B |
    | --- | --- |
    | a\\|b | 2 |
    """

    /// Character offset of the `a\|b` cell so the cursor lands inside the table.
    private var escapedCellLocation: Int {
        (table as NSString).range(of: "a").location
    }

    func testLineWithOnlyEscapedPipeDoesNotFormATable() {
        // `tableCells` honors `\|`; the row gate must too, or a prose line
        // whose only pipe is escaped becomes a header candidate above a
        // separator-shaped line.
        let source = "price is 5 \\| 6\n---|---\n"
        let document = MarkdownParser().parse(source)
        XCTAssertFalse(document.blocks.contains { $0.kind == .tableHeaderRow })
    }

    func testDisplayTextResolvesEscapedPipeAndBackslash() {
        XCTAssertEqual(MarkdownTableEditor.displayText(forSourceCell: #"a\|b"#), "a|b")
        XCTAssertEqual(MarkdownTableEditor.displayText(forSourceCell: #"a\\b"#), #"a\b"#)
        XCTAssertEqual(MarkdownTableEditor.displayText(forSourceCell: #"a\|b\\c"#), #"a|b\c"#)
    }

    func testDisplayTextPreservesNonEscapeBackslashes() {
        // The table layer only emits `\|` / `\\`; any other backslash sequence is
        // hand-authored source and must survive a round trip unchanged.
        XCTAssertEqual(MarkdownTableEditor.displayText(forSourceCell: #"a\*b"#), #"a\*b"#)
        XCTAssertEqual(MarkdownTableEditor.displayText(forSourceCell: "plain"), "plain")
    }

    func testUneditedCommitOfEscapedPipeCellIsNoOp() {
        // Committing the display form (`a|b`) of an `a\|b` cell must not change
        // the source — this is the bug where every commit added a backslash.
        let edit = MarkdownTableEditor.setCellTextEdit(
            text: table,
            selectedRange: NSRange(location: escapedCellLocation, length: 0),
            row: 2,
            column: 0,
            newText: "a|b"
        )
        XCTAssertNil(edit)
    }

    func testUneditedCommitOfHandAuthoredEscapeCellIsNoOp() {
        let source = "| A |\n| --- |\n| a\\*b |"
        let location = (source as NSString).range(of: "a").location
        let edit = MarkdownTableEditor.setCellTextEdit(
            text: source,
            selectedRange: NSRange(location: location, length: 0),
            row: 2,
            column: 0,
            newText: #"a\*b"#
        )
        XCTAssertNil(edit)
    }

    func testEditedCommitEscapesNewPipeExactlyOnce() {
        let edit = MarkdownTableEditor.setCellTextEdit(
            text: table,
            selectedRange: NSRange(location: escapedCellLocation, length: 0),
            row: 2,
            column: 0,
            newText: "a|b|c"
        )
        guard let edit else { return XCTFail("Expected an edit for a changed cell") }
        let result = NSMutableString(string: table)
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertTrue((result as String).contains(#"a\|b\|c"#), result as String)
        XCTAssertFalse((result as String).contains(#"a\\"#), result as String)
    }

    func testEditedCommitPreservesHandAuthoredBackslashEscape() {
        // Editing a cell stored as `a\*b` (display `a\*b`) to append a character
        // must keep the source escape `\*` (escaped asterisk), not double it to
        // `\\*` (escaped backslash + emphasis), which would change the markdown.
        let source = "| A |\n| --- |\n| a\\*b |"
        let location = (source as NSString).range(of: "a").location
        let edit = MarkdownTableEditor.setCellTextEdit(
            text: source,
            selectedRange: NSRange(location: location, length: 0),
            row: 2,
            column: 0,
            newText: #"a\*bc"#
        )
        guard let edit else { return XCTFail("Expected an edit for a changed cell") }
        let result = NSMutableString(string: source)
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertTrue((result as String).contains(#"a\*bc"#), result as String)
        XCTAssertFalse((result as String).contains(#"a\\"#), result as String)
    }

    func testSourceCellIsInverseOfDisplayText() {
        for display in ["a|b", #"a\b"#, #"a\*b"#, #"a\|b"#, #"a\\b"#, "plain", #"\"#, #"a\"#, #"a|b\*c"#] {
            let source = MarkdownTableModel.sourceCell(forDisplayText: display)
            XCTAssertEqual(
                MarkdownTableModel.displayText(forSourceCell: source),
                display,
                "round trip failed for \(display.debugDescription) via source \(source.debugDescription)"
            )
        }
    }
}
