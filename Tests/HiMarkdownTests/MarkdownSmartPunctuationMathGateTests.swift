import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownSmartPunctuationMathGateTests: XCTestCase {
    private func isInMath(_ location: Int, _ source: String) -> Bool {
        let document = MarkdownParser().parse(source)
        return MarkdownTextViewContainer.locationIsInMath(location, blocks: document.blocks, spans: document.spans)
    }

    func testInlineMathSpanIsDetected() {
        // `a $x+1$ b`: the inline-math span covers indices 2...6 (`$x+1$`).
        let source = "a $x+1$ b"
        XCTAssertTrue(isInMath(4, source), "inside the math content")
        XCTAssertTrue(isInMath(3, source), "just inside the opening delimiter")
        XCTAssertFalse(isInMath(0, source), "the leading 'a' is prose")
        XCTAssertFalse(isInMath(8, source), "the trailing 'b' is prose")
    }

    func testMathBlockIsDetected() {
        let source = "before\n$$\nx + 1\n$$\nafter"
        let body = (source as NSString).range(of: "x + 1").location
        XCTAssertTrue(isInMath(body + 1, source), "inside the display-math body")
        XCTAssertFalse(isInMath(1, source), "the 'before' paragraph is prose")
        XCTAssertFalse(
            isInMath((source as NSString).range(of: "after").location, source),
            "the 'after' paragraph is prose"
        )
    }

    func testPlainProseIsNotMath() {
        XCTAssertFalse(isInMath(3, "just some prose with a $ sign but no closing"))
    }
}
