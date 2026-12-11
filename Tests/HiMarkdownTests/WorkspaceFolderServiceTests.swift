import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class WorkspaceFolderServiceTests: XCTestCase {
    private nonisolated(unsafe) var fixture: Fixture!

    override func setUpWithError() throws {
        fixture = try Fixture()
    }

    override func tearDownWithError() throws {
        fixture.cleanUp()
        fixture = nil
    }

    /// A service whose bookmark layer is a no-op (mirrors a non-sandbox context),
    /// so open/restore exercise the real path + tree logic.
    private func makeService() -> WorkspaceFolderService {
        WorkspaceFolderService(
            rememberBookmark: { _ in },
            resolveBookmark: { _ in throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing },
            forgetBookmark: { _ in },
            defaults: fixture.defaults
        )
    }

    func testOpenBuildsTreeAndPersistsPath() {
        let folder = makeService().open(fixture.root)
        XCTAssertEqual(folder.url, fixture.root)
        XCTAssertEqual(folder.nodes.map(\.name), ["note.md"])
        XCTAssertEqual(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey), fixture.root.standardizedFileURL.path)
    }

    func testRestoreReturnsFolderWhenPathPersisted() {
        let service = makeService()
        _ = service.open(fixture.root)
        let restored = service.restoreLastFolder()
        XCTAssertEqual(restored?.url.standardizedFileURL.path, fixture.root.standardizedFileURL.path)
        XCTAssertEqual(restored?.nodes.map(\.name), ["note.md"])
    }

    func testLastFolderRestoresItsSidebarVisibility() {
        let service = makeService()
        fixture.defaults.set(fixture.root.standardizedFileURL.path, forKey: WorkspaceFolderService.lastFolderPathKey)
        XCTAssertTrue(makeService().isLastFolderSidebarVisible)

        service.rememberSidebarVisibility(false, for: fixture.root)
        XCTAssertFalse(makeService().isLastFolderSidebarVisible)

        service.rememberSidebarVisibility(true, for: fixture.root)
        XCTAssertTrue(makeService().isLastFolderSidebarVisible)
    }

    func testOlderFolderWindowCannotChangeTheNewWorkspaceSidebar() throws {
        let service = makeService()
        let newFolder = fixture.root.appendingPathComponent("new-workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: false)
        _ = service.open(fixture.root)
        service.rememberSidebarVisibility(false, for: fixture.root)
        _ = service.open(newFolder)

        service.rememberSidebarVisibility(false, for: fixture.root)
        service.closeFolder(fixture.root)

        XCTAssertTrue(makeService().isLastFolderSidebarVisible)
        XCTAssertEqual(makeService().restoreLastFolder()?.url.standardizedFileURL.path, newFolder.standardizedFileURL.path)
    }

    func testRestoreReturnsNilWhenNoFolderStored() {
        XCTAssertNil(makeService().restoreLastFolder())
    }

    func testRestoreRefreshesStaleBookmark() {
        // A stale resolve (folder moved/renamed) must re-persist a fresh bookmark
        // on restore, or every later launch keeps resolving stale.
        var remembered: [URL] = []
        fixture.defaults.set(fixture.root.standardizedFileURL.path, forKey: WorkspaceFolderService.lastFolderPathKey)
        let service = WorkspaceFolderService(
            rememberBookmark: { remembered.append($0) },
            resolveBookmark: { ResolvedSecurityScopedBookmark(url: $0, isStale: true) },
            forgetBookmark: { _ in },
            defaults: fixture.defaults
        )

        _ = service.restoreLastFolder()

        XCTAssertEqual(remembered.map(\.standardizedFileURL.path), [fixture.root.standardizedFileURL.path])
    }

    func testCloseForgetsPersistedFolder() {
        let service = makeService()
        _ = service.open(fixture.root)
        service.rememberSidebarVisibility(false, for: fixture.root)
        service.closeFolder(fixture.root)
        XCTAssertTrue(makeService().isLastFolderSidebarVisible)
        XCTAssertNil(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey))
        XCTAssertNil(service.restoreLastFolder())
    }

    func testWithFolderAccessRunsBodyAndReturnsValue() {
        var ran = false
        let result = makeService().withFolderAccess(fixture.root) { () -> Int in
            ran = true
            return 42
        }
        XCTAssertTrue(ran)
        XCTAssertEqual(result, 42)
    }

    func testFileContentsReadsTextAndSkipsUnreadable() throws {
        try "hello".write(to: fixture.root.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
        let missing = fixture.root.appendingPathComponent("ghost.md")
        let contents = makeService().fileContents(in: fixture.root, files: [fixture.root.appendingPathComponent("note.md"), missing])
        XCTAssertEqual(contents.count, 1)
        XCTAssertEqual(contents.first?.text, "hello")
    }

    func testFileContentsRespectsMaxFiles() throws {
        var urls: [URL] = []
        for i in 0..<6 {
            let u = fixture.root.appendingPathComponent("f\(i).md")
            try "content \(i)".write(to: u, atomically: true, encoding: .utf8)
            urls.append(u)
        }
        let read = makeService().fileContents(in: fixture.root, files: urls, maxFiles: 3)
        XCTAssertEqual(read.count, 3, "reads at most maxFiles")
    }

    func testFileContentsRespectsTotalBytesBudget() throws {
        var urls: [URL] = []
        for i in 0..<5 {
            let u = fixture.root.appendingPathComponent("big\(i).md")
            try String(repeating: "x", count: 100).write(to: u, atomically: true, encoding: .utf8)
            urls.append(u)
        }
        // Budget allows ~2 files of 100 bytes before the next read is skipped.
        let read = makeService().fileContents(in: fixture.root, files: urls, maxTotalBytes: 150)
        XCTAssertLessThanOrEqual(read.count, 2)
    }

    func testFileContentsSkipsOversizedFiles() throws {
        let big = fixture.root.appendingPathComponent("big.md")
        try String(repeating: "a", count: 50).write(to: big, atomically: true, encoding: .utf8)
        let contents = makeService().fileContents(in: fixture.root, files: [big], maxBytes: 10)
        XCTAssertTrue(contents.isEmpty)
    }

    func testRefreshPicksUpNewFile() throws {
        let service = makeService()
        _ = service.open(fixture.root)
        try "y".write(to: fixture.root.appendingPathComponent("second.md"), atomically: true, encoding: .utf8)
        XCTAssertEqual(service.refresh(fixture.root).map(\.name).sorted(), ["note.md", "second.md"])
    }
}

private struct Fixture {
    let root: URL
    let defaults: UserDefaults
    let suiteName: String

    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-svc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "x".write(to: root.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
        suiteName = "himd-test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }
}
