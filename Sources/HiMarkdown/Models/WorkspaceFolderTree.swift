import Foundation
import PlatformKit

/// One entry in the workspace folder browser: a Markdown file or a directory
/// that (transitively) contains Markdown files. Directories carry their already
/// built `children`; files have `children == nil`.
struct WorkspaceFileNode: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let children: [WorkspaceFileNode]?
    /// Content modification date, used by the date sort orders. `nil` when the
    /// filesystem didn't report one.
    var modificationDate: Date? = nil

    var id: URL { url }
}

/// How the folder browser orders entries within each directory level.
/// Directories always sort ahead of files regardless of the order.
enum WorkspaceFolderSort: String, CaseIterable {
    case nameAscending
    case nameDescending
    case dateModifiedNewest
    case dateModifiedOldest

    /// The order persisted in `EditorPreferences.workspaceFolderSortKey`,
    /// defaulting to `.nameAscending` when unset or unrecognized.
    static var current: WorkspaceFolderSort {
        let raw = UserDefaults.standard.string(forKey: EditorPreferences.workspaceFolderSortKey)
        return raw.flatMap(WorkspaceFolderSort.init(rawValue:)) ?? .nameAscending
    }
}

/// Builds the `WorkspaceFileNode` tree shown by the folder browser.
///
/// The tree contains Markdown files and the directories leading to them;
/// directories with no Markdown anywhere beneath them are pruned so the browser
/// stays relevant to a Markdown editor. Hidden entries (dot-prefixed) and
/// package/bundle directories are skipped, and recursion is depth-capped to
/// guard against symlink cycles.
enum WorkspaceFolderTree {
    /// A workspace-relative file label shared by search and quick open.
    static func displayPath(for fileURL: URL, workspaceRoot: URL?) -> String {
        let fileComponents = fileURL.standardizedFileURL.pathComponents
        if let rootComponents = workspaceRoot?.standardizedFileURL.pathComponents,
           fileComponents.count > rootComponents.count,
           fileComponents.starts(with: rootComponents) {
            return fileComponents.dropFirst(rootComponents.count).joined(separator: "/")
        }

        let parentName = fileURL.deletingLastPathComponent().lastPathComponent
        let fileName = fileURL.lastPathComponent
        return parentName.isEmpty ? fileName : "\(parentName)/\(fileName)"
    }

    private static let maxDepth = 16

    /// Builds the pruned, sorted child nodes directly under `folderURL`.
    /// Returns an empty array for a folder with no Markdown beneath it. The sort
    /// order defaults to the persisted preference so any rebuild (open/refresh)
    /// reflects the user's chosen ordering.
    static func build(
        at folderURL: URL,
        fileManager: FileManager = .default,
        sort: WorkspaceFolderSort = .current
    ) -> [WorkspaceFileNode] {
        buildChildren(of: folderURL, fileManager: fileManager, depth: 0, sort: sort)
    }

    private static func buildChildren(
        of directory: URL,
        fileManager: FileManager,
        depth: Int,
        sort: WorkspaceFolderSort
    ) -> [WorkspaceFileNode] {
        guard depth < maxDepth else { return [] }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .contentModificationDateKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var nodes: [WorkspaceFileNode] = []
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                let children = buildChildren(of: entry, fileManager: fileManager, depth: depth + 1, sort: sort)
                // Prune directories with no Markdown anywhere beneath them.
                guard !children.isEmpty else { continue }
                nodes.append(WorkspaceFileNode(
                    url: entry,
                    name: entry.lastPathComponent,
                    isDirectory: true,
                    children: children,
                    modificationDate: values?.contentModificationDate
                ))
            } else if isMarkdown(entry) {
                nodes.append(WorkspaceFileNode(
                    url: entry,
                    name: entry.lastPathComponent,
                    isDirectory: false,
                    children: nil,
                    modificationDate: values?.contentModificationDate
                ))
            }
        }
        return sorted(nodes, by: sort)
    }

    static func isMarkdown(_ url: URL) -> Bool {
        MarkdownFileTypes.isDocument(url)
    }

    /// The names on the way from the folder to each of its documents.
    static func documentPaths(_ nodes: [WorkspaceFileNode], below folders: [String] = []) -> [[String]] {
        nodes.flatMap { node in
            node.children.map { documentPaths($0, below: folders + [node.name]) } ?? [folders + [node.name]]
        }
    }

    /// Flattens a built tree into a single list of every Markdown *file* (no
    /// directories), ordered by `sort`. Backs the folder browser's flat
    /// "File List" mode — useful for date-sorted "most recently edited"
    /// browsing across a nested folder. Each returned node keeps `children ==
    /// nil` so it renders as a leaf row.
    static func flattenedFiles(_ nodes: [WorkspaceFileNode], by sort: WorkspaceFolderSort) -> [WorkspaceFileNode] {
        var files: [WorkspaceFileNode] = []
        func collect(_ list: [WorkspaceFileNode]) {
            for node in list {
                if let children = node.children {
                    collect(children)
                } else {
                    files.append(node)
                }
            }
        }
        collect(nodes)
        return sorted(files, by: sort)
    }

    /// Directories first, then files, each group ordered by `sort`. Name
    /// comparison uses `localizedStandardCompare` for Finder-style natural
    /// ordering (so `file2` sorts before `file10`); date orders fall back to
    /// natural name order when two entries share a timestamp.
    static func sorted(_ nodes: [WorkspaceFileNode], by sort: WorkspaceFolderSort) -> [WorkspaceFileNode] {
        nodes.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
            switch sort {
            case .nameAscending:
                return nameOrder == .orderedAscending
            case .nameDescending:
                return nameOrder == .orderedDescending
            case .dateModifiedNewest, .dateModifiedOldest:
                let l = lhs.modificationDate ?? .distantPast
                let r = rhs.modificationDate ?? .distantPast
                if l != r { return sort == .dateModifiedNewest ? l > r : l < r }
                return nameOrder == .orderedAscending
            }
        }
    }
}
