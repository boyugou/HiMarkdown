import SwiftUI

extension ContentView {
    func openDocument() {
        guard let url = openDocumentPanelPresenter.selectedURL() else {
            return
        }

        requestDocumentOpen([url])
    }

    /// Returns the tab of this window that shows the file, or nil when it could
    /// not be read or another window has it.
    @discardableResult
    func openDocument(at url: URL) -> UUID? {
        documentOpenRequests.preserveCurrentTab()
        if let owner = ownerInOtherWindow(of: url) {
            documentWindows.show(owner.session, in: owner.window)
            return nil
        }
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
            return workspace.activeDocumentID
        }
        if let alert = result.alert {
            alertState.present(alert)
        }
        return nil
    }

    func reopenLastClosedDocument() {
        guard !workspace.recentlyClosedDocuments.isEmpty else { return }
        documentOpenRequests.preserveCurrentTab()
        if let url = workspace.recentlyClosedDocuments.last?.fileURL, let owner = ownerInOtherWindow(of: url) {
            workspace.forgetLastClosed()
            documentWindows.show(owner.session, in: owner.window)
            return
        }
        finishEditingActiveTab()
        guard workspace.reopenLastClosed() else { return }
        documentSessionState.markEnteredEditor()
        autoShowSidebarIfMultipleDocuments()
        externalChangeWarningState.update(for: workspace.activeDocument)
        checkForExternalFileChanges(sessionID: workspace.activeDocumentID)
    }

    func saveCurrentDocument() {
        let id = workspace.activeDocumentID
        autoSaveScheduler.afterAutosaves(for: [id]) {
            _ = saveOpenDocument(id: id)
        }
    }

    func saveDocumentAs() {
        let id = workspace.activeDocumentID
        autoSaveScheduler.afterAutosaves(for: [id]) {
            _ = saveOpenDocument(id: id, choosingDestination: true)
        }
    }

    /// Once a notice says that the file is gone, only the person knows where the text belongs.
    func saveDestination(of document: MarkdownDocument) -> DocumentSaveDestination {
        externalChangeWarningState.warning(for: document)?.fingerprint.exists == false
            ? .saveAs
            : DocumentSaveDestinationPolicy().destination(for: document)
    }

    /// Save by session so a background tab can be saved without replacing the
    /// active editor or ending any cell draft in a different tab.
    func saveOpenDocument(id: UUID, choosingDestination: Bool = false) -> Bool {
        guard let target = workspace.documents.first(where: { $0.sessionID == id }) else { return false }
        autoSaveScheduler.suspend()
        defer { autoSaveScheduler.resume() }
        let destination = choosingDestination ? .saveAs : saveDestination(of: target)
        let selectedURL: URL?
        switch destination {
        case .save: selectedURL = nil
        case .saveAs:
            guard let url = prompts.saveLocation.selectedURL(for: target) else { return false }
            // The file that is written, which can have an extension more than the entered name.
            let written = MarkdownSaveURLResolver.saveURL(for: url)
            guard documentWindows.owner(of: written, except: id) == nil else {
                prompts.reportOpenElsewhere(written.lastPathComponent)
                return false
            }
            selectedURL = url
        }

        // Commit in place only after a destination was chosen. If saving fails,
        // the cell editor remains available with its text, selection and undo.
        if id == workspace.activeDocumentID, let window = hostingWindow.window {
            NotificationCenter.default.post(
                name: .commitHiMarkdownPendingEditorEdits,
                object: window,
                userInfo: [TableCellSaveOption.continueEditing: true]
            )
        }
        guard let previousDocument = workspace.documents.first(where: { $0.sessionID == id }),
              previousDocument.fileURL == target.fileURL else { return false }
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
            presentSaveFailure(result, for: previousDocument)
            return false
        }
        workspace.replaceDocument(sessionID: id, with: savedDocument)
        finishSuccessfulSave(previousDocument: previousDocument, savedURL: savedDocument.fileURL)
        return true
    }
}
