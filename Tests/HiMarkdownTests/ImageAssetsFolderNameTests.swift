import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ImageAssetsFolderNameTests: XCTestCase {
    func testSanitizerFallsBackOnUnsafeOrEmptyNames() {
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName(nil), "assets")
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName(""), "assets")
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName("   "), "assets")
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName("a/b"), "assets", "no path separators")
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName(".."), "assets")
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName("."), "assets")
    }

    func testSanitizerKeepsValidNamesTrimmed() {
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName("media"), "media")
        XCTAssertEqual(EditorPreferences.sanitizedImageAssetsFolderName("  images  "), "images")
    }

    func testSaveImageDataHonorsCustomFolderName() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let docURL = dir.appendingPathComponent("note.md")

        let png = Data([0x89, 0x50, 0x4E, 0x47]) // not a real image, but bytes to write
        let relative = try XCTUnwrap(
            MarkdownImageImporter.saveImageData(png, suggestedExtension: "png", alongside: docURL, folderName: "media")
        )
        XCTAssertTrue(relative.hasPrefix("media/"), "relative path should use the custom folder: \(relative)")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: dir.appendingPathComponent(relative).path),
            "image should be written under the custom folder"
        )
    }
}
