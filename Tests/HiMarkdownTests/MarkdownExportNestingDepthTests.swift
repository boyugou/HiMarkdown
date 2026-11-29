import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// Deeply nested blockquotes previously overflowed the stack in HTML export
/// (each `> >` level re-enters `htmlBody` recursively → signal 11). Recursive
/// render nesting is now capped; pathological depth renders as escaped text.
final class MarkdownExportNestingDepthTests: XCTestCase {
    func testDeeplyNestedBlockquotesDoNotCrash() {
        let input = String(repeating: "> ", count: 20_000) + "x"
        let start = Date()
        let html = MarkdownHTMLExporter.htmlBody(from: input)
        XCTAssertFalse(html.isEmpty)
        XCTAssertLessThan(-start.timeIntervalSinceNow, 4.0)
    }

    func testModerateNestingStillRendersStructurally() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> > > deep").replacingOccurrences(of: "\n", with: ""),
            "<blockquote><blockquote><blockquote><p>deep</p></blockquote></blockquote></blockquote>"
        )
    }
}
