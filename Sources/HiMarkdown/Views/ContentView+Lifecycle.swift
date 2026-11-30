import SwiftUI

extension ContentView {
    /// Commit while the editor binding still points at the outgoing tab. A
    /// switch in this event can coalesce SwiftUI's active-document onChange.
    func finishEditingActiveTab() {
        guard let window = hostingWindow.window else { return }
        let hadPendingChanges = pendingTableCellChanges
        NotificationCenter.default.post(name: .commitHiMarkdownPendingCellEdits, object: window)
        if hadPendingChanges {
            requestAutoSave(for: document)
            persistRecoveryDraft(for: document)
        }
    }

    func shouldCloseWindow() -> Bool {
        // Pending cell text must land in the document before the dirty
        // check, or "no changes" closes silently and the edit is lost.
        finishEditingActiveTab()
        let closeDecisionController = DocumentCloseDecisionController(
            promptForUnsavedChanges: promptForUnsavedChangesHoldingAutoSave,
            saveDocument: saveCurrentDocument,
            discardDocument: cleanupDiscardedDocument
        )
        let originalActiveID = workspace.activeDocumentID
        let shouldClose = closeDecisionController.shouldCloseAll(workspace.documents) { document in
            workspace.setActive(id: document.sessionID)
        }
        if !shouldClose {
            workspace.setActive(id: originalActiveID)
        }
        return shouldClose
    }

    func cleanupDiscardedDocument(_ document: MarkdownDocument) -> Bool {
        // A debounced autosave still queued for this document would write the very
        // edits being discarded, over the file the user just chose to keep as it was.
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

    // `checkForExternalFileChanges()` and its helpers live in
    // `ContentView+ExternalChangeScan.swift`.

    func persistRecoveryDraft(for document: MarkdownDocument) {
        recoveryDraftScheduler.requestPersistence(document) { document in
            // Encode+write on the store's IO queue: a multi-megabyte draft
            // stalled the main thread every debounce tick while typing. This
            // is always the async background write — on scene-background the
            // process stays alive long enough for it to land, and a real quit
            // goes through the clean-quit prompt first (which saves or discards,
            // clearing drafts). Clears stay ordered behind queued writes inside
            // the store.
            crashRecoveryStore.storeRecoveryDraftInBackground(for: document) { error in
                alertState.present(.crashRecoveryError(
                    "Could not update the crash recovery draft. \(error.localizedDescription)"
                ))
            }
        }
    }

    func requestAutoSave(for document: MarkdownDocument) {
        // The write runs off the main actor on the scheduler's serial IO queue,
        // so a large document no longer stalls the UI on `Data.write(...)` every
        // debounce tick; `handleAutoSaveResult` runs the follow-up on the main
        // actor once the write has landed.
        let writer = backgroundAutoSaveWriter
        autoSaveScheduler.requestAutoSave(
            document,
            allowsUntitledDocuments: saveUntitledByDefault,
            write: { document in writer.autoSave(document) },
            applyResult: { original, result in
                handleAutoSaveResult(original: original, result: result)
            }
        )
    }


    func flushAutoSave() {
        autoSaveScheduler.flushPendingAutoSave()
    }

    func restoreLaunchStateAfterExternalOpenDelivery() {
        DispatchQueue.main.async {
            let externalOpenURLs = PendingExternalOpenURLs.shared.drain()
            let servicesTexts = PendingServicesText.shared.drain()
            if !externalOpenURLs.isEmpty || !servicesTexts.isEmpty {
                for url in externalOpenURLs {
                    openDocument(at: url)
                }
                for text in servicesTexts {
                    createDocument(fromServicesText: text)
                }
                // Recovered unsaved work still surfaces on an external-open
                // launch (and the restore latch is set, so a later window
                // doesn't import a surprise draft) — only the last-document
                // restore yields to the explicitly opened files. The user's
                // file keeps the active tab.
                restoreRecoveryDraftsKeepingActiveTab()
                return
            }

            restoreStartupDocumentIfAvailable()
            restoreWorkspaceFolderIfAvailable()
        }
    }

    func restoreStartupDocumentIfAvailable() {
        // Startup restore (recovery drafts + last-document) is a launch-once
        // concern: the drafts stay on disk until saved/discarded, and every
        // window's onAppear calls this, so without a process-level guard a second
        // window (Cmd-N or window restoration) would re-import the same drafts and
        // duplicate the recovered tabs across windows.
        guard !StartupDocumentRestoreGuard.hasRestored else { return }
        StartupDocumentRestoreGuard.hasRestored = true

        let controller = StartupDocumentRestorationController(
            recoveryDraftController: recoveryDraftController,
            documentOpenController: documentOpenController
        )
        let result = controller.restoreStartupDocument()
        if !result.documents.isEmpty {
            for restoredDocument in result.documents {
                workspace.addOrActivate(restoredDocument)
            }
            externalChangeWarningState.clear()
            documentSessionState.markEnteredEditor()
        }
        if let alert = result.alert {
            alertState.present(alert)
        }
    }

    func flushRecoveryDraft() {
        recoveryDraftScheduler.flushPendingPersistence()
    }
}

/// Process-level latch ensuring startup document/recovery restore runs only for
/// the first window of a launch, so additional windows do not re-import the same
/// still-on-disk recovery drafts.
enum StartupDocumentRestoreGuard {
    @MainActor static var hasRestored = false
}
