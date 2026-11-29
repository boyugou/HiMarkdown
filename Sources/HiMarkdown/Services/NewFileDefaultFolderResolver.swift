import Foundation

/// Resolves where a brand-new (untitled) document is first written.
///
/// When the user has picked a default folder for new files (Settings ▸ General),
/// its path is stored under `EditorPreferences.newFileDefaultFolderPathKey` and
/// its sandbox access lives in `SecurityScopedBookmarkStore`. This resolver
/// turns that path back into a usable directory URL by resolving the bookmark;
/// the returned URL is meant to be written under
/// `SecurityScopedFileAccess.withAccess`, the same start/stop pattern every
/// other file write uses. When no folder is chosen, when the stored path no
/// longer matches a resolvable bookmark, or when the bookmark is stale/corrupt,
/// it falls back to `automaticDirectory` (the app-managed Application Support
/// location), so new-file saving never breaks because a chosen folder went away.
struct NewFileDefaultFolderResolver {
    private let chosenFolderPath: () -> String?
    private let resolveBookmark: (URL) throws -> ResolvedSecurityScopedBookmark
    private let rememberBookmark: (URL) throws -> Void
    private let automaticDirectory: () throws -> URL

    init(
        defaults: UserDefaults = .standard,
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        automaticDirectory: @escaping () throws -> URL
    ) {
        self.init(
            chosenFolderPath: { EditorPreferences.newFileDefaultFolderPath(in: defaults) },
            resolveBookmark: bookmarkStore.resolveBookmark,
            rememberBookmark: bookmarkStore.remember,
            automaticDirectory: automaticDirectory
        )
    }

    init(
        chosenFolderPath: @escaping () -> String?,
        resolveBookmark: @escaping (URL) throws -> ResolvedSecurityScopedBookmark,
        rememberBookmark: @escaping (URL) throws -> Void = { _ in },
        automaticDirectory: @escaping () throws -> URL
    ) {
        self.chosenFolderPath = chosenFolderPath
        self.resolveBookmark = resolveBookmark
        self.rememberBookmark = rememberBookmark
        self.automaticDirectory = automaticDirectory
    }

    /// The directory new untitled documents should be created in. Returns the
    /// user-chosen folder (resolved via its security-scoped bookmark) when one
    /// is set and resolvable, otherwise the automatic Application Support folder.
    func directory() throws -> URL {
        guard let path = chosenFolderPath() else {
            return try automaticDirectory()
        }

        let folderURL = URL(fileURLWithPath: path, isDirectory: true)
        guard let resolved = try? resolveBookmark(folderURL) else {
            return try automaticDirectory()
        }

        if resolved.isStale {
            try? rememberBookmark(resolved.url)
        }
        return resolved.url
    }
}
