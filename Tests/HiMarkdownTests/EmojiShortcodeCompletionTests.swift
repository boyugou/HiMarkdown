import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EmojiShortcodeCompletionTests: XCTestCase {
    private func contextAtEnd(_ text: String) -> (range: NSRange, prefix: String)? {
        EmojiShortcodeCompletion.context(in: text, caretLocation: (text as NSString).length)
    }

    func testDetectsShortcodeInProgress() {
        let ctx = contextAtEnd("hello :sm")
        XCTAssertEqual(ctx?.prefix, "sm")
        // Range spans the colon through the caret.
        XCTAssertEqual(ctx?.range, NSRange(location: 6, length: 3))
    }

    func testColonAtStartOfLine() {
        let ctx = contextAtEnd(":sm")
        XCTAssertEqual(ctx?.prefix, "sm")
        XCTAssertEqual(ctx?.range, NSRange(location: 0, length: 3))
    }

    func testColonGluedToWordDoesNotTrigger() {
        // Avoids matching time / key:value / URLs.
        XCTAssertNil(contextAtEnd("10:30"))
        XCTAssertNil(contextAtEnd("key:value"))
    }

    func testEmptyAfterColonHasEmptyPrefix() {
        let ctx = contextAtEnd("a :")
        XCTAssertEqual(ctx?.prefix, "")
    }

    func testMatchesAreColonWrappedAndPrefixFiltered() {
        let smile = EmojiShortcodeCompletion.matches(forPrefix: "smi")
        XCTAssertTrue(smile.allSatisfy { $0.hasPrefix(":") && $0.hasSuffix(":") })
        XCTAssertTrue(
            smile.contains(":smile:") || smile.contains(":smiley:"),
            "expected a smile shortcode, got \(smile)"
        )
    }

    func testEmptyPrefixYieldsNoMatches() {
        XCTAssertTrue(
            EmojiShortcodeCompletion.matches(forPrefix: "").isEmpty,
            "a bare colon must not dump the whole emoji table"
        )
    }

    func testMatchesAreCappedAndSorted() {
        let all = EmojiShortcodeCompletion.matches(forPrefix: "a", limit: 5)
        XCTAssertLessThanOrEqual(all.count, 5)
        XCTAssertEqual(all, all.sorted())
    }
}
