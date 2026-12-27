import Foundation

struct ResolvedSecurityScopedBookmark: Equatable {
    var url: URL
    var isStale: Bool
}

// UserDefaults supports concurrent access. Mutations of the bookmark map
// also take the storage lock so separate store instances cannot lose entries.
struct SecurityScopedBookmarkStore: @unchecked Sendable {
    enum BookmarkError: Error, Equatable {
        case bookmarkMissing
        /// The file or folder has gone to the Trash.
        case inTrash
    }

    private let userDefaults: UserDefaults
    private let storageKey: String
    let makeBookmarkData: @Sendable (URL) throws -> Data
    private let resolveBookmarkData: @Sendable (Data) throws -> ResolvedSecurityScopedBookmark
    // Launch reads and manual opens can remember different URLs at the same
    // time. Serialize mutations of the shared defaults dictionary, leaving
    // bookmark creation and resolution outside the lock.
    private static let storageLock = NSLock()

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "HiMarkdown.SecurityScopedBookmarks",
        makeBookmarkData: @escaping @Sendable (URL) throws -> Data = { url in
            try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        },
        resolveBookmarkData: @escaping @Sendable (Data) throws -> ResolvedSecurityScopedBookmark = { data in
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
        remember(try makeBookmarkData(url), for: url)
    }

    func remember(_ data: Data, for url: URL) {
        Self.storageLock.withLock {
            var bookmarks = storedBookmarks
            bookmarks[identifier(for: url)] = data
            userDefaults.set(bookmarks, forKey: storageKey)
        }
    }

    /// A bookmark follows its file or folder, also into the Trash. What is written there is lost
    /// when somebody empties it, so nothing follows that far. The bookmark stays, because it is
    /// right again once the file is back. What was opened from the Trash on purpose still opens.
    func resolveBookmark(for url: URL) throws -> ResolvedSecurityScopedBookmark {
        let resolved = try resolveStoredBookmark(for: url)
        guard url.isInsideTrashFolder || !resolved.url.isInsideTrashFolder else { throw BookmarkError.inTrash }
        return resolved
    }

    private func resolveStoredBookmark(for url: URL) throws -> ResolvedSecurityScopedBookmark {
        let key = identifier(for: url)
        guard let data = storedBookmarks[key] else {
            throw BookmarkError.bookmarkMissing
        }

        do {
            return try resolveBookmarkData(data)
        } catch {
            // It is valid again once the disk is connected.
            if url.isOnDisconnectedDisk { throw error }
            // A manual open may have replaced the bookmark while the system
            // was still resolving it. Remove only the bytes that failed.
            Self.storageLock.withLock {
                var bookmarks = storedBookmarks
                guard bookmarks[key] == data else { return }
                bookmarks.removeValue(forKey: key)
                userDefaults.set(bookmarks, forKey: storageKey)
            }
            throw error
        }
    }

    /// A bookmark follows its file, so the one of the old path is still right for
    /// the new path. The old path can get another file, which it must not open.
    func follow(_ moves: [FileMove]) {
        Self.storageLock.withLock {
            var bookmarks = storedBookmarks
            for (path, data) in storedBookmarks {
                guard let newPath = moves.newPath(for: path) else { continue }
                bookmarks.removeValue(forKey: path)
                bookmarks[newPath] = data
            }
            userDefaults.set(bookmarks, forKey: storageKey)
        }
    }

    /// The nearest folder the user previously opened that still contains the
    /// file. A bookmark may follow a moved folder away from the original path.
    func enclosingFolderAccessURL(for file: URL) -> URL? {
        guard file.isFileURL else { return nil }
        let filePath = file.standardizedFileURL.pathComponents
        let bookmarks = storedBookmarks
        var folder = file.deletingLastPathComponent().standardizedFileURL
        while folder.pathComponents.count > 1 {
            if bookmarks[identifier(for: folder)] != nil,
               let resolved = try? resolveBookmark(for: folder), resolved.url.isFileURL {
                let root = resolved.url.standardizedFileURL.pathComponents
                if filePath.count > root.count, filePath.starts(with: root) {
                    return resolved.url
                }
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    func forget(_ url: URL) {
        Self.storageLock.withLock {
            var bookmarks = storedBookmarks
            bookmarks.removeValue(forKey: identifier(for: url))
            userDefaults.set(bookmarks, forKey: storageKey)
        }
    }

    private var storedBookmarks: [String: Data] {
        userDefaults.dictionary(forKey: storageKey) as? [String: Data] ?? [:]
    }

    private func identifier(for url: URL) -> String {
        url.standardizedFileURL.path(percentEncoded: false)
    }
}
