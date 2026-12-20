import XCTest
@testable import HiMarkdown

/// Image import writes into the document's sibling `assets/` folder while the
/// document's security scope is held — without it, a sandboxed bookmark-restored
/// document silently fails the copy and degrades to an in-place reference
/// (invariant #4).
final class MarkdownImageImporterSecurityScopeTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("imgimport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testImportImageHoldsDocumentScopeDuringCopy() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let documentURL = dir.appendingPathComponent("note.md")
        try Data("# note".utf8).write(to: documentURL)
        let source = dir.appendingPathComponent("photo.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: source)
        let destPath = dir.appendingPathComponent("assets/photo.png").path

        var startedURLs: [URL] = []
        var destinationExistedAtStop = false
        let fileAccess = SecurityScopedFileAccess(
            startAccessing: { startedURLs.append($0); return true },
            stopAccessing: { _ in destinationExistedAtStop = FileManager.default.fileExists(atPath: destPath) }
        )

        let relative = MarkdownImageImporter.importImage(at: source, alongside: documentURL, fileAccess: fileAccess)

        XCTAssertEqual(relative, "assets/photo.png")
        XCTAssertEqual(
            startedURLs,
            [documentURL, source],
            "the copy holds the document folder's scope (for the write) and the source image's own scope (for the read)"
        )
        XCTAssertTrue(
            destinationExistedAtStop,
            "the copy must complete WHILE the scope is held, not after it is released"
        )
    }

    func testSaveImageDataHoldsDocumentScopeDuringWrite() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let documentURL = dir.appendingPathComponent("note.md")
        try Data("# note".utf8).write(to: documentURL)

        var started = false
        var assetsFolderExistedAtStop = false
        let fileAccess = SecurityScopedFileAccess(
            startAccessing: { _ in started = true; return true },
            stopAccessing: { _ in
                assetsFolderExistedAtStop = FileManager.default
                    .fileExists(atPath: dir.appendingPathComponent("assets").path)
            }
        )

        let relative = MarkdownImageImporter.saveImageData(
            Data([0x1, 0x2, 0x3]),
            suggestedExtension: "png",
            alongside: documentURL,
            fileAccess: fileAccess
        )

        XCTAssertNotNil(relative)
        XCTAssertTrue(started, "pasted-image write must be wrapped in the document's security scope")
        XCTAssertTrue(assetsFolderExistedAtStop, "the write must complete while the scope is held")
    }
}
