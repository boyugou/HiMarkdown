import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLineEndingInferenceTests: XCTestCase {
    func testFindsLineEndingInsideRange() {
        let source = "alpha\r\nbeta\ngamma\rdelta" as NSString

        XCTAssertEqual(MarkdownLineEndingInference.lineEnding(in: source, startingAt: 0, before: 8), "\r\n")
        XCTAssertEqual(MarkdownLineEndingInference.lineEnding(in: source, startingAt: 7, before: 13), "\n")
        XCTAssertEqual(MarkdownLineEndingInference.lineEnding(in: source, startingAt: 13, before: source.length), "\r")
    }

    func testFindsNearestLineEndingBeforeInsertion() {
        let source = "alpha\r\nbeta\ngamma" as NSString

        XCTAssertEqual(
            MarkdownLineEndingInference.lineEndingBeforeInsertion(in: source, insertionLocation: source.length),
            "\n"
        )
        XCTAssertEqual(
            MarkdownLineEndingInference.lineEndingBeforeInsertion(in: source, insertionLocation: 7),
            "\r\n"
        )
        XCTAssertNil(MarkdownLineEndingInference.lineEndingBeforeInsertion(in: source, insertionLocation: 0))
    }

    func testInferredNewlinePrefersCurrentLineEndingThenPreviousLineEnding() {
        let source = "alpha\r\nbeta\ngamma" as NSString
        let currentLine = source.lineRange(for: NSRange(location: 7, length: 0))
        let finalLine = source.lineRange(for: NSRange(location: source.length, length: 0))

        XCTAssertEqual(
            MarkdownLineEndingInference.inferredNewline(
                in: source,
                lineRange: currentLine,
                insertionLocation: currentLine.location
            ),
            "\n"
        )
        XCTAssertEqual(
            MarkdownLineEndingInference.inferredNewline(
                in: source,
                lineRange: finalLine,
                insertionLocation: finalLine.location
            ),
            "\n"
        )
    }

    func testTrailingLineEndingHelpersHandleLFCRLFAndCR() {
        XCTAssertTrue(MarkdownLineEndingInference.hasTrailingLineEnding("alpha\n"))
        XCTAssertTrue(MarkdownLineEndingInference.hasTrailingLineEnding("alpha\r\n"))
        XCTAssertTrue(MarkdownLineEndingInference.hasTrailingLineEnding("alpha\r"))
        XCTAssertFalse(MarkdownLineEndingInference.hasTrailingLineEnding("alpha"))

        XCTAssertEqual(MarkdownLineEndingInference.removingTrailingLineEnding(from: "alpha\n"), "alpha")
        XCTAssertEqual(MarkdownLineEndingInference.removingTrailingLineEnding(from: "alpha\r\n"), "alpha")
        XCTAssertEqual(MarkdownLineEndingInference.removingTrailingLineEnding(from: "alpha\r"), "alpha")
        XCTAssertEqual(MarkdownLineEndingInference.removingTrailingLineEnding(from: "alpha"), "alpha")
    }
}
