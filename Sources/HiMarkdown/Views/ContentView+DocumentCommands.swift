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
        let target = workspace.documents[index]
        guard confirmClosingDocuments({ $0.shouldClose(target) }),
              let index = workspace.documents.firstIndex(where: { $0.sessionID == target.sessionID }) else { return }
        let closingDocument = workspace.documents[index]
        if closingDocument.sessionID == workspace.activeDocumentID { discardFocusedCellEdit() }
        externalChangeWarningState.clear(for: closingDocument)
        workspace.close(at: index, recordForReopen: shouldRecordClosedDocumentForReopen(closingDocument))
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
        _ = saveCurrentDocument()
    }

    @discardableResult
    func saveCurrentDocument() -> Bool {
        saveOpenDocument(id: workspace.activeDocumentID)
    }

    @discardableResult
    func saveDocumentAs() -> Bool {
        saveOpenDocument(id: workspace.activeDocumentID, choosingDestination: true)
    }

    /// Save by session so a background tab can be saved without replacing the
    /// active editor or ending any cell draft in a different tab.
    func saveOpenDocument(id: UUID, choosingDestination: Bool = false) -> Bool {
        guard let target = workspace.documents.first(where: { $0.sessionID == id }) else { return false }
        let destination = choosingDestination ? .saveAs : DocumentSaveDestinationPolicy().destination(for: target)
        let selectedURL: URL?
        switch destination {
        case .save: selectedURL = nil
        case .saveAs:
            guard let url = saveDocumentPanelPresenter.selectedURL(for: target) else { return false }
            selectedURL = url
        }

        // Commit in place only after a destination was chosen. If saving fails,
        // the cell editor remains available with its text, selection and undo.
        if id == workspace.activeDocumentID, let window = hostingWindow.window {
            NotificationCenter.default.post(name: .commitHiMarkdownPendingCellEdits, object: window,
                                            userInfo: [TableCellSaveOption.continueEditing: true])
        }
        guard let previousDocument = workspace.documents.first(where: { $0.sessionID == id }) else { return false }
        var savedDocument = previousDocument
        let result: DocumentSaveResult
        if let selectedURL {
            result = documentSaveAsController.saveAs(&savedDocument, selectedURL: selectedURL)
        } else if case .save(let url) = DocumentSaveDestinationPolicy().destination(for: previousDocument) {
            result = documentSaveController.save(&savedDocument, to: url)
        } else {
            return false
        }

        guard result.didSave else {
            alertState.present(result.alert)
            return false
        }
        workspace.replaceDocument(sessionID: id, with: savedDocument)
        if let alert = clearSavedDraft(previousDocument) { alertState.present(alert) }
        refreshWorkspaceFolder()
        return true
    }
}
