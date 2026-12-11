import SwiftUI

extension ContentView {
    func presentSaveFailure(_ result: DocumentSaveResult, for document: MarkdownDocument) {
        if let warning = result.externalChange {
            recordSaveConflict(warning, for: document)
        } else {
            alertState.presentIfNotNil(result.alert)
        }
    }

    func recordSaveConflict(_ warning: ExternalChangeWarning, for document: MarkdownDocument) {
        let previousWarning = externalChangeWarningState.warning(for: document)
        guard previousWarning?.fingerprint.exists != warning.fingerprint.exists else { return }
        externalChangeWarningState.record(.init(warning: warning, alert: nil), for: document)
        externalChangeWarningState.update(for: workspace.activeDocument)
        // Supersede any read that started before this write observed the conflict.
        checkForExternalFileChanges(sessionID: document.sessionID)
    }

    func finishSuccessfulSave(previousDocument: MarkdownDocument, savedURL: URL?) {
        if let alert = clearSavedDraft(previousDocument, savedURL: savedURL) {
            alertState.present(alert)
        }
        // A save may have created a new file inside the browsed folder; rebuild
        // the tree so it appears (no-op when no folder is open).
        refreshWorkspaceFolder()
    }

    func clearSavedDraft(_ document: MarkdownDocument, savedURL: URL?) -> AppAlertPresentation? {
        // A background tab may never emit another change after a manual save.
        externalChangeWarningState.clear(for: document)
        autoSaveScheduler.cancelPendingAutoSave(for: document)
        recoveryDraftScheduler.cancelPendingPersistence(for: document.sessionID)
        return savedDocumentCleanupController.cleanupAfterSuccessfulSave(previousDocument: document, savedURL: savedURL)
    }

    /// Saves every dirty file-backed tab. If an unsaved/untitled tab needs a
    /// destination, make it active and hand off to Save As so the user sees the
    /// same native save panel used by the regular Save command.
    func saveAllDocuments() {
        let ids = workspace.documents.map(\.sessionID)
        autoSaveScheduler.afterAutosaves(for: Set(ids)) {
            saveOpenDocuments(ids: ids)
        }
    }

    private func saveOpenDocuments(ids: [UUID]) {
        if ids.contains(workspace.activeDocumentID) { finishEditingActiveTab() }
        let originalActiveID = workspace.activeDocumentID
        var didSaveAnyDocument = false
        var firstCleanupAlert: AppAlertPresentation?

        for id in ids {
            // A Save As panel for an earlier tab can admit an external move,
            // change, or close before this tab is reached.
            guard let candidate = workspace.documents.first(where: { $0.sessionID == id }),
                  candidate.isDirty || candidate.isAutosavedUntitled else { continue }
            switch DocumentSaveDestinationPolicy().destination(for: candidate) {
            case .saveAs:
                // Save As is modal and synchronous; handle this tab's
                // destination, then keep going so later dirty file-backed tabs
                // are still saved. A `return` here stopped Save All at the first
                // untitled tab, silently leaving the rest unsaved.
                workspace.setActive(id: candidate.sessionID)
                if saveOpenDocument(id: id, choosingDestination: true) {
                    didSaveAnyDocument = true
                }
            case .save(let url):
                var savedDocument = candidate
                let result = documentSaveController.save(&savedDocument, to: url)
                guard result.didSave else {
                    workspace.setActive(id: candidate.sessionID)
                    presentSaveFailure(result, for: candidate)
                    return
                }

                workspace.replaceDocument(sessionID: candidate.sessionID, with: savedDocument)
                didSaveAnyDocument = true
                let alert = clearSavedDraft(candidate, savedURL: savedDocument.fileURL)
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
