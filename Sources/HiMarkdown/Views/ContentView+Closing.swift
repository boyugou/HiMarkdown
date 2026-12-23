import AppKit
import SwiftUI

extension ContentView {
    func planWindowClose() -> DocumentClosePlan? {
        documentWindow.positions.editor?.confirmComposition()
        return documentCloseDecisions().closePlan(for: workspace.documents)
    }

    func closeDocument(at index: Int) {
        guard workspace.documents.indices.contains(index) else { return }
        let id = workspace.documents[index].sessionID
        guard let preparation = autoSaveScheduler.prepareClose(.tab(id)) else { return }
        documentOpenRequests.preserveCurrentTab()
        if preparation.hasWrites {
            preparation.afterWrites { [weak window = hostingWindow.window] in
                guard let window, hostingWindow.window === window else {
                    preparation.release()
                    return
                }
                closePreparedDocument(id: id, preparation: preparation)
            }
        } else {
            closePreparedDocument(id: id, preparation: preparation)
        }
    }

    private func closePreparedDocument(id: UUID, preparation: DocumentClosePreparation) {
        defer { preparation.release() }
        guard preparation.beginDecision() else { return }
        if id == workspace.activeDocumentID {
            documentWindow.positions.editor?.confirmComposition()
        }
        guard let target = workspace.documents.first(where: { $0.sessionID == id }),
              documentCloseDecisions().shouldClose(target),
              let index = workspace.documents.firstIndex(where: { $0.sessionID == id }) else { return }

        let closingDocument = workspace.documents[index]
        if id == workspace.activeDocumentID { discardFocusedCellEdit() }
        externalChangeWarningState.clear(for: closingDocument)
        let canReopen = closingDocument.fileURL != nil && !closingDocument.needsUserSaveDecision
        workspace.close(at: index, recordForReopen: canReopen)
        showWelcomeWhenEmpty()
    }

    private func documentCloseDecisions() -> DocumentCloseDecisionController {
        let pendingID = hostingWindow.window?.hasFocusedTableCellDraft == true ? workspace.activeDocumentID : nil
        return DocumentCloseDecisionController(
            pendingEditDocumentID: pendingID,
            promptForUnsavedChanges: { document in
                // With several windows, show the one the question is about.
                documentWindows.bringForward(documentWindow)
                return prompts.unsavedChanges.decision(for: document, hasPendingEdit: document.sessionID == pendingID)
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
