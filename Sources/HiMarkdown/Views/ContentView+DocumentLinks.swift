import AppKit
import EditorKit
import SwiftUI

extension ContentView {
    /// Routes local Markdown links through the workspace's document opener.
    /// Reusing an open tab preserves its unsaved text and needs no disk read.
    func followLocalDocumentLink(_ url: URL, fragment: String?) -> Bool {
        openWorkspaceDocument(url, destination: fragment.map(WorkspaceDestination.heading), opensHere: false)
    }

    func openWorkspaceDocument(_ url: URL, destination: WorkspaceDestination?, opensHere: Bool) -> Bool {
        guard !url.hasDirectoryPath, WorkspaceFolderTree.isMarkdown(url) else { return false }
        let url = url.standardizedFileURL
        let tab = workspace.documents.first { $0.fileURL?.isSameDocument(as: url) == true }
        if tab == nil, let owner = ownerInOtherWindow(of: url) {
            documentWindows.show(owner.session, in: owner.window, destination: destination)
            return true
        }
        let folder = workspaceFolder.flatMap { url.path(below: $0.url) == nil ? nil : $0 }
        // Keep the system's ordinary file-opener flow for an unqualified
        // link outside the workspace. A heading link needs a Markdown editor.
        guard tab != nil || folder != nil || destination != nil || opensHere else { return false }

        workspaceReveal?.cancel()
        let sessionID: UUID?
        if let tab {
            activateDocument(id: tab.sessionID)
            sessionID = tab.sessionID
        } else if let folder {
            sessionID = workspaceFolderService.withFolderAccess(folder) {
                openDocument(at: url)
            }
        } else {
            sessionID = openDocument(at: url)
        }

        workspaceReveal = sessionID.flatMap { sessionID in
            destination.map { WorkspaceRevealRequest(sessionID: sessionID, destination: $0) }
        }
        return true
    }

    /// Opens the page that `[[Page]]` names: beside the document, or anywhere in the
    /// open folder. A page that nobody has written yet is made there.
    func followWikilink(_ link: MarkdownWikilink) {
        let document = EditorDocumentLocationPolicy.documentURL(for: workspace.activeDocument)
        // A new document that has no file yet is at the top of the folder.
        let folder = workspaceFolder.flatMap { folder in
            (document.map { $0.path(below: folder.url) } ?? "").map { (folder, $0.split(separator: "/")) }
        }
        let directory = folder?.1.dropLast().map(String.init) ?? []
        func url(_ path: [String]) -> URL {
            path.reduce(folder?.0.url ?? .homeDirectory) { $0.appendingPathComponent($1) }
        }
        let pages = MarkdownWikilinkPages(folder.map { WorkspaceFolderTree.documentPaths($0.0.nodes) } ?? [])

        for reading in link.readings {
            if let document, let page = reading.documents(beside: document).first(where: isPage) {
                return openPage(page.spelledAsOnDisk, heading: reading.heading)
            }
            if let page = pages.page(for: reading, from: directory).map(url), isPage(page) {
                return openPage(page, heading: reading.heading)
            }
        }
        if let file = document.flatMap(link.file(beside:)), isPage(file) { return openOtherFile(file) }
        // The document can be in a folder that is in the Trash. Nothing may take its place.
        guard let folder = folder?.0, url(directory).isDirectoryOnDisk,
              let page = pages.newPage(for: link, from: directory, hasFolder: {
                  url($0).isDirectoryOnDisk
              }).map(url) else { return reportMissing(link) }
        do {
            try workspaceFolderService.withFolderAccess(folder) {
                // The list of the sidebar can be older than the disk.
                guard !isPage(page) else { return }
                try FileManager.default.createDirectory(
                    at: page.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try Data().write(to: page, options: .withoutOverwriting)
            }
            refreshWorkspaceFolder()
            openPage(page, heading: link.heading)
        } catch {
            presentFileOperationFailure(.createFile, url: page.deletingLastPathComponent(), error: error)
        }
    }

    /// The tab can have the only copy of a text. A new file would take its place.
    private func isPage(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path) && !url.isDirectoryOnDisk
            || documentWindows.owner(of: url) != nil
    }

    private func openPage(_ url: URL, heading: String?) {
        if !openWorkspaceDocument(url, destination: heading.map(WorkspaceDestination.heading), opensHere: true) {
            openOtherFile(url)
        }
    }

    /// A `#hashtag` finds the other documents that have it.
    func searchFolder(for tag: String) {
        guard workspaceFolder != nil else { return }
        findInFolderInitialQuery = tag
        findInFolderPresented = true
    }

    private func reportMissing(_ link: MarkdownWikilink) {
        let name = link.path.last ?? ""
        if link.namesAttachment || workspaceFolder != nil {
            prompts.report(CocoaError(.fileNoSuchFile), String(format: L("“%@” could not be found."), name))
        } else {
            prompts.report(NoFolderForPages(), String(format: L("There is no page “%@” yet."), name))
        }
    }

    private func openOtherFile(_ url: URL) {
        if MarkdownLinkActivationResolver.launchesCode(url) {
            revealInFinder(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct NoFolderForPages: LocalizedError {
    var errorDescription: String? { L("Open the folder of this document. Then the link makes a new page there.") }
}
