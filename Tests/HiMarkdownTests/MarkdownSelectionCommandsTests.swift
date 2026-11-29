import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSelectionCommandsTests: XCTestCase {
    func testLineRangeAtStartOfFirstLine() {
        let range = MarkdownSelectionHelpers.lineRangeExcludingNewline(in: "line 1\nline 2", at: 0)
        XCTAssertEqual(range, NSRange(location: 0, length: 6))
    }

    func testLineRangeAtStartOfSecondLine() {
        let range = MarkdownSelectionHelpers.lineRangeExcludingNewline(in: "line 1\nline 2", at: 7)
        XCTAssertEqual(range, NSRange(location: 7, length: 6))
    }

    func testLineRangeStripsCRLF() {
        let range = MarkdownSelectionHelpers.lineRangeExcludingNewline(in: "line\r\nfoo", at: 0)
        XCTAssertEqual(range, NSRange(location: 0, length: 4))
    }

    func testLineRangeInEmptyString() {
        let range = MarkdownSelectionHelpers.lineRangeExcludingNewline(in: "", at: 0)
        XCTAssertEqual(range, NSRange(location: 0, length: 0))
    }

    func testLineRangeAtEndOfInputReturnsLastLine() {
        let text = "alpha\nbeta"
        let range = MarkdownSelectionHelpers.lineRangeExcludingNewline(in: text, at: (text as NSString).length)
        XCTAssertEqual(range, NSRange(location: 6, length: 4))
    }

    func testLineRangeInMiddleOfLine() {
        let range = MarkdownSelectionHelpers.lineRangeExcludingNewline(in: "hello\nworld\n", at: 3)
        XCTAssertEqual(range, NSRange(location: 0, length: 5))
    }

    func testParagraphRangeSelectsSingleMarkdownParagraph() {
        let text = "First paragraph.\n\nSecond paragraph."
        let range = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(in: text, at: 19)
        XCTAssertEqual(range, NSRange(location: 18, length: 17))
    }

    func testParagraphRangeIncludesSoftWrappedLinesUntilBlankLine() {
        let text = "First paragraph.\ncontinues here.\n\nSecond paragraph."
        let range = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(in: text, at: 20)
        XCTAssertEqual(range, NSRange(location: 0, length: 32))
    }

    func testParagraphRangeStripsTrailingNewlines() {
        let range = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(in: "Alpha\r\n\r\nBeta", at: 2)
        XCTAssertEqual(range, NSRange(location: 0, length: 5))
    }

    func testParagraphRangeAtEndOfInputReturnsLastParagraph() {
        let text = "Alpha\n\nBeta"
        let range = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(in: text, at: (text as NSString).length)
        XCTAssertEqual(range, NSRange(location: 7, length: 4))
    }
}
