import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// The image-insert behavior preference and its base64-embed support.
final class MarkdownImageInsertBehaviorTests: XCTestCase {
    func testExportSafeRasterMimeTypeOnlyAdmitsSanitizerSafeRasters() {
        XCTAssertEqual(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "png"), "image/png")
        XCTAssertEqual(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "JPG"), "image/jpeg")
        XCTAssertEqual(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "jpeg"), "image/jpeg")
        XCTAssertEqual(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "gif"), "image/gif")
        XCTAssertEqual(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "webp"), "image/webp")
        XCTAssertEqual(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "bmp"), "image/bmp")
        // SVG is excluded — an embedded data:image/svg+xml would be stripped by export sanitization.
        XCTAssertNil(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "svg"))
        XCTAssertNil(MarkdownImageImporter.exportSafeRasterMimeType(forExtension: "pdf"))
    }

    func testBase64DataURLEmbedsRasterAndIsExportSafe() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // A tiny valid PNG.
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus(); NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 2, height: 2).fill(); image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        let pngURL = dir.appendingPathComponent("dot.png")
        try png.write(to: pngURL)

        let dataURL = try XCTUnwrap(MarkdownImageImporter.base64DataURL(for: pngURL))
        XCTAssertTrue(dataURL.hasPrefix("data:image/png;base64,"))
        // The emitted data URL survives export sanitization unchanged.
        XCTAssertEqual(sanitizeURL(dataURL), dataURL)
    }

    func testBase64DataURLReturnsNilForNonRaster() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let svgURL = dir.appendingPathComponent("vec.svg")
        try "<svg/>".write(to: svgURL, atomically: true, encoding: .utf8)
        XCTAssertNil(MarkdownImageImporter.base64DataURL(for: svgURL), "SVG isn't an export-safe data: image")
    }

    func testBase64DataURLFromDataEmbedsRasterBytesAndIsExportSafe() throws {
        // Pasteboard bytes (a screenshot) have no source file; the in-memory
        // variant embeds them directly.
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus(); NSColor.blue.setFill(); NSRect(x: 0, y: 0, width: 2, height: 2).fill(); image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))

        let dataURL = try XCTUnwrap(MarkdownImageImporter.base64DataURL(forData: png, suggestedExtension: "png"))
        XCTAssertTrue(dataURL.hasPrefix("data:image/png;base64,"))
        XCTAssertEqual(sanitizeURL(dataURL), dataURL, "survives export sanitization unchanged")
    }

    func testBase64DataURLFromDataRejectsEmptyAndNonRaster() {
        XCTAssertNil(MarkdownImageImporter.base64DataURL(forData: Data(), suggestedExtension: "png"), "empty data")
        XCTAssertNil(
            MarkdownImageImporter.base64DataURL(forData: Data([0x1, 0x2]), suggestedExtension: "svg"),
            "SVG not export-safe"
        )
        // A raw TIFF (the fallback when PNG conversion fails) is not a sanitizer-safe data: image.
        XCTAssertNil(MarkdownImageImporter.base64DataURL(forData: Data([0x1, 0x2]), suggestedExtension: "tiff"))
    }

    func testRequiresDocumentAnchorOnlyForCopyBehaviors() {
        XCTAssertTrue(ImageInsertBehavior.copyToAssetsFolder.requiresDocumentAnchor)
        XCTAssertTrue(ImageInsertBehavior.copyToDocumentFolder.requiresDocumentAnchor)
        XCTAssertFalse(ImageInsertBehavior.embedAsBase64.requiresDocumentAnchor, "base64 is self-contained")
        XCTAssertFalse(ImageInsertBehavior.referenceInPlace.requiresDocumentAnchor, "references the existing file")
    }

    func testBehaviorPreferenceRoundTripsAndDefaults() {
        let defaults = UserDefaults(suiteName: "image-insert-behavior-\(UUID().uuidString)")!
        XCTAssertEqual(EditorPreferences.imageInsertBehavior(in: defaults), .copyToAssetsFolder, "default")
        defaults.set(ImageInsertBehavior.embedAsBase64.rawValue, forKey: EditorPreferences.imageInsertBehaviorKey)
        XCTAssertEqual(EditorPreferences.imageInsertBehavior(in: defaults), .embedAsBase64)
        defaults.set("nonsense", forKey: EditorPreferences.imageInsertBehaviorKey)
        XCTAssertEqual(
            EditorPreferences.imageInsertBehavior(in: defaults),
            .copyToAssetsFolder,
            "unknown falls back to default"
        )
    }

    func testAllBehaviorsHaveLocalizedNames() {
        for behavior in ImageInsertBehavior.allCases {
            XCTAssertFalse(behavior.displayName.isEmpty)
        }
    }
}
