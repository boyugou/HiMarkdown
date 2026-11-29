import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class CodeFenceLanguageCompletionTests: XCTestCase {
    private func context(_ text: String, caretAfter marker: String) -> (range: NSRange, prefix: String)? {
        let caret = (text as NSString).range(of: marker).location + (marker as NSString).length
        return CodeFenceLanguageCompletion.infoStringContext(in: text, caretLocation: caret)
    }

    func testDetectsInfoStringOnOpeningFenceWithPrefix() {
        let ctx = context("```sw", caretAfter: "```sw")
        XCTAssertEqual(ctx?.prefix, "sw")
        XCTAssertEqual(ctx?.range, NSRange(location: 3, length: 2))
    }

    func testEmptyPrefixRightAfterFence() {
        let ctx = context("```", caretAfter: "```")
        XCTAssertEqual(ctx?.prefix, "")
        XCTAssertEqual(ctx?.range, NSRange(location: 3, length: 0))
    }

    func testTildeFenceAlsoDetected() {
        let ctx = context("~~~py", caretAfter: "~~~py")
        XCTAssertEqual(ctx?.prefix, "py")
    }

    func testNoCompletionOnProseLines() {
        XCTAssertNil(CodeFenceLanguageCompletion.infoStringContext(in: "just some text", caretLocation: 5))
    }

    func testNoCompletionAfterWhitespaceInInfoString() {
        // Once the language token is followed by a space, the language is done.
        let text = "```swift wrap"
        let caret = (text as NSString).length
        XCTAssertNil(CodeFenceLanguageCompletion.infoStringContext(in: text, caretLocation: caret))
    }

    func testFewerThanThreeFenceCharsIsNotAFence() {
        XCTAssertNil(CodeFenceLanguageCompletion.infoStringContext(in: "``x", caretLocation: 3))
    }

    func testMatchesFilterByPrefixCaseInsensitively() {
        let all = CodeFenceLanguageCompletion.matches(forPrefix: "")
        XCTAssertEqual(all, CodeFenceLanguageCompletion.languages)
        XCTAssertTrue(CodeFenceLanguageCompletion.matches(forPrefix: "sw").contains("swift"))
        XCTAssertTrue(CodeFenceLanguageCompletion.matches(forPrefix: "SW").contains("swift"))
        XCTAssertFalse(CodeFenceLanguageCompletion.matches(forPrefix: "zzz").contains("swift"))
    }

    func testIndentedFenceIsDetected() {
        let ctx = context("  ```ru", caretAfter: "  ```ru")
        XCTAssertEqual(ctx?.prefix, "ru")
    }
}
