import SwiftUI

/// The window among the other document windows: how it starts, what it leaves
/// for the next launch, and how a document moves to another window.
extension ContentView {
    func registerWindow() {
        documentWindow.host = hostingWindow
        documentWindow.actions = DocumentWindow.Actions(
            workspace: { workspace },
            session: windowSession,
            show: showDocument(id:destination:),
            offer: offerDocument(id:),
            receive: receiveDocument(_:position:),
            giveUp: giveUpDocument(id:),
            autoSave: autoSaveScheduler,
            follow: follow(_:), relink: relink(_:), lookForFileChanges: { checkForExternalFileChanges() }
        )
        let fileWork = documentWindows.fileWork
        autoSaveScheduler.isHeld = fileWork.holds
        autoSaveScheduler.didSettle = fileWork.performReadyWork
        documentWindows.register(documentWindow)
    }

    // MARK: Start

    func start(with request: DocumentWindowRequest) {
        switch request {
        case .empty:
            break
        case .newDocument:
            addDocument()
        case .files(let urls, let folder):
            showFolderOfOtherWindow(folder)
            if folder == nil {
                requestDocumentOpen(urls)
            } else {
                openFilesFromWorkspaceFolder(urls)
            }
        case .folder(let url):
            openWorkspaceFolder(at: url)
        case .document(let id, let folder):
            showFolderOfOtherWindow(folder)
            documentWindows.move(id, to: documentWindow)
        }
    }

    /// Links, images and searches keep working in the new window; its sidebar
    /// stays closed, because the window was opened for one document.
    private func showFolderOfOtherWindow(_ folder: WorkspaceFolder?) {
        guard let folder else { return }
        workspaceFolder = folder
        workspaceImageAccessRevision &+= 1
        startWatchingWorkspaceFolder(folder.url)
    }

    // MARK: Moving a document

    func openInNewWindow(sessionID: UUID) {
        guard workspace.documents.contains(where: { $0.sessionID == sessionID }) else { return }
        documentWindows.open(.document(sessionID, folder: workspaceFolder))
    }

    /// A file that is open already moves with its text; one that another
    /// window shows is brought forward there.
    func openInNewWindow(_ url: URL) {
        guard let owner = documentWindows.owner(of: url) else {
            documentWindows.open(.files([url], folder: workspaceFolder))
            return
        }
        if owner.window === documentWindow {
            openInNewWindow(sessionID: owner.session)
        } else {
            documentWindows.show(owner.session, in: owner.window)
        }
    }

    private func offerDocument(id: UUID) -> (document: MarkdownDocument, position: EditorDocumentPosition?)? {
        if workspace.activeDocumentID == id { finishEditingActiveTab() }
        guard let document = workspace.documents.first(where: { $0.sessionID == id }) else { return nil }
        // A crash before the other window has written its first draft must not lose the text.
        flushRecoveryDraft()
        return (document, documentWindow.positions.position(for: id))
    }

    private func receiveDocument(_ document: MarkdownDocument, position: EditorDocumentPosition?) {
        preserveCurrentTab()
        documentWindow.positions.restore(position, for: document.sessionID)
        workspace.addOrActivate(document)
        documentSessionState.markEnteredEditor()
        requestAutoSave(for: document)
        persistRecoveryDraft(for: document)
        checkForExternalFileChanges(sessionID: document.sessionID)
    }

    /// The draft on disk stays: its document lives on under the same session.
    private func giveUpDocument(id: UUID) {
        guard let index = workspace.documents.firstIndex(where: { $0.sessionID == id }) else { return }
        preserveCurrentTab()
        autoSaveScheduler.cancelPendingAutoSave(for: workspace.documents[index])
        externalChangeWarningState.clear(for: workspace.documents[index])
        workspace.close(at: index)
        showWelcomeWhenEmpty()
    }

    func showDocument(id: UUID, destination: WorkspaceDestination?) {
        activateDocument(id: id)
        reveal(destination, in: id)
    }

    func reveal(_ destination: WorkspaceDestination?, in id: UUID) {
        guard let destination else { return }
        workspaceReveals[id]?.cancel()
        workspaceReveals[id] = WorkspaceRevealRequest(sessionID: id, destination: destination)
    }

    /// Follows a file or a folder that this or another window renames or moves.
    private func follow(_ place: URL) -> FileFollower {
        if document.fileURL?.path(below: place) != nil { finishEditingActiveTab() }
        let documents = workspace.paths(below: place)
        let known = workspace.documents + workspace.recentlyClosedDocuments
        let session = documentWindow.returningSession?.paths(below: place)
        let folder = workspaceFolder.flatMap { folder in
            folder.url.path(below: place).map { (folder, path: $0) }
        }
        let followReads = documentOpenRequests.follow(place, resolvingFolder: workspaceFolderService.resolvedAccessURL)

        return FileFollower(
            documents: Array(documents.values),
            moves: { new in
                let files = known.compactMap { document -> FileMove? in
                    guard let old = document.fileURL, let path = documents[document.sessionID] else { return nil }
                    return FileMove(from: old, to: new.appendingPath(below: path))
                }
                let folders = folder.map { folder, path in
                    [folder.url, folder.bookmarkURL].map { FileMove(from: $0, to: new.appendingPath(below: path)) }
                }
                return files + (folders ?? [])
            },
            follow: { new, links in
                workspace.updateFileURLs(documents, movedTo: new, follow(links, in: documents))
                saveChanges(of: documents)
                if let session { documentWindow.returningSession?.update(session, movedTo: new) }
                if let (folder, path) = folder { showMovedFolder(folder, at: new.appendingPath(below: path)) }
                followReads(new)
            }
        )
    }

