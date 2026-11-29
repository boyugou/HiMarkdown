import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceFileCreationTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-create-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testFirstNameHasNoSuffix() {
        XCTAssertEqual(WorkspaceFileCreation.uniqueMarkdownURL(in: dir).lastPathComponent, "Untitled.md")
    }

    func testSecondNameGetsNumberSuffix() throws {
        try Data().write(to: dir.appendingPathComponent("Untitled.md"))
        XCTAssertEqual(WorkspaceFileCreation.uniqueMarkdownURL(in: dir).lastPathComponent, "Untitled 2.md")
    }

    func testSkipsOverMultipleExisting() throws {
        try Data().write(to: dir.appendingPathComponent("Untitled.md"))
        try Data().write(to: dir.appendingPathComponent("Untitled 2.md"))
        XCTAssertEqual(WorkspaceFileCreation.uniqueMarkdownURL(in: dir).lastPathComponent, "Untitled 3.md")
    }

    func testCreateWritesAFileThatExists() throws {
        let url = try WorkspaceFileCreation.createMarkdownFile(in: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(url.pathExtension, "md")
    }

    func testCreateTwiceMakesTwoDistinctFiles() throws {
        let first = try WorkspaceFileCreation.createMarkdownFile(in: dir)
        let second = try WorkspaceFileCreation.createMarkdownFile(in: dir)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }
}
