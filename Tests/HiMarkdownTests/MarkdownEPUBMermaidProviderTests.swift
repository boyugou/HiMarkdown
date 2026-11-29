import AppKit
import XCTest
@testable import HiMarkdown

/// Headless-safe coverage for the EPUB Mermaid provider's SVG-to-PNG
/// rasterization. The WebKit render that produces the SVG (`MermaidDiagramRenderer.svg`)
/// needs a windowed run loop the headless runner lacks, so it is exercised by
/// `script/verify_macos_export.sh epub`; the rasterization itself is pure AppKit
/// (`NSImage(data:)` decodes SVG on macOS) and is asserted directly here.
@MainActor
final class MarkdownEPUBMermaidProviderTests: XCTestCase {
    func testRasterizesViewBoxSVGToNonTrivialPNG() throws {
        // A Mermaid-shaped root <svg>: a percentage width and a max-width style
        // cap over a pixel viewBox — the shape the provider must normalize before
        // NSImage can decode it to a correctly sized raster.
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80" style="max-width: 120px;" width="100%" height="100%">\
        <rect x="0" y="0" width="120" height="80" fill="#3366cc"/></svg>
        """
        let png = try XCTUnwrap(MarkdownEPUBMermaidProvider.pngData(fromSVG: svg))
        // Real PNG magic and non-trivial size (a decoded raster, not a stub).
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        XCTAssertGreaterThan(png.count, 100)
        // Round-trips to an image sized to the oversampled viewBox extent (2x).
        let image = try XCTUnwrap(NSImage(data: png))
        XCTAssertEqual(image.size.width, 240, accuracy: 1)
        XCTAssertEqual(image.size.height, 160, accuracy: 1)
    }

    func testReturnsNilForSVGWithoutViewBox() {
        // No viewBox means no reliable intrinsic size, so the provider declines
        // rather than emit a zero-sized image.
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"10\" height=\"10\"/></svg>"
        XCTAssertNil(MarkdownEPUBMermaidProvider.pngData(fromSVG: svg))
    }

    func testReturnsNilForNonSVGString() {
        XCTAssertNil(MarkdownEPUBMermaidProvider.pngData(fromSVG: "not an svg"))
    }
}
