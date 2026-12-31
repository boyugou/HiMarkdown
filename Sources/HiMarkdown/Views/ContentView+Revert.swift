import SwiftUI

extension ContentView {
    /// Both reload commands discard local edits. Wait for a write that already
    /// started, then keep pending autosaves paused through the modal decision.
    func reloadActiveDocument(using load: @escaping @MainActor (MarkdownDocument) -> MarkdownDocument?) {
        let id = workspace.activeDocumentID
        autoSaveScheduler.afterAutosaves(for: [id]) {
            guard workspace.activeDocumentID == id else { return }
            finishEditingActiveTab()
            let current = document
            guard let replacement = load(current), document == current, replacement != current else { return }

            // A discarded edit must not reach disk or return as a recovery draft.
            autoSaveScheduler.cancelPendingAutoSave(for: current)
            recoveryDraftScheduler.cancelPendingPersistence(for: current.sessionID)
            try? crashRecoveryStore.clearRecoveryDraft(sessionID: current.sessionID)
            externalChangeWarningState.clear(for: current)
            document = replacement
        }
    }

    func revertDocument() {
        reloadActiveDocument { current in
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
                return try controller.revertedDocument(from: current)
            } catch {
                alertState.present(DocumentRevertErrorPresentation(document: current, error: error).alert)
                return nil
            }
        }
    }
}