    /// Follows a change of links in documents that stay where they are.
    private func relink(_ links: MovedDocumentLinks) -> FileFollower {
        let documents = workspace.paths(below: links.folder).filter { links.concerns($0.value) }
        if documents[document.sessionID] != nil { finishEditingActiveTab() }
        return FileFollower(documents: Array(documents.values), moves: { _ in [] }, follow: { _, links in
            workspace.update(documents, follow(links, in: documents))
            saveChanges(of: documents)
        })
    }

    /// What to do in each of these documents. The one in front keeps its caret and its undo history.
    private func follow(
        _ links: MovedDocumentLinks, in documents: [UUID: String]
    ) -> (inout MarkdownDocument, _ path: String) -> Void {
        let before = document
        guard let path = documents[before.sessionID] else { return links.follow }
        var after = before
        links.follow(&after, at: path)
        _ = documentWindow.positions.editor?.updateLinks(from: before.text, to: after.text, in: before.sessionID)
        return { document, path in
            if document.sessionID == before.sessionID { document.text = before.text }
            links.follow(&document, at: path)
        }
    }

    private func saveChanges(of documents: [UUID: String]) {
        for document in workspace.documents where documents[document.sessionID] != nil {
            requestAutoSave(for: document)
            persistRecoveryDraft(for: document)
        }
    }

    private func showMovedFolder(_ folder: WorkspaceFolder, at url: URL) {
        let moved = workspaceFolderService.folder(folder, movedTo: url)
        documentWindow.movedLinks.finish()
        workspaceFolder = moved
        workspaceImageAccessRevision &+= 1
        startWatchingWorkspaceFolder(moved.url)
        refreshWorkspaceFolder()
    }

    /// After its last document an empty window offers what to open next.
    func showWelcomeWhenEmpty() {
        if workspace.isLoneEmptyDefault { documentSessionState = DocumentSessionState() }
    }

    // MARK: Session

    /// The parts of a session that a person changes with one action. The caret
    /// and the scroll position are read when the window loses focus or closes.
    struct WindowSessionContent: Equatable {
        let files: [URL?]
        let active: UUID
        let folder: URL?
        let isSidebarVisible: Bool
    }

    var windowSessionContent: WindowSessionContent {
        WindowSessionContent(
            files: workspace.documents.map(\.fileURL), active: workspace.activeDocumentID,
            folder: workspaceFolder?.bookmarkURL, isSidebarVisible: sideColumns.wantsSidebar
        )
    }

    private func windowSession() -> WindowSession {
        if let returning = documentWindow.returningSession { return returning }
        var session = WindowSession(
            workspace: workspace, positions: documentWindow.positions,
            folderPath: workspaceFolder?.bookmarkURL.standardizedFileURL.path,
            isSidebarVisible: sideColumns.wantsSidebar
        )
        session.add(&documentWindow.unreachable)
        return session
    }

    /// Reads the files together, so that the window fills in one step. A file
    /// that is gone or open by now is left out, and one on a disk that is not
    /// connected waits for the next launch.
    func reopenDocuments(of session: WindowSession) {
        documentWindow.returningSession = session
        sideColumns.wantsSidebar = session.isSidebarVisible
        hidesSidebarByChoice = !session.isSidebarVisible
        documentWindow.unreachable = WindowSession(
            tabs: session.tabs.filter(\.url.isOnDisconnectedDisk),
            folderPath: session.folderPath.flatMap { URL(fileURLWithPath: $0).isOnDisconnectedDisk ? $0 : nil }
        )
        let urls = session.tabs.map(\.url)
        documentOpenRequests.open(urls) { results, _ in
            let byRequest = Dictionary(results.compactMap { result in
                result.requestedURL.map { ($0, result) }
            }, uniquingKeysWith: { first, _ in first })
            // A Finder request can have won a tab in this window or another
            // one while the files were being read. Snapshot on the first success.
            lazy var paths = documentWindows.openDocumentPaths()
            var reopened: [MarkdownDocument] = []
            var active: UUID?
            for (index, tab) in session.tabs.enumerated() {
                guard let document = byRequest[urls[index]]?.document, let url = document.fileURL else { continue }
                // Two tabs can name one file by now, if it was moved in the Finder.
                let same = paths.register(document.sessionID, at: url)
                if index == session.activeTab { active = same ?? document.sessionID }
                guard same == nil else { continue }
                documentWindow.positions.restore(tab.position, for: document.sessionID)
                reopened.append(document)
            }
            if !reopened.isEmpty {
                // A file from the Finder that is still being read comes in front of them later.
                let isUntouched = workspace.isLoneEmptyDefault && !documentSessionState.hasEnteredEditor
                    && !hasPendingEditorInput
                workspace.addReopened(reopened, active: active, replacingPlaceholder: isUntouched)
                if isUntouched { documentWindow.reopenedDocument = workspace.activeDocumentID }
                documentSessionState.markEnteredEditor()
                externalChangeWarningState.update(for: workspace.activeDocument)
            }
            alertState.reportDocumentOpenErrors(results.compactMap { result in
                guard let alert = result.alert, let url = result.requestedURL,
                      FileManager.default.fileExists(atPath: url.path) else { return nil }
                return alert
            })
        }
    }
}
