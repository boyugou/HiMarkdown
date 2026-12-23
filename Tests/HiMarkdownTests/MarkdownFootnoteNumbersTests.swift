import MarkdownCore
import MarkdownExport
import XCTest
@testable import HiMarkdown

/// One numbering of the notes for the page and for every export.
final class MarkdownFootnoteNumbersTests: XCTestCase {
    private func numbers(_ source: String) -> MarkdownFootnoteNumbers {
        MarkdownFootnoteNumbers(MarkdownParser().parse(source))
    }

    func testNotesCountInTheOrderOfTheirFirstReferences() {
        let found = numbers("""
        One[^b], two[^a], again[^b], unknown[^x].

        > In a quote[^c].

        [^a]: First in the file.
        [^b]: Second in the file.
        [^c]: Third.
        [^d]: Nothing refers to this.
        """)
        XCTAssertEqual(["a", "b", "c", "d", "x"].map { found[$0] }, [2, 1, 3, nil, nil])
    }

    func testNotesOfNotesComeAfterThoseOfTheText() {
        let found = numbers("""
        [^one]: Leads to [^three].

        Text[^one] and more[^two].

        [^two]: The second.
        [^three]: Leads to [^four] and back to [^one].
        [^four]: The end.
        [^lost]: Refers to [^hidden].
        [^hidden]: Only a lost note refers to this.
        """)
        XCTAssertEqual(["one", "two", "three", "four", "lost", "hidden"].map { found[$0] }, [1, 2, 3, 4, nil, nil])
    }

    func testTheFirstDefinitionOfALabelCounts() {
        let found = numbers("Text[^a].\n\n[^a]: One, with [^b].\n[^a]: Two, with [^c].\n[^b]: B.\n[^c]: C.\n")
        XCTAssertEqual(["a", "b", "c"].map { found[$0] }, [1, 2, nil])
        XCTAssertTrue(numbers("[^a]: Nothing refers to it.\n").isEmpty)
        XCTAssertTrue(numbers("Text[^a].\n").isEmpty)
    }

    /// The text showed the label, and the list below counted by itself.
    func testAWebPageShowsTheNumberOfTheNoteItLeadsTo() throws {
        let source = "One[^2], two[^1], [a link[^link]](https://example.org) and three[^last].\n\n"
            + "[^1]: Note one.\n[^2]: Note two, see [^deep].\n[^last]: Last.\n[^deep]: Deep.\n[^link]: Linked.\n"
        let page = try XMLDocument(xmlString: "<div>\(MarkdownHTMLExporter.htmlBody(from: source))</div>")
        let shown = try page.nodes(forXPath: "//p//sup").map { $0.stringValue }
        XCTAssertEqual(shown, ["1", "2", "3", "4"])
        let notes = try page.nodes(forXPath: "//section/ol/li").map { String(($0.stringValue ?? "").prefix(4)) }
        XCTAssertEqual(notes, ["Note", "Note", "Link", "Last", "Deep"])
        for reference in try page.nodes(forXPath: "//sup/a").compactMap({ $0 as? XMLElement }) {
            let target = try XCTUnwrap(reference.attribute(forName: "href")?.stringValue).dropFirst()
            let before = try page.nodes(forXPath: "//li[@id='\(target)']/preceding-sibling::li").count
            XCTAssertEqual(reference.stringValue, String(before + 1))
        }
    }
}
