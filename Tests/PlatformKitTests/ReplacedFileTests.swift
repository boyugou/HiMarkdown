import PlatformKit
import XCTest

/// Saving a document keeps what people and other apps have attached to its file.
final class ReplacedFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReplacedFile-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testAnOldFileKeepsItsTagsDatesAndRights() throws {
        let file = folder.appendingPathComponent("Note.md"), created = Date(timeIntervalSince1970: 1_000_000_000)
        try Data("old".utf8).write(to: file)
        XCTAssertEqual(setxattr(file.path, "com.example.note", "kept", 4, 0, 0), 0)
        XCTAssertEqual(setxattr(file.path, "com.example.sum#C", "old", 3, 0, 0), 0)
        XCTAssertEqual(setxattr(file.path, "com.apple.TextEncoding", "utf-8;134217984", 15, 0, 0), 0)
        #if os(macOS)
        try (file as NSURL).setResourceValue(["Important"], forKey: .tagNamesKey)
        #endif
        try FileManager.default.setAttributes(
            [.creationDate: created, .modificationDate: created, .posixPermissions: 0o640], ofItemAtPath: file.path
        )

        try Data("new".utf8).replaceContents(ofFileAt: file)

        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "new")
        var value = [UInt8](repeating: 0, count: 8)
        XCTAssertEqual(getxattr(file.path, "com.example.note", &value, value.count, 0, 0), 4)
        XCTAssertEqual(getxattr(file.path, "com.example.sum#C", nil, 0, 0, 0), -1, "a checksum of the old contents")
        XCTAssertEqual(getxattr(file.path, "com.apple.TextEncoding", nil, 0, 0, 0), 15)
        #if os(macOS)
        XCTAssertEqual(
            try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.tagNamesKey]).tagNames,
            ["Important"]
        )
        #endif
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(attributes[.creationDate] as? Date, created)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o640)
        XCTAssertGreaterThan(try XCTUnwrap(attributes[.modificationDate] as? Date), created)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Note.md"])
    }

    func testANewFileIsMade() throws {
        let file = folder.appendingPathComponent("New.md")
        XCTAssertTrue(file.isMissingFile)
        try Data("new".utf8).replaceContents(ofFileAt: file)
        XCTAssertFalse(file.isMissingFile)
        XCTAssertTrue(file.appendingPathComponent("below").isMissingFile)
        XCTAssertThrowsError(try Data().replaceContents(ofFileAt: folder.appendingPathComponent("no/New.md")))
    }
}
