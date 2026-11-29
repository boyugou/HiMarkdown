import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownPasteSanitizerTests: XCTestCase {
    func testStripsControlCharactersButKeepsWhitespace() {
        let input = "a\u{0000}b\u{0007}c\u{001B}d\u{007F}e\u{0085}f"
        XCTAssertEqual(MarkdownPasteSanitizer.stripInvisibleControlCharacters(input), "abcdef")
    }

    func testPreservesTabNewlineAndCarriageReturn() {
        let input = "line1\tcol\nline2\r\nline3"
        XCTAssertEqual(MarkdownPasteSanitizer.stripInvisibleControlCharacters(input), input)
    }

    func testPreservesEmojiZWJSequencesAndCJK() {
        // ZWJ (U+200D) is a format char, not a C0/C1 control — must survive so
        // composed emoji and CJK joiners are not mangled.
        let family = "👨\u{200D}👩\u{200D}👧"
        let cjk = "中文测试"
        XCTAssertEqual(MarkdownPasteSanitizer.stripInvisibleControlCharacters(family), family)
        XCTAssertEqual(MarkdownPasteSanitizer.stripInvisibleControlCharacters(cjk), cjk)
    }

    func testCleanTextIsUnchanged() {
        let input = "Normal **markdown** with `code` and [a](b)."
        XCTAssertEqual(MarkdownPasteSanitizer.stripInvisibleControlCharacters(input), input)
    }

    func testStripsVerticalTabAndFormFeedAndC1Block() {
        let input = "x\u{000B}y\u{000C}z\u{0090}w"
        XCTAssertEqual(MarkdownPasteSanitizer.stripInvisibleControlCharacters(input), "xyzw")
    }
}
