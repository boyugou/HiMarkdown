import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WordCountTests: XCTestCase {
    func testLatinWordsSplitOnWhitespace() {
        XCTAssertEqual(WordCount.count(in: "hello world"), 2)
        XCTAssertEqual(WordCount.count(in: "one  two\tthree\nfour"), 4)
    }

    func testCJKCharactersEachCountAsOneWord() {
        // A Chinese sentence has no spaces; each character is a word.
        XCTAssertEqual(WordCount.count(in: "你好世界"), 4)
        XCTAssertEqual(WordCount.count(in: "这是一段中文"), 6)
    }

    func testMixedLatinAndCJK() {
        // "hello" (1) + 世 界 (2) = 3.
        XCTAssertEqual(WordCount.count(in: "hello 世界"), 3)
    }

    func testPunctuationDoesNotInflateCount() {
        XCTAssertEqual(WordCount.count(in: "hello, world!"), 2)
        XCTAssertEqual(WordCount.count(in: "... --- "), 0)
        XCTAssertEqual(WordCount.count(in: "你好，世界。"), 4)  // CJK punctuation not counted
    }

    func testNumbersAndHyphenatedTokens() {
        XCTAssertEqual(WordCount.count(in: "version 2 is state-of-the-art"), 4)
    }

    func testEmptyAndWhitespaceOnly() {
        XCTAssertEqual(WordCount.count(in: ""), 0)
        XCTAssertEqual(WordCount.count(in: "   \n\t "), 0)
    }

    func testJapaneseAndKorean() {
        XCTAssertEqual(WordCount.count(in: "こんにちは"), 5)   // Hiragana
        XCTAssertEqual(WordCount.count(in: "안녕하세요"), 5)   // Hangul
    }

    func testSupplementaryPlaneCJKIdeographsEachCountAsOneWord() {
        // Ideographs in CJK Extensions C-H and the Compatibility Supplement (above
        // the Extension-B range) must count per character like the BMP ideographs,
        // not collapse into one space-delimited token.
        XCTAssertEqual(WordCount.count(in: "\u{2A700}\u{2A701}\u{2A702}"), 3) // Extension C
        XCTAssertEqual(WordCount.count(in: "\u{2B740}\u{2CEB0}"), 2)          // Extensions D, F
        XCTAssertEqual(WordCount.count(in: "\u{30000}\u{2F800}"), 2)          // Extension G, Compat Supplement
    }
}
