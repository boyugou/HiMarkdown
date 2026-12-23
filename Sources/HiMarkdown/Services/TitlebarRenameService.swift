import Foundation

/// Renames the file backing the open document from the window title bar.
///
/// The title-bar rename gesture is available for both folder-opened documents
/// (the sidebar's file tree grants a folder-scoped bookmark) and
/// standalone-opened documents (a single file reached through its own
/// security-scoped bookmark). Each case holds a different scope while
/// `FileManager.moveItem` renames within the parent directory, so this service
/// resolves the correct scope before delegating the actual mutation to
/// ``WorkspaceFileMutation/rename(_:to:)``:
///
/// - **Folder-opened**: the enclosing folder's scope covers the parent
///   directory the move writes into, matching the sidebar's own rename path
///   (`workspaceFolderService.withFolderAccess`).
/// - **Standalone**: the file's own security-scoped bookmark is started for
///   the duration of the move. A user-selected file's bookmark grants the app
///   read/write to that file and, under the App Sandbox, to renames within its
///   containing directory; without holding it, a sandboxed move would be
///   denied. When no bookmark is stored (non-sandbox and test contexts) the
///   move runs against the bare URL, which succeeds there.
///
/// Collaborators are injected so the scope selection and mutation are testable
/// against a real temporary directory without minting genuine bookmarks.
@MainActor
struct TitlebarRenameService {
    /// Where the open document's file access comes from, deciding which
    /// security scope wraps the move.
    enum Scope {
        /// The document is browsed inside an open workspace folder; the folder
        /// URL's scope covers the rename's parent-directory write.
        case workspaceFolder(URL)
        /// The document was opened as a standalone single file; its own
        /// per-file security-scoped bookmark (if any) covers the move.
        case standaloneFile
    }

    private let withFolderAccess: (URL, () throws -> URL) throws -> URL
    private let resolveFileBookmark: (URL) -> URL?
    private let fileAccess: SecurityScopedFileAccess
    private let performRename: (URL, String, (URL) -> Bool) throws -> URL

    init(
        workspaceFolderService: WorkspaceFolderService = WorkspaceFolderService(),
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        performRename: @escaping (URL, String, (URL) -> Bool) throws -> URL = {
            try WorkspaceFileMutation.rename($0, to: $1, isTaken: $2)
        }
    ) {
        self.init(
            withFolderAccess: { folderURL, body in
                try workspaceFolderService.withFolderAccess(folderURL, body)
            },
            resolveFileBookmark: { url in
                (try? bookmarkStore.resolveBookmark(for: url))?.url
            },
            fileAccess: fileAccess,
            performRename: performRename
        )
    }

    init(
        withFolderAccess: @escaping (URL, () throws -> URL) throws -> URL,
        resolveFileBookmark: @escaping (URL) -> URL?,
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        performRename: @escaping (URL, String, (URL) -> Bool) throws -> URL
    ) {
        self.withFolderAccess = withFolderAccess
        self.resolveFileBookmark = resolveFileBookmark
        self.fileAccess = fileAccess
        self.performRename = performRename
    }

    /// Renames `url`'s file to `newName` under the security scope `scope`
    /// requires, returning the new URL. Rethrows ``WorkspaceFileMutation``'s
    /// `invalidName` / `destinationExists` and any file-system failure so the
    /// caller can surface a real error instead of failing silently.
    @discardableResult
    func rename(
        _ url: URL, to newName: String, scope: Scope, isTaken: (URL) -> Bool = { _ in false }
    ) throws -> URL {
        switch scope {
        case .workspaceFolder(let folderURL):
            return try withFolderAccess(folderURL) {
                try performRename(url, newName, isTaken)
            }
        case .standaloneFile:
            // Hold the file's own bookmark scope for the move. The bookmark
            // resolves to the file itself; the sandbox extends the granted
            // access to a rename within its parent directory.
            let accessURL = resolveFileBookmark(url) ?? url
            return try fileAccess.withAccess(to: accessURL) {
                try performRename(url, newName, isTaken)
            }
        }
    }
}
