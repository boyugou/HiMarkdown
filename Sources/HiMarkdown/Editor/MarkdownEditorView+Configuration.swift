import SwiftUI

extension MarkdownEditorView {
    func updateEditor(_ nsView: MarkdownTextViewContainer, coordinator: Coordinator) {
        let previousURL = nsView.installedDocumentSessionID == documentSessionID ? nsView.documentURL : nil
        if let outgoing = nsView.installedDocumentSessionID, !openDocumentSessionIDs.contains(outgoing) {
            // Its tab is closed. This runs inside an update, where a binding still
            // has the old tabs: writing the text of one would bring all back.
            coordinator.installTextBinding(.constant(nsView.textView.string))
        }
        // A responder change can synchronously update the workspace between
        // two replacements in the same command. Keep its binding, buffer and
        // Undo together until publication. Only the last requested tab wins.
        nsView.pendingTabChange = nil
        if nsView.isApplyingStructuredEdit, nsView.installedDocumentSessionID != documentSessionID {
            nsView.pendingTabChange = { [weak nsView, weak coordinator] in
                guard let nsView, let coordinator else { return }
                updateEditor(nsView, coordinator: coordinator)
            }
            return
        }
        nsView.installDocumentSession(documentSessionID)
        // The outgoing editor finishes using its original binding.
        coordinator.installTextBinding($text)
        let versionBeforeConfiguration = nsView.textVersion
        configure(nsView)
        let changedDocument = nsView.isChangingDocumentTab
        // Configuration can synchronously publish a cell edit. A SwiftUI
        // binding read during this update can still return its old snapshot.
        // Let the next update reconcile the model without replaying that text
        // as an external replacement and clearing the native undo history.
        if changedDocument || nsView.textVersion == versionBeforeConfiguration {
            nsView.updateTextDeferringRender(coordinator.currentText, relocatingFrom: previousURL)
        }
        nsView.discardClosedDocumentSessions(keeping: openDocumentSessionIDs)
        if changedDocument { coordinator.publishSelectionAfterDocumentChange(in: nsView) }
        nsView.scheduleWorkspaceReveal(workspaceReveal)
        nsView.updateNewDocumentFocusRequest(newDocumentFocusRequest)
    }

    func configure(_ view: MarkdownTextViewContainer) {
        view.documentPositions = documentPositions
        view.localImages.onFolderAccessNeeded = onImageFolderAccessNeeded
        view.localImages.openFolder = onOpenImageFolder
        view.documentURL = documentURL
        view.workspaceImageAccess = workspaceImageAccess
        view.preferredLineEnding = lineEnding
        view.renderSettings = renderSettings
        view.syntaxOptions = syntaxOptions
        view.applyBehaviorOptions(behaviorOptions)
        view.applyLayoutOptions(layoutOptions)
        applyContextAvailabilityCallbacks(to: view)
        view.openLocalDocumentLink = onOpenLocalDocumentLink
        view.folderLinks = folderLinks
    }
}
