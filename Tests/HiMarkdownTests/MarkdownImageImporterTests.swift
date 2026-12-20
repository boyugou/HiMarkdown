import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageImporterTests: XCTestCase {
    private var workingDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        workingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workingDirectory, FileManager.default.fileExists(atPath: workingDirectory.path) {
            try? FileManager.default.removeItem(at: workingDirectory)
        }
        workingDirectory = nil
        try super.tearDownWithError()
    }

    func testImportImageCopiesFileAndReturnsRelativePath() throws {
        let documentURL = workingDirectory.appendingPathComponent("note.md")
        let sourceImage = workingDirectory.appendingPathComponent("photo.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: sourceImage)

        let relative = MarkdownImageImporter.importImage(at: sourceImage, alongside: documentURL)

        XCTAssertEqual(relative, "assets/photo.png")
        let copied = workingDirectory.appendingPathComponent("assets/photo.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copied.path))
    }

    func testImportImageResolvesFilenameCollisions() throws {
        let documentURL = workingDirectory.appendingPathComponent("note.md")
        let sourceImage = workingDirectory.appendingPathComponent("photo.png")
        try Data([0x89]).write(to: sourceImage)

        let first = MarkdownImageImporter.importImage(at: sourceImage, alongside: documentURL)
        let second = MarkdownImageImporter.importImage(at: sourceImage, alongside: documentURL)
        let third = MarkdownImageImporter.importImage(at: sourceImage, alongside: documentURL)

        XCTAssertEqual(first, "assets/photo.png")
        XCTAssertEqual(second, "assets/photo-1.png")
        XCTAssertEqual(third, "assets/photo-2.png")
        XCTAssertTrue(
            FileManager.default
                .fileExists(atPath: workingDirectory.appendingPathComponent("assets/photo-1.png").path)
        )
        XCTAssertTrue(
            FileManager.default
                .fileExists(atPath: workingDirectory.appendingPathComponent("assets/photo-2.png").path)
        )
    }

    func testSaveImageDataWritesPNGInAssets() throws {
        let documentURL = workingDirectory.appendingPathComponent("note.md")
        let payload = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        let relative = MarkdownImageImporter.saveImageData(payload, suggestedExtension: "png", alongside: documentURL)

        let unwrapped = try XCTUnwrap(relative)
        XCTAssertTrue(unwrapped.hasPrefix("assets/"))
        XCTAssertTrue(unwrapped.hasSuffix(".png"))
        let written = workingDirectory.appendingPathComponent(unwrapped)
        XCTAssertTrue(FileManager.default.fileExists(atPath: written.path))
        let onDisk = try Data(contentsOf: written)
        XCTAssertEqual(onDisk, payload)
        XCTAssertFalse(onDisk.isEmpty)
    }

    func testIsImageURLRecognizesCommonExtensions() {
        XCTAssertTrue(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.png")))
        XCTAssertTrue(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.jpg")))
        XCTAssertTrue(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.JPEG")))
        XCTAssertTrue(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.gif")))
        XCTAssertTrue(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.heic")))
        XCTAssertFalse(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.txt")))
        XCTAssertFalse(MarkdownImageImporter.isImageURL(URL(fileURLWithPath: "/tmp/a.pdf")))
    }

    func testImportImageReturnsNilWhenDocumentURLMissing() throws {
        let sourceImage = workingDirectory.appendingPathComponent("photo.png")
        try Data([0x89]).write(to: sourceImage)

        XCTAssertNil(MarkdownImageImporter.importImage(at: sourceImage, alongside: nil))
        XCTAssertNil(MarkdownImageImporter.saveImageData(Data([0x01]), suggestedExtension: "png", alongside: nil))
    }
}
