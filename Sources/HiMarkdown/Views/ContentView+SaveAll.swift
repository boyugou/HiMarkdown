import SwiftUI

extension ContentView {
    /// Saves every dirty file-backed tab. If an unsaved/untitled tab needs a
    /// destination, make it active and hand off to Save As so the user sees the
    /// same native save panel used by the regular Save command.
    func saveAllDocuments() {
        let originalActiveID = workspace.activeDocumentID
        var didSaveAnyDocument = false
        var firstCleanupAlert: AppAlertPresentation?

        for candidate in workspace.documents where candidate.isDirty || candidate.isAutosavedUntitled {
            switch DocumentSaveDestinationPolicy().destination(for: candidate) {
            case .saveAs:
                // Save As is modal and synchronous; handle this tab's
                // destination, then keep going so later dirty file-backed tabs
                // are still saved. A `return` here stopped Save All at the first
                // untitled tab, silently leaving the rest unsaved.
                workspace.setActive(id: candidate.sessionID)
                if saveDocumentAs() {
                    didSaveAnyDocument = true
                }
            case .save(let url):
                var savedDocument = candidate
                let result = documentSaveController.save(&savedDocument, to: url)
                guard result.didSave else {
                    workspace.setActive(id: candidate.sessionID)
                    alertState.present(result.alert)
                    return
                }

                workspace.replaceDocument(sessionID: candidate.sessionID, with: savedDocument)
                didSaveAnyDocument = true
                if firstCleanupAlert == nil {
                    firstCleanupAlert = savedDocumentCleanupController
                        .cleanupAfterSuccessfulSave(previousDocument: candidate)
                }
            }
        }

        workspace.setActive(id: originalActiveID)
        if didSaveAnyDocument {
            externalChangeWarningState.update(for: workspace.activeDocument)
            refreshWorkspaceFolder()
        }
        if let firstCleanupAlert {
            alertState.present(firstCleanupAlert)
        }
    }
}
