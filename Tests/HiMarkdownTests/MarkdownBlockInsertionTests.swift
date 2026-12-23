import EditorKit
import MarkdownCore
import XCTest

/// Inserting a block never changes what the text around it means.
final class MarkdownBlockInsertionTests: XCTestCase {
    /// `¦` marks the caret, before and after the edit. `«` and `»` enclose a selection.
    private func inserting(_ marked: String, _ make: (String, NSRange) -> MarkdownBlockEdit?) throws -> String {
        var source = marked as NSString
        let selection: NSRange
        if source.contains("«") {
            let start = source.range(of: "«").location
            source = source.replacingOccurrences(of: "«", with: "") as NSString
            let end = source.range(of: "»").location
            source = source.replacingOccurrences(of: "»", with: "") as NSString
            selection = NSRange(location: start, length: end - start)
        } else {
            selection = NSRange(location: source.range(of: "¦").location, length: 0)
            source = source.replacingOccurrences(of: "¦", with: "") as NSString
        }
        let edit = try XCTUnwrap(make(source as String, selection))
        let result = NSMutableString(string: source.replacingCharacters(
            in: edit.replacementRange, with: edit.replacementString
        ))
        result.insert("¦", at: edit.selectedRangeAfterEdit.location)
        return result as String
    }

    private func rule(_ marked: String) throws -> String {
        try inserting(marked, MarkdownBlockEditor.thematicBreakEdit)
    }

    func testARuleStandsApartFromTheTextAroundIt() throws {
        XCTAssertEqual(try rule("¦"), "---\n¦")
        XCTAssertEqual(try rule("Intro¦"), "Intro\n\n---\n¦")
        XCTAssertEqual(try rule("Intro\n¦"), "Intro\n\n---\n¦")
        XCTAssertEqual(try rule("Intro\n\n¦"), "Intro\n\n---\n¦")
        XCTAssertEqual(try rule("One\n¦\nTwo"), "One\n\n---\n¦\nTwo")
        XCTAssertEqual(try rule("One\n\n¦\n\nTwo"), "One\n\n---\n¦\nTwo")
        XCTAssertEqual(try rule("One\r\nTwo¦\r\nThree"), "One\r\nTwo\r\n\r\n---\r\n¦\r\nThree")
        for marked in ["Intro¦", "Intro\n¦", "One¦\nTwo", "One\n¦Two"] {
            let text = try rule(marked).replacingOccurrences(of: "¦", with: "")
            let headings = MarkdownParser().parse(text).blocks.filter {
                if case .heading = $0.kind { return true } else { return false }
            }
            XCTAssertEqual(headings.count, 0, "The rule underlines the paragraph above it in \(text.debugDescription)")
        }
    }

    func testInsertingNeverCutsASentenceOrRemovesText() throws {
        XCTAssertEqual(try rule("One sen¦tence\nNext"), "One sentence\n\n---\n¦\nNext")
        XCTAssertEqual(try rule("One\n¦Two"), "One\n\n---\n¦\nTwo")
        XCTAssertEqual(try rule("One «two» three"), "One two three\n\n---\n¦")
        XCTAssertEqual(
            try inserting("One sen¦tence") { MarkdownBlockEditor.fencedCodeEdit(text: $0, selectedRange: $1) },
            "One sentence\n\n```\n¦\n```"
        )
        XCTAssertEqual(
            try inserting("One\n¦\nTwo", MarkdownBlockEditor.mathBlockEdit), "One\n\n$$\n¦\n$$\n\nTwo"
        )
    }

    func testAClosingFenceDoesNotRunIntoTheNextLine() throws {
        XCTAssertEqual(
            try inserting("«one»\ntwo") { MarkdownBlockEditor.fencedCodeEdit(text: $0, selectedRange: $1) },
            "```\n¦one\n```\ntwo"
        )
        XCTAssertEqual(
            try inserting("«x\r\n»two", MarkdownBlockEditor.mathBlockEdit), "$$\r\n¦x\r\n$$\r\ntwo"
        )
    }

    func testATableTakesInNoTextAroundIt() throws {
        func table(_ marked: String) throws -> String {
            try inserting(marked) {
                MarkdownBlockEditor.tableInsertionEdit(
                    text: $0, selectedRange: $1, header: ["", "", ""], rows: [["", "", ""]]
                )
            }
        }
        let grid = "¦|     |     |     |\n| --- | --- | --- |\n|     |     |     |"
        XCTAssertEqual(try table("¦"), grid)
        XCTAssertEqual(try table("Before¦\nAfter"), "Before\n\n\(grid)\n\nAfter")
        let text = try table("Before¦\nAfter").replacingOccurrences(of: "¦", with: "")
        let rows = MarkdownParser().parse(text).blocks.filter {
            [.tableHeaderRow, .tableSeparatorRow, .tableDataRow].contains($0.kind)
        }
        XCTAssertEqual(rows.count, 3)
    }

    func testPaddingFollowsTheWidestCell() throws {
        XCTAssertEqual(
            try inserting("¦") {
                MarkdownBlockEditor.tableInsertionEdit(
                    text: $0, selectedRange: $1, header: ["Header 1", "B"], rows: [["Cell", "Cell"]]
                )
            },
            "¦| Header 1 | B    |\n| -------- | ---- |\n| Cell     | Cell |"
        )
    }
}
