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

    /// Code used to end where a browser would scroll.
    @MainActor
    func testLongCodeLineIsShownToItsEnd() async throws {
        overridePreference(EditorPreferences.exportMatchesEditorAppearanceKey, with: false)
        let code = "```python\nvalue = \(String(repeating: "count + ", count: 40))'END'\n```"
        let image = try await bitmap(of: code, width: 500)
        XCTAssertEqual(image.size.width, 500)
        // The text at the end is the only one with the color of strings.
        XCTAssertNotNil(columns(in: image) { $0.greenComponent > $0.redComponent + 0.15 && $0.greenComponent < 0.6 })
    }

    @MainActor
    func testWideTableIsShownWithAllItsColumns() async throws {
        overridePreference(EditorPreferences.exportMatchesEditorAppearanceKey, with: false)
        let header = (1...9).map { "Column\($0)WithALongName" }.joined(separator: " | ")
        let rule = Array(repeating: "---", count: 9).joined(separator: " | ")
        let row = (1...8).map(String.init).joined(separator: " | ") + " | ==END=="
        let image = try await bitmap(of: "| \(header) |\n| \(rule) |\n| \(row) |\n", width: 500)
        XCTAssertGreaterThan(image.size.width, 1000)
        let mark = try XCTUnwrap(columns(in: image) { $0.blueComponent < 0.75 && $0.redComponent > 0.95 })
        XCTAssertLessThan(mark.upperBound, image.size.width - 20)
    }

    @MainActor
    private func bitmap(of source: String, width: CGFloat) async throws -> NSBitmapImageRep {
        let data = try await MarkdownImageExporter.pngData(from: source, title: nil, width: width)
        return try XCTUnwrap(NSBitmapImageRep(data: data))
    }

    /// The columns, in points, between the first and the last pixel that matches.
    private func columns(in image: NSBitmapImageRep, where matches: (NSColor) -> Bool) -> ClosedRange<CGFloat>? {
        let scale = CGFloat(image.pixelsWide) / image.size.width
        var found: (first: Int, last: Int)?
        for x in 0..<image.pixelsWide {
            let hit = stride(from: 0, to: image.pixelsHigh, by: 2).contains {
                image.colorAt(x: x, y: $0)?.usingColorSpace(.sRGB).map(matches) ?? false
            }
            if hit { found = (found?.first ?? x, x) }
        }
        return found.map { CGFloat($0.first) / scale...CGFloat($0.last + 1) / scale }
    }
}
