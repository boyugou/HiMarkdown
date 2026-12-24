import EditorKit
import Foundation
import PlatformKit

/// A note that the app has just made. It goes away again when it is left without a word.
struct NewNote: Equatable, Sendable {
    /// The folders that were made for it, the outer one first.
    var folders: [URL] = []
}

/// The note that a link by name leads to.
struct LinkedNote: Sendable {
    let url: URL
    let heading: String?
    /// Nil for a note that was there before.
    var newNote: NewNote?
}

extension MyFilesStore {
    /// The note that `link` names in a note of the folder `directory`, which is below
    /// `folder`. One that nobody has written yet is made. Nil for a missing picture.
    func note(for link: MarkdownWikilink, from directory: [String], in folder: URL) throws -> LinkedNote? {
        let content = content(of: folder)
        let pages = MarkdownWikilinkPages(content.documents, folders: content.folders)
        func url(_ path: some Sequence<String>) -> URL { path.reduce(folder) { $0.appendingPathComponent($1) } }
        for reading in link.readings {
            guard let page = pages.page(for: reading, from: directory) else { continue }
            return LinkedNote(url: url(page), heading: reading.heading)
        }
        // The part of the folder that could not be read may have the note.
        if let error = content.error { throw error }
        guard let page = pages.newPage(for: link, from: directory) else { return nil }
        let file = url(page), folders = try makeFolders(to: file.deletingLastPathComponent())
        do {
            try coordinate(writing: file, options: []) {
                try Data(Self.newNote.utf8).write(to: $0, options: .withoutOverwriting)
            }
        } catch CocoaError.fileWriteFileExists {
            // Another app or device was faster.
            return LinkedNote(url: file, heading: link.heading)
        }
        return LinkedNote(url: file, heading: link.heading, newNote: NewNote(folders: folders))
    }

    /// Removes a note that was made for writing and left without a word in it, and the
    /// folders that were made for it. Never call this on the main thread: a document that
    /// is being opened in the folder waits for that thread, and this waits for the document.
    func discardIfWithoutText(_ note: NewNote, at url: URL) {
        Trace.log("discard")
        discardNoteWithoutText(url)
        Trace.log("note gone \(!fileManager.fileExists(atPath: url.path))")
        guard !fileManager.fileExists(atPath: url.path) else { return }
        for folder in note.folders.reversed() {
            // Leaves a folder that has something in it.
            Trace.log("folder \(folder.lastPathComponent)")
            do {
                try coordinate(writing: folder, options: .forDeleting) { Trace.log("rmdir \(rmdir($0.path)) \(errno)") }
            } catch { Trace.log("folder failed \(error)") }
        }
    }

    /// The notes that were written last, the newest first.
    func changedLast(among notes: [[String]], in folder: URL, limit: Int = 12) -> [[String]] {
        let dated = notes.compactMap { path -> (path: [String], date: Date)? in
            let url = path.reduce(folder) { $0.appendingPathComponent($1) }
            let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return date.map { (path, $0) }
        }
        return dated.sorted { $0.date > $1.date }.prefix(limit).map(\.path)
    }

    /// Waits for a note that is still in iCloud only.
    func text(of url: URL) -> String? {
        var data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, error: nil) { data = try? Data(contentsOf: $0) }
        return data.flatMap(MarkdownFileEncoding.decode)?.text
    }

    private func makeFolders(to place: URL) throws -> [URL] {
        var missing: [URL] = [], folder = place
        while !fileManager.fileExists(atPath: folder.path) {
            missing.insert(folder, at: 0)
            folder.deleteLastPathComponent()
        }
        if let first = missing.first {
            try coordinate(writing: first, options: []) { _ in
                try fileManager.createDirectory(at: place, withIntermediateDirectories: true)
            }
        }
        return missing
    }

    /// The names on the way from the folder to each document and to each folder in it.
    /// With an error, a part of the folder could not be read and is missing.
    func content(of folder: URL) -> (documents: [[String]], folders: [[String]], error: (any Error)?) {
        var documents: [[String]] = [], folders: [[String]] = [], path: [String] = [], failure: (any Error)?
        guard let entries = fileManager.enumerator(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsPackageDescendants,
            errorHandler: { failure = failure ?? $1; return true }
        ) else { return ([], [], CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: folder])) }
        for case let entry as URL in entries {
            let document = Self.documentURL(of: entry), name = document.lastPathComponent
            let isFolder = (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            path.removeLast(max(0, path.count - entries.level + 1))
            path.append(name)
            if name.hasPrefix(".") {
                // Behind a file, this would skip the folder that comes next.
                if isFolder { entries.skipDescendants() }
            } else if isFolder {
                folders.append(path)
            } else if MarkdownFileTypes.isDocument(document) {
                documents.append(path)
            }
        }
        return (documents, folders, failure)
    }
}
