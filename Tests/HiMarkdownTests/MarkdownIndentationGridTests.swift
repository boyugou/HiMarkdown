import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownIndentationGridTests: XCTestCase {
    private func edited(_ text: String, _ direction: MarkdownBlockIndentationDirection) -> String? {
        let source = text as NSString
        guard let edit = MarkdownBlockEditor.indentationEdit(
            text: text, selectedRange: NSRange(location: source.length, length: 0), direction: direction
        ) else { return nil }
        return source.replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    func testIndentAndOutdentRoundTripWithAPrecedingSibling() {
        let original = "- root\n- item"
        let nested = "- root\n  - item"
        XCTAssertEqual(edited(original, .indent), nested)
        XCTAssertEqual(edited(nested, .outdent), original)
    }

    func testOutdentUsesTheParentColumnInsteadOfTheNearestEvenColumn() {
        XCTAssertEqual(edited("- root\n   - item", .outdent), "- root\n- item")
        XCTAssertEqual(edited("1. root\n   - parent\n     - item", .outdent), "1. root\n   - parent\n   - item")
    }

    func testAChildWithoutAPrecedingSiblingStaysAtItsLevel() {
        XCTAssertNil(edited("- root\n  - first child", .indent))
    }

    func testAFirstItemCannotBeIndented() {
        XCTAssertNil(edited("- item", .indent))
        XCTAssertNil(edited(" - item", .indent))
    }

    func testOutdentNormalizesAnOrphanItemToTheLeftMargin() {
        XCTAssertEqual(edited("    - item", .outdent), "- item")
        XCTAssertEqual(edited("   1. item", .outdent), "1. item")
    }

    func testOutdentAtColumnZeroIsNoChange() {
        XCTAssertNil(edited("- item", .outdent))
    }

    func testBlockquoteKeepsItsOwnIndentationPolicy() {
        XCTAssertEqual(edited("   > q", .outdent), "  > q")
    }
}
