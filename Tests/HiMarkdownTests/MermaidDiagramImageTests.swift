import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Draws real diagrams in the offscreen web view. The driver is used directly,
/// because a finished image of the shared renderer reaches every editor in the
/// test process.
@MainActor
final class MermaidDiagramImageTests: XCTestCase {
    /// A tall picture used to be cut or to end in empty space.
    func testDiagramsFillTheirPictures() async throws {
        guard let short = try await draw(nodes: 3) else {
            throw XCTSkip("The web view did not draw a small diagram on this machine")
        }
        let drawn = try await draw(nodes: 40)
        for image in try [short, XCTUnwrap(drawn, "a tall diagram has an image")] {
            let margins = try emptyMargins(of: image)
            XCTAssertEqual(margins.top, margins.bottom, accuracy: 4, "\(image.size)")
            XCTAssertEqual(margins.left, margins.right, accuracy: 4, "\(image.size)")
            XCTAssertLessThan(margins.top, 60)
        }
        XCTAssertGreaterThan(drawn?.size.height ?? 0, short.size.height * 10)
    }

    private func draw(nodes: Int) async throws -> NSImage? {
        let url = try XCTUnwrap(VendoredResource.url("mermaid.bundle", withExtension: "js"))
        let chain = (0..<nodes).map { "N\($0)[Step \($0)]" }.joined(separator: " --> ")
        let html = try MermaidDiagramHarness.html(
            source: "flowchart TD\n  \(chain)", theme: "light", vendoredJS: String(contentsOf: url, encoding: .utf8)
        )
        return await MermaidWebViewDriver(html: html).run().picture
    }

    /// The distance in points from each side to the first pixel that is not the
    /// white page.
    private func emptyMargins(of image: NSImage) throws
        -> (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        let width = Int(image.size.width), height = Int(image.size.height)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        var top = height, left = width, bottom = 0, right = 0
        for row in 0..<height {
            for column in 0..<width {
                let pixel = bytes + (row * width + column) * 4
                guard pixel[3] > 200, Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]) < 700 else { continue }
                (top, bottom) = (min(top, row), max(bottom, row + 1))
                (left, right) = (min(left, column), max(right, column + 1))
            }
        }
        return (CGFloat(top), CGFloat(left), CGFloat(height - bottom), CGFloat(width - right))
    }
}
