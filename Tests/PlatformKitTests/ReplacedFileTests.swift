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

    func testRegularFileReadsObserveTheByteBudgetAndPreserveEmptyFiles() throws {
        let file = folder.appendingPathComponent("Plan.md")
        XCTAssertThrowsError(try Data(regularFileAt: file)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadNoSuchFile)
        }
        try Data().write(to: file)
        XCTAssertEqual(try Data(regularFileAt: file, maxBytes: 0), Data())
        let bytes = Data("行程".utf8)
        try bytes.write(to: file)
        XCTAssertThrowsError(try Data(regularFileAt: file, maxBytes: bytes.count - 1))
        XCTAssertEqual(try Data(regularFileAt: file, maxBytes: bytes.count), bytes)
        XCTAssertThrowsError(try Data(regularFileAt: folder))

        var longer = Data(repeating: 65, count: 1_048_575)
        longer.append(bytes)
        try longer.write(to: file)
        XCTAssertEqual(try Data(regularFileAt: file), longer)
    }

    #if os(macOS)
    func testAFileReplacedByAPipeDoesNotNeedAWriterAndRemainsAPipe() throws {
        let pipe = folder.appendingPathComponent("Plan.md")
        let link = folder.appendingPathComponent("Shortcut.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: pipe)
        for url in [pipe, link] {
            for writing in [false, true] {
                guard mkfifo(pipe.path, 0o600) == 0 else { return XCTFail("Couldn’t create the test pipe") }
                defer { try? FileManager.default.removeItem(at: pipe) }
                let finished = expectation(description: "No writer is connected")
                DispatchQueue.global().async {
                    defer { finished.fulfill() }
                    do {
                        if writing { try Data().replaceContents(ofFileAt: url) }
                        else { _ = try Data(regularFileAt: url) }
                        XCTFail("A pipe was treated as a document")
                    } catch {
                        XCTAssertEqual((error as? CocoaError)?.code, writing ? .fileWriteUnknown : .fileReadUnknown)
                    }
                }
                if XCTWaiter.wait(for: [finished], timeout: 2) != .completed {
                    // Let a regressed, blocking open finish before the test exits.
                    let fd = open(pipe.path, O_WRONLY | O_NONBLOCK)
                    if fd >= 0 { close(fd) }
                    return XCTFail("Opening the pipe waited for a writer")
                }
                var info = stat()
                XCTAssertEqual(lstat(pipe.path, &info), 0)
                XCTAssertEqual(info.st_mode & S_IFMT, S_IFIFO)
                XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), pipe.path)
            }
        }
    }
    #endif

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
