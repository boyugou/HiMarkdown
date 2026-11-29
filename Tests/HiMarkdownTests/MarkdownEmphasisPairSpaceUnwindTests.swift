import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownEmphasisPairSpaceUnwindTests: XCTestCase {
    private func unwind(_ text: String, caret: Int) -> String? {
        guard let edit = MarkdownInlineEditor.emphasisPairSpaceUnwindEdit(
            text: text, selectedRange: NSRange(location: caret, length: 0)
        ) else { return nil }
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return mutable as String
    }

    func testSpaceInsideStarPairCollapsesToMarker() {
        // Auto-pair produced "**" with caret between (location 1). A space
        // unwinds the closing star to a clean "* " bullet marker.
        XCTAssertEqual(unwind("**", caret: 1), "* ")
    }

    func testSpaceInsideUnderscorePairCollapsesToMarker() {
        XCTAssertEqual(unwind("__", caret: 1), "_ ")
    }

    func testStarPairAfterLeadingWhitespaceUnwinds() {
        // A nested-list bullet: "  **" with caret at 3 -> "  * ".
        XCTAssertEqual(unwind("  **", caret: 3), "  * ")
    }

    func testDoesNotTouchStrongPair() {
        // "****" (bold auto-pair) with caret in the middle must not unwind: that
        // is part of `**`, not a single emphasis opener.
        XCTAssertNil(unwind("****", caret: 2))
    }

    func testDoesNotUnwindWhenCaretNotBetweenMatchingDelimiters() {
        XCTAssertNil(unwind("*x", caret: 1))   // not an empty pair
        XCTAssertNil(unwind("ab", caret: 1))   // not delimiters
    }

    func testDoesNotUnwindEscapedOpener() {
        // "\*|*": the opener is escaped, so it is a literal star, not a pair.
        XCTAssertNil(unwind("\\**", caret: 2))
    }

    func testMidLineStarPairUnwinds() {
        // "a**b" with caret at 2 (inside the pair): `a*|*b` + space -> `a* b`.
        XCTAssertEqual(unwind("a**b", caret: 2), "a* b")
    }

    func testNoUnwindAtDocumentStartOrEndBoundaries() {
        XCTAssertNil(unwind("*", caret: 0))   // nothing before
        XCTAssertNil(unwind("*", caret: 1))   // nothing after
    }
}
