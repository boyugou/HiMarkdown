import AppKit
import SwiftUI

extension ContentView {
    func withWorkspaceSidebar<Detail: View>(@ViewBuilder detail: () -> Detail) -> some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            SidebarView(workspace: workspace, folder: workspaceFolder, undo: folderUndo, actions: sidebarActions)
                .onGeometryChange(for: CGFloat.self, of: \.size.width) {
                    sideColumns.measured(.sidebar, width: $0)
                }
                // The split view reads this only from the outermost modifier.
                .navigationSplitViewColumnWidth(min: SideColumns.minimumSidebarWidth, ideal: 240, max: 320)
        } detail: {
            detail()
        }
        .onChange(of: sideColumns.wantsSidebar) { _, isWanted in
            if let folder = workspaceFolder {
                workspaceFolderService.rememberSidebarVisibility(isWanted, for: folder.bookmarkURL)
            }
        }
    }

    private var sidebarActions: SidebarActions {
        SidebarActions(
            showDocument: activateDocument(id:),
            closeDocument: { id in
                if let index = workspace.documents
                    .firstIndex(where: { $0.sessionID == id }) { closeDocument(at: index) }
            },
            openDocumentInNewWindow: openInNewWindow(sessionID:),
            newDocument: { addDocument() },
            openFiles: { $0.forEach(openFileFromWorkspaceFolder) },
            openFileInNewWindow: { openInNewWindow($0) },
            newFile: newFileInWorkspaceFolder,
            newFolder: newFolderInWorkspaceFolder,
            rename: renameWorkspaceFile,
            duplicate: duplicateWorkspaceFile,
            move: moveWorkspaceFiles(_:into:),
            undo: { undoInSidebar(.undo) },
            redo: { undoInSidebar(.redo) },
            moveToTrash: moveWorkspaceFileToTrash,
            revealInFinder: revealInFinder,
            copyPath: copyPathToPasteboard,
            openFolder: openWorkspaceFolder,
            openRecentFolder: { openWorkspaceFolder(at: $0) },
            closeFolder: closeWorkspaceFolder,
            sortChanged: refreshWorkspaceFolder,
            focusEditor: {
                guard let editor = documentWindow.positions.editor?.textView else { return }
                editor.window?.makeFirstResponder(editor)
            }
        )
    }

    /// Prompts for a folder and shows its Markdown file tree in the sidebar.
    func openWorkspaceFolder() {
        guard let url = openDocumentPanelPresenter.selectedFolderURL() else { return }
        openWorkspaceFolder(at: url)
    }

    func openFolderForLocalImages(_ directory: URL) {
        guard let url = openDocumentPanelPresenter.selectedFolderURL(startingAt: directory) else { return }
        do {
            try SecurityScopedBookmarkStore().remember(url)
            workspaceImageAccessRevision &+= 1
        } catch {
            alertState.present(.documentError(error.localizedDescription))
        }
    }

    /// Opens a specific folder URL (e.g. a Recent Folders pick), recording it in
    /// the recents store. Sandboxed access relies on the security-scoped
    /// bookmark minted when the folder was first opened via the panel, so only
    /// previously-opened folders (which is all the recents list contains) open
    /// successfully here.
    func openWorkspaceFolder(at url: URL) {
        workspaceFolderRefreshGeneration.value &+= 1
        folderUndo.forgetAll()
        let folder = workspaceFolderService.open(url)
        workspaceFolder = folder
        workspaceImageAccessRevision &+= 1
        startWatchingWorkspaceFolder(folder.url)
        revealSidebar()
        // Record AFTER the open: a recents pick whose folder is gone (or
        // whose bookmark no longer grants access) must not re-record itself
        // at the top of the list.
        let accessible = workspaceFolderService.withFolderAccess(folder) {
            FileManager.default.isReadableFile(atPath: folder.url.path)
        }
        if accessible {
            RecentFoldersStore.shared.record(url)
        }
    }

    /// Starts watching `folderURL` so files added or removed outside the app
    /// (e.g. in Finder) refresh the tree without reopening the folder.
    func startWatchingWorkspaceFolder(_ folderURL: URL) {
        workspaceFolderWatcher.start(url: folderURL) {
            refreshWorkspaceFolder()
            checkForExternalFileChanges()
        }
    }

    /// Opens a file selected in the folder browser. The open runs while holding
    /// the folder's security scope so a sandboxed read of a file reached only
    /// through the folder bookmark succeeds (and a per-file bookmark is minted
    /// for future independent saves).
    func openFileFromWorkspaceFolder(_ fileURL: URL) {
        guard let folder = workspaceFolder else {
            openDocument(at: fileURL)
            return
        }
        _ = workspaceFolderService.withFolderAccess(folder) {
            openDocument(at: fileURL)
        }
    }

    /// Closes the browsed folder and stops restoring it on next launch.
    func closeWorkspaceFolder() {
        workspaceFolderRefreshGeneration.value &+= 1
        folderUndo.forgetAll()
        workspaceFolderWatcher.stop()
        if let folder = workspaceFolder {
            workspaceFolderService.closeFolder(folder.bookmarkURL)
        }
        workspaceFolder = nil
    }

    /// Rebuilds the open folder's tree (e.g. after saving a new file into it, or
    /// when FSEvents reports an external change). A no-op when no folder is open.
    ///
    /// The recursive directory walk runs off the main actor: this fires on every
    /// debounced FSEvents change (including the app's own autosave into the
    /// watched folder) and on every browser mutation, so a synchronous walk of a
    /// large or deep workspace would stall the UI repeatedly. Inputs are gathered
    /// on the main actor (mirroring ``searchWorkspaceFolder``); the result is
    /// applied back on the main actor only if the same folder is still open (the
    /// user may have switched or closed it while the walk ran).
    func refreshWorkspaceFolder() {
        guard let folder = workspaceFolder else { return }
        let folderURL = folder.url
        let accessURL = folder.url
        let sort = WorkspaceFolderSort.current
        // Generation token: a save-triggered refresh and the FSEvents
        // debounce can overlap, and both walks pass the same-folder guard.
        // Without the token whichever walk FINISHES last wins — possibly the
        // older snapshot, leaving a deleted/renamed file in the sidebar until
        // the next event. Last-STARTED wins instead.
        workspaceFolderRefreshGeneration.value &+= 1
        let generation = workspaceFolderRefreshGeneration.value
        Task {
            let nodes = await Task.detached(priority: .userInitiated) {
                WorkspaceFolderService.buildTree(accessURL: accessURL, sort: sort)
            }.value
            guard workspaceFolder?.url == folderURL,
                  workspaceFolderRefreshGeneration.value == generation else { return }
            workspaceFolder?.nodes = nodes
        }
    }

    /// Creates a new Markdown file in `directory` (under the folder's security
    /// scope), refreshes the tree, and opens the new file for editing.
    func newFileInWorkspaceFolder(in directory: URL) {
        guard let folder = workspaceFolder else { return }
        do {
            let url = try workspaceFolderService.withFolderAccess(folder) {
                try WorkspaceFileCreation.createMarkdownFile(in: directory, isTaken: { documentWindows.isTaken($0) })
            }
            refreshWorkspaceFolder()
            openFileFromWorkspaceFolder(url)
        } catch {
            presentFileOperationFailure(.createFile, url: directory, error: error)
        }
    }

    /// Asks for a new name of a file or a folder.
    func renameWorkspaceFile(_ url: URL) {
        guard let name = prompts.newName(url.lastPathComponent) else { return }
        do {
            let new = try WorkspaceFileMutation.renamedURL(url, to: name)
            relocateWorkspaceFile(.init(from: url, to: new, isRename: true))
        } catch {
            presentFileOperationFailure(.rename, url: url, error: error)
        }
    }

    /// Moves files that were dragged onto a folder of the sidebar.
    func moveWorkspaceFiles(_ urls: [URL], into directory: URL) {
        for url in urls {
            let destination = directory.appendingPathComponent(url.lastPathComponent)
            guard !destination.isSameDocument(as: url) else { continue }
            relocateWorkspaceFile(.init(from: url, to: destination, isRename: false))
        }
    }

    private var folderUndo: SidebarUndo { documentWindow.folderUndo }

    private func undoInSidebar(_ command: SidebarUndo.Command) {
        if let change = folderUndo.take(command) { relocateWorkspaceFile(change, for: command) }
    }

    /// Gives a file or a folder another place in the open folder. A file is
    /// easily dragged by accident, so the sidebar can undo that.
    private func relocateWorkspaceFile(_ change: SidebarUndo.Change, for command: SidebarUndo.Command = .change) {
        guard let folder = workspaceFolder,
              change.to.standardizedFileURL != change.from.standardizedFileURL else { return }
        documentWindows.relocate(change.from, returning: change.texts, { relocation in
            guard !relocation.isTaken(change.to) else {
                throw WorkspaceFileMutation.MutationError.destinationExists(change.to)
            }
            try workspaceFolderService.withFolderAccess(folder) {
                try WorkspaceFileMutation.move(change.from, to: change.to)
                // The move can have waited for a document to be written.
                guard workspaceFolder?.url == folder.url else {
                    _ = relocation.finish(change.to)
                    return
                }
                folderUndo.make(change, for: command) { relocation.finish(change.to) }
            }
            refreshWorkspaceFolder()
        }, failed: {
            folderUndo.giveUp(change)
            presentFileOperationFailure(change.isRename ? .rename : .move, url: change.from, error: $0)
        })
    }

    /// Duplicates a file or folder (`name copy.ext`) under the folder's
    /// security scope and refreshes the tree.
    func duplicateWorkspaceFile(_ url: URL) {
        guard let folder = workspaceFolder else { return }
        do {
            _ = try workspaceFolderService.withFolderAccess(folder) {
                try WorkspaceFileMutation.duplicate(url, isTaken: { documentWindows.isTaken($0) })
            }
            refreshWorkspaceFolder()
        } catch {
            presentFileOperationFailure(.duplicate, url: url, error: error)
        }
    }

    /// Moves a file or folder to the Trash after confirmation, then refreshes
    /// the tree. An open tab keeps its in-memory content (no data loss).
    func moveWorkspaceFileToTrash(_ url: URL) {
        guard let folder = workspaceFolder, prompts.movesToTrash(url) else { return }
        documentWindows.changeFiles(at: url, {
            _ = try workspaceFolderService.withFolderAccess(folder) {
                try WorkspaceFileMutation.moveToTrash(url)
            }
            documentWindows.forgetMoves(at: url)
            refreshWorkspaceFolder()
        }, failed: { presentFileOperationFailure(.moveToTrash, url: url, error: $0) })
    }

    /// Creates a new subfolder in `directory` containing a starter Markdown
    /// file, then opens that file. The starter file is created because the tree
    /// prunes directories with no Markdown beneath them — a brand-new empty
    /// folder would otherwise be invisible — and it gives the user somewhere to
    /// start writing immediately.
    func newFolderInWorkspaceFolder(in directory: URL) {
        guard let folder = workspaceFolder else { return }
        do {
            let fileURL = try workspaceFolderService.withFolderAccess(folder) { () -> URL in
                let newFolder = try WorkspaceFileMutation.createFolder(
                    in: directory, isTaken: { documentWindows.isTaken($0) }
                )
                return try WorkspaceFileCreation.createMarkdownFile(in: newFolder)
            }
            refreshWorkspaceFolder()
            openFileFromWorkspaceFolder(fileURL)
        } catch {
            presentFileOperationFailure(.createFolder, url: directory, error: error)
        }
    }

    /// Reveals a file or folder in Finder.
    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Copies a file or folder's path to the system pasteboard.
    func copyPathToPasteboard(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url.path, forType: .string)
    }

    /// Gathers the inputs a folder content search needs, on the main actor:
    /// the bookmark-resolved access URL, the flattened file set, and the
    /// in-memory text of every open document (so unsaved edits are searched
    /// instead of the stale bytes on disk). `nil` when no folder is open.
    ///
    /// Cheap and main-actor-only; the heavy disk read and matching run off-main
    /// from the resulting `Sendable` bundle (see ``searchWorkspaceFolder(_:)``).
    func workspaceSearchInput() -> WorkspaceSearchInput? {
        guard let folder = workspaceFolder else { return nil }
        let files = WorkspaceQuickOpen.flattenFiles(folder.nodes).map(\.url)
        var openTexts: [String: String] = [:]
        for doc in workspace.documents {
            if let path = doc.fileURL?.standardizedFileURL.path { openTexts[path] = doc.text }
        }
        return WorkspaceSearchInput(
            accessURL: folder.url,
            files: files,
            openTexts: openTexts
        )
    }

    /// Searches the contents of the open folder's files for `query`. Gathers
    /// inputs on the main actor, then runs the disk read (under the folder's
    /// security scope) and matching off the main actor so the UI stays
    /// responsive on large folders. Empty when no folder is open.
    func searchWorkspaceFolder(_ query: String, options: WorkspaceSearchOptions) async -> [WorkspaceSearchFileResult] {
        guard let input = workspaceSearchInput() else { return [] }
        let worker = Task.detached(priority: .userInitiated) {
            WorkspaceSearch.search(query: query, input: input, options: options)
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    /// Opens the file containing a search match and scrolls the editor to the
    /// hit. The target range is queued in `WorkspaceRevealStore` before opening,
    /// which the editor consumes deterministically when it sets up for a freshly
    /// opened or newly activated file. A `.consumeHiMarkdownPendingReveal` post
    /// covers the case where the match is in the already-active document (no
    /// view rebuild occurs, so the editor setup path would not consume the
    /// store); the store keeps the reveal one-shot whichever path fires first.
    func openWorkspaceSearchMatch(_ match: WorkspaceSearchMatch) {
        findInFolderPresented = false
        WorkspaceRevealStore.shared.request(match.documentRange, for: match.fileURL)
        openFileFromWorkspaceFolder(match.fileURL)
        NotificationCenter.default.post(name: .consumeHiMarkdownPendingReveal, object: nil)
    }

    /// Opens the file a `[[wikilink]]` points to. When the target is inside the
    /// open workspace folder it is created if missing (an empty note) under the
    /// folder's security scope and the tree is refreshed — the note-taking
    /// "click a link to make the page" behavior. Outside any open folder the
    /// target is opened only if it already exists.
    func openWikilinkTarget(_ url: URL) {
        if !FileManager.default.fileExists(atPath: url.path), let owner = documentWindows.owner(of: url) {
            // The tab has the only copy of the text. A new file would replace it.
            documentWindows.show(owner.session, in: owner.window)
        } else if let folder = workspaceFolder,
                  MarkdownWikilinkResolver.path(
                      url.standardizedFileURL.path,
                      isWithin: folder.url.standardizedFileURL.path
                  ) {
            let created = workspaceFolderService.withFolderAccess(folder) { () -> Bool in
                guard !FileManager.default.fileExists(atPath: url.path) else { return false }
                return (try? Data().write(to: url)) != nil
            }
            if created { refreshWorkspaceFolder() }
            openFileFromWorkspaceFolder(url)
        } else if FileManager.default.fileExists(atPath: url.path) {
            openDocument(at: url)
        }
    }

    /// Re-opens the workspace folder browsed in the previous session, if its
    /// security-scoped bookmark still resolves. Silent when none was stored.
    func restoreWorkspaceFolderIfAvailable() async {
        if let workspaceFolder {
            startWatchingWorkspaceFolder(workspaceFolder.url)
            return
        }
        let generation = workspaceFolderRefreshGeneration.value
        guard let restored = await workspaceFolderService.restoreLastFolder(isCurrent: {
            workspaceFolder == nil && workspaceFolderRefreshGeneration.value == generation
        }) else { return }
        workspaceFolder = restored
        sideColumns.wantsSidebar = workspaceFolderService.isLastFolderSidebarVisible
        startWatchingWorkspaceFolder(restored.url)
    }

    /// Shows the folder a returning window had.
    func restoreWorkspaceFolder(at url: URL) async {
        let generation = workspaceFolderRefreshGeneration.value
        guard let restored = await workspaceFolderService.restoreFolder(at: url),
              workspaceFolder == nil, workspaceFolderRefreshGeneration.value == generation else { return }
        workspaceFolder = restored
        workspaceImageAccessRevision &+= 1
        startWatchingWorkspaceFolder(restored.url)
    }
}
