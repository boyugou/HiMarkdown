import SwiftUI

extension ContentView {
    /// Main-actor follow-up after a debounced or flushed autosave write lands on
    /// disk: surfaces any write error and applies the saved metadata to its tab.
    /// The write itself ran off the main actor on the scheduler's IO queue.
    func handleAutoSaveResult(original documentToSave: MarkdownDocument, result: DocumentAutoSaveResult) {
        // An outstanding external change fails EVERY debounced autosave;
        // presenting each failure looped a modal alert after every typing
        // pause. Present a given failure once per document until it changes
        // or an autosave succeeds.
        if let alert = result.alert {
            let fingerprint = documentToSave.sessionID.uuidString + "|" + String(describing: alert)
            if fingerprint != lastAutoSaveAlertFingerprint.value {
                lastAutoSaveAlertFingerprint.value = fingerprint
                alertState.present(alert)
            }
        } else {
            lastAutoSaveAlertFingerprint.value = nil
        }

        if let savedDocument = result.document {
            applyAutoSavedDocument(savedDocument)
        }
    }

    func applyAutoSavedDocument(_ savedDocument: MarkdownDocument) {
        // The autosave is debounced per tab, so it can complete for a tab the
        // user has since switched away from. Apply the saved metadata to the tab
        // it belongs to (by sessionID), not just the active binding — otherwise
        // an untitled tab keeps fileURL == nil and re-autosaves to a new file on
        // every pass, orphaning the prior ones.
        let writer = backgroundAutoSaveWriter
        let application = workspace.applyAutoSaved(savedDocument) { tabDocument in
            writer.shouldApply(savedDocument, to: tabDocument)
        }
        // Re-persist the saved tab's crash-recovery draft. The active tab gets this
        // for free via `onChange(of: activeDocument)`, but a BACKGROUND tab's
        // autosave never changes `activeDocument`, so its now-clean draft would
        // otherwise linger and resurface as a spurious "Recovered" document on the
        // next launch (storeRecoveryDraft clears the draft of a non-dirty doc).
        //
        // Only the full-snapshot apply reaches a clean state worth re-persisting.
        // A destination-only claim leaves the tab dirty with its newer live text,
        // so its existing draft already reflects that text — persisting the stale
        // snapshot here would regress it.
        if application == .appliedSnapshot {
            persistRecoveryDraft(for: savedDocument)
        }
    }

    /// Imports crash-recovery drafts WITHOUT stealing the active tab — used
    /// by the external-open launch path, where the explicitly opened file
    /// stays frontmost. Latch semantics match `restoreStartupDocumentIfAvailable`.
    func restoreRecoveryDraftsKeepingActiveTab() {
        guard !StartupDocumentRestoreGuard.hasRestored else { return }
        StartupDocumentRestoreGuard.hasRestored = true

        let result = recoveryDraftController.restoreRecoveryDraftsIfAvailable()
        guard !result.documents.isEmpty || result.alert != nil else { return }
        let activeID = workspace.activeDocument.sessionID
        for restoredDocument in result.documents {
            workspace.addOrActivate(restoredDocument)
        }
        workspace.setActive(id: activeID)
        if !result.documents.isEmpty {
            documentSessionState.markEnteredEditor()
        }
        alertState.presentIfNotNil(result.alert)
    }
}