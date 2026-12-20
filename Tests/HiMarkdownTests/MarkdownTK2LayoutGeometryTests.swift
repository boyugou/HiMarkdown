import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Verifies that the glyph-overlay space reservation actually produces the
/// intended geometry when laid out by the editor's real TextKit 2 stack
/// (`NSTextContentStorage` + `NSTextLayoutManager`) — not merely that the
/// attributes survive. Guards the silent-bug class where an overlay's
/// attribute is present but the carrier line reserves the wrong size, so the
/// drawn glyph overlaps neighbouring text.
final class MarkdownTK2LayoutGeometryTests: XCTestCase {
    @MainActor
    private func layoutHeightOfCarrierLine(_ attributed: NSAttributedString, carrierLocation: Int) -> CGFloat {
        let container = NSTextContainer(size: NSSize(width: 700, height: 100_000))
        container.lineFragmentPadding = 0
        let layoutManager = NSTextLayoutManager()
        let contentStorage = NSTextContentStorage()
        contentStorage.addTextLayoutManager(layoutManager)
        layoutManager.textContainer = container
        contentStorage.textStorage?.setAttributedString(attributed)
        layoutManager.ensureLayout(for: layoutManager.documentRange)

        guard let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: carrierLocation),
              let fragment = layoutManager.textLayoutFragment(for: location) else {
            return 0
        }
        return fragment.layoutFragmentFrame.height
    }

    @MainActor
    func testTableCarrierLineReservesGridHeight() {
        let source = """
        | h1 | h2 |
        |---|---|
        | a | b |
        | c | d |
        plain
        """
        let plain = (source as NSString).range(of: "plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: plain, length: 0)]
        )
        let height = layoutHeightOfCarrierLine(rendered, carrierLocation: 0)
        // 3 visible rows (header + 2 data) must reserve clearly more than a
        // single text line (~20pt). If the tall-font reservation failed, this
        // collapses to ~1 line and the grid would overlap following text.
        XCTAssertGreaterThan(
            height,
            50,
            "table carrier line did not reserve grid height (got \(height)pt) — grid would overlap text"
        )
    }
}
