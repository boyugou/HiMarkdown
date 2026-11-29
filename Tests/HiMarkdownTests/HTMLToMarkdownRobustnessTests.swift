import XCTest
@testable import HiMarkdown
@testable import MarkdownRender
import MarkdownExport

/// The HTML→Markdown converter runs on untrusted clipboard HTML (a paste from
/// any web page), so it must not crash or hang on hostile input. The deep-nesting
/// case previously overflowed the stack via recursive render/dealloc of the node
/// tree (signal 11); nesting is now capped in the tree builder.
final class HTMLToMarkdownRobustnessTests: XCTestCase {
    func testDeeplyNestedDivsDoNotCrash() {
        let depth = 60_000
        let html = String(repeating: "<div>", count: depth) + "content" + String(repeating: "</div>", count: depth)
        let result = HTMLToMarkdown.convert(html)
        XCTAssertNotNil(result)
        XCTAssertTrue(result?.contains("content") == true, "the innermost text survives the depth cap")
    }

    func testDeeplyNestedInlineDoNotCrash() {
        let depth = 60_000
        let html = String(repeating: "<b>", count: depth) + "x" + String(repeating: "</b>", count: depth)
        XCTAssertNotNil(HTMLToMarkdown.convert(html))
    }

    func testMalformedInputDoesNotCrash() {
        for html in ["<<<>>>", "<a href=", "<b><i></b></i>", "<table><tr><td>",
                     "<!--unterminated", "</div></div></div>", "<p" + String(repeating: " a", count: 50_000)] {
            _ = HTMLToMarkdown.convert(html) // must return (nil or value) without crashing
        }
    }
}
