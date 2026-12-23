import SwiftUI

/// File > Rename, Move To and Duplicate for the document in the active tab.
extension ContentView {
    func applyingDocumentFileCommands(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .renameHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                renameActiveDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .moveHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                moveActiveDocument()
            }
            .onReceive(NotificationCenter.default.publisher(for: .duplicateHiMarkdownDocument)) { _ in
                guard hostingWindow.isCommandTargetWindow else { return }
                duplicateActiveDocument()
            }
    }

    /// The file of the document, unless it is only the place of an unsaved draft.
    private var savedFileURL: URL? { document.isAutosavedUntitled ? nil : document.fileURL }

    private func renameActiveDocument() {
        guard let url = savedFileURL, let name = prompts.newName(url.lastPathComponent) else { return }
        do {
            moveDocument(url, to: try WorkspaceFileMutation.renamedURL(url, to: name), failure: .rename)
        } catch {
            presentFileOperationFailure(.rename, url: url, error: error)
        }
    }

    private func moveActiveDocument() {
        guard let url = savedFileURL,
              let folder = prompts.newFolder(url.deletingLastPathComponent()) else { return }
        let destination = folder.appendingPathComponent(url.lastPathComponent)
        moveDocument(url, to: destination, granting: [folder], failure: .move)
    }

    private func moveDocument(
        _ url: URL, to destination: URL, granting granted: [URL] = [], failure: FileOperationFailure
    ) {
        // The folder that was chosen can be the one the file is in, spelled in another way.
        let folder = destination.deletingLastPathComponent()
        if destination.lastPathComponent == url.lastPathComponent,
           folder.isSameDocument(as: url.deletingLastPathComponent()) { return }
        documentWindows.relocate(url, { relocation in
            try documentAccessService.mover.move(url, to: destination, granting: granted, relocation)
            refreshWorkspaceFolder()
        }, failed: { error in
            guard granted.isEmpty, DocumentFileMover.needsConfirmation(error) else {
                return presentFileOperationFailure(failure, url: url, error: error)
            }
            guard let confirmed = prompts.confirmedPlace(destination) else { return }
            moveDocument(url, to: confirmed, granting: [confirmed], failure: failure)
        })
    }

    /// An unsaved copy in a new tab, like the system's Duplicate: the file
    /// stays as it is, and the copy gets one when it is saved.
    private func duplicateActiveDocument() {
        guard let url = savedFileURL else { return }
        finishEditingActiveTab()
        addDocument(MarkdownDocument(
            displayName: WorkspaceFileMutation.uniqueCopyURL(for: url).lastPathComponent,
            text: document.text, fileURL: nil, savedText: "", loadedFileModificationDate: nil,
            lineEnding: document.lineEnding, textEncoding: document.textEncoding
        ))
    }
}
