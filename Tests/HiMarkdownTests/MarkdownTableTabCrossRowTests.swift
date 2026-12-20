import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Tab from the last cell of a non-final table row must move into the first
/// cell of the next row (skipping the non-editable separator), not park on the
/// row's trailing newline. Parking there let a subsequent Tab append a row
/// between the header and its separator, destroying the table.
final class MarkdownTableTabCrossRowTests: XCTestCase {
    private let table = "| A | B |\n| --- | --- |\n| C | D |\n| E | F |"

    private func char(at location: Int, in source: String) -> String {
        let ns = source as NSString
        guard location < ns.length else { return "<end>" }
        return ns.substring(with: NSRange(location: location, length: 1))
    }

    private func tabForward(at location: Int, in source: String) -> TabNavigationResult? {
        MarkdownTableEditor.tabNavigation(
            text: source,
            selectedRange: NSRange(location: location, length: 0),
            isBackward: false
        )
    }

    func testTabAndShiftTabCrossBorderlessRowsWithEscapedPipes() throws {
        let source = "A|B\r\n---|---\r\n𠀀\\|研究|D\r\n正文"
        let ns = source as NSString
        let b = ns.range(of: "B").location
        let first = ns.range(of: "𠀀").location
        guard case .moveCursor(let moved)? = tabForward(at: b, in: source),
              case .moveCursor(let back)? = MarkdownTableEditor.tabNavigation(
                  text: source,
                  selectedRange: moved,
                  isBackward: true
              )
        else { return XCTFail("Expected navigation between the header and first data row") }
        XCTAssertEqual(moved.location, first)
        XCTAssertEqual(back.location, b)
        guard case .insertEdit(let edit)? = tabForward(at: ns.range(of: "D").location, in: source)
        else { return XCTFail("Expected a new data row") }
        let edited = ns.replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(edited, source.replacingOccurrences(of: "D\r\n", with: "D\r\n|    |    |\r\n"))
        XCTAssertEqual(
            MarkdownTableModel.parseTableBlock(text: edited, cursorLocation: edit.selectedRangeAfterEdit.location)?
                .rowIndex,
            3
        )
    }

    func testTabAppendsBelowTheSeparatorOfAHeaderOnlyTable() {
        let source = "  A|B\n  ---|---\nAfter"
        guard case .insertEdit(let edit)? = tabForward(at: 4, in: source) else { return XCTFail("Expected new row") }
        let edited = (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertEqual(edited, "  A|B\n  ---|---\n  |    |    |\nAfter")
    }

    func testTabFromHeaderLastCellSkipsSeparatorToFirstDataRow() throws {
        // Caret in header cell B (offset 6).
        guard case .moveCursor(let r)? = tabForward(at: 6, in: table) else {
            return XCTFail("expected moveCursor")
        }
        XCTAssertEqual(char(at: r.location, in: table), "C", "must land on the first data row, not the separator")
    }

    func testTabFromDataRowLastCellMovesToNextDataRow() throws {
        // Caret in data row 1 cell D. `| C | D |` begins at offset 24; D is at 30.
        let dRange = (table as NSString).range(of: "D")
        guard case .moveCursor(let r)? = tabForward(at: dRange.location, in: table) else {
            return XCTFail("expected moveCursor")
        }
        XCTAssertEqual(char(at: r.location, in: table), "E", "must land on the next data row's first cell")
    }

    func testTabFromLastRowLastCellStillAppends() {
        // Caret at the very end (last cell of the last data row).
        let result = tabForward(at: (table as NSString).length, in: table)
        guard case .insertEdit? = result else {
            return XCTFail("expected insertEdit (append) at the last row, got \(String(describing: result))")
        }
    }

    func testTabFromHeaderTrailingNewlineDoesNotInsertBetweenHeaderAndSeparator() throws {
        // The old bug parked the caret on the header's trailing newline (offset 9);
        // a Tab from there must cross rows, never produce an inserting edit that
        // fuses a row onto the separator.
        let result = tabForward(at: 9, in: table)
        if case .insertEdit(let e)? = result {
            XCTFail("Tab on the header newline must not insert; got \(e.replacementString.debugDescription)")
        }
        if case .moveCursor(let r)? = result {
            XCTAssertEqual(char(at: r.location, in: table), "C", "crosses to the first data row")
        }
    }
}
