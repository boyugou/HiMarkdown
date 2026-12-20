import MarkdownRender
import UIKit
import XCTest

/// Guards the inline MathJax image orientation on iOS. The rasterized math image
/// is upright (the WKWebView canvas renders top-down), and the iOS inline glyph
/// overlay paints it with a plain `UIImage.draw(in:)` in a top-left context, so
/// `rasterizeForInlineOverlay` must preserve the orientation (no vertical flip).
/// A flip seated inline `\frac` / `\sqrt` / sum limits upside-down (radical bar
/// at the bottom, exponents reading as subscripts). The macOS branch flips
/// instead — it draws `respectFlipped: true` into a flipped `NSTextView`; this
/// test pins the opposite iOS contract (see `MarkdownInlineMathOrientationTests`
/// in the macOS suite for the AppKit side).
final class MarkdownInlineMathOrientationTests: XCTestCase {
    /// A bitmap whose opaque pixels live only in the top (low-y) UIKit half.
    private func topWeightedImage(size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.clear.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height / 2))
        }
    }

    /// Fraction of opaque pixels in the first half of the bitmap's rows. The
    /// absolute row orientation is irrelevant: the test compares this between the
    /// input and the rasterized output with the same sampling, so a preserved
    /// orientation reads equal and a vertical flip reads inverted.
    private func firstHalfInkFraction(_ image: UIImage) -> Double {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return -1 }
        let w = cg.width, h = cg.height
        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * h)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buffer, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return -1 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var firstHalfInk = 0
        var totalInk = 0
        for row in 0..<h {
            for col in 0..<w where buffer[row * bytesPerRow + col * 4 + 3] > 127 {
                totalInk += 1
                if row < h / 2 { firstHalfInk += 1 }
            }
        }
        return totalInk == 0 ? 0 : Double(firstHalfInk) / Double(totalInk)
    }

    func testInlineOverlayRasterizeKeepsOrientation() {
        let size = CGSize(width: 40, height: 40)
        let input = topWeightedImage(size: size)

        let inputFraction = firstHalfInkFraction(input)
        // Sanity: the synthetic image is genuinely vertically weighted, so a flip
        // would be detectable (it would invert this fraction).
        XCTAssertTrue(
            inputFraction > 0.8 || inputFraction < 0.2,
            "the synthetic input must be top/bottom weighted, got \(inputFraction)"
        )

        let output = MarkdownInlineMathAttachment.rasterizeForInlineOverlay(input, to: size)
        let outputFraction = firstHalfInkFraction(output)

        // iOS must NOT flip: the ink stays in the same half it started in.
        XCTAssertEqual(
            outputFraction, inputFraction, accuracy: 0.1,
            "rasterizeForInlineOverlay must keep the MathJax image upright on iOS (no vertical flip)"
        )
    }
}
