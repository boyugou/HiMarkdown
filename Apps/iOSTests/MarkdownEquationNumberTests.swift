import MarkdownCore
import MarkdownRender
import XCTest

/// The iOS editor draws an auto equation number `(n)` beside each plain
/// display-math block, matching the macOS editor and the exporters. These pin
/// the shared numbering data path the iOS draw relies on (reachable from the iOS
/// module): display-math blocks are numbered in document order, and a body that
/// numbers itself (`\tag`) opts out of the overlay number.
final class MarkdownEquationNumberTests: XCTestCase {
    private func mathBlockLocations(in blocks: [MarkdownBlock]) -> [Int] {
        blocks.compactMap { block in
            if case .mathBlock = block.kind { return block.sourceRange.location }
            return nil
        }.sorted()
    }

    func testDisplayBlocksAreNumberedInDocumentOrder() {
        let source = "$$\na = b\n$$\n\nText between.\n\n$$\nc = d\n$$\n"
        let blocks = MarkdownParser().parse(source).blocks
        let numbers = MarkdownEquationLabels.numbersByBlockLocation(in: blocks)
        let ordered = mathBlockLocations(in: blocks).compactMap { numbers[$0] }
        XCTAssertEqual(ordered, [1, 2], "the two display equations number 1 then 2 in document order")
    }

    func testTaggedBodyOptsOutOfTheOverlayNumber() {
        XCTAssertTrue(
            MarkdownEquationLabels.bodySelfNumbers("E = mc^2 \\tag{42}"),
            "a \\tag body numbers itself, so the editor draws no overlay number"
        )
        XCTAssertTrue(
            MarkdownEquationLabels.bodySelfNumbers("x = 1 \\nonumber"),
            "a \\nonumber body opts out"
        )
        XCTAssertFalse(
            MarkdownEquationLabels.bodySelfNumbers("a = b"),
            "a plain body takes the overlay number"
        )
    }
}
