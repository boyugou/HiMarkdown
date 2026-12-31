import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownNestedQuoteTests: XCTestCase {
    func testDeepQuotesListsAndCodeKeepAWritingColumn() {
        let prefix = String(repeating: ">", count: 24) + " "
        let quote = ["Line", "- A list", "  - [ ] A task", "```", "    let x = 2", "```"]
            .map { prefix + $0 }.joined(separator: "\n")
        let nested = (0..<12).map { String(repeating: "  ", count: $0) + "- item" }.joined(separator: "\n")
        let source = [quote, nested, "> [!NOTE]\n" + prefix + "1. [ ] Detail", "After."].joined(separator: "\n\n")
        for size in [17.0, 27, 42] {
            let renderer = MarkdownAttributeRenderer(settings: .default.withBodyFontSize(size))
            for width in [CGFloat(120), 158, 351] {
                let rendered = renderer.render(source, width: width)
                let text = NSRange(location: 0, length: rendered.length)
                rendered.enumerateAttribute(.paragraphStyle, in: text) { value, range, _ in
                    guard let style = value as? NSParagraphStyle else { return }
                    let line = (source as NSString).substring(with: range)
                    let leading = max(style.headIndent, style.firstLineHeadIndent)
                    let room = width + min(0, style.tailIndent) - leading
                    XCTAssertGreaterThanOrEqual(
                        room,
                        min(CGFloat(size), width / 4),
                        "\(line) at \(width), size \(size)"
                    )
                }
            }
        }
    }

    @MainActor
    func testNarrowingAndWideningRestoresTheQuoteDepthAndFollowingLine() throws {
        let prefix = String(repeating: ">", count: 18) + " "
        let source = prefix + "Field notes\r\n\r\nAfter"
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.updateText(source)
        let last = (source as NSString).range(of: "After")
        for width in [820.0, 246, 820] {
            host.window.setContentSize(NSSize(width: width, height: 480))
            container.layoutSubtreeIfNeeded()
            container.finalizeDeferredWidthTracking()
            container.ensureFullDocumentLayout()
            let bars = view.quoteDecorations(in: view.bounds).bars
            let first = try XCTUnwrap(view.glyphRect(forCharacterRange: (source as NSString).range(of: "Field")))
            let following = try XCTUnwrap(view.glyphRect(forCharacterRange: last))
            XCTAssertGreaterThan(following.minY, first.minY)
            XCTAssertLessThan(following.maxY, container.bounds.height)
            XCTAssertTrue(bars.allSatisfy { $0.rect.maxX <= first.minX })
            XCTAssertGreaterThan(bars.count, 0)
            if width == 820 { XCTAssertEqual(bars.count, 18) }
            XCTAssertEqual(view.string, source)
        }
    }

    @MainActor
    func testNarrowListKeepsBothQuoteBarsClearOfText() throws {
        let host = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 208, height: 480))
        let source = "- Notes\n  >> text\n\nAfter"
        host.container.updateText(source)
        host.container.ensureFullDocumentLayout()
        let view = host.container.textView
        let text = try XCTUnwrap(view.glyphRect(forCharacterRange: (source as NSString).range(of: "text")))
        let bars = view.quoteDecorations(in: view.bounds).bars
        XCTAssertEqual(bars.count, 2)
        for bar in bars { XCTAssertLessThanOrEqual(bar.rect.maxX, text.minX) }
        for (outer, inner) in zip(bars, bars.dropFirst()) {
            XCTAssertLessThanOrEqual(outer.rect.maxX, inner.rect.minX)
        }
    }

    @MainActor
    func testCompressedCalloutEndsAboveItsShallowerSibling() throws {
        let host = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 208, height: 480))
        let source = ">>> [!NOTE]\n>>> body\n>> sibling\n\nAfter"
        host.container.updateText(source)
        host.container.ensureFullDocumentLayout()
        let view = host.container.textView
        let panel = try XCTUnwrap(view.quoteDecorations(in: view.bounds).callouts.first).panel
        let body = try XCTUnwrap(view.glyphRect(forCharacterRange: (source as NSString).range(of: "body")))
        let sibling = try XCTUnwrap(view.glyphRect(forCharacterRange: (source as NSString).range(of: "sibling")))
        XCTAssertGreaterThan(panel.maxY, body.midY)
        XCTAssertLessThanOrEqual(panel.maxY, sibling.midY)
    }

    @MainActor
    func testNarrowingKeepsCodeInsideItsQuotedListPanel() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let source = ">> - a\n>>   ```\n>>   abc\n>>   ```\n\nAfter"
        host.container.updateText(source)
        let view = host.container.textView
        for width in [820.0, 208, 246, 820] {
            host.window.setContentSize(NSSize(width: width, height: 480))
            host.container.layoutSubtreeIfNeeded()
            host.container.finalizeDeferredWidthTracking()
            host.container.ensureFullDocumentLayout()
            let panel = try XCTUnwrap(view.codeBlockPanels().first).rect
            let code = try XCTUnwrap(view.glyphRect(forCharacterRange: (source as NSString).range(of: "abc")))
            XCTAssertGreaterThanOrEqual(code.minX, panel.minX)
            XCTAssertLessThanOrEqual(code.maxX, panel.maxX)
            XCTAssertEqual(view.string, source)
        }
    }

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

    func testTheTextOfAQuoteStandsBehindItsBar() {
        let source = "> Just one level\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let indent = (rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "Just").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent
        XCTAssertEqual(indent, MarkdownPageMetrics(bodySize: 17).quoteIndent)
    }
}
