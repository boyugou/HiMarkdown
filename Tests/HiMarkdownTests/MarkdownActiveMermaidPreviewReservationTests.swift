import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// While a Mermaid (or `math`) fenced block is edited, the diagram preview drawn
/// below the source must reserve its full height as paragraph spacing on the
/// closing fence, so the following section is pushed down rather than overlapped.
/// The fence-decoration post-pass must not shrink that reservation back to the
/// default code-block gap.
final class MarkdownActiveMermaidPreviewReservationTests: XCTestCase {
    func testActiveMermaidClosingFenceReservesPreviewHeight() throws {
        let source = "```mermaid\nflowchart TD\nA --> B\n```\n\nNext section.\n"
        let ns = source as NSString
        let caret = ns.range(of: "flowchart").location
        let previewImage = NSImage(size: NSSize(width: 360, height: 280))

        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)],
            mermaidImageProvider: { _ in previewImage }
        )

        // The closing ``` fence line carries the reservation.
        let closingFence = ns.range(of: "```", options: .backwards)
        let para = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: closingFence.location, effectiveRange: nil) as? NSParagraphStyle,
            "closing fence should have a paragraph style"
        )
        // The diagram is ~280pt tall; the reserved gap below the fence must clear
        // it (the bug shrank this to the ~14pt default code-block gap, so the
        // diagram overlapped the next section).
        XCTAssertGreaterThan(
            para.paragraphSpacing,
            200,
            "closing fence must reserve the preview height, not the default gap"
        )
    }

    /// Opening a diagram fires a source-ordered partial render that installs the
    /// preview on the closing fence before the fence is styled. The closing ```
    /// must still get the code-panel indent (not sit at zero indent, escaping the
    /// panel) while keeping the reserved preview height.
    func testActiveMermaidClosingFenceStaysIndentedOnPartialRender() throws {
        let source = "```mermaid\nflowchart TD\nA --> B\n```\n\nNext section.\n"
        let ns = source as NSString
        let caret = ns.range(of: "flowchart").location
        let previewImage = NSImage(size: NSSize(width: 360, height: 280))

        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let sourceOrdered = document.blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
        let closingFence = ns.range(of: "```", options: .backwards)
        // A caret-enter restyle renders only the touched window, source-ordered.
        let window = NSRange(location: 0, length: NSMaxRange(closingFence))

        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)],
            restrictedTo: window,
            sourceOrderedBlocks: sourceOrdered,
            mermaidImageProvider: { _ in previewImage }
        )

        let para = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: closingFence.location, effectiveRange: nil) as? NSParagraphStyle,
            "closing fence should have a paragraph style"
        )
        XCTAssertEqual(
            para.headIndent,
            MarkdownCodeBlockMetrics.sourceHorizontalInset,
            accuracy: 0.5,
            "opened closing fence keeps the code-panel indent, not zero indent"
        )
        XCTAssertEqual(para.firstLineHeadIndent, MarkdownCodeBlockMetrics.sourceHorizontalInset, accuracy: 0.5)
        XCTAssertGreaterThan(para.paragraphSpacing, 200, "still reserves the preview height below the opened fence")
    }
}
