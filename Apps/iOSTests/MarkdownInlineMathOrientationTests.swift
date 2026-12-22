import MarkdownRender
import UIKit
import XCTest

/// The editor paints a formula's image with a plain `UIImage.draw(in:)`, so the
/// image itself has to be upright.
@MainActor
final class MarkdownInlineMathOrientationTests: XCTestCase {
    /// Fraction of opaque pixels in the first half of the bitmap's rows, which
    /// is the top of the image.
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

    func testARaisedLetterIsAtTheTop() throws {
        func image(_ latex: String) throws -> UIImage {
            try XCTUnwrap(MarkdownInlineMathAttachment(latex: latex, pointSize: 40, color: .black).image)
        }
        // The other half of each formula is an empty space of the same height.
        XCTAssertGreaterThan(firstHalfInkFraction(try image("\\phantom{x}^{M^M}")), 0.8)
        XCTAssertLessThan(firstHalfInkFraction(try image("\\phantom{x^{M^M}}_{M_M}")), 0.2)
    }
}
