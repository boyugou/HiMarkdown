import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageExporterTests: XCTestCase {
    @MainActor
    func testProducesPNGData() async throws {
        let data = try await MarkdownImageExporter.pngData(
            from: "# Title\n\nBody **bold** and a list:\n\n- one\n- two",
            title: "Doc"
        )
        // PNG signature: 0x89 'P' 'N' 'G'.
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "should be a PNG")
        XCTAssertGreaterThan(data.count, 1000, "a rendered document image should be non-trivial")
    }

    @MainActor
    func testImageWidthMatchesRequestedWidth() async throws {
        let width: CGFloat = 600
        let data = try await MarkdownImageExporter.pngData(from: "# Heading\n\nParagraph.", title: nil, width: width)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: data))
        // The snapshot is configured with snapshotWidth == width; the pixel
        // width should match (allowing for backing-scale multiples).
        XCTAssertEqual(
            CGFloat(rep.pixelsWide).truncatingRemainder(dividingBy: width),
            0,
            "pixel width \(rep.pixelsWide) should be an integer multiple of \(width)"
        )
    }
}
