import XCTest
@testable import HiMarkdowniOS

/// The My Files store's listing/sorting and create/rename/delete/move rules over
/// a temporary directory — the data layer behind the custom file browser.
final class MyFilesStoreTests: XCTestCase {
    private var root: URL!
    private let store = MyFilesStore()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testListsFoldersFirstThenMarkdownOnly() throws {
        try store.createDocument(named: "note", in: root)
        try store.createFolder(named: "Folder", in: root)
        // A non-Markdown file must be ignored by the Markdown browser.
        try Data("x".utf8).write(to: root.appendingPathComponent("image.png"))

        let items = store.items(in: root, sort: .name, ascending: true)
        XCTAssertEqual(items.map(\.displayName), ["Folder", "note"], "folders sort ahead of documents; .png is hidden")
        XCTAssertTrue(items[0].isDirectory)
        XCTAssertFalse(items[1].isDirectory)
    }

    func testCreateDocumentSeedsTemplateAndUniquifiesName() throws {
        let first = try store.createDocument(named: "Draft", in: root)
        XCTAssertEqual(first.pathExtension, "md")
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "# \n", "seeded with the empty-H1 template")

        let second = try store.createDocument(named: "Draft", in: root)
        XCTAssertEqual(second.deletingPathExtension().lastPathComponent, "Draft 2", "a collision gets a numeric suffix")
    }

    func testStageForDeletionRemovesFromStoreAndRestoreReturnsIt() throws {
        let url = try store.createDocument(named: "Keepsake", in: root)
        try Data("# Important\n".utf8).write(to: url)

        let staged = try store.stageForDeletion(MyFilesItem(url: url, isDirectory: false, modifiedDate: Date(timeIntervalSince1970: 0), size: 0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "staged delete removes it from the store")
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.path), "the staged copy survives for undo")

        try store.restoreFromStaging(staged, to: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "undo restores it to its original location")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Important\n", "content is preserved across stage/restore")
    }

    func testPurgeStagedDeletesPermanently() throws {
        let url = try store.createDocument(named: "Disposable", in: root)
        let staged = try store.stageForDeletion(MyFilesItem(url: url, isDirectory: false, modifiedDate: Date(timeIntervalSince1970: 0), size: 0))
        store.purgeStaged(staged)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path), "purge removes the staged copy for good")
    }

    func testCreateFolderUniquifies() throws {
        _ = try store.createFolder(named: "Work", in: root)
        let second = try store.createFolder(named: "Work", in: root)
        XCTAssertEqual(second.lastPathComponent, "Work 2")
    }

    func testCaseOnlyRenameChangesTheNameInPlace() throws {
        let doc = try store.createDocument(named: "notes", in: root, contents: "keep me")
        let item = MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0)
        let renamed = try store.rename(item, to: "Notes")
        XCTAssertEqual(renamed.lastPathComponent, "Notes.md")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["Notes.md"],
                       "the file carries the new case and no temporary name is left behind")
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), "keep me")
    }

    func testRenameDocumentKeepsMarkdownExtension() throws {
        let doc = try store.createDocument(named: "old", in: root)
        let item = MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0)
        let renamed = try store.rename(item, to: "new title")
        XCTAssertEqual(renamed.lastPathComponent, "new title.md", "a bare new name still saves as .md")
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
    }

    func testSortByModifiedDescendingPutsNewestFirst() throws {
        let a = try store.createDocument(named: "a", in: root)
        let b = try store.createDocument(named: "b", in: root)
        // Make `a` newer than `b`.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 100)], ofItemAtPath: a.path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: b.path)

        let items = store.items(in: root, sort: .modified, ascending: false)
        XCTAssertEqual(items.map(\.displayName), ["a", "b"], "newest modified first")
    }

    func testDeleteRemovesItem() throws {
        let doc = try store.createDocument(named: "trash", in: root)
        try store.delete(MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
    }

    func testMoveIntoFolder() throws {
        let doc = try store.createDocument(named: "movable", in: root)
        let folder = try store.createFolder(named: "Dest", in: root)
        let moved = try store.move(MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0), into: folder)
        XCTAssertEqual(moved.deletingLastPathComponent().lastPathComponent, "Dest")
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
        XCTAssertEqual(store.directChildCount(of: folder), 1)
    }

    func testFolderSubtitleCountsChildren() throws {
        let folder = try store.createFolder(named: "Box", in: root)
        try store.createDocument(named: "one", in: folder)
        try store.createDocument(named: "two", in: folder)
        XCTAssertEqual(store.directChildCount(of: folder), 2)
    }
}
