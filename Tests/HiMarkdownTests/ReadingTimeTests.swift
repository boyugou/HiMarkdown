import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ReadingTimeTests: XCTestCase {
    func testEmptyContentHasNoReadingTime() {
        let reading = ReadingTime(wordCount: 0)
        XCTAssertEqual(reading.minutes, 0)
        XCTAssertEqual(reading.displayText, "")
    }

    // Any non-empty content of a minute or less reads as "1 min read"; this
    // codebase does not use a "< 1 min read" variant.
    func testSingleWordReadsAsOneMinute() {
        let reading = ReadingTime(wordCount: 1)
        XCTAssertEqual(reading.minutes, 1)
        XCTAssertEqual(reading.displayText, "1 min read")
    }

    func testExactlyOneMinuteOfWords() {
        let reading = ReadingTime(wordCount: 200)
        XCTAssertEqual(reading.minutes, 1)
        XCTAssertEqual(reading.displayText, "1 min read")
    }

    func testOneWordOverRoundsUp() {
        let reading = ReadingTime(wordCount: 201)
        XCTAssertEqual(reading.minutes, 2)
        XCTAssertEqual(reading.displayText, "2 min read")
    }

    func testFourMinutesOfWords() {
        let reading = ReadingTime(wordCount: 800)
        XCTAssertEqual(reading.minutes, 4)
        XCTAssertEqual(reading.displayText, "4 min read")
    }
}
