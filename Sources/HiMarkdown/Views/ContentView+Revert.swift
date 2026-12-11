import SwiftUI

extension ContentView {
    func revertDocument() {
        let controller = DocumentRevertController(
            loadDocument: documentAccessService.load,
            confirmRevert: documentRevertPrompt.shouldRevert
        )

        do {
            let revertedDocument = try controller.revertedDocument(from: document)
            guard revertedDocument != document else {
                return
            }

            // The reverted document carries a NEW sessionID: cancel the old
            // session's pending recovery snapshot and delete its on-disk
            // draft, or the discarded edits come back as a "Recovered" tab on
            // the next launch (mirrors cleanupDiscardedDocument).
            recoveryDraftScheduler.cancelPendingPersistence(for: document.sessionID)
            try? crashRecoveryStore.clearRecoveryDraft(sessionID: document.sessionID)
            externalChangeWarningState.clear(for: document)
            document = revertedDocument
        } catch {
            alertState.present(DocumentRevertErrorPresentation(document: document, error: error).alert)
        }
    }
}
