import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTableContextTests: XCTestCase {

    private let table = "| A | B |\n| --- | --- |\n| C | D |"

    func testTrueOnHeaderRow() {
        XCTAssertTrue(MarkdownTableEditor.isInsideTable(text: table, location: 2))
    }

    func testTrueOnSeparatorRow() {
        let separatorStart = ("| A | B |\n" as NSString).length + 1
        XCTAssertTrue(MarkdownTableEditor.isInsideTable(text: table, location: separatorStart))
    }

    func testTrueOnDataRow() {
        let dataStart = ("| A | B |\n| --- | --- |\n" as NSString).length + 1
        XCTAssertTrue(MarkdownTableEditor.isInsideTable(text: table, location: dataStart))
    }

    func testFalseInPlainParagraph() {
        let text = "This is a plain paragraph with no table."
        XCTAssertFalse(MarkdownTableEditor.isInsideTable(text: text, location: 5))
    }

    func testFalseForLonePipeLineWithoutSeparator() {
        let text = "| A | B | C |\nJust text below."
        XCTAssertFalse(MarkdownTableEditor.isInsideTable(text: text, location: 2))
    }

    func testFalsePastEndOfText() {
        XCTAssertFalse(MarkdownTableEditor.isInsideTable(text: table, location: ("\(table)x" as NSString).length + 100))
    }

    func testFalseForNegativeLocation() {
        XCTAssertFalse(MarkdownTableEditor.isInsideTable(text: table, location: -1))
    }

    func testTrueOnLastDataRow() {
        XCTAssertTrue(MarkdownTableEditor.isInsideTable(text: table, location: (table as NSString).length - 2))
    }

    func testFalseOnBlankLineAfterTable() {
        let text = table + "\n\nA paragraph."
        // Blank line location: immediately after the table's trailing newline.
        let blankLocation = (table + "\n" as NSString).length
        XCTAssertFalse(MarkdownTableEditor.isInsideTable(text: text, location: blankLocation))
    }
}
