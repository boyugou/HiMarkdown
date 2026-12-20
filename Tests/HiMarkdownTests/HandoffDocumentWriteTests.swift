import PlatformKit
import XCTest
@testable import HiMarkdown

final class HandoffDocumentWriteTests: XCTestCase {
    private var written: [URL] = []

    override func tearDown() {
        for url in written { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        written = []
        super.tearDown()
    }

    private func write(_ name: String, _ contents: String) throws -> URL {
        let url = try XCTUnwrap(AppDelegate.writeHandoffDocument(MarkdownHandoffPayload(
            fileName: name,
            contents: contents
        )))
        written.append(url)
        return url
    }

    func testAHostileFileNameCannotLeaveTheHandoffFolder() throws {
        let url = try write("../../escape.md", "x")
        XCTAssertEqual(url.lastPathComponent, "escape.md")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Handoff", isDirectory: true)
            .resolvingSymlinksInPath().path + "/"
        XCTAssertTrue(url.resolvingSymlinksInPath().path.hasPrefix(root), "\(url.path) is outside \(root)")
    }

    func testTwoHandoffsWithTheSameNameKeepTheirOwnContents() throws {
        let first = try write("Notes.md", "one")
        let second = try write("Notes.md", "two")
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "two")
        XCTAssertEqual(first.lastPathComponent, "Notes.md")
    }

    func testAnEmptyOrExtensionlessNameGetsADefault() throws {
        XCTAssertEqual(try write("", "x").lastPathComponent, "Handoff.md")
        XCTAssertEqual(try write("Journal", "x").lastPathComponent, "Journal.md")
    }
}
