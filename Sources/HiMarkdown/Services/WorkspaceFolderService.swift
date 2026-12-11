import Foundation

/// An opened workspace folder and its current Markdown file tree.
struct WorkspaceFolder: Equatable {
    let url: URL
    var nodes: [WorkspaceFileNode]

    var name: String { url.lastPathComponent }
}

/// Opens, persists, and refreshes the workspace folder shown in the browser
/// sidebar.
///
/// A chosen folder's security-scoped bookmark is stored in
/// `SecurityScopedBookmarkStore` (so access survives relaunch under the sandbox)
/// and its path is recorded under `lastFolderPathKey` for startup restore. The
/// tree is built via `WorkspaceFolderTree` while holding security-scoped access
/// to the resolved folder URL. Collaborators are injected so the open/refresh/
/// restore logic is testable against a real temporary directory without minting
/// genuine bookmarks.
@MainActor
struct WorkspaceFolderService {
    static let lastFolderPathKey = "hiMarkdownLastWorkspaceFolderPath"
    private static let lastFolderSidebarVisibleKey = "hiMarkdownLastWorkspaceFolderSidebarVisible"

    private let rememberBookmark: (URL) throws -> Void
    private let resolveBookmark: (URL) throws -> ResolvedSecurityScopedBookmark
    private let forgetBookmark: (URL) -> Void
    private let fileAccess: SecurityScopedFileAccess
    private let buildTree: (URL) -> [WorkspaceFileNode]
    private let defaults: UserDefaults

    init(
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        buildTree: @escaping (URL) -> [WorkspaceFileNode] = { WorkspaceFolderTree.build(at: $0) },
        defaults: UserDefaults = .standard
    ) {
        self.init(
            rememberBookmark: bookmarkStore.remember,
            resolveBookmark: bookmarkStore.resolveBookmark,
            forgetBookmark: bookmarkStore.forget,
            fileAccess: fileAccess,
            buildTree: buildTree,
            defaults: defaults
        )
    }

    init(
        rememberBookmark: @escaping (URL) throws -> Void,
        resolveBookmark: @escaping (URL) throws -> ResolvedSecurityScopedBookmark,
        forgetBookmark: @escaping (URL) -> Void = { _ in },
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        buildTree: @escaping (URL) -> [WorkspaceFileNode] = { WorkspaceFolderTree.build(at: $0) },
        defaults: UserDefaults = .standard
    ) {
        self.rememberBookmark = rememberBookmark
        self.resolveBookmark = resolveBookmark
        self.forgetBookmark = forgetBookmark
        self.fileAccess = fileAccess
        self.buildTree = buildTree
        self.defaults = defaults
    }

    /// Opens a user-selected folder: persists access and builds its tree.
    func open(_ folderURL: URL) -> WorkspaceFolder {
        try? rememberBookmark(folderURL)
        defaults.set(folderURL.standardizedFileURL.path, forKey: Self.lastFolderPathKey)
        defaults.set(true, forKey: Self.lastFolderSidebarVisibleKey)
        return WorkspaceFolder(url: folderURL, nodes: tree(for: folderURL))
    }

    /// Rebuilds the tree for an already-open folder (after edits on disk).
    func refresh(_ folderURL: URL) -> [WorkspaceFileNode] {
        tree(for: folderURL)
    }

    /// Restores the last opened folder, or `nil` when none was stored or its
    /// bookmark can no longer be resolved (folder moved/deleted/permission lost).
    func restoreLastFolder() -> WorkspaceFolder? {
        guard let path = defaults.string(forKey: Self.lastFolderPathKey) else { return nil }
        let url = URL(fileURLWithPath: path)
        let accessURL: URL
        do {
            let resolved = try resolveBookmark(url)
            accessURL = resolved.url
            // A stale resolve means the folder moved/renamed; macOS asks the app
            // to re-create and persist a fresh bookmark, or the next launch keeps
            // resolving stale. Mirrors DocumentAccessService.load.
            if resolved.isStale {
                try? rememberBookmark(resolved.url)
            }
        } catch SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing {
            // No stored bookmark — fall back to the bare path (works for
            // non-sandbox/test contexts; a sandboxed read without a bookmark
            // simply yields an empty tree, which we treat as "nothing to show").
            accessURL = url
        } catch {
            forgetBookmark(url)
            clearLastFolder()
            return nil
        }
        return WorkspaceFolder(url: url, nodes: fileAccess.withAccess(to: accessURL) { buildTree(accessURL) })
    }

    /// A previously saved folder without a visibility preference opens visible.
    var isLastFolderSidebarVisible: Bool {
        defaults.object(forKey: Self.lastFolderSidebarVisibleKey) as? Bool ?? true
    }

    /// Another window can still display an older folder after the last folder changes.
    func rememberSidebarVisibility(_ isVisible: Bool, for folderURL: URL) {
        guard isLastFolder(folderURL) else { return }
        defaults.set(isVisible, forKey: Self.lastFolderSidebarVisibleKey)
    }

