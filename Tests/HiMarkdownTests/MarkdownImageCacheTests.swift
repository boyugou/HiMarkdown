import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageCacheTests: XCTestCase {
    func testCacheReusesDecodedImageWhenFileDoesNotChange() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 80, height: 40), color: .systemBlue).write(to: imageURL)

        let cache = MarkdownImageCache()
        let first = try XCTUnwrap(cache.image(at: imageURL))
        let second = try XCTUnwrap(cache.image(at: imageURL))

        XCTAssertTrue(first === second)
    }

    func testCacheReloadsDecodedImageAfterFileChanges() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 80, height: 40), color: .systemBlue).write(to: imageURL)

        let cache = MarkdownImageCache()
        let first = try XCTUnwrap(cache.image(at: imageURL))

        Thread.sleep(forTimeInterval: 0.02)
        try makePNGImage(size: NSSize(width: 120, height: 60), color: .systemGreen).write(to: imageURL)

        let second = try XCTUnwrap(cache.image(at: imageURL))

        XCTAssertFalse(first === second)
        XCTAssertEqual(second.size.width / second.size.height, 2.0, accuracy: 0.01)
    }

    /// A cache hit must reflect the file the instant it changes: freshness is
    /// decided by the caller's own `stat`, never by an asynchronous event that
    /// may not have been delivered yet. Rewriting and re-reading back to back
    /// is the worst case for any event-driven scheme.
    func testCacheNeverServesAStaleImageAcrossRapidRewrites() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("diagram.png")
        let cache = MarkdownImageCache()

        for width in stride(from: 40, through: 240, by: 4) {
            try makePNGImage(size: NSSize(width: CGFloat(width), height: 20), color: .systemBlue).write(to: imageURL)
            let image = try XCTUnwrap(cache.image(at: imageURL))
            XCTAssertEqual(
                image.size.width / image.size.height, Double(width) / 20.0, accuracy: 0.01,
                "stale image served after the file was rewritten to width \(width)"
            )
        }
    }

    func testCacheEvictsLeastRecentlyUsedImagesWhenCostLimitIsExceeded() throws {
        let directory = try makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let firstURL = directory.appendingPathComponent("first.png")
        let secondURL = directory.appendingPathComponent("second.png")
        let thirdURL = directory.appendingPathComponent("third.png")
        try makePNGImage(size: NSSize(width: 10, height: 10), color: .systemBlue).write(to: firstURL)
        try makePNGImage(size: NSSize(width: 10, height: 10), color: .systemGreen).write(to: secondURL)
        try makePNGImage(size: NSSize(width: 10, height: 10), color: .systemRed).write(to: thirdURL)

        // The fixture measures ten pixels per side on both standard and Retina displays.
        let cache = MarkdownImageCache(maxPixelCost: 200)
        let first = try XCTUnwrap(cache.image(at: firstURL))
        _ = try XCTUnwrap(cache.image(at: secondURL))
        _ = try XCTUnwrap(cache.image(at: thirdURL))
        let reloadedFirst = try XCTUnwrap(cache.image(at: firstURL))

        XCTAssertFalse(first === reloadedFirst)
        XCTAssertLessThanOrEqual(cache.currentPixelCost, 200)
    }

    func testCacheRefreshesRecencyWhenImageIsReused() throws {
        let directory = try makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let firstURL = directory.appendingPathComponent("first.png")
        let secondURL = directory.appendingPathComponent("second.png")
        let thirdURL = directory.appendingPathComponent("third.png")
        try makePNGImage(size: NSSize(width: 10, height: 10), color: .systemBlue).write(to: firstURL)
        try makePNGImage(size: NSSize(width: 10, height: 10), color: .systemGreen).write(to: secondURL)
        try makePNGImage(size: NSSize(width: 10, height: 10), color: .systemRed).write(to: thirdURL)

        // The fixture measures ten pixels per side on both standard and Retina displays.
        let cache = MarkdownImageCache(maxPixelCost: 200)
        let first = try XCTUnwrap(cache.image(at: firstURL))
        let second = try XCTUnwrap(cache.image(at: secondURL))
        XCTAssertTrue(first === cache.image(at: firstURL))

        _ = try XCTUnwrap(cache.image(at: thirdURL))

        XCTAssertTrue(first === cache.image(at: firstURL))
        XCTAssertFalse(second === cache.image(at: secondURL))
        XCTAssertLessThanOrEqual(cache.currentPixelCost, 200)
    }

    func testFilesAndEmbeddedImagesShareTheSamePixelBudget() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("file.png")
        let size = NSSize(width: 10, height: 10)
        try makePNGImage(size: size, color: .systemBlue).write(to: url)
        let first = try "data:image/png;base64," + makePNGImage(size: size, color: .red).base64EncodedString()
        let second = try "data:image/png;base64," + makePNGImage(size: size, color: .green).base64EncodedString()
        let cache = MarkdownImageCache(maxPixelCost: 200)
        let file = try XCTUnwrap(cache.image(at: url))
        let onPage = try XCTUnwrap(cache.dataURLImage(first))
        XCTAssertEqual(cache.currentPixelCost, 200)
        XCTAssertTrue(cache.image(at: url) === file)
        _ = try XCTUnwrap(cache.dataURLImage(second))
        XCTAssertEqual(cache.currentPixelCost, 200)
        XCTAssertTrue(cache.dataURLImage(first) === onPage)
        XCTAssertTrue(cache.image(at: url) === file)
        cache.removeFileImages()
        XCTAssertEqual(cache.currentPixelCost, 100)
        XCTAssertTrue(cache.dataURLImage(first) === onPage)
        cache.removeAll()
        XCTAssertEqual(cache.currentPixelCost, 0)
        XCTAssertFalse(cache.dataURLImage(first) === onPage)
    }

    func testAnEvictedPictureIsReleasedWhenItsLastPreviewCloses() throws {
        let size = NSSize(width: 20, height: 10)
        let first = try "data:image/png;base64," + makePNGImage(size: size, color: .blue).base64EncodedString()
        let second = try "data:image/png;base64," + makePNGImage(size: size, color: .red).base64EncodedString()
        let cache = MarkdownImageCache(maxPixelCost: 200)
        weak var former: NSImage?
        try autoreleasepool {
            let preview = try XCTUnwrap(cache.dataURLImage(first))
            former = preview
            _ = try XCTUnwrap(cache.dataURLImage(second))
            XCTAssertTrue(cache.dataURLImage(first) === preview)
        }
        XCTAssertNil(former)
        XCTAssertEqual(cache.currentPixelCost, 200)
        _ = try XCTUnwrap(cache.dataURLImage(first))
        XCTAssertEqual(cache.currentPixelCost, 200)

        let tiny = MarkdownImageCache(maxPixelCost: 1)
        try autoreleasepool {
            let preview = try XCTUnwrap(tiny.dataURLImage(second))
            former = preview
            XCTAssertTrue(tiny.dataURLImage(second) === preview)
        }
        XCTAssertNil(former)
        XCTAssertEqual(tiny.currentPixelCost, 0)
    }

    @MainActor
    func testClosingATabReleasesItsPicturesAndKeepsOnesUsedByTheActiveTab() throws {
        let size = NSSize(width: 20, height: 10)
        let first = try "data:image/png;base64," + makePNGImage(size: size, color: .red).base64EncodedString()
        let shared = try "data:image/png;base64," + makePNGImage(size: size, color: .green).base64EncodedString()
        let view = MarkdownTextViewContainer()
        let a = UUID(), b = UUID()
        let cache = view.renderer.imageCache
        view.installDocumentSession(a)
        let left = try XCTUnwrap(cache.dataURLImage(first))
        let both = try XCTUnwrap(cache.dataURLImage(shared))
        view.installDocumentSession(b)
        view.discardClosedDocumentSessions(keeping: [a, b])
        XCTAssertEqual(cache.currentPixelCost, 400)
        XCTAssertTrue(cache.dataURLImage(shared) === both)
        view.discardClosedDocumentSessions(keeping: [b])
        XCTAssertEqual(cache.currentPixelCost, 200)
        XCTAssertTrue(cache.dataURLImage(shared) === both)
        XCTAssertFalse(cache.dataURLImage(first) === left)
    }

    @MainActor
    func testClosingAnotherTabPreservesAPictureBeforeTheReturningPageRenders() throws {
        let view = MarkdownTextViewContainer()
        let cache = view.renderer.imageCache
        let data = try makePNGImage(size: NSSize(width: 20, height: 10), color: .blue)
        let url = "data:image/png;base64," + data.base64EncodedString()
        let first = UUID(), second = UUID(), third = UUID()
        view.installDocumentSession(first)
        let picture = try XCTUnwrap(cache.dataURLImage(url))
        view.refreshRenderer()
        XCTAssertTrue(view.renderer.imageCache === cache)
        view.installDocumentSession(second)
        view.installDocumentSession(third)
        view.discardClosedDocumentSessions(keeping: [first, third])
        XCTAssertEqual(cache.currentPixelCost, 200, "the background tab is still open")

        view.installDocumentSession(first)
        view.discardClosedDocumentSessions(keeping: [first])
        XCTAssertTrue(cache.dataURLImage(url) === picture)
        view.installDocumentSession(nil)
        view.discardClosedDocumentSessions(keeping: [])
        XCTAssertEqual(cache.currentPixelCost, 0)
    }

    func testTheEmbeddedKeyLimitKeepsRecentlyUsedPictures() throws {
        let data = try makePNGImage(size: NSSize(width: 10, height: 10), color: .green)
        let urls = (0...16).map { "data:image/png;id=\($0);base64," + data.base64EncodedString() }
        let cache = MarkdownImageCache(maxPixelCost: 6400)
        let previews = try urls.prefix(16).map { try XCTUnwrap(cache.dataURLImage($0)) }
        XCTAssertTrue(cache.dataURLImage(urls[0]) === previews[0])
        _ = try XCTUnwrap(cache.dataURLImage(urls[16]))
        XCTAssertTrue(cache.dataURLImage(urls[0]) === previews[0])
        XCTAssertFalse(cache.dataURLImage(urls[1]) === previews[1])
        XCTAssertEqual(cache.currentPixelCost, 1600)
    }

    func testRendererUsesCacheButStillFitsImagePerRenderWidth() throws {
        let directory = try makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 1000, height: 500), color: .systemBlue).write(to: imageURL)

        let renderer = MarkdownAttributeRenderer(imageCache: MarkdownImageCache())
        let source = "Look ![Diagram](diagram.png)"
        let imageLocation = (source as NSString).range(of: "Diagram").location
        let narrow = renderer.render(
            source,
            width: 300,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )
        let wide = renderer.render(
            source,
            width: 900,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )

        let narrowPreview = try XCTUnwrap(narrow.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)
        let widePreview = try XCTUnwrap(wide.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)

        XCTAssertLessThan(narrowPreview.bounds.width, widePreview.bounds.width)
        XCTAssertEqual(narrowPreview.bounds.width / narrowPreview.bounds.height, 2.0, accuracy: 0.01)
        XCTAssertEqual(widePreview.bounds.width / widePreview.bounds.height, 2.0, accuracy: 0.01)
    }

    func testBlockImageReservesItsLineHeight() throws {
        // A block image (sole content of its line) must reserve a line tall enough
        // for the image, so it doesn't overflow onto the lines below. Regression:
        // the body paragraph's maximumLineHeight cap suppressed the carrier-font
        // line height, so the image overflowed the following content.
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("pic.png")
        try makePNGImage(size: NSSize(width: 240, height: 120), color: .systemBlue).write(to: imageURL)

        let renderer = MarkdownAttributeRenderer(imageCache: MarkdownImageCache())
        let source = "# Heading\n\nBefore.\n\n![pic](pic.png)\n\nAfter.\n"
        let imageLocation = (source as NSString).range(of: "pic](").location
        let rendered = renderer.render(
            source,
            width: 700,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )
        let preview = try XCTUnwrap(
            rendered.attribute(.hiMarkdownImagePreview, at: imageLocation, effectiveRange: nil) as? MarkdownImagePreview
        )
        let paragraph = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: imageLocation, effectiveRange: nil) as? NSParagraphStyle
        )
        XCTAssertEqual(
            paragraph.minimumLineHeight,
            preview.bounds.height,
            accuracy: 0.5,
            "the block image's line reserves the full image height"
        )
        XCTAssertEqual(
            paragraph.maximumLineHeight,
            preview.bounds.height,
            accuracy: 0.5,
            "the body line-height cap must not shrink the image's line below the image"
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makePNGImage(size: NSSize, color: NSColor) throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        color.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
