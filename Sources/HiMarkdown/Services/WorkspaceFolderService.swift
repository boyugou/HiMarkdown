import Darwin
import Foundation

/// An opened workspace folder and its current Markdown file tree.
struct WorkspaceFolder: Equatable, Sendable {
    /// The current on-disk root, carrying security scope when resolved.
    let url: URL
    var nodes: [WorkspaceFileNode]
    /// The persisted key can still be the previous path of a moved folder.
    let bookmarkURL: URL

    init(url: URL, nodes: [WorkspaceFileNode], bookmarkURL: URL? = nil) {
        self.url = url
        self.nodes = nodes
        self.bookmarkURL = bookmarkURL ?? url
    }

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
    private static var folderSelectionRevision: UInt64 = 0

    private let makeBookmarkData: @Sendable (URL) throws -> Data
    private let storeBookmark: (Data, URL) -> Void
    private let resolveBookmark: @Sendable (URL) throws -> ResolvedSecurityScopedBookmark
    private let fileAccess: SecurityScopedFileAccess
    private let buildTree: @Sendable (URL, WorkspaceFolderSort) -> [WorkspaceFileNode]
    private let defaults: UserDefaults

    init(
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        buildTree: @escaping @Sendable (URL, WorkspaceFolderSort) -> [WorkspaceFileNode] = {
            WorkspaceFolderTree.build(at: $0, sort: $1)
        },
        defaults: UserDefaults = .standard
    ) {
        self.init(
            makeBookmarkData: bookmarkStore.makeBookmarkData,
            storeBookmark: bookmarkStore.remember(_:for:),
            resolveBookmark: bookmarkStore.resolveBookmark,
            fileAccess: fileAccess,
            buildTree: buildTree,
            defaults: defaults
        )
    }

    init(
        makeBookmarkData: @escaping @Sendable (URL) throws -> Data,
        storeBookmark: @escaping (Data, URL) -> Void,
        resolveBookmark: @escaping @Sendable (URL) throws -> ResolvedSecurityScopedBookmark,
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        buildTree: @escaping @Sendable (URL, WorkspaceFolderSort) -> [WorkspaceFileNode] = {
            WorkspaceFolderTree.build(at: $0, sort: $1)
        },
        defaults: UserDefaults = .standard
    ) {
        self.makeBookmarkData = makeBookmarkData
        self.storeBookmark = storeBookmark
        self.resolveBookmark = resolveBookmark
        self.fileAccess = fileAccess
        self.buildTree = buildTree
        self.defaults = defaults
    }

    /// Opens a user-selected folder: persists access and builds its tree.
    func open(_ folderURL: URL) -> WorkspaceFolder {
        Self.folderSelectionRevision &+= 1
        if let data = try? makeBookmarkData(folderURL) { storeBookmark(data, folderURL) }
        defaults.set(folderURL.standardizedFileURL.path, forKey: Self.lastFolderPathKey)
        defaults.set(true, forKey: Self.lastFolderSidebarVisibleKey)
        let accessURL = resolvedAccessURL(for: folderURL)
        return WorkspaceFolder(url: accessURL, nodes: tree(at: accessURL), bookmarkURL: folderURL)
    }

    /// Rebuilds the tree for an already-open folder (after edits on disk).
    func refresh(_ folderURL: URL) -> [WorkspaceFileNode] {
        tree(at: resolvedAccessURL(for: folderURL))
    }

    /// Restores the last opened folder, or `nil` when none was stored or its
    /// bookmark can no longer be resolved (folder moved/deleted/permission lost).
    func restoreLastFolder(isCurrent: () -> Bool = { true }) async -> WorkspaceFolder? {
        guard let path = defaults.string(forKey: Self.lastFolderPathKey) else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let revision = Self.folderSelectionRevision
        let restored = await read(url)
        guard !Task.isCancelled, isCurrent(), Self.folderSelectionRevision == revision,
              defaults.string(forKey: Self.lastFolderPathKey) == path else {
            return nil
        }
        guard let restored else {
            if !url.isOnDisconnectedDisk { clearLastFolder() }
            return nil
        }
        let folder = remember(restored, openedAs: url)
        let restoredPath = folder.bookmarkURL.standardizedFileURL.path
        if restoredPath != path { defaults.set(restoredPath, forKey: Self.lastFolderPathKey) }
        return folder
    }

    /// Reads the folder a window of the last run showed.
    func restoreFolder(at url: URL) async -> WorkspaceFolder? {
        guard let restored = await read(url), !Task.isCancelled else { return nil }
        return remember(restored, openedAs: url)
    }

