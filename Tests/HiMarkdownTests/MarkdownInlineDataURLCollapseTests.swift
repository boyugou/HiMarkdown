import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A base64 `data:` image payload collapses to near-zero width even when the
/// caret is inside the image (revealed/source form), so it never lays out the
/// multi-KB token; source bytes are preserved.
final class MarkdownInlineDataURLCollapseTests: XCTestCase {
    private let payload = String(repeating: "A", count: 200)

    private func source() -> String { "![alt](data:image/png;base64,\(payload))" }

    private func fontSize(at location: Int, activeRanges: [NSRange]) -> CGFloat? {
        let rendered = MarkdownAttributeRenderer().render(source(), width: 700, activeRanges: activeRanges)
        return (rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.pointSize
    }

    private var payloadLocation: Int {
        (source() as NSString).range(of: "base64,").location + ("base64," as NSString).length + 10
    }

    func testPayloadCollapsedWhenConcealed() {
        // Caret outside (concealed) — payload near-zero.
        let size = try? XCTUnwrap(fontSize(at: payloadLocation, activeRanges: [NSRange(location: 0, length: 0)]))
        XCTAssertEqual(size ?? 99, MarkdownAttributeRenderer.concealedMarkupFontSize, accuracy: 0.001)
    }

    func testPayloadCollapsedWhenRevealed() {
        // Caret inside the image span (revealed/source) — payload still near-zero.
        let inside = (source() as NSString).range(of: "base64,").location
        let size = try? XCTUnwrap(fontSize(at: payloadLocation, activeRanges: [NSRange(location: inside, length: 0)]))
        XCTAssertEqual(size ?? 99, MarkdownAttributeRenderer.concealedMarkupFontSize, accuracy: 0.001)
    }

    func testSourcePreserved() {
        let rendered = MarkdownAttributeRenderer().render(
            source(),
            width: 700,
            activeRanges: [NSRange(location: 5, length: 0)]
        )
        XCTAssertEqual(rendered.string, source(), "rendering never mutates the source bytes")
    }

    func testShortDataURLNotForcedCollapsed() {
        // A short payload (<= 24 chars) stays legible rather than collapsed.
        let shortSource = "![a](data:image/png;base64,QUJD)"
        let loc = (shortSource as NSString).range(of: "QUJD").location
        let inside = (shortSource as NSString).range(of: "base64,").location
        let rendered = MarkdownAttributeRenderer().render(
            shortSource,
            width: 700,
            activeRanges: [NSRange(location: inside, length: 0)]
        )
        let size = (rendered.attribute(.font, at: loc, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
        XCTAssertGreaterThan(size, 1, "a short data URL is not force-collapsed")
    }
}
