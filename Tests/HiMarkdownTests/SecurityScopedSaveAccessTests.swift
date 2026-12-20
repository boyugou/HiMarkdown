import XCTest
@testable import HiMarkdown

/// `SecurityScopedSaveAccess.write(to:_:)` is the Mac App Store sandbox fix for
/// autosave: an untitled document written into a user-chosen default folder has
/// no per-file bookmark yet, so a sandboxed background autosave must fall back
/// to the folder's own bookmark rather than failing on every tick. These tests
/// exercise the three resolution branches directly against mock closures.
final class SecurityScopedSaveAccessTests: XCTestCase {
    func testWriteUsesFileBookmarkWhenOneExists() throws {
        let fileURL = URL(fileURLWithPath: "/tmp/doc.md")
        let bookmarkedURL = URL(fileURLWithPath: "/private/tmp/doc.md")
        var accessedURLs: [URL] = []
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { accessedURLs.append($0); return true },
                stopAccessing: { _ in }
            ),
            resolveBookmark: { url in
                XCTAssertEqual(url, fileURL)
                return ResolvedSecurityScopedBookmark(url: bookmarkedURL, isStale: false)
            },
            forgetBookmark: { _ in XCTFail("should not forget a resolvable bookmark") }
        )

        var writtenURL: URL?
        try access.write(to: fileURL) { targetURL in writtenURL = targetURL }

        XCTAssertEqual(writtenURL, bookmarkedURL, "the file's own bookmark-resolved URL is the write target")
        XCTAssertEqual(accessedURLs, [bookmarkedURL])
    }

    func testWriteFallsBackToFolderBookmarkForAnUntitledFileWithNoFileBookmarkYet() throws {
        let fileURL = URL(fileURLWithPath: "/Users/x/Notes/Untitled.md")
        let folderURL = fileURL.deletingLastPathComponent()
        var accessedURLs: [URL] = []
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { accessedURLs.append($0); return true },
                stopAccessing: { _ in }
            ),
            resolveBookmark: { url in
                if url == folderURL {
                    return ResolvedSecurityScopedBookmark(url: folderURL, isStale: false)
                }
                throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing
            },
            forgetBookmark: { _ in XCTFail("a missing file bookmark is expected, not a corrupt one") }
        )

        var writtenURL: URL?
        try access.write(to: fileURL) { targetURL in writtenURL = targetURL }

        XCTAssertEqual(writtenURL, fileURL, "falling back to the folder's scope still writes the file's own path")
        XCTAssertEqual(accessedURLs, [folderURL], "the folder's bookmark, not the missing file bookmark, is held")
    }

    func testWriteUsesBareURLWhenNeitherFileNorFolderHasABookmark() throws {
        let fileURL = URL(fileURLWithPath: "/Users/x/Desktop/note.md")
        var accessedURLs: [URL] = []
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { accessedURLs.append($0); return true },
                stopAccessing: { _ in }
            ),
            resolveBookmark: { _ in throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing },
            forgetBookmark: { _ in XCTFail("no bookmark exists to forget") }
        )

        var writtenURL: URL?
        try access.write(to: fileURL) { targetURL in writtenURL = targetURL }

        XCTAssertEqual(writtenURL, fileURL)
        XCTAssertEqual(accessedURLs, [fileURL])
    }

    func testWriteForgetsAndFallsThroughOnACorruptFileBookmark() throws {
        let fileURL = URL(fileURLWithPath: "/Users/x/Notes/doc.md")
        var forgottenURLs: [URL] = []
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(startAccessing: { _ in true }, stopAccessing: { _ in }),
            resolveBookmark: { url in
                if url == fileURL {
                    throw CocoaError(.fileReadCorruptFile)
                }
                throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing
            },
            forgetBookmark: { forgottenURLs.append($0) }
        )

        var writtenURL: URL?
        try access.write(to: fileURL) { targetURL in writtenURL = targetURL }

        XCTAssertEqual(forgottenURLs, [fileURL], "a corrupt bookmark must be forgotten, not retried forever")
        XCTAssertEqual(writtenURL, fileURL, "still completes the write via the bare URL")
    }

    func testWriteDoesNotFollowABookmarkIntoTheTrash() throws {
        let fileURL = URL(fileURLWithPath: "/Users/x/Notes/doc.md")
        let trashedURL = URL(fileURLWithPath: "/Users/x/.Trash/doc.md")
        var accessedURLs: [URL] = []
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { accessedURLs.append($0); return true },
                stopAccessing: { _ in }
            ),
            resolveBookmark: { url in
                if url == fileURL { return ResolvedSecurityScopedBookmark(url: trashedURL, isStale: false) }
                throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing
            },
            forgetBookmark: { _ in }
        )

        var writtenURL: URL?
        try access.write(to: fileURL) { targetURL in writtenURL = targetURL }

        XCTAssertEqual(
            writtenURL,
            fileURL,
            "a trashed file is written at (and reported missing from) its own path, never inside the Trash"
        )
        XCTAssertFalse(accessedURLs.contains(trashedURL))
    }

    func testAFileOpenedFromTheTrashOnPurposeKeepsResolvingThere() throws {
        let trashedURL = URL(fileURLWithPath: "/Users/x/.Trash/doc.md")
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(startAccessing: { _ in true }, stopAccessing: { _ in }),
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: trashedURL, isStale: false) },
            forgetBookmark: { _ in }
        )

        XCTAssertEqual(access.resolvedBookmarkIfAvailable(for: trashedURL)?.url, trashedURL)
    }

    func testAMovedFileIsStillFollowedOutsideTheTrash() throws {
        let fileURL = URL(fileURLWithPath: "/Users/x/Notes/doc.md")
        let movedURL = URL(fileURLWithPath: "/Users/x/Archive/doc.md")
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(startAccessing: { _ in true }, stopAccessing: { _ in }),
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: movedURL, isStale: false) },
            forgetBookmark: { _ in }
        )

        XCTAssertEqual(access.resolvedBookmarkIfAvailable(for: fileURL)?.url, movedURL)
    }

    func testTrashFolderDetectionCoversUserAndVolumeTrash() {
        XCTAssertTrue(URL(fileURLWithPath: "/Users/x/.Trash/a.md").isInsideTrashFolder)
        XCTAssertTrue(URL(fileURLWithPath: "/Volumes/Data/.Trashes/501/a.md").isInsideTrashFolder)
        XCTAssertFalse(URL(fileURLWithPath: "/Users/x/Notes/Trash notes/a.md").isInsideTrashFolder)
        XCTAssertFalse(URL(fileURLWithPath: "/Users/x/Notes/a.md").isInsideTrashFolder)
    }
}
