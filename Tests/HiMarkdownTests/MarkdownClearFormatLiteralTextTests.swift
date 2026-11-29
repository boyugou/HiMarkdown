import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Clear Format strips parsed markup only; literal text the parser classified
/// as content — including `<u>` characters inside a code span — is preserved.
final class MarkdownClearFormatLiteralTextTests: XCTestCase {
    func testClearFormatKeepsLiteralUnderlineTagsInsideCodeSpan() throws {
        let source = "`<u>x</u>`"
        let edit = try XCTUnwrap(MarkdownClearFormatter.edit(
            text: source,
            selectedRange: NSRange(location: 0, length: (source as NSString).length)
        ))
        XCTAssertEqual(edit.replacementString, "<u>x</u>", "backticks strip; the literal tags stay")
    }

    func testClearFormatStillUnwrapsParsedUnderline() throws {
        let source = "say <u>hello</u> now"
        let edit = try XCTUnwrap(MarkdownClearFormatter.edit(
            text: source,
            selectedRange: NSRange(location: 0, length: (source as NSString).length)
        ))
        XCTAssertEqual(edit.replacementString, "say hello now")
    }
}
