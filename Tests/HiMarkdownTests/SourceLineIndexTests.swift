import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SourceLineIndexTests: XCTestCase {
    func testBuildsLineRangesIncludingLineBreaks() {
        let source = "One\nTwo\r\nThree"
        let index = SourceLineIndex(source)

        XCTAssertEqual(index.lines.map(\.contentRange), [
            NSRange(location: 0, length: 3),
            NSRange(location: 4, length: 3),
            NSRange(location: 9, length: 5)
        ])

        XCTAssertEqual(index.lines.map(\.fullRange), [
            NSRange(location: 0, length: 4),
            NSRange(location: 4, length: 5),
            NSRange(location: 9, length: 5)
        ])
    }

    func testExpandsEditRangeToContainingLine() {
        let source = "Alpha\nBeta\nGamma"
        let index = SourceLineIndex(source)

        XCTAssertEqual(
            index.affectedFullLineRange(for: NSRange(location: 8, length: 1)),
            NSRange(location: 6, length: 5)
        )
    }

    func testExpandsMultilineEditRangeToTouchedLines() {
        let source = "Alpha\nBeta\nGamma"
        let index = SourceLineIndex(source)

        XCTAssertEqual(
            index.affectedFullLineRange(for: NSRange(location: 3, length: 8)),
            NSRange(location: 0, length: 11)
        )
    }

    func testDirectAffectedLineRangeMatchesIndexAcrossEverySweepPosition() {
        // The reparse planner uses the direct NSString form so a keystroke no
        // longer rebuilds the whole line table; the two implementations must
        // agree on every edit position and length, including the caret-at-
        // line-boundary widening and end-of-document edge cases.
        let sources = [
            "Alpha\nBeta\nGamma",
            "One\nTwo\r\nThree\n",
            "\n\nLeading blanks\n\n",
            "single",
            "trailing newline\n"
        ]
        for source in sources {
            let index = SourceLineIndex(source)
            let ns = source as NSString
            for location in 0...ns.length {
                for length in [0, 1, 3, 7] where location + length <= ns.length {
                    let range = NSRange(location: location, length: length)
                    XCTAssertEqual(
                        SourceLineIndex.affectedFullLineRange(for: range, in: ns),
                        index.affectedFullLineRange(for: range),
                        "divergence for \(range) in \(source.debugDescription)"
                    )
                }
            }
        }
    }
}
