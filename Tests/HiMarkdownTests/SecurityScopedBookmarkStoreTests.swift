import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SecurityScopedBookmarkStoreTests: XCTestCase {
    func testRememberStoresSecurityScopedBookmarkDataByStandardizedPath() throws {
        let defaults = try makeUserDefaults()
        let url = URL(fileURLWithPath: "/tmp/HiMarkdown/../HiMarkdown/Note.md")
        let bookmarkData = Data([1, 2, 3])
        let store = SecurityScopedBookmarkStore(
            userDefaults: defaults,
            makeBookmarkData: { receivedURL in
                XCTAssertEqual(receivedURL, url)
                return bookmarkData
            },
            resolveBookmarkData: { _ in
                XCTFail("Resolve should not be called while remembering a bookmark.")
                return ResolvedSecurityScopedBookmark(url: url, isStale: false)
            }
        )

        try store.remember(url)

        let storedBookmarks = try XCTUnwrap(
            defaults
                .dictionary(forKey: "HiMarkdown.SecurityScopedBookmarks") as? [String: Data]
        )
        XCTAssertEqual(storedBookmarks["/tmp/HiMarkdown/Note.md"], bookmarkData)
    }

    func testResolveReturnsResolvedBookmark() throws {
        let defaults = try makeUserDefaults()
        let url = URL(fileURLWithPath: "/tmp/Note.md")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Resolved.md")
        defaults.set(["/tmp/Note.md": Data([4, 5, 6])], forKey: "HiMarkdown.SecurityScopedBookmarks")

        let store = SecurityScopedBookmarkStore(
            userDefaults: defaults,
            makeBookmarkData: { _ in Data() },
            resolveBookmarkData: { data in
                XCTAssertEqual(data, Data([4, 5, 6]))
                return ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: true)
            }
        )

        XCTAssertEqual(
            try store.resolveBookmark(for: url),
            ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: true)
        )
    }

    func testResolveThrowsWhenBookmarkIsMissing() throws {
        let defaults = try makeUserDefaults()
        let url = URL(fileURLWithPath: "/tmp/Missing.md")
        let store = SecurityScopedBookmarkStore(userDefaults: defaults)

        XCTAssertThrowsError(try store.resolveBookmark(for: url)) { error in
            XCTAssertEqual(error as? SecurityScopedBookmarkStore.BookmarkError, .bookmarkMissing)
        }
    }

    func testForgetRemovesStoredBookmark() throws {
        let defaults = try makeUserDefaults()
        let url = URL(fileURLWithPath: "/tmp/Note.md")
        defaults.set(["/tmp/Note.md": Data([7, 8, 9])], forKey: "HiMarkdown.SecurityScopedBookmarks")

        SecurityScopedBookmarkStore(userDefaults: defaults).forget(url)

        let storedBookmarks = defaults.dictionary(forKey: "HiMarkdown.SecurityScopedBookmarks") as? [String: Data]
        XCTAssertEqual(storedBookmarks, [:])
    }

    func testFailedResolutionDoesNotForgetANewerBookmarkForTheSameURL() throws {
        let defaults = try makeUserDefaults()
        let url = URL(fileURLWithPath: "/tmp/Note.md")
        let newStore = SecurityScopedBookmarkStore(userDefaults: defaults)
        let newerBookmark = Data([4, 5, 6])
        let store = SecurityScopedBookmarkStore(
            userDefaults: defaults,
            makeBookmarkData: { _ in Data([1, 2, 3]) },
            resolveBookmarkData: { _ in
                newStore.remember(newerBookmark, for: url)
                throw CocoaError(.fileReadCorruptFile)
            }
        )
        try store.remember(url)
        XCTAssertThrowsError(try store.resolveBookmark(for: url))
        let entries = defaults.dictionary(forKey: "HiMarkdown.SecurityScopedBookmarks") as? [String: Data]
        XCTAssertEqual(entries?[url.standardizedFileURL.path], newerBookmark)
    }

    private func makeUserDefaults() throws -> UserDefaults {
        let suiteName = "HiMarkdownTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}
