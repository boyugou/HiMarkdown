import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Draws real diagrams in the offscreen web view. The driver is used directly,
/// because a finished image of the shared renderer reaches every editor in the
/// test process.
@MainActor
final class MermaidDiagramImageTests: XCTestCase {
    func testTallDiagramIsDrawnInFull() async throws {
        guard let short = try await draw(nodes: 3) else {
            throw XCTSkip("The web view did not draw a small diagram on this machine")
        }
        let shortHeight = try inkHeight(of: short)
        XCTAssertGreaterThan(shortHeight, 200)

        let drawn = try await draw(nodes: 40)
        let tall = try XCTUnwrap(drawn, "a tall diagram has an image")
        // Both images have two points for each point of the diagram, so the
        // height grows by the same step for every node.
        let step = (shortHeight - 2 * 38) / 2
        XCTAssertEqual(try inkHeight(of: tall), 2 * 38 + 39 * step, accuracy: 4 * step)
        XCTAssertEqual(tall.size.width, short.size.width, accuracy: 60)
    }

    private func draw(nodes: Int) async throws -> NSImage? {
        let url = try XCTUnwrap(VendoredResource.url("mermaid.bundle", withExtension: "js"))
        let chain = (0..<nodes).map { "N\($0)[Step \($0)]" }.joined(separator: " --> ")
        let html = try MermaidDiagramHarness.html(
            source: "flowchart TD\n  \(chain)", theme: "light", vendoredJS: String(contentsOf: url, encoding: .utf8)
        )
        return await MermaidWebViewDriver(html: html).run()
    }

    /// The distance in points between the first and the last row that has a
    /// colour other than the white page.
    private func inkHeight(of image: NSImage) throws -> CGFloat {
        let width = 200, height = Int(image.size.height)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        let rows = (0..<height).filter { row in
            (0..<width).contains { column in
                let pixel = bytes + (row * width + column) * 4
                return pixel[3] > 200 && Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]) < 700
            }
        }
        return CGFloat((rows.last ?? 0) - (rows.first ?? 0))
    }
}
