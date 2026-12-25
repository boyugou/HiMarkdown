import AppKit
import SwiftUI

extension ContentView {
    /// Resolve access and read on the worker, then reconcile each
    /// tab only if its saved baseline still matches the one that was checked.
    func checkForExternalFileChanges() {
        checkForExternalFileChanges(sessionID: nil)
    }

    func checkForExternalFileChanges(sessionID: UUID?) {
        let documents = workspace.documents.filter { document in
            document.fileURL != nil && (sessionID == nil || document.sessionID == sessionID)
        }
        guard !documents.isEmpty else { return }
        let accessURL = workspaceFolder?.url
        let scanGeneration = externalChangeScanGeneration
        let generation = scanGeneration.begin(
            for: documents.map(\.sessionID), keeping: Set(workspace.documents.map(\.sessionID))
        )
        Task {
            let outcomes = await documentAccessService.scanExternalChanges(documents, workspaceAccessURL: accessURL) {
                scanGeneration.isCurrent(generation, for: $0)
            }
            applyExternalChangeScan(documents: documents, outcomes: outcomes, generation: generation)
        }
    }

    private func applyExternalChangeScan(
        documents: [MarkdownDocument], outcomes: [ExternalChangeProbeOutcome?], generation: UInt64
    ) {
        let hasMarkedText = (hostingWindow.window?.firstResponder as? NSTextView)?.hasMarkedText() == true
        let protectsEditor = pendingTableCellChanges || hasMarkedText
        for (original, outcome) in zip(documents, outcomes) {
            let sessionID = original.sessionID
            guard let outcome, externalChangeScanGeneration.isCurrent(generation, for: sessionID) else { continue }
            if case .relocated(let relocation) = outcome, let scope = relocation.workspaceAccessURL,
               scope != workspaceFolder?.url { continue }
            // The app may have written a draft that the user has already
            // undone. Wait for autosave to advance the baseline before deciding
            // whether this is an outside change.
            guard !autoSaveScheduler.isWriting(sessionID: sessionID) else {
                externalChangeScanGeneration.deferUntilSaved(sessionID)
                continue
            }
            switch workspace.applyExternalFileChange(
                outcome,
                checked: original,
                protectingActiveEditor: protectsEditor,
                isOpenElsewhere: { documentWindows.owner(of: $0, except: sessionID) != nil }
            ) {
            case .discarded:
                break
            case .unchanged, .reloaded:
                _ = externalChangeScanGeneration.recordFailure(nil, for: sessionID)
                let isBack = externalChangeWarningState.warning(for: original) != nil
                externalChangeWarningState.record(.init(warning: nil, alert: nil), for: original)
                // Autosave has stopped at the warning, and the next one would come with the next edit.
                if isBack, let live = workspace.documents.first(where: { $0.sessionID == sessionID }), live.isDirty {
                    requestAutoSave(for: live)
                }
            case .warning(let warning):
                _ = externalChangeScanGeneration.recordFailure(nil, for: sessionID)
                // Inline recovery follows the affected tab. An event from a
                // background file must not steal the active editing focus.
                externalChangeWarningState.record(.init(warning: warning, alert: nil), for: original)
            case .relocated(let bookmark, let warning):
                _ = externalChangeScanGeneration.recordFailure(nil, for: sessionID)
                guard let updated = workspace.documents.first(where: { $0.sessionID == original.sessionID }),
                      let url = updated.fileURL else { continue }
                let bookmarks = SecurityScopedBookmarkStore()
                bookmarks.remember(bookmark, for: url)
                if let oldURL = original.fileURL { bookmarks.forget(oldURL) }
                autoSaveScheduler.cancelPendingAutoSave(for: original)
                externalChangeWarningState.record(.init(warning: warning, alert: nil), for: updated)
                persistRecoveryDraft(for: updated)
                if updated.isDirty && warning == nil { requestAutoSave(for: updated) }
            case .failure(let message):
                let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError, userInfo: [
                    NSLocalizedDescriptionKey: message
                ])
                if workspace.activeDocumentID == sessionID,
                   externalChangeScanGeneration.recordFailure(message, for: sessionID) {
                    alertState.present(externalChangeController.alertForFailedCheck(document: original, error: error))
                }
            }
        }
        externalChangeWarningState.update(for: workspace.activeDocument)
    }
}
