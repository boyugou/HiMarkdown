import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Covers the JavaScriptCore-hosted MathJax renderer and the SVG-to-image
/// converter that together render the full-LaTeX constructs the native
/// `BlockMathRenderer` does not draw. Runs headlessly: JavaScriptCore needs no
/// window and the SVG is rasterized off-screen.
@MainActor
final class MathJaxSVGRendererTests: XCTestCase {
    func testRendersAlignmentEnvironmentToSVG() {
        // `align` is precisely a case the native renderer falls back on.
        let svg = MathJaxSVGRenderer.shared.svg(forLatex: "\\begin{align} a &= b \\\\ c &= d \\end{align}")
        XCTAssertNotNil(svg)
        XCTAssertTrue(svg?.contains("<svg") == true)
    }

    func testRendersCommonConstructs() {
        for latex in ["\\frac{1}{2}", "\\sum_{i=0}^{n} i^2", "\\sqrt{x^2 + y^2}"] {
            XCTAssertNotNil(MathJaxSVGRenderer.shared.svg(forLatex: latex), latex)
        }
    }

    func testCachingReturnsSameResult() {
        let first = MathJaxSVGRenderer.shared.svg(forLatex: "x^2")
        let second = MathJaxSVGRenderer.shared.svg(forLatex: "x^2")
        XCTAssertEqual(first, second)
    }

    func testConverterProducesSizedImage() throws {
        let svg = try XCTUnwrap(MathJaxSVGRenderer.shared.svg(forLatex: "\\sum_{i=0}^{n} i^2"))
        let image = try XCTUnwrap(MathJaxSVGImage.image(fromSVG: svg, pointSize: 18, color: .black))
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
    }

    func testConverterTintsGlyphsToRequestedColor() throws {
        let svg = try XCTUnwrap(MathJaxSVGRenderer.shared.svg(forLatex: "x^2"))
        let image = try XCTUnwrap(MathJaxSVGImage.image(fromSVG: svg, pointSize: 40, color: .red))
        // The glyphs should be tinted red, not MathJax's default black.
        let (r, g, b) = maxOpaqueChannels(of: image)
        XCTAssertGreaterThan(r, 0.5, "expected red glyph pixels")
        XCTAssertLessThan(g, 0.5)
        XCTAssertLessThan(b, 0.5)
    }

    func testInlineGlyphIsSizedToFontXHeightNotUndersized() throws {
        // A bare `x` is one ex tall in MathJax's output, so its rasterized height
        // should track the surrounding font's x-height. The earlier viewBox/1000
        // scale produced ~84% of that, leaving inline math visibly small.
        let pointSize: CGFloat = 16
        let xHeight = NSFont.systemFont(ofSize: pointSize).xHeight
        let svg = try XCTUnwrap(MathJaxSVGRenderer.shared.svg(forLatex: "x", display: false))
        let image = try XCTUnwrap(MathJaxSVGImage.image(fromSVG: svg, pointSize: pointSize, color: .black))
        XCTAssertGreaterThan(
            image.size.height,
            xHeight * 0.95,
            "inline math x-height should match the font, not render undersized"
        )
        XCTAssertLessThan(
            image.size.height,
            xHeight * 1.4,
            "a bare x should not be much taller than one x-height"
        )
    }

    func testConverterRejectsNonSVGInput() {
        XCTAssertNil(MathJaxSVGImage.image(fromSVG: "ERR:something", pointSize: 18, color: .black))
        XCTAssertNil(MathJaxSVGImage.image(fromSVG: "<svg>no viewbox</svg>", pointSize: 18, color: .black))
    }

    func testInlineRenderingReportsPlausibleBaselineDepth() throws {
        // A fraction has content below the baseline (the denominator), so depth
        // is positive and within the image height.
        let svg = try XCTUnwrap(MathJaxSVGRenderer.shared.svg(forLatex: #"\frac{a}{b}"#, display: false))
        let rendering = try XCTUnwrap(MathJaxSVGImage.rendering(fromSVG: svg, pointSize: 18, color: .black))
        XCTAssertGreaterThan(rendering.baselineDepth, 0)
        XCTAssertLessThan(rendering.baselineDepth, rendering.image.size.height)
    }

    func testInlineMathAttachmentSitsOnTextBaseline() throws {
        // Lay out "Hg<math>Hg" and confirm the math attachment's bottom sits the
        // reported depth below the text baseline (so it rests on the baseline,
        // not floating or sunk). Verified headlessly via TextKit geometry.
        let latex = #"\frac{a}{b}"#
        let pointSize: CGFloat = 18
        let svg = try XCTUnwrap(MathJaxSVGRenderer.shared.svg(forLatex: latex, display: false))
        let depth = try XCTUnwrap(MathJaxSVGImage.rendering(fromSVG: svg, pointSize: pointSize, color: .labelColor))
            .baselineDepth

        let storage = NSTextStorage(string: "Hg")
        let font = NSFont.systemFont(ofSize: pointSize)
        storage.addAttribute(.font, value: font, range: NSRange(location: 0, length: 2))
        let attachment = MarkdownInlineMathAttachment(latex: latex, pointSize: pointSize, color: .labelColor)
        storage.append(NSAttributedString(attachment: attachment))
        storage.append(NSAttributedString(string: "Hg", attributes: [.font: font]))

        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 1000, height: 1000))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)

        let attachmentGlyphs = layout.glyphRange(
            forCharacterRange: NSRange(location: 2, length: 1),
            actualCharacterRange: nil
        )
        let attachmentRect = layout.boundingRect(forGlyphRange: attachmentGlyphs, in: container)
        let lineRect = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let baselineY = lineRect.origin.y + layout.location(forGlyphAt: 0).y

        // The rasterized image ceils its height, so allow a small tolerance.
        XCTAssertEqual(attachmentRect.maxY, baselineY + depth, accuracy: 3.0)
    }

    /// Largest red/green/blue seen across sufficiently opaque pixels.
    private func maxOpaqueChannels(of image: NSImage) -> (Double, Double, Double) {
        let width = Int(image.size.width.rounded()), height = Int(image.size.height.rounded())
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: max(width, 1), pixelsHigh: max(height, 1),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return (0, 0, 0) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        var maxR = 0.0, maxG = 0.0, maxB = 0.0
        for y in 0..<height {
            for x in 0..<width where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 {
                let color = bitmap.colorAt(x: x, y: y)!
                maxR = max(maxR, Double(color.redComponent))
                maxG = max(maxG, Double(color.greenComponent))
                maxB = max(maxB, Double(color.blueComponent))
            }
        }
        return (maxR, maxG, maxB)
    }
}

final class MarkdownInlineMathAttachmentThreadingTests: XCTestCase {
    func testMathJaxBackedAttachmentDoesNotTrapWhenConstructedOffMainThread() {
        let constructed = expectation(description: "background attachment returned")
        DispatchQueue.global(qos: .userInitiated).async {
            _ = MarkdownInlineMathAttachment(latex: #"\frac{a}{b}"#, pointSize: 18, color: .black)
            constructed.fulfill()
        }
        wait(for: [constructed], timeout: 2)
    }
}
