import XCTest
@testable import EditorKit

final class MarkdownEmphasisPairSpaceUnwindTests: XCTestCase {
    func testWhitespaceConsumesTrackedClosingDelimiters() throws {
        for marker in ["*", "_"] {
            let prefix = "Start "
            let opening = NSRange(location: prefix.utf16.count, length: 0)
            let plan = try XCTUnwrap(MarkdownPairedDelimiterTyping.plan(
                text: prefix, selectedRange: opening, delimiter: marker, emphasisPair: nil
            ))
            let pair = try XCTUnwrap(plan.emphasisPair)
            let text = prefix + plan.edit.replacementString
            let edit = try XCTUnwrap(pair.whitespaceEdit(in: text, selection: pair.caret, whitespace: "\t"))
            XCTAssertEqual(edit.replacementRange, NSRange(location: pair.caret.location, length: 1))
            XCTAssertEqual(edit.replacementString, "\t")
            XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: pair.caret.location + 1, length: 0))
            XCTAssertNil(pair.whitespaceEdit(in: prefix + marker + "x", selection: pair.caret, whitespace: " "))
            XCTAssertNil(pair.whitespaceEdit(in: text, selection: opening, whitespace: " "))
        }
    }

    func testEscapedEmphasisKeepsNativeInsertion() {
        for marker in ["*", "_"] {
            let prefix = "Escaped \\"
            XCTAssertNil(MarkdownPairedDelimiterTyping.plan(
                text: prefix + marker, selectedRange: NSRange(location: prefix.utf16.count, length: 0),
                delimiter: marker, emphasisPair: nil
            ))
        }
    }
}
