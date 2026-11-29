import Foundation

/// FileManager-backed operations for the My Files browser over the app's local
/// store ("On My iPhone/iPad › Hi Markdown" = the app's `Documents` directory).
/// Pure of UIKit so the listing, sorting, and create/rename/delete rules are
/// unit-testable against a temporary directory.
struct MyFilesStore {
    let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MyFiles-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch {
            preconditionFailure("Cannot prepare isolated verification store: \(error)")
        }
    }()

    /// Folders and `.md` documents directly inside `directory`, ordered with
    /// folders first and then by `sort`. Non-Markdown files and hidden entries
    /// are omitted so the browser stays a Markdown surface.
    func items(in directory: URL, sort: MyFilesSort, ascending: Bool) -> [MyFilesItem] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )) ?? []
        let items = urls.compactMap { url -> MyFilesItem? in
            let values = try? url.resourceValues(forKeys: keys)
            let isDirectory = values?.isDirectory ?? false
            if !isDirectory, url.pathExtension.lowercased() != "md" { return nil }
            let size = isDirectory ? directChildCount(of: url) : (values?.fileSize ?? 0)
            return MyFilesItem(
                url: url,
                isDirectory: isDirectory,
                modifiedDate: values?.contentModificationDate ?? .distantPast,
                size: size
            )
        }
        return sorted(items, by: sort, ascending: ascending)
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
            return count + ((isDir || url.pathExtension.lowercased() == "md") ? 1 : 0)
        }
    }

    @discardableResult
    func createFolder(named name: String, in directory: URL) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = trimmed.isEmpty ? NSLocalizedString("New Folder", comment: "") : trimmed
        let url = uniqueURL(forBaseName: safe, extension: nil, in: directory)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    /// Creates a new Markdown document seeded with an empty H1 (matching the
    /// browser-created template), returning its URL.
    @discardableResult
    func createDocument(named name: String, in directory: URL, contents: String = "# \n") throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.hasSuffix(".md") ? String(trimmed.dropLast(3)) : trimmed
        let safe = base.isEmpty ? NSLocalizedString("Untitled", comment: "") : base
        let url = uniqueURL(forBaseName: safe, extension: "md", in: directory)
        try Data(contents.utf8).write(to: url, options: .atomic)
        return url
    }

    /// Renames a folder or document. A document keeps its `.md` extension even if
    /// the user typed a bare name; the source filename always stays `.md`.
    @discardableResult
    func rename(_ item: MyFilesItem, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return item.url }
        let directory = item.url.deletingLastPathComponent()
        let target: URL
        if item.isDirectory {
            target = directory.appendingPathComponent(trimmed, isDirectory: true)
        } else {
            let base = trimmed.hasSuffix(".md") ? String(trimmed.dropLast(3)) : trimmed
            target = directory.appendingPathComponent(base).appendingPathExtension("md")
        }
        guard target != item.url else { return item.url }
        if target.lastPathComponent.caseInsensitiveCompare(item.url.lastPathComponent) == .orderedSame {
            // A case-only rename: a case-insensitive volume sees both names as the one file and
            // refuses to move it onto itself, so go through a temporary name.
            let temporary = directory.appendingPathComponent(".\(UUID().uuidString).rename")
            try fileManager.moveItem(at: item.url, to: temporary)
            do {
                try fileManager.moveItem(at: temporary, to: target)
            } catch {
                try? fileManager.moveItem(at: temporary, to: item.url)
                throw error
            }
            return target
        }
        try fileManager.moveItem(at: item.url, to: target)
        return target
    }

    func delete(_ item: MyFilesItem) throws {
        try fileManager.removeItem(at: item.url)
    }

    /// Staging area for just-deleted items, so a delete can be undone before it
    /// is purged. In the temporary directory; the OS reclaims any leak.
    private var trashStagingDirectory: URL {
        fileManager.temporaryDirectory.appendingPathComponent("HiMarkdownTrash", isDirectory: true)
    }

    /// Moves an item out of the store into the staging area and returns its
    /// staged URL, so the delete is reversible until it is purged. Lets a
    /// mistaken delete be undone rather than losing the document outright.
    func stageForDeletion(_ item: MyFilesItem) throws -> URL {
        try fileManager.createDirectory(at: trashStagingDirectory, withIntermediateDirectories: true)
        let staged = uniqueURL(
            forBaseName: item.url.deletingPathExtension().lastPathComponent,
            extension: item.url.pathExtension.isEmpty ? nil : item.url.pathExtension,
            in: trashStagingDirectory
        )
        try fileManager.moveItem(at: item.url, to: staged)
        return staged
    }

    /// Restores a staged item to its original location (Undo).
    func restoreFromStaging(_ stagedURL: URL, to originalURL: URL) throws {
        try fileManager.moveItem(at: stagedURL, to: originalURL)
    }

    /// Permanently removes a staged item once its undo window has passed.
    func purgeStaged(_ stagedURL: URL) {
        try? fileManager.removeItem(at: stagedURL)
    }

    /// Moves an item into `destination` (a folder), keeping its filename, with a
    /// numeric suffix if a same-named item already lives there.
    @discardableResult
    func move(_ item: MyFilesItem, into destination: URL) throws -> URL {
        let ext = item.isDirectory ? nil : item.url.pathExtension
        let base = item.isDirectory ? item.url.lastPathComponent : item.url.deletingPathExtension().lastPathComponent
        let target = uniqueURL(forBaseName: base, extension: ext, in: destination)
        try fileManager.moveItem(at: item.url, to: target)
        return target
    }

    /// Brings an external file into `directory` as a `.md` document under a
    /// unique name (the document picker and a drag-and-drop drop both land here).
    /// `move` consumes a temporary copy; `copy` leaves the source in place.
    @discardableResult
    func importFile(at source: URL, into directory: URL, move: Bool) throws -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let target = uniqueURL(forBaseName: base, extension: "md", in: directory)
        if move {
            try fileManager.moveItem(at: source, to: target)
        } else {
            try fileManager.copyItem(at: source, to: target)
        }
        return target
    }

    /// Writes dropped or pasted text as a new `.md` document in `directory`.
    @discardableResult
    func importText(_ text: String, suggestedName: String?, into directory: URL) throws -> URL {
        let trimmed = (suggestedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? NSLocalizedString("Imported", comment: "") : trimmed
        let target = uniqueURL(forBaseName: base, extension: "md", in: directory)
        try Data(text.utf8).write(to: target, options: .atomic)
        return target
    }

    /// A URL in `directory` for `baseName`(.ext), appending " 2", " 3", … until it
    /// does not collide with an existing entry.
    func uniqueURL(forBaseName baseName: String, extension ext: String?, in directory: URL) -> URL {
        func make(_ name: String) -> URL {
            let withName = directory.appendingPathComponent(name)
            return ext.map { withName.appendingPathExtension($0) } ?? withName
        }
        var candidate = make(baseName)
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = make("\(baseName) \(counter)")
            counter += 1
        }
        return candidate
    }
}
