import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownCodeBlockExtractorTests: XCTestCase {
    private func content(_ text: String, _ cursor: Int) -> String? {
        MarkdownCodeBlockExtractor.codeBlockContent(text: text, cursorLocation: cursor)
    }

    func testExtractsContentWithoutFencesOrLanguage() {
        let text = "before\n\n```swift\nlet x = 1\nprint(x)\n```\n\nafter"
        let cursor = (text as NSString).range(of: "let x").location
        XCTAssertEqual(content(text, cursor), "let x = 1\nprint(x)")
    }

    func testCaretOnFenceLineStillExtracts() {
        let text = "```\ncode\n```\n"
        XCTAssertEqual(content(text, 1), "code") // caret on the opening fence line
    }

    func testReturnsNilOutsideCodeBlock() {
        let text = "paragraph\n\n```\ncode\n```\n"
        XCTAssertNil(content(text, 2)) // in the paragraph
    }

    func testEmptyCodeBlockYieldsEmptyString() {
        let text = "```\n```\n"
        XCTAssertEqual(content(text, 1), "")
    }

    func testMultipleBlocksPicksTheOneAtCaret() {
        let text = "```\nfirst\n```\n\n```\nsecond\n```\n"
        let cursor = (text as NSString).range(of: "second").location
        XCTAssertEqual(content(text, cursor), "second")
    }
}
