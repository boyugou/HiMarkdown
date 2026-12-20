import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Focus Mode dims inactive paragraphs by overriding their foreground color.
/// Concealed markup and block/inline image-glyph carriers are hidden with a
/// `.clear` foreground while their font is sized to reserve the image's height,
/// so a blanket recolor would reveal a giant stray glyph behind a Mermaid / math
/// / image block (observed live as a huge "g" over a Mermaid diagram). These
/// tests pin the fix: dimming preserves transparent (concealed) spans.
@MainActor
final class MarkdownFocusModeConcealmentTests: XCTestCase {
    private func color(_ attributed: NSAttributedString, at location: Int) -> NSColor? {
        attributed.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
    }

    func testFocusDimmingPreservesConcealedCarrierButDimsVisibleText() {
        // Two paragraphs: "ab" then "cd". "a" simulates a concealed carrier
        // (clear foreground + tiny reserved font), "b"/"cd" are visible text.
        let source = "ab\ncd"
        let attributed = NSMutableAttributedString(string: source)
        let full = NSRange(location: 0, length: attributed.length)
        attributed.addAttribute(.foregroundColor, value: NSColor.black, range: full)
        attributed.addAttributes(
            [.foregroundColor: NSColor.clear, .font: NSFont.systemFont(ofSize: 0.1)],
            range: NSRange(location: 0, length: 1) // "a" concealed carrier
        )

        let renderer = MarkdownAttributeRenderer()
        // Caret in the second paragraph ("cd"), so the first paragraph is inactive
        // and gets dimmed.
        renderer.applyFocusModeDimming(
            to: attributed,
            activeRanges: [NSRange(location: 4, length: 0)],
            source: source
        )

        // The concealed carrier must STAY transparent (the regression).
        XCTAssertEqual(
            color(attributed, at: 0)?.alphaComponent,
            0,
            "focus dimming must not recolor a concealed (clear) carrier glyph"
        )
        // Visible text in the inactive paragraph must be dimmed (no longer black,
        // and not transparent).
        let dimmedB = color(attributed, at: 1)
        XCTAssertNotEqual(dimmedB, NSColor.black, "visible inactive text should be dimmed")
        XCTAssertNotEqual(dimmedB?.alphaComponent, 0, "visible inactive text should remain drawn")
        // The active paragraph keeps its original color.
        XCTAssertEqual(
            color(attributed, at: 3),
            NSColor.black,
            "active paragraph text must not be dimmed"
        )
    }

    func testConcealedBlockImageCarrierStaysHiddenUnderFocusMode() {
        // End-to-end through the renderer using block math, which installs a
        // block-image glyph over a concealed source carrier the same way Mermaid
        // does (and which renders headlessly via the MathJax bundle, unlike the
        // offscreen-WebView Mermaid path). With focus mode on and the caret
        // outside the block, the concealed source must stay transparent, not
        // surface as a giant stray glyph.
        let source = "# Title\n\nText here.\n\n$$\n\\frac{1}{2}\n$$\n"
        let ns = source as NSString
        let caret = ns.range(of: "Text here.")
        let mathBody = ns.range(of: "\\frac")
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret.location, length: 0)],
            focusMode: true
        )

        let carrierColor = rendered.attribute(.foregroundColor, at: mathBody.location, effectiveRange: nil) as? NSColor
        XCTAssertEqual(
            carrierColor?.alphaComponent,
            0,
            "block-image source carrier must stay concealed under focus mode, not be recolored visible"
        )
    }
}
