import SwiftUI

extension ContentView {
    /// Opens files in tabs of this window. One that another window has open
    /// stays there; it comes forward if it is the one asked for last.
    @discardableResult
    func requestDocumentOpen(
        _ urls: [URL], workspaceRead: DocumentOpenRequests.WorkspaceRead? = nil,
        destination: WorkspaceDestination? = nil, focusIf: (@MainActor () -> Bool)? = nil,
        onReadFinished: (@MainActor () -> Void)? = nil
    ) -> DocumentOpenRequests.Cancel? {
        guard let last = urls.last else { return nil }
        var lastOwner: (window: DocumentWindow, session: UUID)?
        let here = urls.filter { url in
            guard let owner = documentWindows.owner(of: url) else { return true }
            // An explicit re-open in Finder can refresh a clean tab. Navigating
            // through the folder or a link always uses the tab's live buffer.
            if owner.window === documentWindow, workspaceRead == nil { return true }
            if url == last { lastOwner = owner }
            return false
        }
        // A Command-click in an inactive window follows the link there
        // without bringing that window forward.
        let localBackgroundOpen = workspaceRead != nil && !hostingWindow.isExternalOpenTarget
        let initial = workspace
        let cancel = documentOpenRequests.open(here, workspace: workspaceRead) { results, mayActivate in
            // An untouched window has nothing that the file could push aside.
            let isTarget = hostingWindow.isExternalOpenTarget
            let activate = mayActivate && (isTarget || initial.isLoneEmptyDefault || localBackgroundOpen)
                && (isUnchanged(since: initial) || (initial.isLoneEmptyDefault && isShowingUntouchedRestoredTab))
                && !hasPendingEditorInput && (focusIf?() ?? true)
            if activate, results.contains(where: { $0.document != nil }) { finishEditingActiveTab() }

            var appliedFile = false
            for result in results {
                guard let opened = result.document else { continue }
                // Another window can have opened the file while it was being read.
                if let owner = opened.fileURL.flatMap(ownerInOtherWindow) {
                    // Even an empty window can no longer redirect a request
                    // once the user has begun working in another window.
                    if activate, isTarget, result.requestedURL == last {
                        documentWindows.show(owner.session, in: owner.window, destination: destination)
                    }
                    continue
                }
                guard workspace.applyDocumentOpen(opened, startedFrom: initial, activate: activate) else { continue }
                appliedFile = true
                if result.requestedURL == last {
                    // A new background tab still owes its reader a jump on
                    // first visit. Never move the caret in the current draft.
                    reveal(destination, in: activate ? workspace.activeDocumentID : opened.sessionID)
                }
                if let recent = result.recentLocation {
                    RecentDocumentsStore.shared.recordResolvedPath(recent.normalizedPath, promote: activate)
                    if activate {
                        SecurityScopedFileAccess().withAccess(to: recent.accessURL) {
                            RecentDocumentRegistry().remember(recent.accessURL)
                        }
                    }
                }
            }
            if appliedFile {
                documentSessionState.markEnteredEditor()
                autoShowSidebarIfMultipleDocuments()
                if activate {
                    if focusIf != nil { requestEditorFocus() }
                    externalChangeWarningState.update(for: workspace.activeDocument)
                    checkForExternalFileChanges(sessionID: workspace.activeDocumentID)
                }
            }
            onReadFinished?()
            alertState.reportDocumentOpenErrors(results.compactMap(\.alert))
        }
        guard let lastOwner else { return cancel }
        if lastOwner.window === documentWindow {
            showDocument(id: lastOwner.session, destination: destination)
            if focusIf?() == true { requestEditorFocus() }
        } else {
            preserveCurrentTab()
            documentWindows.show(lastOwner.session, in: lastOwner.window, destination: destination)
        }
        return cancel
    }

    private func isUnchanged(since initial: MarkdownDocumentWorkspace) -> Bool {
        workspace.activeDocumentID == initial.activeDocumentID
            && workspace.activeDocument.text.isLiterallyEqual(to: initial.activeDocument.text)
    }

    func ownerInOtherWindow(of url: URL) -> (window: DocumentWindow, session: UUID)? {
        documentWindows.owner(of: url).flatMap { $0.window === documentWindow ? nil : $0 }
    }
}
