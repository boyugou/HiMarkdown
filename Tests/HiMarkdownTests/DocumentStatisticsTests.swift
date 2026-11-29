import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentStatisticsTests: XCTestCase {
    func testEmptyContentIsAllZeros() {
        let stats = DocumentStatistics(plainContent: "", words: 0, characters: 0)
        XCTAssertEqual(stats.words, 0)
        XCTAssertEqual(stats.characters, 0)
        XCTAssertEqual(stats.charactersIncludingSpaces, 0)
        XCTAssertEqual(stats.sentences, 0)
        XCTAssertEqual(stats.paragraphs, 0)
        XCTAssertEqual(stats.readingTime.minutes, 0)
    }

    func testCharactersExcludingSpacesDropsWhitespace() {
        // The popover's "Characters" row (spaces excluded) must differ from
        // "Characters with spaces" when the text contains whitespace.
        let stats = DocumentStatistics(plainContent: "Hi world\nhere", words: 3, characters: 13)
        XCTAssertEqual(stats.charactersIncludingSpaces, 13)
        XCTAssertEqual(stats.charactersExcludingSpaces, 11) // "Hiworldhere"
        XCTAssertNotEqual(stats.charactersExcludingSpaces, stats.charactersIncludingSpaces)
    }

    func testSimpleSentence() {
        let stats = DocumentStatistics(plainContent: "Hello world.", words: 2, characters: 12)
        XCTAssertEqual(stats.words, 2)
        XCTAssertEqual(stats.sentences, 1)
        XCTAssertEqual(stats.paragraphs, 1)
    }

    func testMultipleSentenceTerminators() {
        let stats = DocumentStatistics(plainContent: "One. Two! Three?", words: 3, characters: 16)
        XCTAssertEqual(stats.sentences, 3)
    }

    func testParagraphsSeparatedByBlankLine() {
        let stats = DocumentStatistics(plainContent: "P1 line\n\nP2 line", words: 4, characters: 14)
        XCTAssertEqual(stats.paragraphs, 2)
    }

    func testLineCount() {
        XCTAssertEqual(DocumentStatistics.lineCount(of: ""), 0)
        XCTAssertEqual(DocumentStatistics.lineCount(of: "single"), 1)
        XCTAssertEqual(DocumentStatistics.lineCount(of: "a\nb\nc"), 3)
        XCTAssertEqual(DocumentStatistics.lineCount(of: "a\n"), 2)
        XCTAssertEqual(DocumentStatistics.lineCount(of: "\n\n"), 3)
    }

    func testLinesFieldDefaultsToZeroAndStoresPassedValue() {
        XCTAssertEqual(DocumentStatistics(plainContent: "x", words: 1, characters: 1).lines, 0)
        XCTAssertEqual(DocumentStatistics(plainContent: "x", words: 1, characters: 1, lines: 7).lines, 7)
    }

    func testConsecutiveTerminatorsCollapse() {
        let stats = DocumentStatistics(plainContent: "Wait?! Really.", words: 2, characters: 12)
        XCTAssertEqual(stats.sentences, 2)
    }

    func testCJKSentenceTerminators() {
        // Chinese sentences end in full-width 。！？, not ASCII punctuation.
        let stats = DocumentStatistics(plainContent: "你好。世界！真的？", words: 5, characters: 5)
        XCTAssertEqual(stats.sentences, 3)
    }

    func testCJKReadingTimeWeightsGlyphsAtHalfWord() {
        // 800 CJK glyphs read about as fast as 400 English words (2 min at
        // 200 wpm), not 800 (which would read as 4 min).
        let content = String(repeating: "字", count: 800)
        let stats = DocumentStatistics(plainContent: content, words: 800, characters: 800)
        XCTAssertEqual(stats.readingTime.minutes, 2)
    }

    func testLatinReadingTimeUnaffected() {
        let stats = DocumentStatistics(plainContent: "word", words: 400, characters: 4)
        XCTAssertEqual(stats.readingTime.minutes, 2)  // 400 / 200 wpm, no CJK adjustment
    }
}
