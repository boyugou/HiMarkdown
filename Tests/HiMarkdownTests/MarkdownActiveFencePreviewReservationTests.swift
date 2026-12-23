import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An actively-edited `mermaid` / `math` fence reserves the gap below its closing
/// fence (as paragraph spacing) for the preview drawn there, in BOTH full and
/// partial renders. The closing-fence delimiter is a separate block styled in
/// source order on a partial render (after the reservation), so it must not
/// restyle the line as code and shrink the reserved gap — otherwise the preview
/// overlaps the next block (the caret-enter "double render").
final class MarkdownActiveFencePreviewReservationTests: XCTestCase {
    private func closingFenceSpacing(
        _ source: String,
        caretNeedle: String,
        restricted: Bool,
        drawsPreview: Bool = true,
        provider: ((String) -> PlatformImage?)? = nil
    ) -> CGFloat? {
        let ns = source as NSString
        let caret = ns.range(of: caretNeedle).location
        let closing = ns.range(of: "```", options: .backwards)
        var renderer = MarkdownAttributeRenderer()
        renderer.drawsActiveMathBlockPreview = drawsPreview
        let rendered = renderer.render(
            document: renderer.parse(source),
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)],
            restrictedTo: restricted ? NSRange(location: 0, length: NSMaxRange(closing)) : nil,
            mermaidImageProvider: provider
        )
        return (rendered.attribute(.paragraphStyle, at: closing.location, effectiveRange: nil) as? NSParagraphStyle)?
            .paragraphSpacing
    }

    func testMathFenceReservesPreviewGapInFullAndPartialRenders() {
        let source = "```math\n\\nabla \\cdot \\vec{E} = \\frac{\\rho}{\\varepsilon_0}\n```\n\n# Next\n"
        XCTAssertGreaterThan(
            closingFenceSpacing(source, caretNeedle: "nabla", restricted: false) ?? 0,
            50,
            "full render reserves the math preview gap"
        )
        XCTAssertGreaterThan(
            closingFenceSpacing(source, caretNeedle: "nabla", restricted: true) ?? 0,
            50,
            "partial (caret-enter) render also reserves the math preview gap"
        )
    }

    func testMermaidFenceReservesPreviewGapInFullAndPartialRenders() {
        let source = "```mermaid\nflowchart TD\nA --> B\n```\n\n# Next\n"
        let img = NSImage(size: NSSize(width: 360, height: 280))
        XCTAssertGreaterThan(
            closingFenceSpacing(source, caretNeedle: "flowchart", restricted: false, provider: { _ in img }) ?? 0,
            200,
            "full render reserves the mermaid preview gap"
        )
        XCTAssertGreaterThan(
            closingFenceSpacing(source, caretNeedle: "flowchart", restricted: true, provider: { _ in img }) ?? 0,
            200,
            "partial (caret-enter) render also reserves the mermaid preview gap"
        )
    }

    func testActiveMermaidPreviewFitsThePanelAndReservesItsScaledHeight() throws {
        let source = "```mermaid\nflowchart LR\nA --> B\n```\n\nNext paragraph\n"
        let image = NSImage(size: NSSize(width: 400, height: 200))
        let text = source as NSString
        let caret = text.range(of: "flowchart").location
        let closing = text.range(of: "```", options: .backwards).location
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)

        for restricted in [false, true] {
            for width: CGFloat in [292.5, 552] {
                let rendered = renderer.render(
                    document: document,
                    width: width,
                    activeRanges: [NSRange(location: caret, length: 0)],
                    restrictedTo: restricted ? NSRange(location: 0, length: closing + 3) : nil,
                    mermaidImageProvider: { _ in image }
                )
                let preview = try XCTUnwrap(rendered.attribute(
                    .hiMarkdownMathPreview,
                    at: closing,
                    effectiveRange: nil
                ) as? MarkdownMathPreviewGlyph)
                let paragraph = try XCTUnwrap(rendered.attribute(
                    .paragraphStyle,
                    at: closing,
                    effectiveRange: nil
                ) as? NSParagraphStyle)
                let availableWidth = width - 2 * MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
                XCTAssertEqual(preview.drawSize.width, min(availableWidth, image.size.width), accuracy: 0.01)
                XCTAssertEqual(preview.drawSize.width / preview.drawSize.height, 2, accuracy: 0.01)
                // The bottom of the panel, the separator and the space around it. The next block
                // brings its own distance.
                let metrics = MarkdownPageMetrics(bodySize: 17)
                XCTAssertEqual(
                    paragraph.paragraphSpacing,
                    preview.drawSize.height + metrics.codePadding + metrics.textRise + 18, accuracy: 0.01
                )
            }
        }
    }

    func testFencedMathAndMermaidReserveNoGapWhenPreviewDrawingDisabled() {
        // A host that does not paint the preview-below (iOS) reserves no gap below
        // an actively-edited ```math / ```mermaid fence, so the source has no dead
        // band beneath it.
        let math = "```math\n\\nabla \\cdot \\vec{E} = \\frac{\\rho}{\\varepsilon_0}\n```\n\n# Next\n"
        XCTAssertLessThan(
            closingFenceSpacing(math, caretNeedle: "nabla", restricted: false, drawsPreview: false) ?? 0,
            30,
            "math fence reserves no preview gap when preview drawing is off"
        )

        let mermaid = "```mermaid\nflowchart TD\nA --> B\n```\n\n# Next\n"
        let img = NSImage(size: NSSize(width: 360, height: 280))
        XCTAssertLessThan(
            closingFenceSpacing(
                mermaid,
                caretNeedle: "flowchart",
                restricted: false,
                drawsPreview: false,
                provider: { _ in img }
            ) ?? 0,
            30,
            "mermaid fence reserves no preview gap when preview drawing is off"
        )
    }
}
