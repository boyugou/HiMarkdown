import XCTest
@testable import HiMarkdowniOS

final class DocumentSharePackageTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
            .standardizedFileURL
        for path in ["Notes/Trip.md", "Notes/map.png", "Notes/my photo.jpg", "Notes/media/dam.png", "shared/logo.png"] {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(path.utf8).write(to: file)
        }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func items(_ source: String) throws -> [URL] {
        try DocumentSharePackage.items(for: folder.appendingPathComponent("Notes/Trip.md"), source: source)
    }

    func testADocumentWithoutLocalImagesIsSharedAlone() throws {
        let source = "Text ![remote](https://example.org/a.png) ![gone](missing.png) `![code](map.png)`"
        XCTAssertEqual(try items(source).map(\.lastPathComponent), ["Trip.md"])
    }

    func testImagesBesideTheDocumentTravelWithIt() throws {
        let source = "![Map](map.png)\n\n[![Photo](my%20photo.jpg)](https://example.org)\n\n![Again](map.png)"
        XCTAssertEqual(try items(source).map(\.lastPathComponent), ["Trip.md", "map.png", "my photo.jpg"])
    }

    func testImagesInOtherFoldersKeepTheirPlaceInAnArchive() throws {
        let shared = try items("![Dam](media/dam.png) ![Logo](../shared/logo.png)")
        XCTAssertEqual(shared.map(\.lastPathComponent), ["Trip.zip"])
        // Entry names are stored uncompressed in a zip directory.
        let archive = try Data(contentsOf: XCTUnwrap(shared.first))
        for path in ["Trip/Notes/Trip.md", "Trip/Notes/media/dam.png", "Trip/shared/logo.png"] {
            XCTAssertNotNil(archive.range(of: Data(path.utf8)), path)
        }
        XCTAssertNil(archive.range(of: Data("map.png".utf8)))
    }
}
