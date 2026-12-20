import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport

/// Local images in export HTML inline as data: URIs so PDF/PNG/print (which
/// load with a nil base URL) and a self-contained HTML file keep their
/// images; remote and unresolvable sources pass through untouched.
final class MarkdownExportImageInlinerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ImageInliner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir.appendingPathComponent("images"), withIntermediateDirectories: true
        )
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent("images/photo.png"))
        try png.write(to: dir.appendingPathComponent("my pic.png"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: dir)
    }

    func testRelativeAndPercentEncodedSourcesInline() {
        let html = #"<p><img src="images/photo.png" alt="a"> <img src="my%20pic.png" alt="b"></p>"#
        let inlined = MarkdownExportImageInliner.inlineLocalImages(in: html, imageBaseURL: dir)
        XCTAssertEqual(inlined.components(separatedBy: "data:image/png;base64,").count - 1, 2)
        XCTAssertFalse(inlined.contains("src=\"images/photo.png\""))
    }

    func testRemoteAndMissingSourcesPassThrough() {
        let html = #"<img src="https://example.com/x.png" alt=""> <img src="missing.png" alt="">"#
        let inlined = MarkdownExportImageInliner.inlineLocalImages(in: html, imageBaseURL: dir)
        XCTAssertEqual(inlined, html)
    }

    func testAbsolutePathInlinesWithoutABaseURL() {
        let html = "<img src=\"\(dir.path)/images/photo.png\" alt=\"\">"
        let inlined = MarkdownExportImageInliner.inlineLocalImages(in: html, imageBaseURL: nil)
        XCTAssertTrue(inlined.contains("data:image/png;base64,"))
    }

    func testInlinesRawHTMLImagesRegardlessOfAttributeOrderAndQuoting() {
        // Sanitized raw HTML keeps the author's tag shape: src may not be first,
        // may be single-quoted, and the tag name may be uppercased. All must
        // still inline for a self-contained export.
        let html = """
        <img alt="a" src="images/photo.png">
        <img alt='b' src='images/photo.png'>
        <IMG SRC="images/photo.png">
        """
        let inlined = MarkdownExportImageInliner.inlineLocalImages(in: html, imageBaseURL: dir)
        XCTAssertEqual(
            inlined.components(separatedBy: "data:image/png;base64,").count - 1,
            3,
            "every img shape inlines: \(inlined)"
        )
        XCTAssertFalse(inlined.contains("images/photo.png"), "no local src is left un-inlined")
    }

    func testDataSrcIsNotMistakenForSrc() {
        // A lazy-loading raw <img> carries data-src before the real src. The
        // inliner must inline the real src and never touch data-src — matching
        // the `src` inside `data-src` would rewrite the placeholder and shadow
        // the real source.
        let html = #"<img data-src="LAZY-placeholder.png" src="images/photo.png">"#
        let inlined = MarkdownExportImageInliner.inlineLocalImages(in: html, imageBaseURL: dir)
        XCTAssertTrue(inlined.contains("data:image/png;base64,"), "the real src inlines: \(inlined)")
        XCTAssertTrue(
            inlined.contains(#"data-src="LAZY-placeholder.png""#),
            "data-src must be left untouched: \(inlined)"
        )
    }

    func testRootedDestinationResolvesThroughFrontMatterRootURL() {
        // `/images/photo.png` with `root-url: .` resolves below the document
        // folder — the editor renders it; exports must too.
        let html = #"<img src="/images/photo.png" alt="">"#
        let inlined = MarkdownExportImageInliner.inlineLocalImages(
            in: html, imageBaseURL: dir, imageRootURL: dir
        )
        XCTAssertTrue(inlined.contains("data:image/png;base64,"), "rooted path inlines: \(inlined)")
    }
}
