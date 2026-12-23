import Foundation

/// What the sidebar lists: the open documents and the files of the folder.
struct SidebarContent: Equatable {
    struct Document: Equatable {
        let id: UUID
        let title: String
        /// Tells documents of the same name apart.
        let detail: String?
        let url: URL?
        let isEdited: Bool
    }

    struct Folder: Equatable {
        let url: URL
        let name: String
        /// Files and subfolders, or only files in the flat list.
        let nodes: [WorkspaceFileNode]
    }

    var documents: [Document] = []
    var activeDocument: UUID?
    var folder: Folder?

    var activeURL: URL? { documents.first { $0.id == activeDocument }?.url }

    init(documents: [Document] = [], activeDocument: UUID? = nil, folder: Folder? = nil) {
        self.documents = documents
        self.activeDocument = activeDocument
        self.folder = folder
    }

    /// `list` makes the rows of the folder out of its tree.
    init(
        workspace: MarkdownDocumentWorkspace, folder: WorkspaceFolder?,
        list: ([WorkspaceFileNode]) -> [WorkspaceFileNode] = { $0 }
    ) {
        let titles = Dictionary(grouping: workspace.documents, by: \.displayedTitle)
        documents = workspace.documents.map { document in
            let title = document.displayedTitle
            let isAmbiguous = (titles[title]?.count ?? 0) > 1
            return Document(
                id: document.sessionID, title: title,
                detail: document.isAutosavedUntitled
                    ? L("Draft")
                    : isAmbiguous ? document.fileURL?.deletingLastPathComponent().lastPathComponent : nil,
                url: document.isAutosavedUntitled ? nil : document.fileURL, isEdited: document.isDirty
            )
        }
        activeDocument = workspace.activeDocumentID
        self.folder = folder.map { Folder(url: $0.url, name: $0.name, nodes: list($0.nodes)) }
    }
}

/// All files of a folder in one sorted list. It is asked for with every change of
/// a document, also while someone writes, and sorts only for another folder or order.
@MainActor
final class SidebarFlatList {
    private var source: (nodes: [WorkspaceFileNode], sort: WorkspaceFolderSort)?
    private var files: [WorkspaceFileNode] = []

    func files(in nodes: [WorkspaceFileNode], by sort: WorkspaceFolderSort) -> [WorkspaceFileNode] {
        if source?.sort != sort || source?.nodes != nodes {
            files = WorkspaceFolderTree.flattenedFiles(nodes, by: sort)
            source = (nodes, sort)
        }
        return files
    }
}

/// A row of the sidebar. The list keeps the selection and the open folders by
/// the identity of these objects, so a row that stays is updated in place.
final class SidebarItem: NSObject {
    enum Kind: Equatable {
        case openFiles
        case folder(String?)
        case document(SidebarContent.Document)
        case file(URL, name: String)
        case directory(URL, name: String)
        case openFolder
        case emptyFolder
    }

    let id: String
    fileprivate(set) var kind: Kind
    fileprivate(set) var children: [SidebarItem] = []

    fileprivate init(id: String, kind: Kind) {
        self.id = id
        self.kind = kind
    }

    var isSection: Bool {
        switch kind {
        case .openFiles, .folder: true
        default: false
        }
    }

    var title: String {
        switch kind {
        case .openFiles: L("Open Files")
        case .folder(let name): name ?? L("Folder")
        case .document(let document): document.title
        case .file(_, let name), .directory(_, let name): name
        case .openFolder: L("Open Folder…")
        case .emptyFolder: L("No Markdown files in this folder.")
        }
    }

    /// The file or folder on disk that the row stands for.
    var url: URL? {
        switch kind {
        case .document(let document): document.url
        case .file(let url, _), .directory(let url, _): url
        default: nil
        }
    }

    var isDirectory: Bool {
        if case .directory = kind { true } else { false }
    }
}

/// Turns the content into rows and keeps the rows that are still there.
struct SidebarItems {
    private(set) var sections: [SidebarItem] = []
    private var all: [String: SidebarItem] = [:]
    private var root: URL?

    func document(_ id: UUID) -> SidebarItem? { all["document:\(id)"] }

    func file(_ url: URL) -> SidebarItem? {
        guard let root = root?.canonicalDocumentPath.path else { return nil }
        let path = url.canonicalDocumentPath.path
        return path.hasPrefix(root + "/") ? all["file:" + path.dropFirst(root.count + 1)] : nil
    }

    /// Returns whether rows were added, removed or moved.
    mutating func update(to content: SidebarContent) -> Bool {
        var next: [String: SidebarItem] = [:]
        var hasMoved = false

        func item(_ id: String, _ kind: SidebarItem.Kind, _ children: [SidebarItem] = []) -> SidebarItem {
            let item = all[id] ?? SidebarItem(id: id, kind: kind)
            if all[id] == nil || !item.children.elementsEqual(children, by: ===) { hasMoved = true }
            item.kind = kind
            item.children = children
            next[id] = item
            return item
        }
        // Files are told apart by their path in the folder, which needs no
        // access to the disk. A flat list has files of several subfolders.
        let rootPath = content.folder.map { $0.url.path + "/" } ?? ""
        func rows(for nodes: [WorkspaceFileNode]) -> [SidebarItem] {
            nodes.map { node in
                let path = node.url.path
                let id = "file:" + (path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : path)
                return node.isDirectory
                    ? item(id, .directory(node.url, name: node.name), rows(for: node.children ?? []))
                    : item(id, .file(node.url, name: node.name))
            }
        }

        let openFiles = item("section:open", .openFiles, content.documents.map {
            item("document:\($0.id)", .document($0))
        })
        let folderRows = content.folder.map { folder in
            folder.nodes.isEmpty ? [item("empty", .emptyFolder)] : rows(for: folder.nodes)
        }
        let folder = item(
            "section:folder", .folder(content.folder?.name), folderRows ?? [item("open-folder", .openFolder)]
        )
        sections = [openFiles, folder]
        hasMoved = hasMoved || next.count != all.count
        all = next
        root = content.folder?.url
        return hasMoved
    }
}
