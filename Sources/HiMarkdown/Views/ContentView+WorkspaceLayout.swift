import SwiftUI

extension ContentView {
    /// The binding remains tied to its session across tab changes.
    private var activeDocumentBinding: Binding<MarkdownDocument> {
        let snapshot = workspace.activeDocument
        return Binding(
            get: { workspace.documents.first { $0.sessionID == snapshot.sessionID } ?? snapshot },
            set: { workspace.replaceDocument(sessionID: snapshot.sessionID, with: $0) }
        )
    }

    var workspaceSplitView: some View {
        withWorkspaceSidebar {
            if showsWelcome {
                WelcomeView(
                    newDocument: { addDocument() },
                    openDocument: openDocument,
                    openFolder: openWorkspaceFolder,
                    openRecentDocument: { requestDocumentOpen([$0]) },
                    openRecentFolder: { openWorkspaceFolder(at: $0) }
                )
            } else {
                EditorWorkspaceView(
                    document: activeDocumentBinding,
                    openDocumentSessionIDs: Set(workspace.documents.map(\.sessionID)),
                    newDocumentFocusRequest: newDocumentFocusRequest,
                    externalChangeWarning: externalChangeWarningState.warning(for: document),
                    saveConflictCopy: saveDocumentAs,
                    revertConflict: revertDocument,
                    outline: outlineVisibility,
                    outlineWidthChanged: { sideColumns.measured(.outline, width: $0) },
                    documentPositions: documentWindow.positions,
                    linkedHeading: linkedHeading,
                    onOpenLocalDocumentLink: followLocalDocumentLink,
                    folderLinks: FolderLinkActions(follow: followWikilink, search: searchFolder(for:)),
                    workspaceImageAccess: WorkspaceImageAccess(
                        folderURL: workspaceFolder?.url, revision: workspaceImageAccessRevision
                    ),
                    onOpenImageFolder: openFolderForLocalImages
                )
            }
        }
        .onChange(of: workspace.activeDocumentID) { _, sessionID in
            if let request = linkedHeading, request.sessionID != sessionID {
                request.cancel()
                linkedHeading = nil
            }
            if let request = newDocumentFocusRequest, request.sessionID != workspace.activeDocumentID {
                request.invalidate()
                newDocumentFocusRequest = nil
            }
        }
    }
}