    private func read(_ url: URL) async -> FolderRestoreRead? {
        let sort = WorkspaceFolderSort.current
        let worker = Task.detached(priority: .userInitiated) {
            [resolveBookmark, buildTree, makeBookmarkData] () -> FolderRestoreRead? in
            let resolved: ResolvedSecurityScopedBookmark?
            do {
                resolved = try resolveBookmark(url)
            } catch SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing {
                resolved = nil
            } catch {
                return nil
            }
            guard !Task.isCancelled else { return nil }
            let accessURL = resolved?.url ?? url
            return SecurityScopedFileAccess().withAccess(to: accessURL) {
                let moved = accessURL.standardizedFileURL.path != url.standardizedFileURL.path
                let replacementBookmark = moved || resolved?.isStale == true ? try? makeBookmarkData(accessURL) : nil
                return FolderRestoreRead(
                    accessURL: accessURL, nodes: buildTree(accessURL, sort), replacementBookmark: replacementBookmark
                )
            }
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private func remember(_ restored: FolderRestoreRead, openedAs url: URL) -> WorkspaceFolder {
        var bookmarkURL = url
        if let data = restored.replacementBookmark {
            // Leave the old lookup usable for existing recent-folder items.
            storeBookmark(data, url)
            if restored.accessURL.standardizedFileURL.path != url.standardizedFileURL.path {
                bookmarkURL = restored.accessURL
                storeBookmark(data, bookmarkURL)
            }
        }
        return WorkspaceFolder(url: restored.accessURL, nodes: restored.nodes, bookmarkURL: bookmarkURL)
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

    /// Forgets the persisted folder so it is not restored next launch. Its
    /// bookmark stays: Recent Folders and other windows open it with that.
    func closeFolder(_ folderURL: URL) {
        guard isLastFolder(folderURL) else { return }
        Self.folderSelectionRevision &+= 1
        clearLastFolder()
    }

    private func isLastFolder(_ folderURL: URL) -> Bool {
        defaults.string(forKey: Self.lastFolderPathKey) == folderURL.standardizedFileURL.path
    }

    private func clearLastFolder() {
        defaults.removeObject(forKey: Self.lastFolderPathKey)
        defaults.removeObject(forKey: Self.lastFolderSidebarVisibleKey)
    }

    /// The folder with its new place, after it or a folder around it was renamed or moved.
    func folder(_ folder: WorkspaceFolder, movedTo url: URL) -> WorkspaceFolder {
        if isLastFolder(folder.bookmarkURL) {
            defaults.set(url.standardizedFileURL.path, forKey: Self.lastFolderPathKey)
        }
        return WorkspaceFolder(url: resolvedAccessURL(for: url), nodes: folder.nodes, bookmarkURL: url)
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

    func withFolderAccess<T>(_ folder: WorkspaceFolder, _ body: () throws -> T) rethrows -> T {
        try fileAccess.withAccess(to: folder.url, body)
    }

    /// Obtain the security-scoped root before leaving the main actor.
    func resolvedAccessURL(for folderURL: URL) -> URL {
        (try? resolveBookmark(folderURL))?.url ?? folderURL
    }

    /// Visit in sidebar order. Stop as soon as the search has enough matches.
    /// Open buffers always take precedence, even beyond the disk read budget.
    nonisolated static func visitSearchFiles(
        in input: WorkspaceSearchInput,
        maxBytes: Int = 2_000_000,
        maxFiles: Int = 5_000,
        maxTotalBytes: Int = 64_000_000,
        visit: (URL, String) -> Bool
    ) {
        let didStart = input.accessURL.startAccessingSecurityScopedResource()
        defer { if didStart { input.accessURL.stopAccessingSecurityScopedResource() } }
        // Only resolve paths for plausible aliases. Doing so for every file
        // would cost as much as reading the small notes themselves.
        var drafts: [FileIdentity: [(url: URL, text: String)]] = [:]
        for (path, text) in input.openTexts {
            guard !Task.isCancelled else { return }
            let url = URL(fileURLWithPath: path, isDirectory: false)
            if let target = FileIdentity(at: url, followingLinks: true) {
                drafts[target, default: []].append((url, text))
            }
        }
        func draft(for file: URL) -> String? {
            if let text = input.openTexts[file.standardizedFileURL.path] { return text }
            guard !drafts.isEmpty, let target = FileIdentity(at: file, followingLinks: true) else { return nil }
            // Separate hard links can be edited and saved independently.
            return drafts[target]?.first { file.isSameDocument(as: $0.url) }?.text
        }

        var remaining = maxTotalBytes
        for (index, file) in input.files.enumerated() {
            guard !Task.isCancelled else { break }
            if !input.openTexts.isEmpty, let text = draft(for: file) {
                if !visit(file, text) { break }
                continue
            }
            guard index < maxFiles, remaining > 0 else {
                if input.openTexts.isEmpty { break }
                continue
            }
            guard let bytes = searchBytes(of: file, limit: min(maxBytes, remaining)) else { continue }
            remaining -= bytes.count
            guard !Task.isCancelled, let text = String(data: bytes, encoding: .utf8) else { continue }
            if !visit(file, text) { break }
        }
    }

    /// Check the open file itself. A directory entry can change between drawing
    /// the sidebar and searching. A pipe named with a .md suffix must not block
    /// the worker, and a growing file cannot consume more than the read budget.
    private nonisolated static func searchBytes(of file: URL, limit: Int) -> Data? {
        guard file.isFileURL, limit >= 0 else { return nil }
        let descriptor = Darwin.open(file.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size >= 0, info.st_size <= limit else { return nil }
        let expected = Int(info.st_size)
        if expected == 0 { return Data() }
        guard let data = try? handle.read(upToCount: expected), data.count == expected,
              fstat(descriptor, &info) == 0, info.st_size == expected else { return nil }
        return data
    }

    private func tree(at accessURL: URL) -> [WorkspaceFileNode] {
        return fileAccess.withAccess(to: accessURL) { buildTree(accessURL, .current) }
    }

    /// Keep the bookmark-resolved root accessible throughout the directory walk.
    /// Sorting preferences are captured by the caller on the main actor.
    nonisolated static func buildTree(accessURL: URL, sort: WorkspaceFolderSort) -> [WorkspaceFileNode] {
        let didStart = accessURL.startAccessingSecurityScopedResource()
        defer { if didStart { accessURL.stopAccessingSecurityScopedResource() } }
        return WorkspaceFolderTree.build(at: accessURL, sort: sort)
    }
}

private struct FolderRestoreRead: Sendable {
    let accessURL: URL
    let nodes: [WorkspaceFileNode]
    let replacementBookmark: Data?
}
