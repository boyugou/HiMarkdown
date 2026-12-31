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
            makeBookmarkData: { _ in Data() },
            storeBookmark: { _, _ in },
            resolveBookmark: { _ in throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing },
            defaults: fixture.defaults
        )
    }

    func testOpenBuildsTreeAndPersistsPath() {
        let folder = makeService().open(fixture.root)
        XCTAssertEqual(folder.url, fixture.root)
        XCTAssertEqual(folder.nodes.map(\.name), ["note.md"])
        XCTAssertEqual(
            fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey),
            fixture.root.standardizedFileURL.path
        )
    }

    func testRestoreReturnsFolderWhenPathPersisted() async {
        let service = makeService()
        _ = service.open(fixture.root)
        let restored = await service.restoreLastFolder()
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

    /// Recent Folders, and another window at the next launch, open the folder
    /// with its bookmark.
    func testClosingAFolderKeepsAccessToIt() async throws {
        let root = fixture.root
        let bookmarks = SecurityScopedBookmarkStore(
            userDefaults: fixture.defaults, makeBookmarkData: { _ in Data("bookmark".utf8) },
            resolveBookmarkData: { _ in ResolvedSecurityScopedBookmark(url: root, isStale: false) }
        )
        let service = WorkspaceFolderService(bookmarkStore: bookmarks, defaults: fixture.defaults)
        _ = service.open(root)
        service.closeFolder(root)

        XCTAssertNil(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey))
        XCTAssertNoThrow(try bookmarks.resolveBookmark(for: root))
        let restored = await service.restoreFolder(at: root)
        XCTAssertEqual(restored?.nodes.map(\.name), ["note.md"])
    }

    func testOlderFolderWindowCannotChangeTheNewWorkspaceSidebar() async throws {
        let service = makeService()
        let newFolder = fixture.root.appendingPathComponent("new-workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: false)
        _ = service.open(fixture.root)
        service.rememberSidebarVisibility(false, for: fixture.root)
        _ = service.open(newFolder)

        service.rememberSidebarVisibility(false, for: fixture.root)
        service.closeFolder(fixture.root)

        XCTAssertTrue(makeService().isLastFolderSidebarVisible)
        let restored = await makeService().restoreLastFolder()
        XCTAssertEqual(restored?.url.standardizedFileURL.path, newFolder.standardizedFileURL.path)
    }

    func testRestoreReturnsNilWhenNoFolderStored() async {
        let restored = await makeService().restoreLastFolder()
        XCTAssertNil(restored)
    }

    func testRestoreAdoptsTheMovedFolderAndPreservesItsOldBookmarkLookup() async {
        // A stale resolve (folder moved/renamed) must re-persist a fresh bookmark
        // on restore, or every later launch keeps resolving stale.
        var remembered: [URL] = []
        let movedFolder = fixture.root
        let oldFolder = movedFolder.appendingPathComponent("old-name", isDirectory: true)
        fixture.defaults.set(oldFolder.standardizedFileURL.path, forKey: WorkspaceFolderService.lastFolderPathKey)
        let service = WorkspaceFolderService(
            makeBookmarkData: { url in
                XCTAssertEqual(url, movedFolder)
                XCTAssertFalse(Thread.isMainThread)
                return Data()
            },
            storeBookmark: { _, url in remembered.append(url) },
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: movedFolder, isStale: true) },
            defaults: fixture.defaults
        )

        service.rememberSidebarVisibility(false, for: oldFolder)
        let restored = await service.restoreLastFolder()

        XCTAssertFalse(makeService().isLastFolderSidebarVisible)
        XCTAssertEqual(restored?.nodes.map(\.name), ["note.md"])
        XCTAssertEqual(restored?.url.standardizedFileURL.path, movedFolder.standardizedFileURL.path)
        XCTAssertEqual(
            remembered.map(\.standardizedFileURL.path),
            [oldFolder.standardizedFileURL.path, movedFolder.standardizedFileURL.path]
        )
        XCTAssertEqual(
            fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey),
            movedFolder.standardizedFileURL.path
        )
    }

    func testRestoreScansOffMainThreadAndDropsSupersededResults() async {
        let folder = fixture.root
        fixture.defaults.set(folder.path, forKey: WorkspaceFolderService.lastFolderPathKey)
        let scanStarted = expectation(description: "Background scan reached the filesystem")
        let continueScan = DispatchSemaphore(value: 0)
        var isCurrent = true
        let service = WorkspaceFolderService(
            makeBookmarkData: { _ in Data() },
            storeBookmark: { _, _ in XCTFail("An obsolete restore must not save a bookmark") },
            resolveBookmark: { url in
                XCTAssertFalse(Thread.isMainThread)
                return ResolvedSecurityScopedBookmark(url: url, isStale: true)
            },
            buildTree: { url, sort in
                XCTAssertFalse(Thread.isMainThread)
                scanStarted.fulfill()
                _ = continueScan.wait(timeout: .now() + 5)
                return WorkspaceFolderTree.build(at: url, sort: sort)
            },
            defaults: fixture.defaults
        )
        let task = Task { await service.restoreLastFolder(isCurrent: { isCurrent }) }
        await fulfillment(of: [scanStarted], timeout: 10)
        isCurrent = false
        continueScan.signal()

        let result = await task.value
        XCTAssertNil(result)
        XCTAssertEqual(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey), folder.path)
    }

    func testMovedFolderUsesItsCurrentRootEvenIfBookmarkRenewalFails() async {
        let movedFolder = fixture.root
        let oldFolder = movedFolder.appendingPathComponent("old-name", isDirectory: true)
        fixture.defaults.set(oldFolder.path, forKey: WorkspaceFolderService.lastFolderPathKey)
        let service = WorkspaceFolderService(
            makeBookmarkData: { _ in throw CocoaError(.fileWriteNoPermission) },
            storeBookmark: { _, _ in XCTFail("The failed renewal must not be persisted") },
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: movedFolder, isStale: true) },
            defaults: fixture.defaults
        )

        let restored = await service.restoreLastFolder()

        XCTAssertEqual(restored?.url.standardizedFileURL.path, movedFolder.standardizedFileURL.path)
        XCTAssertEqual(restored?.bookmarkURL.standardizedFileURL.path, oldFolder.standardizedFileURL.path)
        XCTAssertEqual(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey), oldFolder.path)
    }

    func testReopeningTheSameFolderSupersedesAnOldFailedRestore() async {
        let folder = fixture.root
        fixture.defaults.set(folder.path, forKey: WorkspaceFolderService.lastFolderPathKey)
        let resolveStarted = expectation(description: "The old bookmark was loaded")
        let continueResolve = DispatchSemaphore(value: 0)
        let service = WorkspaceFolderService(
            makeBookmarkData: { _ in Data() },
            storeBookmark: { _, _ in XCTFail("The invalid bookmark cannot be stored") },
            resolveBookmark: { _ in
                resolveStarted.fulfill()
                _ = continueResolve.wait(timeout: .now() + 5)
                throw CocoaError(.fileReadCorruptFile)
            },
            defaults: fixture.defaults
        )
        let task = Task { await service.restoreLastFolder() }
        await fulfillment(of: [resolveStarted], timeout: 10)
        _ = makeService().open(folder)
        continueResolve.signal()

        let result = await task.value
        XCTAssertNil(result)
        XCTAssertEqual(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey), folder.path)
    }

    func testCloseForgetsPersistedFolder() async {
        let service = makeService()
        _ = service.open(fixture.root)
        service.rememberSidebarVisibility(false, for: fixture.root)
        service.closeFolder(fixture.root)
        XCTAssertTrue(makeService().isLastFolderSidebarVisible)
        XCTAssertNil(fixture.defaults.string(forKey: WorkspaceFolderService.lastFolderPathKey))
        let restored = await service.restoreLastFolder()
        XCTAssertNil(restored)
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
        let contents = read(
            files: [fixture.root.appendingPathComponent("note.md"), missing]
        )
        XCTAssertEqual(contents.count, 1)
        XCTAssertEqual(contents.first?.text, "hello")
    }

    func testFolderMatchesUseTheOffsetsOfTheTextThatOpensInTheEditor() throws {
        for encoding in [TextEncoding.utf8, .utf8BOM, .utf16LE, .utf16BE] {
            let file = fixture.root.appendingPathComponent("Plan-\(encoding).md")
            try encoding.encodedData(for: "🏞️ Trip\r\n我的行程。\r\n").write(to: file)
            let loaded = try MarkdownFileService().load(file)
            let input = WorkspaceSearchInput(accessURL: fixture.root, files: [file], openTexts: [:])
            let match = try XCTUnwrap(WorkspaceSearch.search(query: "行程", input: input).first?.matches.first)
            XCTAssertEqual(match.lineNumber, 2)
            XCTAssertEqual(match.documentRange, (loaded.text as NSString).range(of: "行程"))
        }
    }

    func testFileContentsRespectsMaxFiles() throws {
        var urls: [URL] = []
        for i in 0..<6 {
            let u = fixture.root.appendingPathComponent("f\(i).md")
            try "content \(i)".write(to: u, atomically: true, encoding: .utf8)
            urls.append(u)
        }
        let read = self.read(files: urls, maxFiles: 3)
        XCTAssertEqual(read.count, 3, "reads at most maxFiles")
    }

    func testFileContentsRespectsTotalBytesBudget() throws {
        var urls: [URL] = []
        for i in 0..<5 {
            let u = fixture.root.appendingPathComponent("big\(i).md")
            try String(repeating: "x", count: 100).write(to: u, atomically: true, encoding: .utf8)
            urls.append(u)
        }
        let read = self.read(files: urls, maxTotalBytes: 150)
        XCTAssertEqual(read.map(\.url), [urls[0]])
    }

    func testFileContentsSkipsOversizedFiles() throws {
        let big = fixture.root.appendingPathComponent("big.md")
        try String(repeating: "a", count: 50).write(to: big, atomically: true, encoding: .utf8)
        let contents = read(files: [big], maxBytes: 10)
        XCTAssertTrue(contents.isEmpty)
    }

    func testFolderSearchUsesTheSameDraftAsOpeningTheHitThroughASymlink() throws {
        let note = fixture.root.appendingPathComponent("Note.md")
        let alias = fixture.root.appendingPathComponent("Link.md")
        let other = fixture.root.appendingPathComponent("Separate.md")
        try Data("Saved".utf8).write(to: note)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: note)
        try FileManager.default.linkItem(at: note, to: other)
        let contents = read(files: [note, other], drafts: [alias.standardizedFileURL.path: "Draft"])
        XCTAssertEqual(contents.map(\.text), ["Draft", "Saved"])
        let afterBudget = read(files: [alias], maxFiles: 0, drafts: [note.standardizedFileURL.path: "Draft"])
        XCTAssertEqual(afterBudget.map(\.text), ["Draft"])
    }

    func testOpenDraftsStayInOrderAfterTheDiskBudgetRunsOut() throws {
        let urls = (0..<4).map { fixture.root.appendingPathComponent("\($0).md") }
        for url in urls {
            try "猫".write(to: url, atomically: true, encoding: .utf8)
        }
        let read = self.read(files: urls, maxFiles: 2, maxTotalBytes: 3, drafts: [
            urls[0].standardizedFileURL.path: "First draft",
            urls[3].standardizedFileURL.path: "Last draft"
        ])
        XCTAssertEqual(read.map(\.url), [urls[0], urls[1], urls[3]])
        XCTAssertEqual(read.map(\.text), ["First draft", "猫", "Last draft"])
    }

    func testSearchSkipsIncompleteFilesAndCanStopAtTheFirstResult() throws {
        let names = ["large.md", "binary.md", "first.md", "second.md"]
        let files = names.map { fixture.root.appendingPathComponent($0) }
        try Data(repeating: 97, count: 13).write(to: files[0])
        try Data([0xFF]).write(to: files[1])
        try Data("One".utf8).write(to: files[2])
        try Data("Two".utf8).write(to: files[3])
        let entries = read(files: files, maxBytes: 12, maxTotalBytes: 6)
        XCTAssertEqual(entries.map(\.text), ["One"])
        let input = WorkspaceSearchInput(accessURL: fixture.root, files: Array(files.suffix(2)), openTexts: [:])
        var visited: [String] = []
        WorkspaceFolderService.visitSearchFiles(in: input) { _, text in
            visited.append(text)
            return false
        }
        XCTAssertEqual(visited, ["One"])
    }

    private func read(
        files: [URL], maxBytes: Int = 1024, maxFiles: Int = 100, maxTotalBytes: Int = 8192,
        drafts: [String: String] = [:]
    ) -> [(url: URL, text: String)] {
        let root = makeService().resolvedAccessURL(for: fixture.root)
        let input = WorkspaceSearchInput(accessURL: root, files: files, openTexts: drafts)
        var entries: [(URL, String)] = []
        WorkspaceFolderService.visitSearchFiles(
            in: input, maxBytes: maxBytes, maxFiles: maxFiles, maxTotalBytes: maxTotalBytes
        ) { url, text in
            entries.append((url, text))
            return true
        }
        return entries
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
