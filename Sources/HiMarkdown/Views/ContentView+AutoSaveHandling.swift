import SwiftUI

extension ContentView {
    /// Main-actor follow-up after a debounced or flushed autosave write lands on
    /// disk: surfaces any write error and applies the saved metadata to its tab.
    /// The write itself ran off the main actor on the scheduler's IO queue.
    func handleAutoSaveResult(original documentToSave: MarkdownDocument, result: DocumentAutoSaveResult) {
        let sessionID = documentToSave.sessionID
        defer {
            if externalChangeScanGeneration.takeDeferredScan(for: sessionID) {
                checkForExternalFileChanges(sessionID: sessionID)
            }
        }
        if let url = documentToSave.fileURL,
           workspace.documents.first(where: { $0.sessionID == sessionID })?.fileURL != url {
            return
        }
        if let warning = result.externalChange {
            if let current = workspace.documents.first(where: { $0.sessionID == sessionID }),
               current.savedText.isLiterallyEqual(to: documentToSave.savedText),
               current.loadedFileModificationDate == documentToSave.loadedFileModificationDate {
                recordSaveConflict(warning, for: current)
            }
            return
        }
        // Keep repeated background I/O failures from reopening a dialog.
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
        guard application != .rejected else { return }
        if application == .appliedSnapshot {
            externalChangeWarningState.clear(for: savedDocument)
        }
        // A background tab gets no active-document change notification.
        // Advancing its baseline can make an undo dirty again. Persistence
        // resolves the live tab by session ID, even if this snapshot is old.
        persistRecoveryDraft(for: savedDocument)
    }
}
