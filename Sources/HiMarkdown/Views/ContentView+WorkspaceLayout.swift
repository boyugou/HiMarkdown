import SwiftUI

extension ContentView {
    /// The binding remains tied to its session across tab changes.
    private var activeDocumentBinding: Binding<MarkdownDocument> {
        let snapshot = workspace.activeDocument
        return Binding(
            get: { workspace.documents.first { $0.sessionID == snapshot.sessionID } ?? snapshot },
            set: { updated in
                // The user now owns this tab, even if autosave finishes before
                // the other files in the launch request arrive.
                if documentWindow.reopenedDocument == snapshot.sessionID { documentWindow.reopenedDocument = nil }
                workspace.replaceDocument(sessionID: snapshot.sessionID, with: updated)
            }
        )
    }

    var workspaceSplitView: some View {
        let openSessions = Set(workspace.documents.map(\.sessionID))
        return withWorkspaceSidebar {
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
                    openDocumentSessionIDs: openSessions,
                    newDocumentFocusRequest: newDocumentFocusRequest,
                    externalChangeWarning: externalChangeWarningState.warning(for: document),
                    saveConflictCopy: saveDocumentAs,
                    revertConflict: revertDocument,
                    outline: outlineVisibility,
                    outlineWidthChanged: { sideColumns.measured(.outline, width: $0) },
                    documentPositions: documentWindow.positions,
                    workspaceReveal: workspaceReveals[workspace.activeDocumentID],
                    onOpenLocalDocumentLink: followLocalDocumentLink,
                    folderLinks: folderLinkActions,
                    workspaceImageAccess: WorkspaceImageAccess(
                        folderURL: workspaceFolder?.url, revision: workspaceImageAccessRevision
                    ),
                    onOpenImageFolder: openFolderForLocalImages
                )
            }
        }
        .onChange(of: openSessions) { _, open in
            for id in workspaceReveals.keys where !open.contains(id) {
                workspaceReveals.removeValue(forKey: id)?.cancel()
            }
        }
        .onChange(of: workspace.activeDocumentID) { previous, _ in
            workspaceReveals.removeValue(forKey: previous)?.cancel()
            if let request = newDocumentFocusRequest, request.sessionID != workspace.activeDocumentID {
                request.invalidate()
                newDocumentFocusRequest = nil
            }
        }
    }
}
