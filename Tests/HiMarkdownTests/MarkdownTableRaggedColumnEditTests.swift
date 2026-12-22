import XCTest
@testable import HiMarkdown
@testable import MarkdownCore
@testable import MarkdownRender

/// Column structural edits on a ragged table (header/separator narrower than a
/// body row). The renderer widens a ragged table to the widest row, so a column
/// visible only in a wider body row must still be deletable / movable /
/// alignable — gating these on the header or separator count made them dead
/// no-ops, and aligning a body-only column must not leave the header narrower
/// than the separator (which de-tables the header).
final class MarkdownTableRaggedColumnEditTests: XCTestCase {
    private func apply(_ edit: MarkdownBlockEdit, to source: String) -> String {
        (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    private func kinds(_ source: String) -> [String] {
        MarkdownParser().parse(source).blocks.map { "\($0.kind)" }
    }

    /// header 1 cell, separator 1 cell, body 2 cells; cursor in the body-only
    /// second column.
    private let raggedSource = "| H |\n| --- |\n| a | b |"
    private var bodySecondColumnRange: NSRange {
        NSRange(location: (raggedSource as NSString).range(of: "b").location, length: 0)
    }

    func testDeleteBodyOnlyColumnIsNotANoOp() throws {
        let edit = try XCTUnwrap(
            MarkdownTableEditor.deleteColumnEdit(text: raggedSource, selectedRange: bodySecondColumnRange),
            "deleting the visible second column must not no-op"
        )
        let result = apply(edit, to: raggedSource)
        XCTAssertEqual(kinds(result), ["tableHeaderRow", "tableSeparatorRow", "tableDataRow"], result)
        XCTAssertFalse(result.contains("b"), "the deleted column's content is gone: \(result)")
    }

    func testAlignBodyOnlyColumnKeepsHeaderAndSeparatorSameWidth() throws {
        let edit = try XCTUnwrap(
            MarkdownTableEditor.setColumnAlignmentEdit(
                text: raggedSource,
                selectedRange: bodySecondColumnRange,
                alignment: .center
            ),
            "aligning the visible second column must not no-op"
        )
        let result = apply(edit, to: raggedSource)
        // Must stay a valid table: a header narrower than the separator de-tables.
        XCTAssertEqual(kinds(result), ["tableHeaderRow", "tableSeparatorRow", "tableDataRow"], result)
        XCTAssertTrue(result.contains(":---:"), "center marker applied to the second column: \(result)")
    }

    func testMoveBodyOnlyColumnIsNotANoOp() throws {
        let edit = try XCTUnwrap(
            MarkdownTableEditor.moveColumnEdit(
                text: raggedSource,
                selectedRange: bodySecondColumnRange,
                towardFirst: true
            ),
            "moving the visible second column must not no-op"
        )
        let result = apply(edit, to: raggedSource)
        XCTAssertEqual(kinds(result), ["tableHeaderRow", "tableSeparatorRow", "tableDataRow"], result)
    }

    func testRectangularTableColumnOpsStillWork() throws {
        // The widest-row gating must not regress the ordinary rectangular case.
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let range = NSRange(location: (source as NSString).range(of: "2").location, length: 0)
        XCTAssertNotNil(MarkdownTableEditor.deleteColumnEdit(text: source, selectedRange: range))
        XCTAssertNotNil(MarkdownTableEditor.setColumnAlignmentEdit(
            text: source,
            selectedRange: range,
            alignment: .right
        ))
        XCTAssertNotNil(MarkdownTableEditor.moveColumnEdit(text: source, selectedRange: range, towardFirst: true))
    }
}
