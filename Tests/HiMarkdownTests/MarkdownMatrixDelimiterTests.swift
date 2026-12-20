import AppKit
import XCTest
@testable import MarkdownRender

/// A matrix environment's left and right delimiters must be mirror images:
/// the left parenthesis sits in its own slot at the left edge, not shifted into
/// the first column. The bug drew the left delimiter one slot-width too far
/// right, so its tips landed on top of the leftmost cells while the right
/// delimiter stayed correctly placed — a visible left/right asymmetry.
final class MarkdownMatrixDelimiterTests: XCTestCase {
    /// First and last image columns (from each edge) that carry any ink.
    private func inkMargins(_ image: NSImage) throws -> (left: Int, right: Int) {
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
        func columnHasInk(_ x: Int) -> Bool {
            for y in 0..<h where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                return true
            }
            return false
        }
        var left = 0
        while left < w, !columnHasInk(left) { left += 1 }
        var right = w - 1
        while right >= 0, !columnHasInk(right) { right -= 1 }
        XCTAssertLessThan(left, right, "the image carries ink")
        return (left, w - 1 - right)
    }

    @MainActor
    func testPmatrixDelimitersAreLeftRightSymmetric() throws {
        let environment = MathGridLayout.Environment(
            left: .paren, right: .paren, leftAligned: false,
            rows: [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]]
        )
        let rendered = try XCTUnwrap(
            MathGridLayout.render(environment, pointSize: 20, color: .black)
        )
        let margins = try inkMargins(rendered.image)
        // Symmetric layout => the gap from the left edge to the first ink (the
        // left paren's belly) equals the gap from the right edge to the last ink
        // (the right paren's belly). The bug left the whole left slot blank and
        // pushed the paren ~one slot-width inward, making `left` much larger.
        XCTAssertEqual(
            CGFloat(margins.left),
            CGFloat(margins.right),
            accuracy: 5,
            "left/right delimiter margins should match (left=\(margins.left), right=\(margins.right))"
        )
    }
}
