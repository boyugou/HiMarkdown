import AppKit
import SwiftUI

extension ContentView {
    func withWorkspaceSidebar<Detail: View>(@ViewBuilder detail: () -> Detail) -> some View {
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            SidebarView(
                workspace: workspace,
                onSelectDocument: activateDocument(id:),
                onAddDocument: { addDocument() },
                onCloseDocument: closeDocument(at:),
                onOpenDocumentInNewWindow: openInNewWindow(sessionID:),
                workspaceFolder: workspaceFolder,
                onOpenFolder: openWorkspaceFolder,
                onCloseFolder: closeWorkspaceFolder,
                onOpenFile: openFileFromWorkspaceFolder,
                onOpenFileInNewWindow: { openInNewWindow($0) },
                onNewFile: newFileInWorkspaceFolder,
                onNewFolder: newFolderInWorkspaceFolder,
                onRevealInFinder: revealInFinder,
                onCopyPath: copyPathToPasteboard,
                onRename: renameWorkspaceFile,
                onDuplicate: duplicateWorkspaceFile,
                onMoveToTrash: moveWorkspaceFileToTrash,
                onSortChanged: refreshWorkspaceFolder,
                onOpenFolderURL: { openWorkspaceFolder(at: $0) }
            )
        } detail: {
            detail()
        }
        .onChange(of: sidebarVisibility) { _, visibility in
            if let folder = workspaceFolder {
                workspaceFolderService.rememberSidebarVisibility(visibility != .detailOnly, for: folder.bookmarkURL)
            }
        }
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

    /// Renames a file or folder after prompting for a new name. Runs under the
    /// folder's security scope, re-points the open tabs to the new place, and
    /// refreshes the tree. Surfaces a modal error on failure (name taken, etc.).
    func renameWorkspaceFile(_ url: URL) {
        guard let folder = workspaceFolder,
              let newName = prompts.newName(url.lastPathComponent) else { return }
        documentWindows.relocate(url, { relocation in
            try workspaceFolderService.withFolderAccess(folder) {
                relocation.finish(try WorkspaceFileMutation.rename(url, to: newName, isTaken: relocation.isTaken))
            }
            refreshWorkspaceFolder()
        }, failed: { presentFileOperationFailure(.rename, url: url, error: $0) })
    }

    /// Renames the active document's file to `newName` from the window title
    /// bar's click-to-rename accessory. Reuses the same file-mutation and
    /// tab-re-point machinery the sidebar rename uses, choosing the security
    /// scope from how the document was opened:
    ///
    /// - **Folder-opened** (a folder is browsed in the sidebar): the folder's
    ///   scope covers the parent-directory write, exactly as
    ///   ``renameWorkspaceFile(_:)`` does.
    /// - **Standalone** (`workspaceFolder == nil`): the document's own per-file
    ///   security-scoped bookmark is held for the move, so a sandboxed rename of
    ///   a single opened file is not silently denied.
    ///
    /// A no-op when the active document has no file on disk yet (nothing to
    /// rename). Surfaces a modal error on failure (taken name, sandbox denial)
    /// rather than failing silently, then refreshes the folder tree when one is
    /// open.
    func renameActiveDocument(to newName: String) {
        guard let url = workspace.activeDocument.fileURL,
              !workspace.activeDocument.isAutosavedUntitled else { return }
        let scope: TitlebarRenameService.Scope
        if let folder = workspaceFolder {
            scope = .workspaceFolder(folder.url)
        } else {
            scope = .standaloneFile
        }
        documentWindows.relocate(url, { relocation in
            relocation.finish(try titlebarRenameService.rename(
                url, to: newName, scope: scope, isTaken: relocation.isTaken
            ))
            refreshWorkspaceFolder()
        }, failed: { presentFileOperationFailure(.rename, url: url, error: $0) })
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
        sidebarVisibility = workspaceFolderService.isLastFolderSidebarVisible ? .all : .detailOnly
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

    /// Reveals the workspace sidebar once a second document is open. Called from
    /// the new/open-document paths rather than a view `.onChange` so the body's
    /// modifier chain stays small enough for the Swift type-checker. The sidebar
    /// is not force-hidden when the count drops back to one — once shown, the
    /// user controls dismissal.
    func autoShowSidebarIfMultipleDocuments() {
        if workspace.documents.count > 1, sidebarVisibility != .all {
            revealSidebarAnimated()
        }
    }

    /// Reveals the sidebar if it is currently collapsed, so a freshly opened
    /// workspace folder is visible.
    func revealSidebar() {
        if sidebarVisibility == .detailOnly {
            revealSidebarAnimated()
        }
    }

    /// Sets `sidebarVisibility = .all`, animated unless the system's Reduce
    /// Motion accessibility setting is on, in which case the change is
    /// instant.
    private func revealSidebarAnimated() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            sidebarVisibility = .all
            return
        }
        withAnimation(.easeInOut(duration: 0.16)) {
            sidebarVisibility = .all
        }
    }
}
