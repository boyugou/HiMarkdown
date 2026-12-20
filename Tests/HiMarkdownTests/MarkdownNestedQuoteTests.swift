import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownNestedQuoteTests: XCTestCase {
    func testMarkerRunDepthAndRange() {
        func run(_ s: String) -> (Int, String) {
            let ns = s as NSString
            let r = MarkdownBlockquote.markerRun(atLineStart: 0, in: ns)
            return (r.depth, ns.substring(with: r.range))
        }
        XCTAssertEqual(run("> one").0, 1)
        XCTAssertEqual(run("> one").1, "> ")
        XCTAssertEqual(run("> > two").0, 2)
        XCTAssertEqual(run("> > two").1, "> > ")
        XCTAssertEqual(run(">>tight").0, 2)
        XCTAssertEqual(run("plain").0, 0)
        XCTAssertEqual(run("   > indented").0, 1)
    }

    func testNestedQuoteStepsInByDepth() {
        let source = "> Outer quote\n> > Nested quote\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        func indent(_ s: String) -> CGFloat {
            (rendered.attribute(
                .paragraphStyle,
                at: ns.range(of: s).location,
                effectiveRange: nil
            ) as? NSParagraphStyle)?.headIndent ?? 0
        }
        XCTAssertGreaterThan(indent("> > Nested"), indent("> Outer"), "nested quote did not step in")
    }

    func testNestedQuoteInnerMarkerIsConcealed() {
        // The whole `> > ` run must be concealed when the block is not active —
        // a nested quote must never show a literal `>` in its text.
        let source = "> Outer quote\n> > Nested quote\n"
        let ns = source as NSString
        // caret far from the nested line so it conceals
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let nestedLine = ns.range(of: "> > Nested").location
        // The inner `>` is the third character of the line (>, space, >).
        let innerMarker = rendered.attribute(.foregroundColor, at: nestedLine + 2, effectiveRange: nil) as? NSColor
        XCTAssertEqual(
            innerMarker,
            NSColor.clear,
            "inner quote marker should be concealed, not rendered as literal text"
        )
    }

    func testSingleQuoteIndentUnchanged() {
        // Depth-1 quotes must keep their original 18pt indent (no regression).
        let source = "> Just one level\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let indent = (rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "Just").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent
        XCTAssertEqual(indent, 18)
    }
}
