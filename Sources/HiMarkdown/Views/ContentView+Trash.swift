import Foundation
import PlatformKit

/// The sidebar moves files and folders to the Trash without a question, because Undo brings
/// them back. An open tab keeps its text all the time, and is not saved while its file is gone.
extension ContentView {
    func moveWorkspaceFileToTrash(_ url: URL) {
        moveToTrash(.init([FileMove(from: url, to: url)], kind: .trash))
    }

    func moveToTrash(_ change: SidebarUndo.Change, for command: SidebarUndo.Command = .change) {
        guard let folder = workspaceFolder else { return }
        let url = change.moves[0].from, folderUndo = documentWindow.folderUndo
        documentWindows.changeFiles(at: [url], {
            try workspaceFolderService.withFolderAccess(folder) {
                // The list still showed it. This happens when the keys are pressed twice.
                guard !url.isMissingItem else { return folderUndo.giveUp(change) }
                let places = places(of: [url], in: folder)
                let trashed = try documentWindows.moveToTrash(url)
                // This can have waited for a document to be written, and the window shows another folder.
                let isSameFolder = workspaceFolder?.url == folder.url
                if isSameFolder { linksCannotFollow(to: places, in: folder) }
                guard let trashed, isSameFolder else {
                    folderUndo.giveUp(change)
                    documentWindows.forgetMoves(at: url)
                    return
                }
                folderUndo.make(change, for: command) { made in
                    // It can have another name there.
                    made.files = [.init(move: FileMove(from: url, to: trashed))]
                    documentWindows.forgetMoves(at: url)
                }
            }
            showFileChanges()
        }, failed: { error in
            folderUndo.giveUp(change)
            guard (error as? CocoaError)?.code == .featureUnsupported else {
                return presentFileOperationFailure(.moveToTrash, url: url, error: error)
            }
            if prompts.deletesForGood(url) { deleteForGood(url) }
        })
    }

    /// Takes back that something went to the Trash.
    func putBack(_ change: SidebarUndo.Change) {
        guard let folder = workspaceFolder else { return }
        let url = change.moves[0].to, folderUndo = documentWindow.folderUndo
        documentWindows.changeFiles(at: [url], {
            try workspaceFolderService.withFolderAccess(folder) {
                try WorkspaceFileMutation.move(change.moves)
                guard workspaceFolder?.url == folder.url else { return documentWindows.forgetMoves(at: url) }
                folderUndo.make(change, for: .undo) { _ in documentWindows.forgetMoves(at: url) }
            }
            showFileChanges()
        }, failed: { error in
            folderUndo.putOff(change)
            let failure = error as? WorkspaceFileMutation.Failure
            presentFileOperationFailure(.putBack, url: url, error: failure?.error ?? error)
        })
    }

    private func showFileChanges() {
        refreshWorkspaceFolder()
        documentWindows.lookForFileChanges()
        // It can be one of the recent folders, or have one inside.
        NotificationCenter.default.post(name: RecentFoldersStore.didChangeNotification, object: nil)
    }

    private func deleteForGood(_ url: URL) {
        guard let folder = workspaceFolder else { return }
        documentWindows.changeFiles(at: [url], {
            try workspaceFolderService.withFolderAccess(folder) {
                let places = places(of: [url], in: folder)
                try FileManager.default.removeItem(at: url)
                if workspaceFolder?.url == folder.url { linksCannotFollow(to: places, in: folder) }
            }
            documentWindows.forgetMoves(at: url)
            showFileChanges()
        }, failed: { presentFileOperationFailure(.delete, url: url, error: $0) })
    }
}
