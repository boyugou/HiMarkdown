import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDataURLImageTests: XCTestCase {
    /// A 1×1 transparent PNG as a base64 data URL.
    private let onePixelPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    func testDataURLImageDecodes() {
        let cache = MarkdownImageCache()
        let image = cache.dataURLImage(onePixelPNG)
        XCTAssertNotNil(image)
        XCTAssertEqual(image?.size.width, 1)
        XCTAssertEqual(image?.size.height, 1)
    }

    func testDataURLImageIsCachedAcrossCalls() {
        let cache = MarkdownImageCache()
        let first = cache.dataURLImage(onePixelPNG)
        let second = cache.dataURLImage(onePixelPNG)
        XCTAssertNotNil(first)
        XCTAssertTrue(first === second, "expected the same memoized NSImage instance")
    }

    func testNonBase64DataURLReturnsNil() {
        let cache = MarkdownImageCache()
        XCTAssertNil(cache.dataURLImage("data:text/plain,hello"))
    }

    func testMalformedDataURLReturnsNil() {
        let cache = MarkdownImageCache()
        XCTAssertNil(cache.dataURLImage("data:image/png;base64,not-valid-base64-@@@"))
        XCTAssertNil(cache.dataURLImage("not a data url"))
    }

    @MainActor
    func testRendererProducesImagePreviewForDataURL() {
        let renderer = MarkdownAttributeRenderer()
        let preview = renderer.imagePreview(destination: onePixelPNG, width: 600, imageBaseURL: nil)
        XCTAssertNotNil(preview)
        XCTAssertGreaterThan(preview?.bounds.width ?? 0, 0)
    }

    @MainActor
    func testLongBlockImageSourceOccupiesOnePreviewLineWithoutABadge() throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 300,
            pixelsHigh: 150,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        var seed: UInt32 = 73
        for index in 0..<(bitmap.bytesPerRow * bitmap.pixelsHigh) {
            seed = 1_664_525 &* seed &+ 1_013_904_223
            bytes[index] = index % 4 == 3 ? 255 : UInt8(truncatingIfNeeded: seed >> 16)
        }
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).base64EncodedString()
        for alt in ["Landscape", "😀 plot", ""] {
            let source = "![\(alt)](data:image/png;base64,\(data))\n\nAfter."
            let renderer = MarkdownAttributeRenderer()
            let rendered = renderer.render(source, width: 300, activeRanges: [])
            let storage = NSTextStorage(attributedString: rendered)
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            let delegate = MarkdownSpellCheckLayoutDelegate()
            layout.delegate = delegate
            layout.ensureLayout(for: container)
            let imageRange = (source as NSString).lineRange(for: NSRange(location: 0, length: 0))
            var lines = 0
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(
                forCharacterRange: imageRange,
                actualCharacterRange: nil
            )) { _, _, _, _, _ in
                lines += 1
            }
            XCTAssertEqual(lines, 1, "hidden source must not add image-height rows")
            XCTAssertLessThanOrEqual(layout.usedRect(for: container).width, 300.5)
            rendered.enumerateAttribute(.backgroundColor, in: imageRange) { value, _, _ in
                XCTAssertNil(value, "the source badge must disappear when its preview renders")
            }
            let carrier = alt.isEmpty ? 0 : 2
            let range = (source as NSString).rangeOfComposedCharacterSequence(at: carrier)
            XCTAssertNotNil(rendered.attribute(.hiMarkdownImagePreview, at: carrier, effectiveRange: nil))
            for location in range.location..<NSMaxRange(range) {
                let font = try XCTUnwrap(rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
                XCTAssertEqual(font.pointSize, CGFloat(renderer.settings.bodyFontSize), accuracy: 0.01)
            }
            XCTAssertEqual(Array(storage.string.utf8), Array(source.utf8))
        }
    }
}
