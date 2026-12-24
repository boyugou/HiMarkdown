import EditorKit
import UIKit

/// `[[Page]]` names a note anywhere in My Files, or in the outside folder that has this
/// document. A note that nobody has written yet is made, and goes away again when it is
/// left without a word.
extension EditorViewController {
    func followWikilink(_ link: MarkdownWikilink) {
        guard !lacksFolder else {
            offerFolder(NSLocalizedString("Linked notes need access to this document's folder.", comment: "")) {
                [weak self] in self?.followWikilink(link)
            }
            return
        }
        guard let split = splitViewController as? WorkspaceSplitViewController else { return }
        let request = split.beginOpening(), earlier = linkSearch
        linkSearch = Task {
            // It may have made the same note, which is removed again.
            await earlier?.value
            // What the person has opened in the meantime wins.
            guard split.isLatestOpening(request) else { return }
            do {
                let note = try await note(for: link)
                guard split.isLatestOpening(request) else {
                    if let note, let new = note.newNote {
                        await Task.detached { MyFilesStore().discardIfWithoutText(new, at: note.url) }.value
                    }
                    return
                }
                guard let note else { return presentMissingPage(link) }
                split.openDocument(
                    note.url, revealing: note.heading.map(DocumentReveal.heading), newNote: note.newNote
                )
            } catch {
                if split.isLatestOpening(request) { presentMissingPage(link, error: error) }
            }
        }
    }

    private func note(for link: MarkdownWikilink) async throws -> LinkedNote? {
        let folder = try await folderOfNotes(), file = document.fileURL
        guard let place = file.path(inside: folder) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSURLErrorKey: folder])
        }
        let directory = Array(place.dropLast())
        return try await Task.detached(priority: .userInitiated) {
            try MyFilesStore().note(for: link, from: directory, in: folder)
        }.value
    }

    private func folderOfNotes() async throws -> URL {
        let folder = document.fileURL.deletingLastPathComponent()
        guard folder.path(inside: MyFilesStore.documentsRoot) == nil,
              let location = locations.location(containing: folder) else { return MyFilesStore.documentsRoot }
        // After a launch, the folder cannot be read before it is asked for.
        return try await locations.url(of: location)
    }

    private func presentMissingPage(_ link: MarkdownWikilink, error: (any Error)? = nil) {
        let format = error == nil
            ? NSLocalizedString("There is no page \u{201C}%@\u{201D}", comment: "A linked note")
            : NSLocalizedString("Couldn't open \u{201C}%@\u{201D}", comment: "A linked note")
        let alert = UIAlertController(
            title: String(format: format, link.path.last ?? ""), message: error?.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}
