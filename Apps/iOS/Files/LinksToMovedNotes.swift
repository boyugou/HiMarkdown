import EditorKit
import Foundation
import MarkdownCore
import PlatformKit

/// The notes of a folder that link to something that has moved in it.
struct LinksToMovedNotes: Sendable {
    /// Their paths from the folder.
    let notes: [[String]]
    private let folder: URL
    private let links: MarkdownMovedLinks

    /// Reads all notes of the folder, so never call this on the main thread. What is only in
    /// the cloud is left out, because reading would get it from there, and so is a link to a file
    /// elsewhere. `unsaved` has the texts of notes that are open.
    init(_ moves: MarkdownFolderMoves, in folder: URL, unsaved: [[String]: [String]] = [:]) {
        let documents = MyFilesStore().content(of: folder).documents
        let values = try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        links = MarkdownMovedLinks(
            moves, in: folder, documents: documents,
            ignoresCase: values?.volumeSupportsCaseSensitiveNames == false
        )
        self.folder = folder
        notes = links.changedDocuments(among: documents) { path in
            let file = Self.place(of: path, in: folder)
            let isLink = try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink
            let isReadable = isLink == false && !MyFilesStore.isDataless(file)
            let text = (isReadable ? try? Data(regularFileAt: file) : nil).flatMap(MarkdownFileEncoding.decode)?.text
            return (text.map { [$0] } ?? []) + unsaved[path, default: []]
        }
    }

    /// Changes the links, and returns the notes in which that was not possible. Each file is
    /// read again, so what somebody has written since then stays. A note that is open here
    /// saves its text before, and takes the change in afterwards.
    func update() -> [URL] {
        notes.compactMap { path in
            let file = Self.place(of: path, in: folder)
            do {
                try MyFilesStore().coordinate(writing: file, options: .forMerging) { try change($0, at: path) }
                return nil
            } catch {
                return file
            }
        }
    }

    private func change(_ file: URL, at path: [String]) throws {
        guard let decoded = MarkdownFileEncoding.decode(try Data(regularFileAt: file)) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        guard let text = links.text(decoded.text, ofDocumentAt: path) else { return }
        guard let body = text.data(using: decoded.encoding.encoding) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try (Data(decoded.encoding.bom) + body).replaceContents(ofFileAt: file)
    }

    private static func place(of path: [String], in folder: URL) -> URL {
        path.reduce(folder) { $0.appendingPathComponent($1) }
    }
}
