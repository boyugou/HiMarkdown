import Foundation

struct ResolvedSecurityScopedBookmark: Equatable {
    var url: URL
    var isStale: Bool
}

struct SecurityScopedBookmarkStore {
    enum BookmarkError: Error, Equatable {
        case bookmarkMissing
    }

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let makeBookmarkData: (URL) throws -> Data
    private let resolveBookmarkData: (Data) throws -> ResolvedSecurityScopedBookmark

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "HiMarkdown.SecurityScopedBookmarks",
        makeBookmarkData: @escaping (URL) throws -> Data = { url in
            try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        },
        resolveBookmarkData: @escaping (Data) throws -> ResolvedSecurityScopedBookmark = { data in
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            return ResolvedSecurityScopedBookmark(url: url, isStale: isStale)
        }
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.makeBookmarkData = makeBookmarkData
        self.resolveBookmarkData = resolveBookmarkData
    }

    func remember(_ url: URL) throws {
        var bookmarks = storedBookmarks
        bookmarks[identifier(for: url)] = try makeBookmarkData(url)
        userDefaults.set(bookmarks, forKey: storageKey)
    }

    func resolveBookmark(for url: URL) throws -> ResolvedSecurityScopedBookmark {
        guard let data = storedBookmarks[identifier(for: url)] else {
            throw BookmarkError.bookmarkMissing
        }

        return try resolveBookmarkData(data)
    }

    func forget(_ url: URL) {
        var bookmarks = storedBookmarks
        bookmarks.removeValue(forKey: identifier(for: url))
        userDefaults.set(bookmarks, forKey: storageKey)
    }

    private var storedBookmarks: [String: Data] {
        userDefaults.dictionary(forKey: storageKey) as? [String: Data] ?? [:]
    }

    private func identifier(for url: URL) -> String {
        url.standardizedFileURL.path(percentEncoded: false)
    }
}
