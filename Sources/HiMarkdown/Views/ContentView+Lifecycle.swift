import AppKit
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
        confirmClosingDocuments { $0.shouldCloseAll(workspace.documents) }
    }

    func confirmClosingDocuments(_ decide: (DocumentCloseDecisionController) -> Bool) -> Bool {
        let pendingID = hostingWindow.window?.hasFocusedTableCellDraft == true ? workspace.activeDocumentID : nil
        let controller = DocumentCloseDecisionController(
            pendingEditDocumentID: pendingID,
            promptForUnsavedChanges: { document in
                unsavedChangesPrompt.decision(for: document, hasPendingEdit: document.sessionID == pendingID)
            },
            saveDocument: { saveOpenDocument(id: $0.sessionID) },
            discardDocument: cleanupDiscardedDocument
        )
        // The alert and any follow-up Save As panel run nested event loops.
        // Keep queued autosaves held until the entire decision is resolved.
        autoSaveScheduler.suspend()
        defer { autoSaveScheduler.resume() }
        return decide(controller)
    }

    func discardFocusedCellEdit() {
        hostingWindow.window?.discardFocusedTableCellDraft()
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

    func restoreLaunchStateAfterExternalOpenDelivery() async {
        // Let AppKit deliver any startup Open Documents event before choosing
        // between the explicitly requested documents and the recent file.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        guard !Task.isCancelled else { return }

        let external = PendingExternalOpenURLs.shared
        let externalOpenURLs = hostingWindow.isExternalOpenTarget ? external.drain() : []
        let servicesTexts = PendingServicesText.shared.drain()
        if !externalOpenURLs.isEmpty || !servicesTexts.isEmpty {
            requestDocumentOpen(externalOpenURLs)
            for text in servicesTexts { createDocument(fromServicesText: text) }
            await restoreStartupDocumentIfAvailable(includeRecentDocument: false)
        } else {
            async let folderRestore: Void = restoreWorkspaceFolderIfAvailable()
            await restoreStartupDocumentIfAvailable(includeRecentDocument: !external.hasPendingFiles)
            await folderRestore
        }
    }

    private func restoreStartupDocumentIfAvailable(includeRecentDocument: Bool) async {
        let firstDocumentID = workspace.activeDocumentID
        let recoveryStore = crashRecoveryStore
        let restoreRecent = includeRecentDocument && !documentOpenRequests.hasRequestedDocuments
        guard let result = await StartupDocumentRestoreCoordinator.shared.claimResult({
            StartupDocumentRestorationController(
                recoveryDraftStore: recoveryStore, includeRecentDocument: restoreRecent
            )
        }, waitingFor: documentOpenRequests) else { return }

        let canOpenRecent = restoreRecent && !documentOpenRequests.hasRequestedDocuments
        let canActivate = (canOpenRecent || result.source == .recovery)
            && firstDocumentID == workspace.activeDocumentID
            && workspace.isLoneEmptyDefault
            && !documentSessionState.hasEnteredEditor
        if workspace.applyStartupRestoration(result, canActivateRestoredDocument: canActivate) {
            if canActivate { externalChangeWarningState.update(for: workspace.activeDocument) }
            documentSessionState.markEnteredEditor()
            autoShowSidebarIfMultipleDocuments()
            if result.source == .recent, let url = result.document?.fileURL {
                RecentDocumentsStore.shared.recordResolvedPath(url.standardizedFileURL.path)
            }
        }
        if canActivate || result.source == .recovery {
            alertState.presentIfNotNil(result.alert)
        }
    }

    func flushRecoveryDraft() {
        recoveryDraftScheduler.flushPendingPersistence()
    }
}
