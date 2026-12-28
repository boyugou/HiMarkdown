import EditorKit
import UIKit

/// What `[[` offers: the notes of My Files, or of the outside folder that has this document.
extension EditorViewController {
    func offerWikilinkNames() {
        let completion = controller.wikilinkNames.completion
        completion.loadNames = { [weak self] in await self?.wikilinkNames() }
        completion.loadText = { [weak self] in await self?.textOfNote($0) }
        controller.onNeedsFolderForNames = { [weak self] in
            guard let self, lacksFolder else { return false }
            offerFolder(NSLocalizedString("Linked notes need access to this document's folder.", comment: "")) {
                [weak self] in self?.controller.perform(.noteLink)
            }
            return true
        }
    }

    private func wikilinkNames() async -> MarkdownWikilinkCompletion.Names? {
        guard !lacksFolder, let folder = try? await folderOfNotes(),
              let document = document.fileURL.path(inside: folder) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let store = MyFilesStore(), notes = store.content(of: folder).documents
            return MarkdownWikilinkCompletion.Names(
                search: MarkdownWikilinkSearch(notes), directory: Array(document.dropLast()),
                document: document, recent: store.changedLast(among: notes, in: folder)
            )
        }.value
    }

    /// The headings of the note that is written come from the editor.
    private func textOfNote(_ path: [String]) async -> String? {
        guard let folder = try? await folderOfNotes() else { return nil }
        if document.fileURL.path(inside: folder) == path { return controller.source }
        let url = path.reduce(folder) { $0.appendingPathComponent($1) }
        return await Task.detached(priority: .userInitiated) { MyFilesStore().text(of: url) }.value
    }
}
