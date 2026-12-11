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
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            SidebarView(
                workspace: workspace,
                onSelectDocument: activateDocument(id:),
                onAddDocument: { addDocument() },
                onCloseDocument: closeDocument(at:),
                workspaceFolder: workspaceFolder,
                onOpenFolder: openWorkspaceFolder,
                onCloseFolder: closeWorkspaceFolder,
                onOpenFile: openFileFromWorkspaceFolder,
                onNewFile: newFileInWorkspaceFolder,
                onNewFolder: newFolderInWorkspaceFolder,
                onRevealInFinder: revealInFinder,
                onCopyPath: copyPathToPasteboard,
                onRename: renameWorkspaceFile,
                onDuplicate: duplicateWorkspaceFile,
                onMoveToTrash: moveWorkspaceFileToTrash,
                onSortChanged: refreshWorkspaceFolder,
                onOpenFolderURL: { openWorkspaceFolder(at: $0) }
            )
        } detail: {
            if documentSessionState.shouldShowWelcome(for: document) {
                WelcomeView()
            } else {
                EditorWorkspaceView(
                    document: activeDocumentBinding,
                    externalChangeWarning: externalChangeWarningState.lastWarning,
                    linkedHeading: linkedHeading,
                    onOpenLocalDocumentLink: followLocalDocumentLink
                )
            }
        }
        .onChange(of: workspace.activeDocumentID) { _, sessionID in
            if let request = linkedHeading, request.sessionID != sessionID {
                request.cancel()
                linkedHeading = nil
            }
        }
    }
}
