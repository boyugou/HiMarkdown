import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Nested items follow the actual ancestry of their markers, including
/// variable-width numbered parents. Marker-less code retains its classification.
final class MarkdownDeepNestedListTests: XCTestCase {
    private func orderedBlocks(_ source: String) -> [MarkdownBlock] {
        MarkdownParser().parse(source).blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
    }

    func testUnorderedListNestsAtAnyDepth() {
        let blocks = orderedBlocks("- a\n  - b\n    - c")

        XCTAssertEqual(blocks.map(\.kind), [.unorderedListItem, .unorderedListItem, .unorderedListItem])
        XCTAssertFalse(blocks.contains { $0.kind == .indentedCodeBlock })
    }

    func testNestedUnorderedDepthsDerivedFromIndentation() {
        let renderer = MarkdownAttributeRenderer()
        let source = "- a\n  - b\n    - c"
        let blocks = orderedBlocks(source)

        XCTAssertEqual(blocks.map { renderer.listDepth(for: $0, source: source) }, [0, 1, 2])
    }

    func testOrderedListNestsWithMarkerWidthIndentation() {
        let blocks = orderedBlocks("1. a\n   1. b\n      1. c")

        XCTAssertEqual(blocks.map(\.kind), [.orderedListItem, .orderedListItem, .orderedListItem])
        XCTAssertFalse(blocks.contains { $0.kind == .indentedCodeBlock })
    }

    func testDisplayDepthFollowsParentsInsteadOfCountingSpaces() {
        let renderer = MarkdownAttributeRenderer()
        let examples = [
            ("99. a\n    1. b\n       1. c", [0, 1, 2]),
            ("- a\n  - b\n- c\n    - d", [0, 1, 0, 1]),
            ("1. a\n  2. b", [0, 0]),
            ("- [ ] a\n  - [ ] b", [0, 1]),
        ]
        for (source, expected) in examples {
            let blocks = orderedBlocks(source)
            XCTAssertEqual(blocks.map { renderer.listDepth(for: $0, source: source) }, expected, source)
        }
    }

    func testPlainFourSpaceLineStaysIndentedCode() {
        let blocks = orderedBlocks("Before\n\n    plain code line\n\nAfter")

        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .blank, .indentedCodeBlock, .blank, .paragraph])
    }

    func testFourSpaceIndentedMarkerIsNestedListItem() {
        let blocks = orderedBlocks("- a\n    - deep")

        XCTAssertEqual(blocks.map(\.kind), [.unorderedListItem, .unorderedListItem])
        XCTAssertFalse(blocks.contains { $0.kind == .indentedCodeBlock })
    }

    func testTaskListNestsAtFourSpaceIndent() {
        let blocks = orderedBlocks("- [ ] a\n    - [ ] b")

        XCTAssertEqual(blocks.map(\.kind), [.taskListItem(isCompleted: false), .taskListItem(isCompleted: false)])
        XCTAssertFalse(blocks.contains { $0.kind == .indentedCodeBlock })
    }

    func testIndentedMarkerInsideFencedCodeBlockIsUnaffected() {
        // The fenced code block governs the indented `- x` line: it spans that
        // line's content regardless of how the per-line classifier labels it,
        // so the fence stays intact and inline spans inside it are suppressed.
        let source = "```\n    - **x**\n```"
        let document = MarkdownParser().parse(source)
        let fence = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: nil) })

        XCTAssertEqual(NSMaxRange(fence.sourceRange), (source as NSString).length)
        XCTAssertFalse(document.spans.contains { $0.kind == .strong })
    }

    func testFourSpaceIndentedBlockquoteRemainsIndentedCode() {
        let blocks = orderedBlocks("Before\n\n    > not a quote\n\nAfter")

        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .blank, .indentedCodeBlock, .blank, .paragraph])
    }
}
