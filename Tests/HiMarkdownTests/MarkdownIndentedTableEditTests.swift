import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A table nested in a list item carries a leading indent. A structural edit
/// must re-apply that indent when it rebuilds the table source, rather than
/// flattening every row out to column 0 (which pulls the table out of the list).
final class MarkdownIndentedTableEditTests: XCTestCase {
    private func apply(_ edit: MarkdownBlockEdit, to source: String) -> String {
        (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    /// `1. Item` with a 3-space-indented table under it.
    private let source = "1. Item\n\n   | A | B |\n   | --- | --- |\n   | a | b |"

    private func caret(on text: String) -> NSRange {
        NSRange(location: (source as NSString).range(of: text).location, length: 0)
    }

    func testFormatTableKeepsIndentAndSelectedCell() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.reflowEdit(text: source, selectedRange: caret(on: "b")))
        let result = apply(edit, to: source)
        let rows = result.split(separator: "\n").dropFirst()
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows.allSatisfy { $0.hasPrefix("   |") })
        XCTAssertEqual((result as NSString).range(of: "b").location, edit.selectedRangeAfterEdit.location)
    }

    func testAlignColumnKeepsTheTableIndent() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.setColumnAlignmentEdit(
            text: source,
            selectedRange: caret(on: "a"),
            alignment: .center
        ))
        let result = apply(edit, to: source)
        for line in ["| A | B |", "| a"] {
            XCTAssertTrue(result.contains("   \(line)"), "table row kept its 3-space indent: \(result)")
        }
        XCTAssertFalse(result.contains("\n| A | B |"), "no row flattened to column 0: \(result)")
    }

    func testInsertColumnKeepsTheTableIndent() throws {
        let edit = try XCTUnwrap(MarkdownTableEditor.insertColumnEdit(
            text: source,
            selectedRange: caret(on: "a"),
            after: true
        ))
        let result = apply(edit, to: source)
        XCTAssertFalse(result.contains("\n| "), "no table row flattened to column 0: \(result)")
        XCTAssertTrue(result.contains("   | a "), "the data row kept its indent: \(result)")
    }

    func testTopLevelTableStaysAtColumnZero() throws {
        // The unindented baseline must not gain a stray indent.
        let flat = "| A | B |\n| --- | --- |\n| a | b |"
        let range = NSRange(location: (flat as NSString).range(of: "a").location, length: 0)
        let edit = try XCTUnwrap(MarkdownTableEditor.setColumnAlignmentEdit(
            text: flat,
            selectedRange: range,
            alignment: .center
        ))
        let result = (flat as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertTrue(result.hasPrefix("| A | B |"), "top-level table stays flush left: \(result)")
    }
}
