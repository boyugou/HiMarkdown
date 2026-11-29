import XCTest
@testable import HiMarkdowniOS

/// Verifies the import helpers behind drag-and-drop and the document picker:
/// a dropped file lands as a uniquely named `.md` (moving or copying its
/// source), and dropped text becomes a document with a sensible name.
final class MyFilesImportTests: XCTestCase {
    private var root: URL!
    private var scratch: URL!
    private let store = MyFilesStore()

    override func setUpWithError() throws {
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("import-\(UUID().uuidString)")
        root = base.appendingPathComponent("store")
        scratch = base.appendingPathComponent("scratch")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }

    private func makeSource(_ name: String, _ contents: String = "hi") throws -> URL {
        let url = scratch.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func testImportFileMovingConsumesSource() throws {
        let source = try makeSource("Notes.txt", "body")
        let target = try store.importFile(at: source, into: root, move: true)
        XCTAssertEqual(target.lastPathComponent, "Notes.md")
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "body")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path), "moving should consume the source")
    }

    func testImportFileCopyingKeepsSource() throws {
        let source = try makeSource("Keep.md", "x")
        let target = try store.importFile(at: source, into: root, move: false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "copying should leave the source")
    }

    func testImportUniquifiesAgainstExistingName() throws {
        let first = try makeSource("Plan.md", "1")
        let a = try store.importFile(at: first, into: root, move: true)
        let second = try makeSource("Plan.md", "2")
        let b = try store.importFile(at: second, into: root, move: true)
        XCTAssertEqual(a.lastPathComponent, "Plan.md")
        XCTAssertEqual(b.lastPathComponent, "Plan 2.md")
    }

    func testImportTextWritesNamedDocument() throws {
        let url = try store.importText("# Title\n\nText.", suggestedName: "Dropped Note", into: root)
        XCTAssertEqual(url.lastPathComponent, "Dropped Note.md")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Title\n\nText.")
    }

    func testImportTextDefaultsNameWhenMissing() throws {
        let url = try store.importText("body", suggestedName: nil, into: root)
        XCTAssertEqual(url.deletingPathExtension().lastPathComponent, "Imported")
    }

    func testMoveIntoFolderRelocatesDocument() throws {
        let doc = try store.importText("doc", suggestedName: "Loose", into: root)
        let folder = try store.createFolder(named: "Archive", in: root)
        let item = MyFilesItem(url: doc, isDirectory: false, modifiedDate: .distantPast, size: 0)
        let moved = try store.move(item, into: folder)
        XCTAssertEqual(moved.deletingLastPathComponent().lastPathComponent, "Archive")
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
    }
}
