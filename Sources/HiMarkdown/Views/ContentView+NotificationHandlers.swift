import AppKit
import SwiftUI

extension ContentView {
    /// Applies the document/tab/export notification observers to `content`.
    ///
    /// Extracted from `body` into its own function so each is type-checked
    /// independently — the combined `onReceive` chain plus the split view and
    /// lifecycle modifiers in one expression exceeds the Swift type-checker's
    /// comfortable bound.
    func applyingNotificationHandlers(_ content: some View) -> some View {
        applyingSaveNotificationHandlers(applyingOpenNotificationHandlers(applyingTabNotificationHandlers(content)))
            .onChange(of: alertState.isPresented) { _, isPresented in
                if !isPresented { alertState.presentPendingOpenErrors() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .hiMarkdownTableCellDirtyStateChanged)) { note in
                guard hostingWindow.isFromHostedWindow(note),
                      let field = note.object as? MarkdownTableCellField else { return }
                pendingTableCellChanges = field.hasPendingChanges
            }
    }

    /// Settings or another utility window can be in front of the window that
    /// takes a command.
    private func bringForwardIfBehind() {
        guard let window = hostingWindow.window, !window.isKeyWindow else { return }
        documentWindows.bringForward(documentWindow)
    }

    func activateDocument(id: UUID) {
        documentOpenRequests.preserveCurrentTab()
        guard workspace.activeDocumentID != id else { return }
        linkedHeading?.cancel()
        newDocumentFocusRequest?.invalidate()
        finishEditingActiveTab()
        workspace.setActive(id: id)
        checkForExternalFileChanges(sessionID: id)
    }

    func addDocument(_ newDocument: MarkdownDocument = .empty) {
        documentOpenRequests.preserveCurrentTab()
        finishEditingActiveTab()
        if workspace.isLoneEmptyDefault, documentSessionState.shouldShowWelcome(for: document) {
            // Nobody has seen the document behind Welcome.
            workspace = MarkdownDocumentWorkspace(
                initial: newDocument, recentlyClosed: workspace.recentlyClosedDocuments
            )
        } else {
            workspace.addNew(newDocument)
        }
        newDocumentFocusRequest?.invalidate()
        let activeWorkspace = $workspace
        newDocumentFocusRequest = MarkdownNewDocumentFocusRequest(sessionID: newDocument.sessionID) {
            activeWorkspace.wrappedValue.activeDocumentID
        }
        documentSessionState.markEnteredEditor()
        autoShowSidebarIfMultipleDocuments()
    }

    /// Tab lifecycle and switching observers.
    private func applyingTabNotificationHandlers(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .newHiMarkdownDocument)) { _ in
                guard hostingWindow.isExternalOpenTarget else { return }
                // Multi-tab workspace: a new document always opens in a fresh tab
                // alongside whatever the user already has open. No replace prompt.
                bringForwardIfBehind()
                addDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .openHiMarkdownDocumentInNewWindow)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                openInNewWindow(sessionID: workspace.activeDocumentID)
            }
            .onReceive(NotificationCenter.default.publisher(for: .newHiMarkdownDocumentFromSelection)) { notification in
                guard hostingWindow.isExternalOpenTarget else { return }
                guard let text = notification.object as? String else { return }
                PendingServicesText.shared.remove(text)
                createDocument(fromServicesText: text)
            }
            .onReceive(NotificationCenter.default.publisher(for: .closeHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                closeDocument(at: workspace.activeIndex)
            }
            .onReceive(NotificationCenter.default.publisher(for: .reopenClosedHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                reopenLastClosedDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .switchToPreviousHiMarkdownTab)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                guard workspace.documents.count > 1 else { return }
                let prev = (workspace.activeIndex + workspace.documents.count - 1) % workspace.documents.count
                activateDocument(id: workspace.documents[prev].sessionID)
            }
            .onReceive(NotificationCenter.default.publisher(for: .switchToNextHiMarkdownTab)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                guard workspace.documents.count > 1 else { return }
                let next = (workspace.activeIndex + 1) % workspace.documents.count
                activateDocument(id: workspace.documents[next].sessionID)
            }
    }

    /// Observers that open documents, folders and links, and that search the folder.
    private func applyingOpenNotificationHandlers(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .openHiMarkdownDocument)) { _ in
                guard hostingWindow.isExternalOpenTarget else { return }
                openDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .openHiMarkdownFolder)) { notification in
                guard hostingWindow.isExternalOpenTarget else { return }
                if let url = notification.object as? URL {
                    openWorkspaceFolder(at: url)
                } else {
                    openWorkspaceFolder()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showHiMarkdownQuickOpen)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                // Quick Open browses the workspace folder; ignore when none is open.
                if workspaceFolder != nil { quickOpenPresented = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showHiMarkdownFindInFolder)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                if workspaceFolder != nil {
                    findInFolderInitialQuery = ""
                    findInFolderPresented = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .searchHiMarkdownFolderForTag)) { note in
                guard hostingWindow.isCommandTargetWindow else { return }
                guard workspaceFolder != nil, let tag = note.object as? String else { return }
                findInFolderInitialQuery = tag
                findInFolderPresented = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .openHiMarkdownFileURL)) { notification in
                guard hostingWindow.isExternalOpenTarget else { return }
                guard let url = notification.object as? URL else { return }
                bringForwardIfBehind()
                requestDocumentOpen([url])
            }
            .onReceive(NotificationCenter.default.publisher(for: .openHiMarkdownExternalFiles)) { notification in
                guard hostingWindow.isExternalOpenTarget,
                      let pending = notification.object as? PendingExternalOpenURLs else { return }
                requestDocumentOpen(pending.drain())
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                guard let window = hostingWindow.window, notification.object as? NSWindow === window else { return }
                requestDocumentOpen(PendingExternalOpenURLs.shared.drain())
            }
            .onReceive(NotificationCenter.default.publisher(for: .openHiMarkdownWikilink)) { notification in
                guard hostingWindow.isCommandTargetWindow else { return }
                guard let url = notification.object as? URL else { return }
                openWikilinkTarget(url)
            }
    }

    /// Save, rename, encoding and export observers.
    private func applyingSaveNotificationHandlers(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .saveHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                saveCurrentDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .saveHiMarkdownDocumentAs)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                saveDocumentAs()
            }
            .onReceive(NotificationCenter.default.publisher(for: .saveAllHiMarkdownDocuments)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                saveAllDocuments()
            }
            .onReceive(NotificationCenter.default.publisher(for: .revertHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                revertDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .renameHiMarkdownDocument)) { notification in
                // The title-bar accessory carries its own window: route the
                // rename to that window's document only, so a second open
                // window ignores a rename meant for another.
                let postingWindow = notification.userInfo?[RenameNotificationKey.window] as? NSWindow
                guard hostingWindow.window == nil || hostingWindow.window === postingWindow else { return }
                guard let newName = notification.object as? String else { return }
                renameActiveDocument(to: newName)
            }
            .onReceive(NotificationCenter.default.publisher(for: .reopenHiMarkdownWithEncoding)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                reopenActiveDocumentWithChosenEncoding()
            }
            .onReceive(NotificationCenter.default.publisher(for: .showHiMarkdownExportError)) { notification in
                guard let exportError = HiMarkdownExportErrorNotification.delivered(
                    notification,
                    to: hostingWindow.window
                ) else { return }
                alertState.present(.exportError(exportError))
            }
    }
}
