import EditorKit
import SwiftUI

/// What `[[` offers in the editor of this window: the pages of the open folder.
extension ContentView {
    var folderLinkActions: FolderLinkActions {
        FolderLinkActions(
            follow: followWikilink, search: searchFolder(for:), names: wikilinkNames, text: textOfPage
        )
    }

    private func wikilinkNames() async -> MarkdownWikilinkCompletion.Names? {
        guard let folder = workspaceFolder else { return nil }
        func path(_ url: URL) -> [String]? {
            url.path(below: folder.url).map { $0.split(separator: "/").map(String.init) }
        }
        let document = EditorDocumentLocationPolicy.documentURL(for: workspace.activeDocument).map(path)
        // A document outside the folder cannot link to a page in it by name.
        if let document, document == nil { return nil }
        let recent = (workspace.documents.compactMap(\.fileURL) + RecentDocumentsMenuModel.shared.urls)
            .compactMap(path)
        return await Task.detached(priority: .userInitiated) {
            MarkdownWikilinkCompletion.Names(
                search: MarkdownWikilinkSearch(WorkspaceFolderTree.documentPaths(folder.nodes)),
                directory: document.map { Array(($0 ?? []).dropLast()) } ?? [],
                document: document ?? nil, recent: recent
            )
        }.value
    }

    /// The headings of an open document are those of its tab.
    private func textOfPage(_ path: [String]) async -> String? {
        guard let folder = workspaceFolder else { return nil }
        let url = path.reduce(folder.url) { $0.appendingPathComponent($1) }
        if let owner = documentWindows.owner(of: url),
           let document = owner.window.documents.first(where: { $0.sessionID == owner.session }) {
            return document.text
        }
        return await Task.detached(priority: .userInitiated) { try? MarkdownFileService().load(url).text }.value
    }
}
