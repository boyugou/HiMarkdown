import Foundation
import PlatformKit

/// The file operations of the browser, for the app's own folder ("On My iPhone/iPad ›
/// Hi Markdown") and for folders elsewhere that the person added. Changes are
/// coordinated, so that iCloud Drive, other apps, and open documents follow them.
/// Pure of UIKit so the rules are unit-testable against a temporary directory.
struct MyFilesStore {
    let fileManager: FileManager
    /// Tests have no cloud, and say themselves what is only there.
    let isOnlyInCloud: @Sendable (URL) -> Bool

    init(
        fileManager: FileManager = .default, isOnlyInCloud: @escaping @Sendable (URL) -> Bool = Self.isDataless
    ) {
        self.fileManager = fileManager
        self.isOnlyInCloud = isOnlyInCloud
    }

    /// The app-owned local root the browser opens to.
    static var documentsRoot: URL {
        verificationRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// UI fixtures must neither accumulate demo duplicates nor edit the normal
    /// store. One directory is shared by every scene in this test process.
    private static let verificationRoot: URL? = {
        let env = ProcessInfo.processInfo.environment
        guard env["HIMARKDOWN_ISOLATED_STORE"] != nil || env["HIMARKDOWN_SEED_DEMO"] != nil else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MyFiles-\(UUID().uuidString)",
            isDirectory: true
        )
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch {
            preconditionFailure("Cannot prepare isolated verification store: \(error)")
        }
    }()

    /// Folders and Markdown documents directly inside `directory`, ordered with
    /// folders first and then by `sort`. Other files and hidden entries are
    /// omitted so the browser stays a Markdown surface.
    func items(in directory: URL, sort: MyFilesSort, ascending: Bool) -> [MyFilesItem] {
        (try? contents(of: directory, sort: sort, ascending: ascending)) ?? []
    }

