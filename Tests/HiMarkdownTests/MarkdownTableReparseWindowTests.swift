import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A table cell commit rewrites the whole (multi-line) table block. These tests
/// pin that such an in-place rewrite takes the incremental reparse path with a
/// table-local window — not a whole-document reparse — so committing a cell in a
/// long document stays fast.
@MainActor
final class MarkdownTableReparseWindowTests: XCTestCase {
    private func fixture()
        -> (container: MarkdownTextViewContainer, tableRange: NSRange, newTable: String, fullLength: Int) {
        let container = MarkdownTextViewContainer()
        // A long document so a local reparse window is far smaller than the whole
        // document (the point of taking the incremental path on a cell commit).
        let lead = String(repeating: "A paragraph of prose here.\n\n", count: 60)
        let trail = String(repeating: "Trailing prose paragraph.\n\n", count: 60)
        container.updateText(lead + "| Name | Score |\n| --- | --- |\n| Alpha | 1 |\n\n" + trail)
        container.applyMarkdownRendering(preservingSelection: true) // cache the block list
        let ns = container.textView.string as NSString
        let start = ns.range(of: "| Name | Score |").location
        let last = ns.range(of: "| Alpha | 1 |")
        let tableRange = NSRange(location: start, length: NSMaxRange(last) - start)
        // Same line count (3 rows) — only a cell's text differs.
        let newTable = "| Name | Score |\n| --- | --- |\n| Beta | 1 |"
        return (container, tableRange, newTable, ns.length)
    }

    func testInPlaceTableRewriteTakesIncrementalReparsePath() throws {
        let f = fixture()
        f.container.apply(
            replacementString: f.newTable,
            replacementRange: f.tableRange,
            selectedRangeAfterEdit: NSRange(location: f.tableRange.location, length: 0),
            actionName: "Edit Table Cell",
            rewritesExistingLinesInPlace: true
        )
        XCTAssertFalse(
            f.container.pendingForceFullReparse,
            "an in-place table rewrite (same line count) must not force a full-document reparse"
        )
        let window = try XCTUnwrap(f.container.pendingReparseRange)
        XCTAssertLessThan(
            window.length, f.fullLength / 2,
            "the reparse window stays local to the table, not the whole document"
        )
    }

    func testMultilineRewriteReparsesFromBlankLineToBlankLine() throws {
        let f = fixture()
        f.container.apply(
            replacementString: f.newTable,
            replacementRange: f.tableRange,
            selectedRangeAfterEdit: NSRange(location: f.tableRange.location, length: 0),
            actionName: "Edit Table Cell"
        )
        XCTAssertFalse(f.container.pendingForceFullReparse)
        let window = try XCTUnwrap(f.container.pendingReparseRange)
        let text = f.container.textView.string as NSString
        let table = text.range(of: f.newTable)
        XCTAssertEqual(NSIntersectionRange(window, table), table, "every line of the replacement is parsed")
        XCTAssertLessThan(window.length, f.fullLength / 2)
        for edge in [text.lineRange(for: NSRange(location: window.location, length: 0)),
                     text.lineRange(for: NSRange(location: NSMaxRange(window) - 1, length: 0))] {
            XCTAssertEqual(text.substring(with: edge), "\n", "the window begins and ends with a blank line")
        }
    }

    func testTypingANewSeparatorOutsideAnyTableStillFullReparses() {
        // Typing a separator line on a non-table line can turn the line above into
        // a header, so it is NOT confined to an existing table and must still take
        // the full reparse (the window planner's confined-to-table fast path must
        // not fire here).
        let container = MarkdownTextViewContainer()
        let lead = String(repeating: "Prose paragraph.\n\n", count: 40)
        container.updateText(lead + "Header line\nnot a table yet\n\n" + lead)
        container.applyMarkdownRendering(preservingSelection: true)
        let ns = container.textView.string as NSString
        let lineLoc = ns.range(of: "not a table yet").location
        container.recordPendingSourceEdit(affectedRange: NSRange(
            location: lineLoc,
            length: ("not a table yet" as NSString).length
        ))
        // The edited line is plain prose, not a table row, so the window is not the
        // confined-table fast path; it falls through to the normal planning.
        XCTAssertNotNil(container.pendingReparseRange)
    }
}
