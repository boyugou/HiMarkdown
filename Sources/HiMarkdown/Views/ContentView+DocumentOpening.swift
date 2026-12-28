import SwiftUI

extension ContentView {
    /// Opens files in tabs of this window. One that another window has open
    /// stays there; it comes forward if it is the one asked for last.
    func requestDocumentOpen(_ urls: [URL]) {
        guard let last = urls.last else { return }
        let here = urls.filter { ownerInOtherWindow(of: $0) == nil }
        let initial = workspace
        documentOpenRequests.open(here) { results, mayActivate in
            // An untouched window has nothing that the file could push aside.
            let activate = mayActivate && (hostingWindow.isExternalOpenTarget || initial.isLoneEmptyDefault)
                && (isUnchanged(since: initial) || showsOnlyReturnedDocuments(since: initial))
                && !pendingTableCellChanges
            if activate, results.contains(where: { $0.document != nil }) { finishEditingActiveTab() }

            var appliedFile = false
            for result in results {
                guard let opened = result.document else { continue }
                // Another window can have opened the file while it was being read.
                if let owner = opened.fileURL.flatMap(ownerInOtherWindow) {
                    if mayActivate,
                       result.requestedURL == last { documentWindows.show(owner.session, in: owner.window) }
                    continue
                }
                guard workspace.applyDocumentOpen(opened, startedFrom: initial, activate: activate) else { continue }
                appliedFile = true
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
                    externalChangeWarningState.update(for: workspace.activeDocument)
                    checkForExternalFileChanges(sessionID: workspace.activeDocumentID)
                }
            }
            alertState.reportDocumentOpenErrors(results.compactMap(\.alert))
        }
        if let owner = ownerInOtherWindow(of: last) {
            documentOpenRequests.preserveCurrentTab()
            documentWindows.show(owner.session, in: owner.window)
        }
    }

    private func isUnchanged(since initial: MarkdownDocumentWorkspace) -> Bool {
        workspace.activeDocumentID == initial.activeDocumentID
            && workspace.activeDocument.text.isLiterallyEqual(to: initial.activeDocument.text)
    }

    /// The tabs of the last run took the place of the empty document while the
    /// file was being read, and nobody has used the window yet.
    private func showsOnlyReturnedDocuments(since initial: MarkdownDocumentWorkspace) -> Bool {
        initial.isLoneEmptyDefault && workspace.activeDocumentID == documentWindow.reopenedDocument
            && !workspace.activeDocument.isDirty
    }

    func ownerInOtherWindow(of url: URL) -> (window: DocumentWindow, session: UUID)? {
        documentWindows.owner(of: url).flatMap { $0.window === documentWindow ? nil : $0 }
    }
}