    func contents(of directory: URL, sort: MyFilesSort, ascending: Bool) throws -> [MyFilesItem] {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey
        ]
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        let items = urls.compactMap { entry -> MyFilesItem? in
            let url = Self.documentURL(of: entry)
            if url.lastPathComponent.hasPrefix(".") { return nil }
            let values = try? entry.resourceValues(forKeys: keys)
            let isDirectory = values?.isDirectory ?? false
            if !isDirectory, !MarkdownFileTypes.isDocument(url) { return nil }
            return MyFilesItem(
                url: url,
                isDirectory: isDirectory,
                modifiedDate: values?.contentModificationDate ?? .distantPast,
                size: isDirectory ? directChildCount(of: url) : (values?.fileSize ?? 0),
                isDownloaded: isDirectory || (url == entry && !Self.isDataless(entry)
                    && values?.ubiquitousItemDownloadingStatus != .notDownloaded)
            )
        }
        return sorted(items, by: sort, ascending: ascending)
    }

    /// iCloud Drive can keep `.Note.md.icloud` in the place of a document that is
    /// not on the device. Opening the document under its real name downloads it.
    static func documentURL(of entry: URL) -> URL {
        let name = entry.lastPathComponent
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 else { return entry }
        return entry.deletingLastPathComponent().appendingPathComponent(String(name.dropFirst().dropLast(7)))
    }

    /// Whether the system keeps only the name and size of a file, whose text a
    /// sync service delivers when it is read.
    static func isDataless(_ url: URL) -> Bool {
        var status = stat()
        return lstat(url.path, &status) == 0 && status.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// Orders items folders-first, then by the chosen key. A name sort always
    /// reads ascending within the secondary tiebreak so equal keys stay stable.
    func sorted(_ items: [MyFilesItem], by sort: MyFilesSort, ascending: Bool) -> [MyFilesItem] {
        items.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            switch sort {
            case .name:
                let order = a.displayName.localizedStandardCompare(b.displayName)
                return ascending ? order == .orderedAscending : order == .orderedDescending
            case .modified:
                return ascending ? a.modifiedDate < b.modifiedDate : a.modifiedDate > b.modifiedDate
            case .size:
                return ascending ? a.size < b.size : a.size > b.size
            }
        }
    }

    /// Count of folders + Markdown files directly inside a folder (its subtitle).
    func directChildCount(of directory: URL) -> Int {
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        )) ?? []
        return urls.reduce(0) { count, url in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return count + (isDir || MarkdownFileTypes.isDocument(url) ? 1 : 0)
        }
    }

    @discardableResult
    func createFolder(named name: String, in directory: URL) throws -> URL {
        let safe = MarkdownFileNameSanitizer.component(name)
        let url = uniqueURL(
            forBaseName: safe.isEmpty ? NSLocalizedString("New Folder", comment: "") : safe,
            extension: nil, in: directory
        )
        try coordinate(writing: url) { try fileManager.createDirectory(at: $0, withIntermediateDirectories: false) }
        return url
    }

    /// Creates a new Markdown document seeded with an empty H1 (matching the
    /// browser-created template), returning its URL.
    @discardableResult
    func createDocument(named name: String, in directory: URL, contents: String = newNote) throws -> URL {
        let safe = MarkdownFileNameSanitizer.component(name)
        let base = safe.hasSuffix(".md") ? String(safe.dropLast(3)) : safe
        return try createFile(
            Data(contents.utf8), named: base.isEmpty ? NSLocalizedString("Untitled", comment: "") : base,
            extension: "md", in: directory
        )
    }

    /// Writes a new file under a free name. Another file that gets the same name at the
    /// same moment, from a shortcut or another window, is not replaced.
    @discardableResult
    func createFile(_ contents: Data, named name: String, extension ext: String, in directory: URL) throws -> URL {
        for _ in 0..<100 {
            let url = uniqueURL(forBaseName: name, extension: ext, in: directory)
            do {
                try coordinate(writing: url, options: []) { try contents.write(to: $0, options: .withoutOverwriting) }
                return url
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: directory])
    }

    static let newNote = "# \n"

    /// The file is read again first, because another device may have written to it.
    func discardNoteWithoutText(_ url: URL) {
        Trace.log("coordinate note")
        try? coordinate(writing: url, options: .forDeleting) { file in
            Trace.log("note granted")
            let text = try String(contentsOf: file, encoding: .utf8)
            guard text.allSatisfy({ $0.isWhitespace || $0 == "#" }) else { return }
            try fileManager.removeItem(at: file)
        }
    }

    /// Renames a folder or document. A document keeps its extension when the
    /// person typed a bare name.
    @discardableResult
    func rename(_ item: MyFilesItem, to newName: String) throws -> URL {
        let name = MarkdownFileNameSanitizer.component(newName)
        guard !name.isEmpty else { return item.url }
        let directory = item.url.deletingLastPathComponent()
        let target: URL
        if item.isDirectory {
            target = directory.appendingPathComponent(name, isDirectory: true)
        } else {
            let typed = directory.appendingPathComponent(name)
            target = MarkdownFileTypes.isDocument(typed) ? typed : typed.appendingPathExtension(item.url.pathExtension)
        }
        guard target != item.url else { return item.url }
        try relocateWithLinks([Move(item: item, destination: target)])
        return target
    }

    /// Moves an item to the system's trash, where the Files app lists it under
    /// Recently Deleted, and returns its place there. The system coordinates this call
    /// itself; coordinating it here too would make it wait for itself forever.
    func trash(_ item: MyFilesItem) throws -> URL {
        var place: NSURL?
        try fileManager.trashItem(at: item.url, resultingItemURL: &place)
        return place as URL? ?? item.url
    }

    func deletePermanently(_ item: MyFilesItem) throws {
        try coordinate(writing: item.url, options: .forDeleting) { try fileManager.removeItem(at: $0) }
    }

    /// Moves a file or folder without looking at the links in it. A taken name is refused
    /// before the system tells a document that is open under it to make way.
    func relocate(_ source: URL, to destination: URL) throws {
        let folder = source.deletingLastPathComponent()
        if folder.path == destination.deletingLastPathComponent().path,
           destination.lastPathComponent.caseInsensitiveCompare(source.lastPathComponent) == .orderedSame {
            // Only the capitals change: a volume that ignores them sees both names as the one file
            // and refuses to move it onto itself, so go through a temporary name.
            let temporary = folder.appendingPathComponent(".\(UUID().uuidString).rename")
            return try coordinate(moving: source, to: destination) { source, destination in
                try fileManager.moveItem(at: source, to: temporary)
                do {
                    try fileManager.moveItem(at: temporary, to: destination)
                } catch {
                    try? fileManager.moveItem(at: temporary, to: source)
                    throw error
                }
            }
        }
        guard !isTaken(destination) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: destination.path])
        }
        try coordinate(moving: source, to: destination) { try fileManager.moveItem(at: $0, to: $1) }
    }

    func duplicate(_ item: MyFilesItem) throws -> URL {
        let target = uniqueURL(
            forBaseName: item.isDirectory
                ? item.url.lastPathComponent
                : item.url.deletingPathExtension().lastPathComponent,
            extension: item.isDirectory ? nil : item.url.pathExtension,
            in: item.url.deletingLastPathComponent()
        )
        try copy(item.url, to: target)
        return target
    }

    func copy(_ source: URL, to target: URL) throws {
        var failure: NSError?
        var result = Result<Void, Error>.success(())
        NSFileCoordinator().coordinate(
            readingItemAt: source, options: [], writingItemAt: target, options: .forReplacing, error: &failure
        ) { source, target in
            result = Result { try fileManager.copyItem(at: source, to: target) }
        }
        if let failure { throw failure }
        try result.get()
    }

    func coordinate(
        writing url: URL, options: NSFileCoordinator.WritingOptions = .forReplacing, _ change: (URL) throws -> Void
    ) throws {
        var failure: NSError?
        var result = Result<Void, Error>.success(())
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &failure) { url in
            result = Result { try change(url) }
        }
        if let failure { throw failure }
        try result.get()
    }

    private func coordinate(moving source: URL, to target: URL, _ change: (URL, URL) throws -> Void) throws {
        var failure: NSError?
        var result = Result<Void, Error>.success(())
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(
            writingItemAt: source, options: .forMoving, writingItemAt: target, options: .forReplacing, error: &failure
        ) { source, target in
            result = Result {
                try change(source, target)
                coordinator.item(at: source, didMoveTo: target)
            }
        }
        if let failure { throw failure }
        try result.get()
    }

    /// Brings an external file into `directory` as a `.md` document under a
    /// unique name (the document picker and a drag-and-drop drop both land here).
    /// `move` consumes a temporary copy; `copy` leaves the source in place.
    @discardableResult
    func importFile(at source: URL, into directory: URL, move: Bool) throws -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let target = uniqueURL(forBaseName: base, extension: "md", in: directory)
        if move { try relocate(source, to: target) } else { try copy(source, to: target) }
        return target
    }

    /// Writes dropped or pasted text as a new `.md` document in `directory`.
    @discardableResult
    func importText(_ text: String, suggestedName: String?, into directory: URL) throws -> URL {
        let name = MarkdownFileNameSanitizer.component(suggestedName ?? "")
        return try createFile(
            Data(text.utf8), named: name.isEmpty ? NSLocalizedString("Imported", comment: "") : name,
            extension: "md", in: directory
        )
    }

    private func isTaken(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path) || fileManager.fileExists(
            atPath: url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud").path
        )
    }

    /// A URL in `directory` for `baseName`(.ext), appending " 2", " 3", … until it
    /// does not collide with an existing entry.
    func uniqueURL(
        forBaseName baseName: String, extension ext: String?, in directory: URL,
        isReserved: (URL) -> Bool = { _ in false }
    ) -> URL {
        func make(_ name: String) -> URL {
            let withName = directory.appendingPathComponent(name)
            return ext.map { withName.appendingPathExtension($0) } ?? withName
        }
        var candidate = make(baseName)
        var counter = 2
        while isTaken(candidate) || isReserved(candidate) {
            candidate = make("\(baseName) \(counter)")
            counter += 1
        }
        return candidate
    }
}
