import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class UntitledDocumentAutosaveDestinationTests: XCTestCase {
    func testCreatesAutosaveDirectoryAndReturnsMarkdownURL() throws {
        let root = try makeTemporaryDirectory()
        let destination = UntitledDocumentAutosaveDestination(
            autosaveDirectory: { root.appendingPathComponent("Autosaved Untitled", isDirectory: true) },
            fileName: { _ in "Untitled.md" }
        )

        let url = try destination.url(forSessionID: UUID())

        XCTAssertEqual(url.lastPathComponent, "Untitled.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
    }

    func testResolvesSameURLForSameSessionAcrossRepeatedTicks() throws {
        let root = try makeTemporaryDirectory()
        let directory = root.appendingPathComponent("Autosaved Untitled", isDirectory: true)
        let destination = UntitledDocumentAutosaveDestination(autosaveDirectory: { directory })
        let sessionID = UUID()

        let first = try destination.url(forSessionID: sessionID)
        // Simulate the write having created the file on a prior tick: a fresh
        // resolve for the same session must not shy away to a new name.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "# Draft\n".write(to: first, atomically: true, encoding: .utf8)
        let second = try destination.url(forSessionID: sessionID)

        XCTAssertEqual(first, second)
    }

    func testResolvesDistinctURLsForDistinctSessions() throws {
        let root = try makeTemporaryDirectory()
        let destination = UntitledDocumentAutosaveDestination(
            autosaveDirectory: { root.appendingPathComponent("Autosaved Untitled", isDirectory: true) }
        )

        let first = try destination.url(forSessionID: UUID())
        let second = try destination.url(forSessionID: UUID())

        XCTAssertNotEqual(first, second)
    }

    func testDefaultAutosaveURLPolicyRejectsOrdinaryUserFiles() {
        let userFileURL = URL(fileURLWithPath: "/Users/example/Documents/Notes.md")

        XCTAssertFalse(UntitledDocumentAutosaveDestination.isDefaultAutosaveURL(userFileURL))
    }

    func testUsesResolverChosenFolderForNewUntitledFile() throws {
        let root = try makeTemporaryDirectory()
        let chosen = root.appendingPathComponent("Chosen", isDirectory: true)
        let automatic = root.appendingPathComponent("Automatic", isDirectory: true)
        let resolver = NewFileDefaultFolderResolver(
            chosenFolderPath: { chosen.path },
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: chosen, isStale: false) },
            automaticDirectory: { automatic }
        )
        let destination = UntitledDocumentAutosaveDestination(
            autosaveDirectory: resolver.directory,
            fileName: { _ in "Untitled.md" }
        )

        let url = try destination.url(forSessionID: UUID())

        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, chosen.standardizedFileURL)
        XCTAssertEqual(url.lastPathComponent, "Untitled.md")
    }

    func testFallsBackToAutomaticFolderWhenNoChosenFolder() throws {
        let root = try makeTemporaryDirectory()
        let automatic = root.appendingPathComponent("Automatic", isDirectory: true)
        let resolver = NewFileDefaultFolderResolver(
            chosenFolderPath: { nil },
            resolveBookmark: { _ in throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing },
            automaticDirectory: { automatic }
        )
        let destination = UntitledDocumentAutosaveDestination(
            autosaveDirectory: resolver.directory,
            fileName: { _ in "Untitled.md" }
        )

        let url = try destination.url(forSessionID: UUID())

        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, automatic.standardizedFileURL)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
