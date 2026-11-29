import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Guards the inline MathJax image orientation. The MathJax-path image is baked
/// pre-flipped for the block renderer's plain draw, but the inline glyph overlay
/// draws `respectFlipped: true` (like the upright native-renderer image), so the
/// inline attachment re-bakes the MathJax image with a vertical flip. Without it,
/// inline `\frac` / `\sqrt` / sum limits rendered upside-down (numerator below
/// the bar, radical bar at the bottom). This is hard to pixel-test end to end
/// (it needs a live MathJax render and the flipped text view), so the flip itself
/// is verified deterministically here with a synthetic top-weighted image.
@MainActor
final class MarkdownInlineMathOrientationTests: XCTestCase {
    /// Builds an image whose opaque pixels live only in the TOP half.
    private func topWeightedImage(size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor.black.setFill()
        // lockFocus is non-flipped (origin bottom-left), so the upper half is the
        // higher-y band.
        NSRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2).fill()
        image.unlockFocus()
        return image
    }

    /// Fraction of opaque pixels found in the top half of a rasterized image.
    private func topInkFraction(_ image: NSImage, size: NSSize) -> Double {
        let pixelsWide = Int(size.width)
        let pixelsHigh = Int(size.height)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return 0 }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()

        var topInk = 0
        var totalInk = 0
        for y in 0..<pixelsHigh {
            for x in 0..<pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                totalInk += 1
                // NSBitmapImageRep row 0 is the visual top.
                if y < pixelsHigh / 2 { topInk += 1 }
            }
        }
        return totalInk == 0 ? 0 : Double(topInk) / Double(totalInk)
    }

    func testInlineOverlayRasterizeFlipsVertically() {
        let size = NSSize(width: 40, height: 40)
        let input = topWeightedImage(size: size)

        // Sanity: the synthetic input really is top-weighted.
        XCTAssertGreaterThan(topInkFraction(input, size: size), 0.8)

        let output = MarkdownInlineMathAttachment.rasterizeForInlineOverlay(input, to: size)

        // After the vertical flip the ink must move to the bottom half, so that
        // the overlay's `respectFlipped` draw seats MathJax math right-side up.
        XCTAssertLessThan(
            topInkFraction(output, size: size), 0.2,
            "rasterizeForInlineOverlay must flip the MathJax image vertically so inline math is not upside-down"
        )
    }
}
