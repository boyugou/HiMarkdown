import XCTest
@testable import PlatformKit

final class MarkdownFileNameSanitizerTests: XCTestCase {
    func testSeparatorsBecomeSpaces() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("a/b:c\\d"), "a b c d")
    }

    func testTraversalCannotSurvive() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("../../etc/passwd"), "etc passwd")
        XCTAssertEqual(MarkdownFileNameSanitizer.component(".."), "")
        XCTAssertEqual(MarkdownFileNameSanitizer.component("../escape.md"), "escape.md")
    }

    func testLeadingDotsAreStrippedSoTheFileIsNotHidden() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("  .hidden name  "), "hidden name")
    }

    func testWhitespaceAndNewlinesCollapse() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("a\n\n  b   c"), "a b c")
    }

    func testNothingUsableYieldsEmpty() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("  ///  "), "")
        XCTAssertEqual(MarkdownFileNameSanitizer.component(""), "")
    }

    func testUnicodeAndInnerDotsSurvive() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("日本語 — café.v2.md"), "日本語 — café.v2.md")
    }
}
