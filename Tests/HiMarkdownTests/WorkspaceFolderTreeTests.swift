import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceFolderTreeTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-tree-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ relativePath: String) throws {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "x".write(to: url, atomically: true, encoding: .utf8)
    }

    private func mkdir(_ relativePath: String) throws {
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(relativePath),
            withIntermediateDirectories: true
        )
    }

    func testIncludesMarkdownFilesAndSkipsOthers() throws {
        try write("notes.md")
        try write("readme.markdown")
        try write("image.png")
        try write("data.json")
        let nodes = WorkspaceFolderTree.build(at: root)
        XCTAssertEqual(nodes.map(\.name).sorted(), ["notes.md", "readme.markdown"])
    }

    func testDirectoriesSortBeforeFilesThenAlphabetical() throws {
        try write("zebra.md")
        try write("alpha.md")
        try write("sub/inner.md")
        let names = WorkspaceFolderTree.build(at: root).map(\.name)
        XCTAssertEqual(names, ["sub", "alpha.md", "zebra.md"])
    }

    func testPrunesDirectoriesWithoutMarkdown() throws {
        try write("keep/note.md")
        try mkdir("empty")
        try write("assets/logo.png")
        let names = WorkspaceFolderTree.build(at: root).map(\.name)
        XCTAssertEqual(names, ["keep"])
    }

    func testNestedMarkdownKeepsAncestorChain() throws {
        try write("a/b/c/deep.md")
        let top = WorkspaceFolderTree.build(at: root)
        XCTAssertEqual(top.map(\.name), ["a"])
        let a = try XCTUnwrap(top.first?.children)
        XCTAssertEqual(a.map(\.name), ["b"])
        let b = try XCTUnwrap(a.first?.children)
        let c = try XCTUnwrap(b.first?.children)
        XCTAssertEqual(c.map(\.name), ["deep.md"])
        XCTAssertFalse(c[0].isDirectory)
        XCTAssertNil(c[0].children)
    }

    func testSkipsHiddenEntries() throws {
        try write(".hidden.md")
        try write("visible.md")
        XCTAssertEqual(WorkspaceFolderTree.build(at: root).map(\.name), ["visible.md"])
    }

    func testEmptyFolderYieldsNoNodes() {
        XCTAssertTrue(WorkspaceFolderTree.build(at: root).isEmpty)
    }
}
