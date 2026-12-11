import SwiftUI

extension ContentView {
    func requestDocumentOpen(_ urls: [URL]) {
        let initial = workspace
        documentOpenRequests.open(urls) { results, mayActivate in
            let activate = mayActivate && hostingWindow.isExternalOpenTarget
                && workspace.activeDocumentID == initial.activeDocumentID
                && workspace.activeDocument.text.isLiterallyEqual(to: initial.activeDocument.text)
                && !pendingTableCellChanges
            if activate, results.contains(where: { $0.document != nil }) { finishEditingActiveTab() }

            var appliedFile = false
            for result in results {
                guard let opened = result.document,
                      workspace.applyDocumentOpen(opened, startedFrom: initial, activate: activate) else { continue }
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
    }
}
