import AppKit
import SwiftUI

extension ContentView {
    func planWindowClose() -> DocumentClosePlan? {
        documentCloseDecisions().closePlan(for: workspace.documents)
    }

    func holdAutoSaveForClose() -> @MainActor () -> Void {
        autoSaveScheduler.suspend()
        return autoSaveScheduler.resume
    }

    func confirmClosingDocument(_ document: MarkdownDocument) -> Bool {
        let resumeAutoSave = holdAutoSaveForClose()
        defer { resumeAutoSave() }
        return documentCloseDecisions().shouldClose(document)
    }

    private func documentCloseDecisions() -> DocumentCloseDecisionController {
        let pendingID = hostingWindow.window?.hasFocusedTableCellDraft == true ? workspace.activeDocumentID : nil
        return DocumentCloseDecisionController(
            pendingEditDocumentID: pendingID,
            promptForUnsavedChanges: { document in
                unsavedChangesPrompt.decision(for: document, hasPendingEdit: document.sessionID == pendingID)
            },
            saveDocument: { saveOpenDocument(id: $0.sessionID) },
            discardDocument: cleanupDiscardedDocument
        )
    }

    func discardFocusedCellEdit() {
        hostingWindow.window?.discardFocusedTableCellDraft()
    }

    func cleanupDiscardedDocument(_ snapshot: MarkdownDocument) -> Bool {
        // An autosave already in progress may have attached a backing URL
        // while a close dialog was open.
        guard let document = workspace.documents.first(where: { $0.sessionID == snapshot.sessionID }) else {
            return true
        }
        // A debounced autosave still queued for this document would write the very
        // edits being discarded, over the file the user just chose to keep as it was.
        autoSaveScheduler.cancelPendingAutoSave(for: snapshot)
        autoSaveScheduler.cancelPendingAutoSave(for: document)
        // Drop any debounced recovery snapshot for this session first, so a flush
        // on window close cannot re-write the draft we are about to delete and
        // resurrect the discarded edits.
        recoveryDraftScheduler.cancelPendingPersistence(for: document.sessionID)
        if let alert = discardedDocumentCleanupController.cleanupAfterDiscarding(document) {
            alertState.present(alert)
            return false
        }

        return true
    }
}
