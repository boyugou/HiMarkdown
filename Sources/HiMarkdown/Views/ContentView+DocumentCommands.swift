import SwiftUI

extension ContentView {
    func openDocument() {
        guard let url = openDocumentPanelPresenter.selectedURL() else {
            return
        }

        requestDocumentOpen([url])
    }

    func openDocument(at url: URL) {
        documentOpenRequests.preserveCurrentTab()
        let result = documentOpenController.open(url)
        if let openedDocument = result.document {
            finishEditingActiveTab()
            // Open in a new tab (or focus the existing one if the same file is
            // already open). The workspace replaces its lone empty default
            // when the user opens their first file from the welcome state.
            workspace.addOrActivate(openedDocument)
            autoShowSidebarIfMultipleDocuments()
            documentSessionState.markEnteredEditor()
            externalChangeWarningState.update(for: workspace.activeDocument)
            checkForExternalFileChanges(sessionID: workspace.activeDocumentID)
        }
        if let alert = result.alert {
            alertState.present(alert)
        }
    }

    /// Closes the tab at the given index. When the tab has unsaved changes the
    /// user is asked whether to save, discard, or cancel — same prompt the
    /// app uses elsewhere — so closing never silently drops edits.
    func closeDocument(at index: Int) {
        guard workspace.documents.indices.contains(index) else { return }
        documentOpenRequests.preserveCurrentTab()
        if index == workspace.activeIndex || workspace.documents[index].needsUserSaveDecision {
            finishEditingActiveTab()
        }
        let target = workspace.documents[index]
        // Closing a BACKGROUND tab returns to the tab the user was on,
        // whatever the prompt outcome; closing the active tab falls to a
        // neighbor (workspace.close's index adjustment).
        let previousActiveID = workspace.activeIndex != index
            ? workspace.documents[workspace.activeIndex].sessionID
            : nil

        if target.isDirty || target.isAutosavedUntitled {
            workspace.setActive(id: target.sessionID)
            let allowed = documentReplacementController.canReplace(target)
            // On cancel, restore focus. When "Save" was chosen canReplace
            // already cleaned the doc, so the close below removes it.
            if !allowed {
                if let previousActiveID { workspace.setActive(id: previousActiveID) }
                return
            }
        }

        let closingDocument = workspace.documents[index]
        externalChangeWarningState.clear(for: closingDocument)
        workspace.close(at: index, recordForReopen: shouldRecordClosedDocumentForReopen(closingDocument))
        if let previousActiveID {
            workspace.setActive(id: previousActiveID)
        }
    }

    func reopenLastClosedDocument() {
        guard !workspace.recentlyClosedDocuments.isEmpty else { return }
        documentOpenRequests.preserveCurrentTab()
        finishEditingActiveTab()
        guard workspace.reopenLastClosed() else { return }
        documentSessionState.markEnteredEditor()
        autoShowSidebarIfMultipleDocuments()
        externalChangeWarningState.update(for: workspace.activeDocument)
        checkForExternalFileChanges(sessionID: workspace.activeDocumentID)
    }

    private func shouldRecordClosedDocumentForReopen(_ document: MarkdownDocument) -> Bool {
        document.fileURL != nil && !document.isDirty && !document.isAutosavedUntitled
    }

    func saveDocument() {
        if case .save = DocumentSaveDestinationPolicy().destination(for: document), let window = hostingWindow.window {
            NotificationCenter.default.post(name: .commitHiMarkdownPendingCellEdits, object: window,
                                            userInfo: [TableCellSaveOption.continueEditing: true])
        }
        _ = saveCurrentDocument()
    }

    @discardableResult
    func saveCurrentDocument() -> Bool {
        switch DocumentSaveDestinationPolicy().destination(for: document) {
        case .saveAs:
            return saveDocumentAs()
        case .save(let url):
            let previousDocument = document
            let result = documentSaveController.save(&document, to: url)
            if result.didSave {
                finishSuccessfulSave(previousDocument: previousDocument)
                return true
            }

            presentSaveFailure(result, for: previousDocument)
            return false
        }
    }

    @discardableResult
    func saveDocumentAs() -> Bool {
        autoSaveScheduler.suspend()
        defer { autoSaveScheduler.resume() }
        finishEditingActiveTab()
        let original = document
        guard let selectedURL = saveDocumentPanelPresenter.selectedURL(for: original),
              let previousDocument = workspace.documents.first(where: { $0.sessionID == original.sessionID }),
              previousDocument.fileURL == original.fileURL else { return false }

        // Finder can select a different tab while the native panel is open.
        // Write and update the tab that opened the panel.
        var savedDocument = previousDocument
        let result = documentSaveAsController.saveAs(&savedDocument, selectedURL: selectedURL)
        if result.didSave {
            workspace.replaceDocument(sessionID: previousDocument.sessionID, with: savedDocument)
            finishSuccessfulSave(previousDocument: previousDocument)
            return true
        }

        presentSaveFailure(result, for: previousDocument)
        return false
    }
}
