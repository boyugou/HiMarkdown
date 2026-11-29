import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The math-gate index must answer identically to the linear
/// `MarkdownTextViewContainer.locationIsInMath` oracle at every caret location,
/// so swapping per-keystroke callers onto the O(log n) index changes cost, not
/// behavior.
final class MarkdownMathRangeIndexTests: XCTestCase {
    private let corpus: [String] = [
        "plain prose with no math at all, just words.",
        "inline $x + 1$ math in a sentence.",
        "edge $a$ here",
        "price is $5 and $10, not math.",
        "$$\na = b\n$$",
        "before\n\n$$\nc = d \\label{eq}\n$$\n\nafter",
        "two $p$ and $q$ inline spans plus $$\nr = s\n$$ block",
        "mix\n$$\n\\sum_i x_i\n$$\ntext $y^2$ more\n\n$$\nz = 0\n$$",
        "$inline at start$ then prose",
        "trailing inline math $w$"
    ]

    func testIndexMatchesLinearOracleAtEveryLocation() {
        for source in corpus {
            let document = MarkdownParser().parse(source)
            let index = MarkdownMathRangeIndex(document: document)
            let length = (source as NSString).length
            for location in 0...length {
                let expected = MarkdownTextViewContainer.locationIsInMath(
                    location, blocks: document.blocks, spans: document.spans
                )
                XCTAssertEqual(
                    index.contains(location: location), expected,
                    "math-gate mismatch at \(location) in \(source.debugDescription)"
                )
            }
        }
    }

    func testNoMathDocumentReportsNoMathAnywhere() {
        let document = MarkdownParser().parse("# Heading\n\nJust prose, no dollar signs.")
        let index = MarkdownMathRangeIndex(document: document)
        let length = (document.source as NSString).length
        for location in 0...length {
            XCTAssertFalse(index.contains(location: location))
        }
    }
}
