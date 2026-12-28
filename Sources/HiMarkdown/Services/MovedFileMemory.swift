import Foundation

/// A file or folder that the app renamed or moved.
struct FileMove: Equatable, Sendable {
    let from: URL
    let to: URL

    /// The new path of a file that was at `path`, or nil when it is not part of
    /// the move. Compares names only: the old place is gone.
    func newPath(for path: String) -> String? {
        let old = from.standardizedFileURL.path
        guard path == old || path.hasPrefix(old + "/") else { return nil }
        return to.standardizedFileURL.path + path.dropFirst(old.count)
    }
}

extension [FileMove] {
    /// The first move that concerns the path counts.
    func newPath(for path: String) -> String? {
        lazy.compactMap { $0.newPath(for: path) }.first
    }

    /// The list after the moves, each path once.
    func newPaths(for paths: [String]) -> [String] {
        paths.reduce(into: []) { result, path in
            let path = newPath(for: path) ?? path
            if !result.contains(path) { result.append(path) }
        }
    }
}

/// What the app keeps by path for its next launch: the permission to open files
/// and folders, and the recent ones.
struct MovedFileMemory {
    var bookmarks = SecurityScopedBookmarkStore()
    var documents = RecentDocumentsStore.shared
    var folders = RecentFoldersStore.shared

    func follow(_ moves: [FileMove]) {
        bookmarks.follow(moves)
        documents.follow(moves)
        folders.follow(moves)
    }
}
