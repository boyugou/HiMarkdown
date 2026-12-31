import SwiftUI

extension ContentView {
    /// Marked text and a cell draft both live outside the document binding.
    /// A background read finishing must not turn either into a user edit.
    var hasPendingEditorInput: Bool {
        pendingTableCellChanges || (hostingWindow.window?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    var isShowingUntouchedRestoredTab: Bool {
        documentWindow.reopenedDocument == workspace.activeDocumentID && !document.isDirty
    }

    /// A tab the user chose takes priority over both a pending open
    /// and a late recovery draft, even after switching away and back.
    func preserveCurrentTab() {
        documentWindow.reopenedDocument = nil
        documentOpenRequests.preserveCurrentTab()
    }

    /// Commit while the editor binding still points at the outgoing tab. A
    /// switch in this event can coalesce SwiftUI's active-document onChange.
    func finishEditingActiveTab() {
        if let window = hostingWindow.window {
            NotificationCenter.default.post(name: .commitHiMarkdownPendingEditorEdits, object: window)
        }
        // An ordinary edit (including undo) can already be in the binding
        // without a SwiftUI update between the keystroke and the tab switch.
        requestAutoSave(for: document)
        persistRecoveryDraft(for: document)
    }

    // `checkForExternalFileChanges()` and its helpers live in
    // `ContentView+ExternalChangeScan.swift`.

    func persistRecoveryDraft(for document: MarkdownDocument) {
        recoveryDraftScheduler.requestPersistence(for: document.sessionID) { sessionID in
            // A SwiftUI change can arrive after a save or a close. Resolve
            // the session again when the debounced write is about to start.
            guard let document = workspace.documents.first(where: { $0.sessionID == sessionID }) else { return }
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

        if let restoredWindowID {
            documentWindow.id = restoredWindowID
        } else {
            restoredWindowID = documentWindow.id
        }
        let request = documentWindows.takeRequest(for: documentWindow)
        let session = documentWindows.claimSession(for: documentWindow)

        let external = PendingExternalOpenURLs.shared
        let externalOpenURLs = hostingWindow.isExternalOpenTarget ? external.drain() : []
        let servicesTexts = PendingServicesText.shared.drain()
        if let request { start(with: request) }
        if let session { reopenDocuments(of: session) }
        requestDocumentOpen(externalOpenURLs)
        for text in servicesTexts { createDocument(fromServicesText: text) }

        let isFresh = request == nil && session == nil && externalOpenURLs.isEmpty && servicesTexts.isEmpty
        async let folderRestore: Void = restoreFolder(of: session, orLastFolder: isFresh)
        // Unsaved text of the last run comes back in any case.
        await restoreStartupDocumentIfAvailable(includeRecentDocument: isFresh && !external.hasPendingFiles)
        await documentOpenRequests.waitUntilIdle()
        await folderRestore
        documentWindow.returningSession = nil
        documentWindow.reopenedDocument = nil
        documentWindows.saveSession(of: documentWindow)
    }

    private func restoreFolder(of session: WindowSession?, orLastFolder isWanted: Bool) async {
        if let path = session?.folderPath {
            await restoreWorkspaceFolder(at: URL(fileURLWithPath: path, isDirectory: true))
        } else if isWanted {
            await restoreWorkspaceFolderIfAvailable()
        }
    }

    private func restoreStartupDocumentIfAvailable(includeRecentDocument: Bool) async {
        let firstDocumentID = workspace.activeDocumentID
        let recoveryStore = crashRecoveryStore
        let restoreRecent = includeRecentDocument && !documentOpenRequests.hasRequestedDocuments
        guard let result = await startupRestoration.claimResult({
            StartupDocumentRestorationController(
                recoveryDraftStore: recoveryStore, includeRecentDocument: restoreRecent
            )
        }, waitingFor: documentOpenRequests) else { return }

        let canOpenRecent = restoreRecent && !documentOpenRequests.hasRequestedDocuments
        let isUntouched = firstDocumentID == workspace.activeDocumentID
            && workspace.isLoneEmptyDefault
            && !documentSessionState.hasEnteredEditor
        // Recovered text is newer than the file of a tab that returned, so it
        // is what the person has to see first.
        let canActivate = !hasPendingEditorInput && (
            result.source == .recovery ? isUntouched || isShowingUntouchedRestoredTab : canOpenRecent && isUntouched
        )
        if canActivate, !isUntouched, !result.documents.isEmpty { finishEditingActiveTab() }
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
