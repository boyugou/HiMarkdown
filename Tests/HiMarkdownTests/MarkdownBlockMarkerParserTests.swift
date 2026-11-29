import XCTest
@testable import EditorKit

/// Direct unit tests for the marker regexes every list/quote/heading toggle
/// flows through — previously exercised only via editing-behavior tests.
final class MarkdownBlockMarkerParserTests: XCTestCase {
    func testOrderedRemovalPrefixAcceptsAnyIndentAndBothSeparators() {
        XCTAssertEqual(MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: "1. a"), 3)
        XCTAssertEqual(MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: "    12) b"), 8)
        XCTAssertNil(MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: "1.x"))
        XCTAssertNil(MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: "a 1. b"))
    }

    func testUnorderedAndTaskRemovalPrefixes() {
        XCTAssertEqual(MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: "- a"), 2)
        XCTAssertEqual(MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: "      * b"), 8)
        XCTAssertNil(MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: "-a"))
        XCTAssertEqual(MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: "- [x] done"), 6)
        XCTAssertEqual(MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: "    - [ ] t"), 10)
        XCTAssertNil(MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: "- [y] no"))
    }

    func testHeadingLevelCountsHashesAndRejectsNonHeadings() {
        XCTAssertEqual(MarkdownBlockMarkerParser.headingLevel(in: "# Title"), 1)
        XCTAssertEqual(MarkdownBlockMarkerParser.headingLevel(in: "### Sub"), 3)
        XCTAssertEqual(MarkdownBlockMarkerParser.headingLevel(in: "###### Deep"), 6)
        XCTAssertEqual(MarkdownBlockMarkerParser.headingLevel(in: "Plain paragraph"), 0)
        XCTAssertEqual(MarkdownBlockMarkerParser.headingLevel(in: "#NoSpace"), 0)
        XCTAssertEqual(MarkdownBlockMarkerParser.headingLevel(in: "####### TooMany"), 0)
    }

    func testBlockquoteRemovalPrefixHandlesOptionalSpace() {
        XCTAssertEqual(MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: "> q"), 2)
        XCTAssertEqual(MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: ">q"), 1)
        XCTAssertNil(MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: "q > r"))
    }

    func testMarkerAccessorsReturnRangesAndPrefixes() throws {
        let unordered = try XCTUnwrap(MarkdownBlockMarkerParser.unorderedListMarker(in: "  - item"))
        XCTAssertEqual(unordered.prefix, "  - ")
        let task = try XCTUnwrap(MarkdownBlockMarkerParser.taskListMarker(in: "- [x] t"))
        XCTAssertEqual(task.prefix, "- [ ] ")
        let heading = try XCTUnwrap(MarkdownBlockMarkerParser.headingMarker(in: "## Title"))
        XCTAssertEqual(heading.range.length, 3)
        let checkbox = try XCTUnwrap(MarkdownBlockMarkerParser.taskListCheckbox(in: "- [X] t"))
        XCTAssertTrue(checkbox.isCompleted)
    }

    func testHeadingMarkerContentExcludesATXClosingSequence() throws {
        // A trailing ATX closing run is marker, not content, so toggling the
        // heading off does not leave a stray "##" behind.
        func content(_ line: String) throws -> String {
            let marker = try XCTUnwrap(MarkdownBlockMarkerParser.headingMarker(in: line))
            return (line as NSString).substring(with: marker.contentRange)
        }
        XCTAssertEqual(try content("## T ##"), "T")
        XCTAssertEqual(try content("## T ###  "), "T")    // longer run, trailing spaces
        XCTAssertEqual(try content("## ##"), "")           // closing-only -> empty heading
        XCTAssertEqual(try content("## # T"), "# T")       // leading hash is content
        XCTAssertEqual(try content("## a###"), "a###")     // no space before run -> content
        XCTAssertEqual(try content("## T"), "T")           // unchanged when no closing run
    }
}
