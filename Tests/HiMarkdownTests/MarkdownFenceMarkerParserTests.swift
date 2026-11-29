import XCTest
@testable import MarkdownCore
@testable import EditorKit

/// Pins MarkdownFenceMarkerParser's acceptance to the block parser's: the
/// two previously disagreed (unbounded indent, no backtick-info rule), so
/// typing/Return behavior and rendering diverged inside indented code.
final class MarkdownFenceMarkerParserTests: XCTestCase {
    func testAcceptsFencesTheParserAccepts() {
        XCTAssertNotNil(MarkdownFenceMarkerParser.marker(in: "```"))
        XCTAssertNotNil(MarkdownFenceMarkerParser.marker(in: "~~~~"))
        XCTAssertNotNil(MarkdownFenceMarkerParser.marker(in: "   ```swift"))
        XCTAssertNotNil(MarkdownFenceMarkerParser.marker(in: "~~~ any`info`ok"))
    }

    func testRejectsWhatTheParserRejects() {
        XCTAssertNil(MarkdownFenceMarkerParser.marker(in: "    ```"), "4-space indent is code")
        XCTAssertNil(MarkdownFenceMarkerParser.marker(in: "``"), "two backticks")
        XCTAssertNil(MarkdownFenceMarkerParser.marker(in: "```a`b"), "backtick in backtick-fence info")
        XCTAssertNil(MarkdownFenceMarkerParser.marker(in: ""))
    }

    func testParityWithTheBlockParserAcrossAFixtureSweep() {
        let parser = MarkdownParser()
        let fixtures = [
            "```", "~~~", "   ```", "    ```", "\t```", "``", "```swift",
            "```a`b", "~~~a`b", "prose", "  ~~~~~~",
        ]
        for line in fixtures {
            let parserOpens = parser.parse(line + "\ncode\n").blocks
                .contains { $0.kind == .fencedCodeDelimiter && $0.sourceRange.location == 0 }
            let helperOpens = MarkdownFenceMarkerParser.marker(in: line) != nil
            XCTAssertEqual(helperOpens, parserOpens, "divergence on \(line.debugDescription)")
        }
    }
}
