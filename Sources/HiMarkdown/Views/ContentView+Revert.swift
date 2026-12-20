import SwiftUI

extension ContentView {
    func revertDocument() {
        let id = workspace.activeDocumentID
        autoSaveScheduler.afterAutosaves(for: [id]) {
            guard workspace.activeDocumentID == id else { return }
            revertActiveDocument()
        }
    }

    private func revertActiveDocument() {
        autoSaveScheduler.suspend()
        defer { autoSaveScheduler.resume() }
        finishEditingActiveTab()
        let current = document
        // Use the document's bookmarked access. An unavailable permission is
        // not proof of deletion, and a failed reload must preserve the draft.
        let diskFileExists = (try? documentAccessService.externalChangeWarning(for: current))?.fingerprint
            .exists ?? true
        let fileExists: (URL) -> Bool = { _ in diskFileExists }
        let prompt = DocumentRevertPrompt(fileExists: fileExists)
        let controller = DocumentRevertController(
            loadDocument: documentAccessService.load,
            confirmRevert: prompt.shouldRevert,
            fileExists: fileExists
        )

        do {
            let revertedDocument = try controller.revertedDocument(from: current)
            guard document == current, revertedDocument != current else {
                return
            }

            // The reverted document carries a NEW sessionID: cancel the old
            // session's pending recovery snapshot and delete its on-disk
            // draft, or the discarded edits come back as a "Recovered" tab on
            // the next launch (mirrors cleanupDiscardedDocument).
            autoSaveScheduler.cancelPendingAutoSave(for: current)
            recoveryDraftScheduler.cancelPendingPersistence(for: current.sessionID)
            try? crashRecoveryStore.clearRecoveryDraft(sessionID: current.sessionID)
            externalChangeWarningState.clear(for: current)
            document = revertedDocument
        } catch {
            alertState.present(DocumentRevertErrorPresentation(document: current, error: error).alert)
        }
    }
}
