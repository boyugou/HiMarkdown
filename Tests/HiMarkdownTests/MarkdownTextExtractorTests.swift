import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextExtractorTests: XCTestCase {
    private func extract(_ source: String) -> String {
        MarkdownTextExtractor.plainContent(of: source)
    }

    func testEmptyString() {
        XCTAssertEqual(extract(""), "")
    }

    func testHeadingStripsHashes() {
        XCTAssertTrue(extract("# Hello").contains("Hello"))
        XCTAssertFalse(extract("# Hello").contains("#"))
    }

    func testStrongStripsAsterisks() {
        let out = extract("**bold** text")
        XCTAssertTrue(out.contains("bold"))
        XCTAssertTrue(out.contains("text"))
        XCTAssertFalse(out.contains("*"))
    }

    func testInlineLinkKeepsOnlyText() {
        let out = extract("[link](url)")
        XCTAssertTrue(out.contains("link"))
        XCTAssertFalse(out.contains("url"))
        XCTAssertFalse(out.contains("("))
        XCTAssertFalse(out.contains("["))
    }

    func testInlineImageKeepsOnlyAlt() {
        let out = extract("![alt](src)")
        XCTAssertTrue(out.contains("alt"))
        XCTAssertFalse(out.contains("src"))
        XCTAssertFalse(out.contains("!"))
    }

    func testStrikethrough() {
        let out = extract("~~strike~~")
        XCTAssertTrue(out.contains("strike"))
        XCTAssertFalse(out.contains("~"))
    }

    func testHighlight() {
        let out = extract("==highlight==")
        XCTAssertTrue(out.contains("highlight"))
        XCTAssertFalse(out.contains("="))
    }

    func testFencedCodeBlockPreservesContent() {
        let source = "```\nlet x = 1\n```"
        let out = extract(source)
        XCTAssertTrue(out.contains("let x = 1"))
        XCTAssertFalse(out.contains("```"))
    }

    func testReferenceDefinitionStripped() {
        let out = extract("[ref]: http://example.com")
        XCTAssertFalse(out.contains("example.com"))
        XCTAssertFalse(out.contains("ref"))
    }

    func testHtmlCommentStripped() {
        let out = extract("<!-- hidden -->")
        XCTAssertFalse(out.contains("hidden"))
        XCTAssertFalse(out.contains("<!--"))
    }

    func testWikilinkKeepsTarget() {
        XCTAssertEqual(extract("[[Page]]"), "Page")
    }

    func testPipedWikilinkKeepsAliasNotTarget() {
        // The display alias is the visible text; the target and the `|` must not
        // reach the word/character counters.
        XCTAssertEqual(extract("[[Page|Label]]"), "Label")
    }
}
