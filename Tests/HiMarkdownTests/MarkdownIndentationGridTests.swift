import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Indent and outdent snap list/quote indentation to the 2-space grid, so they
/// are clean inverses and a stray off-grid indent is normalized rather than
/// nudged one column at a time.
final class MarkdownIndentationGridTests: XCTestCase {
    private func edited(_ text: String, _ direction: MarkdownBlockIndentationDirection) -> String? {
        MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0),
            direction: direction
        )?.replacementString
    }

    func testOutdentFromOffGridThreeSpacesSnapsToTwo() {
        XCTAssertEqual(edited("   - x", .outdent), "  - x", "3 spaces outdents to the grid column at 2, not 1")
    }

    func testIndentFromOffGridOneSpaceSnapsToTwo() {
        XCTAssertEqual(edited(" - x", .indent), "  - x", "1 space indents up to the grid column at 2, not 3")
    }

    func testIndentFromOffGridThreeSpacesSnapsToFour() {
        XCTAssertEqual(edited("   - x", .indent), "    - x")
    }

    func testCleanIndentOutdentRoundTrips() {
        let indented = edited("- x", .indent)
        XCTAssertEqual(indented, "  - x")
        XCTAssertEqual(edited("  - x", .outdent), "- x", "outdent undoes indent on the grid")
    }

    func testOutdentTwoSpacesGoesToZero() {
        XCTAssertEqual(edited("  - x", .outdent), "- x")
    }

    func testOutdentFourSpacesGoesToTwo() {
        XCTAssertEqual(edited("    - x", .outdent), "  - x")
    }

    func testOutdentAtColumnZeroIsNoChange() {
        XCTAssertNil(edited("- x", .outdent), "nothing to outdent at the left margin")
    }

    func testBlockquoteSnapsToGridToo() {
        XCTAssertEqual(edited("   > q", .outdent), "  > q")
    }

    func testOrderedItemSnapsToGrid() {
        XCTAssertEqual(edited("   1. x", .outdent), "  1. x")
    }
}
