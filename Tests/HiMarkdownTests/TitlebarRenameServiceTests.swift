import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class TitlebarRenameServiceTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-title-rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeFile(_ name: String, contents: String = "x") throws -> URL {
        let url = dir.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A service that records which scope path was taken, so the tests can
    /// assert the folder branch wraps in `withFolderAccess` and the standalone
    /// branch resolves the file's own bookmark — while still performing a real
    /// rename on disk.
    private func makeService(
        onFolderAccess: @escaping (URL) -> Void = { _ in },
        onResolveFileBookmark: @escaping (URL) -> Void = { _ in }
    ) -> TitlebarRenameService {
        TitlebarRenameService(
            withFolderAccess: { folderURL, body in
                onFolderAccess(folderURL)
                return try body()
            },
            resolveFileBookmark: { url in
                onResolveFileBookmark(url)
                return nil
            },
            performRename: { try WorkspaceFileMutation.rename($0, to: $1) }
        )
    }

    func testStandaloneRenameMovesFileOnDisk() throws {
        let url = try makeFile("old.md", contents: "hello")
        var resolvedBookmarkFor: URL?
        let service = makeService(onResolveFileBookmark: { resolvedBookmarkFor = $0 })

        let newURL = try service.rename(url, to: "new", scope: .standaloneFile)

        XCTAssertEqual(newURL.lastPathComponent, "new.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: newURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try String(contentsOf: newURL, encoding: .utf8), "hello")
        XCTAssertEqual(resolvedBookmarkFor, url, "standalone scope must resolve the file's own bookmark")
    }

    func testFolderScopedRenameWrapsInFolderAccessAndMovesFile() throws {
        let url = try makeFile("note.md")
        var folderAccessFor: URL?
        let service = makeService(onFolderAccess: { folderAccessFor = $0 })

        let newURL = try service.rename(url, to: "renamed", scope: .workspaceFolder(dir))

        XCTAssertEqual(newURL.lastPathComponent, "renamed.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: newURL.path))
        XCTAssertEqual(folderAccessFor, dir, "folder scope must hold the folder's access")
    }

    func testCollisionThrowsDestinationExistsAndLeavesFileUntouched() throws {
        let url = try makeFile("keep.md")
        _ = try makeFile("taken.md")
        let service = makeService()

        XCTAssertThrowsError(try service.rename(url, to: "taken", scope: .standaloneFile)) { error in
            guard case WorkspaceFileMutation.MutationError.destinationExists = error else {
                return XCTFail("expected destinationExists, got \(error)")
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "original file survives a failed rename")
    }

    func testEmptyNameThrowsInvalidName() throws {
        let url = try makeFile("a.md")
        let service = makeService()
        XCTAssertThrowsError(try service.rename(url, to: "   ", scope: .standaloneFile)) { error in
            guard case WorkspaceFileMutation.MutationError.invalidName = error else {
                return XCTFail("expected invalidName, got \(error)")
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testSlashInNameThrowsInvalidName() throws {
        let url = try makeFile("a.md")
        let service = makeService()
        XCTAssertThrowsError(try service.rename(url, to: "a/b", scope: .standaloneFile)) { error in
            guard case WorkspaceFileMutation.MutationError.invalidName = error else {
                return XCTFail("expected invalidName, got \(error)")
            }
        }
    }

    func testMutationErrorHasLocalizedDescription() {
        let collision = WorkspaceFileMutation.MutationError.destinationExists(URL(fileURLWithPath: "/tmp/taken.md"))
        XCTAssertTrue(
            collision.localizedDescription.contains("taken.md"),
            "the collision error names the conflicting file"
        )
        let invalid = WorkspaceFileMutation.MutationError.invalidName("")
        XCTAssertFalse(
            invalid.localizedDescription.isEmpty,
            "the invalid-name error has a user-facing sentence"
        )
    }
}