    /// Forgets the persisted folder so it is not restored next launch.
    func closeFolder(_ folderURL: URL) {
        if isLastFolder(folderURL) {
            clearLastFolder()
        }
        forgetBookmark(folderURL)
    }

    private func isLastFolder(_ folderURL: URL) -> Bool {
        defaults.string(forKey: Self.lastFolderPathKey) == folderURL.standardizedFileURL.path
    }

    private func clearLastFolder() {
        defaults.removeObject(forKey: Self.lastFolderPathKey)
        defaults.removeObject(forKey: Self.lastFolderSidebarVisibleKey)
    }

    /// Runs `body` while holding the folder's security-scoped access.
    ///
    /// Under the sandbox, a file reached only through the folder browser has no
    /// bookmark of its own; reading it requires the folder's scope to be active.
    /// Opening a file inside this closure lets the document loader read it and
    /// mint a per-file bookmark for later independent saves.
    @discardableResult
    func withFolderAccess<T>(_ folderURL: URL, _ body: () throws -> T) rethrows -> T {
        let accessURL = (try? resolveBookmark(folderURL))?.url ?? folderURL
        return try fileAccess.withAccess(to: accessURL) { try body() }
    }

    /// Reads UTF-8 text for `files` while holding the folder's security scope,
    /// skipping files that are unreadable, not valid UTF-8, or larger than
    /// `maxBytes`. Reads at most `maxFiles` and stops once `maxTotalBytes` of
    /// text has been gathered, so searching a pathologically large folder
    /// stays bounded; the search just covers the first files (the folder tree
    /// is sorted, so this is deterministic).
    func fileContents(
        in folderURL: URL,
        files: [URL],
        maxBytes: Int = 2_000_000,
        maxFiles: Int = 5_000,
        maxTotalBytes: Int = 64_000_000
    ) -> [(url: URL, text: String)] {
        let accessURL = (try? resolveBookmark(folderURL))?.url ?? folderURL
        return Self.readContents(
            accessURL: accessURL,
            files: files,
            maxBytes: maxBytes,
            maxFiles: maxFiles,
            maxTotalBytes: maxTotalBytes
        )
    }

    /// Resolves the security-scoped access URL for `folderURL` so a disk read
    /// can later be performed off the main actor via ``readContents`` while
    /// holding that scope. Returns the bare folder URL when no bookmark
    /// resolves (non-sandbox/test contexts), matching ``fileContents``.
    func resolvedAccessURL(for folderURL: URL) -> URL {
        (try? resolveBookmark(folderURL))?.url ?? folderURL
    }

    /// Reads UTF-8 text for `files` while holding `accessURL`'s security scope,
    /// applying the same skip/cap rules as ``fileContents``.
    ///
    /// `nonisolated` so the heavy disk read can run off the main actor. The
    /// security scope (`startAccessingSecurityScopedResource`) is process-wide,
    /// not thread-bound, so starting and stopping it here off-main is correct;
    /// the scope must wrap the read, hence it is acquired inside this function
    /// rather than left to a main-actor caller. `accessURL` must be the
    /// bookmark-resolved folder URL (see ``resolvedAccessURL(for:)``).
    nonisolated static func readContents(
        accessURL: URL,
        files: [URL],
        maxBytes: Int = 2_000_000,
        maxFiles: Int = 5_000,
        maxTotalBytes: Int = 64_000_000
    ) -> [(url: URL, text: String)] {
        let didStart = accessURL.startAccessingSecurityScopedResource()
        defer { if didStart { accessURL.stopAccessingSecurityScopedResource() } }

        var results: [(url: URL, text: String)] = []
        var totalBytes = 0
        for url in files.prefix(maxFiles) {
            guard totalBytes < maxTotalBytes else { break }
            guard let data = try? Data(contentsOf: url),
                  data.count <= maxBytes,
                  let text = String(data: data, encoding: .utf8) else { continue }
            totalBytes += data.count
            results.append((url, text))
        }
        return results
    }

    private func tree(for folderURL: URL) -> [WorkspaceFileNode] {
        let accessURL = (try? resolveBookmark(folderURL))?.url ?? folderURL
        return fileAccess.withAccess(to: accessURL) { buildTree(accessURL) }
    }

    /// Builds the folder tree while holding `accessURL`'s security scope,
    /// `nonisolated` so the recursive directory walk can run off the main actor.
    /// The security scope is process-wide (not thread-bound), so acquiring and
    /// releasing it here off-main is correct — the same pattern ``readContents``
    /// uses. `accessURL` must be the bookmark-resolved folder URL (see
    /// ``resolvedAccessURL(for:)``); `sort` is read on the main actor and passed
    /// in so this never touches `UserDefaults` off-main.
    nonisolated static func buildTree(accessURL: URL, sort: WorkspaceFolderSort) -> [WorkspaceFileNode] {
        let didStart = accessURL.startAccessingSecurityScopedResource()
        defer { if didStart { accessURL.stopAccessingSecurityScopedResource() } }
        return WorkspaceFolderTree.build(at: accessURL, sort: sort)
    }
}
