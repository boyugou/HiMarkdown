import SwiftUI

extension ContentView {
    /// Routes local Markdown links through the workspace's document opener.
    /// Reusing an open tab preserves its unsaved text and needs no disk read.
    func followLocalDocumentLink(_ url: URL, fragment: String?) -> Bool {
        guard !url.hasDirectoryPath, WorkspaceFolderTree.isMarkdown(url) else { return false }
        let url = url.standardizedFileURL
        let tab = workspace.documents.first { $0.fileURL?.isSameDocument(as: url) == true }
        if tab == nil, let owner = ownerInOtherWindow(of: url) {
            documentWindows.show(owner.session, in: owner.window, heading: fragment)
            return true
        }
        let folder = workspaceFolder.flatMap { folder in
            MarkdownWikilinkResolver.path(url.path, isWithin: folder.url.standardizedFileURL.path) ? folder : nil
        }
        // Keep the system's ordinary file-opener flow for an unqualified
        // link outside the workspace. A heading link needs a Markdown editor.
        guard tab != nil || folder != nil || fragment != nil else { return false }

        linkedHeading?.cancel()
        let sessionID: UUID?
        if let tab {
            activateDocument(id: tab.sessionID)
            sessionID = tab.sessionID
        } else if let folder {
            sessionID = workspaceFolderService.withFolderAccess(folder) {
                openDocument(at: url)
            }
        } else {
            sessionID = openDocument(at: url)
        }

        linkedHeading = sessionID.flatMap { sessionID in
            fragment.map { WorkspaceHeadingReveal(sessionID: sessionID, fragment: $0) }
        }
        return true
    }
}
