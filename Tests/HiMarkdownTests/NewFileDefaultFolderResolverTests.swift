import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class NewFileDefaultFolderResolverTests: XCTestCase {
    private let automaticURL = URL(fileURLWithPath: "/tmp/automatic", isDirectory: true)
    private let chosenURL = URL(fileURLWithPath: "/Users/example/Notes", isDirectory: true)

    func testFallsBackToAutomaticWhenNoFolderChosen() throws {
        let resolver = NewFileDefaultFolderResolver(
            chosenFolderPath: { nil },
            resolveBookmark: { _ in
                XCTFail("bookmark should not be consulted when automatic"); throw SecurityScopedBookmarkStore
                    .BookmarkError
                    .bookmarkMissing
            },
            automaticDirectory: { self.automaticURL }
        )

        XCTAssertEqual(try resolver.directory(), automaticURL)
    }

    func testResolvesChosenFolderThroughItsBookmark() throws {
        let resolver = NewFileDefaultFolderResolver(
            chosenFolderPath: { self.chosenURL.path },
            resolveBookmark: { url in
                XCTAssertEqual(url.standardizedFileURL.path, self.chosenURL.path)
                return ResolvedSecurityScopedBookmark(url: self.chosenURL, isStale: false)
            },
            automaticDirectory: { self.automaticURL }
        )

        XCTAssertEqual(try resolver.directory(), chosenURL)
    }

    func testRefreshesStaleBookmarkAndStillResolves() throws {
        var remembered: [URL] = []
        let resolver = NewFileDefaultFolderResolver(
            chosenFolderPath: { self.chosenURL.path },
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: self.chosenURL, isStale: true) },
            rememberBookmark: { remembered.append($0) },
            automaticDirectory: { self.automaticURL }
        )

        XCTAssertEqual(try resolver.directory(), chosenURL)
        XCTAssertEqual(remembered, [chosenURL])
    }

    func testFallsBackToAutomaticWhenChosenFolderBookmarkMissing() throws {
        let resolver = NewFileDefaultFolderResolver(
            chosenFolderPath: { self.chosenURL.path },
            resolveBookmark: { _ in throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing },
            automaticDirectory: { self.automaticURL }
        )

        XCTAssertEqual(try resolver.directory(), automaticURL)
    }
}
