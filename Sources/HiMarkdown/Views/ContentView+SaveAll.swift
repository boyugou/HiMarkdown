import SwiftUI

extension ContentView {
    func clearSavedDraft(_ document: MarkdownDocument) -> AppAlertPresentation? {
        // A background tab may never emit another change after a manual save.
        externalChangeWarningState.clear(for: document)
        autoSaveScheduler.cancelPendingAutoSave(for: document)
        recoveryDraftScheduler.cancelPendingPersistence(for: document.sessionID)
        return savedDocumentCleanupController.cleanupAfterSuccessfulSave(previousDocument: document)
    }

    /// Saves every dirty file-backed tab. If an unsaved/untitled tab needs a
    /// destination, make it active and hand off to Save As so the user sees the
    /// same native save panel used by the regular Save command.
    func saveAllDocuments() {
        finishEditingActiveTab()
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
                let alert = clearSavedDraft(candidate)
                firstCleanupAlert = firstCleanupAlert ?? alert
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
