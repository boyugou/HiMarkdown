import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A long run of consecutive non-blank lines (a big table/list, or unwrapped
/// prose) previously made block parsing O(n²): `parseSetextHeadings` rescanned
/// the whole paragraph run from every line looking for a setext underline. The
/// run is now skipped once no underline is found.
final class MarkdownConsecutiveLineParsePerfTests: XCTestCase {
    func testManyConsecutiveLinesParseLinearly() {
        let parser = MarkdownParser()
        let input = String(repeating: "hello world\n", count: 10_000)
        let start = Date()
        _ = parser.parse(input)
        XCTAssertLessThan(-start.timeIntervalSinceNow, 1.0, "consecutive-line parse regressed to quadratic")
    }

    func testLargeTableParsesLinearly() {
        let parser = MarkdownParser()
        var table = "| a | b |\n|---|---|\n"
        for _ in 0..<10_000 { table += "| 1 | 2 |\n" }
        let start = Date()
        _ = parser.parse(table)
        XCTAssertLessThan(-start.timeIntervalSinceNow, 2.0)
    }

    func testSetextHeadingsStillParse() {
        let parser = MarkdownParser()
        XCTAssertTrue(parser.parse("Title\n=====\n").blocks.contains { $0.kind == .heading(level: 1) })
        XCTAssertTrue(parser.parse("Multi\nline\n-----\n").blocks.contains { $0.kind == .heading(level: 2) })
        // A setext heading following a run of plain lines still resolves.
        let mixed = parser.parse("a\nb\nc\n\nTitle\n===\n")
        XCTAssertTrue(mixed.blocks.contains { $0.kind == .heading(level: 1) })
    }
}
