import Foundation

/// File-system mutations invoked from the workspace folder browser: moving an
/// entry to the Trash and renaming. Pure logic over an injectable
/// `FileManager`, unit-tested against a temporary directory. Callers run these
/// while holding the folder's security scope (see
/// `WorkspaceFolderService.withFolderAccess`).
enum WorkspaceFileMutation {
    enum MutationError: Error {
        /// The requested rename target already exists.
        case destinationExists(URL)
        /// The new name was empty or contained a path separator.
        case invalidName(String)
    }

    /// Duplicates `url` next to itself with a non-colliding name in the macOS
    /// style: `spec.md` → `spec copy.md`, then `spec copy 2.md`, … . Works for
    /// both files and directories. Returns the new URL.
    @discardableResult
    static func duplicate(_ url: URL, fileManager: FileManager = .default) throws -> URL {
        let destination = uniqueCopyURL(for: url, fileManager: fileManager)
        try fileManager.copyItem(at: url, to: destination)
        return destination
    }

    /// Computes the `… copy[N]` destination URL for duplicating `url`.
    static func uniqueCopyURL(for url: URL, fileManager: FileManager = .default) -> URL {
        let directory = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = (url.lastPathComponent as NSString).deletingPathExtension
        func candidate(_ suffix: String) -> URL {
            let name = ext.isEmpty ? "\(base)\(suffix)" : "\(base)\(suffix).\(ext)"
            return directory.appendingPathComponent(name)
        }
        let first = candidate(" copy")
        if !fileManager.fileExists(atPath: first.path) { return first }
        var index = 2
        while true {
            let next = candidate(" copy \(index)")
            if !fileManager.fileExists(atPath: next.path) { return next }
            index += 1
        }
    }

    /// Creates a new subdirectory in `directory` with a non-colliding name
    /// (`untitled folder`, then `untitled folder 2`, …) and returns its URL.
    @discardableResult
    static func createFolder(
        in directory: URL,
        baseName: String = "untitled folder",
        fileManager: FileManager = .default
    ) throws -> URL {
        let url = uniqueFolderURL(in: directory, baseName: baseName, fileManager: fileManager)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    /// Computes a non-colliding folder URL in `directory`.
    static func uniqueFolderURL(
        in directory: URL,
        baseName: String = "untitled folder",
        fileManager: FileManager = .default
    ) -> URL {
        let first = directory.appendingPathComponent(baseName)
        if !fileManager.fileExists(atPath: first.path) { return first }
        var index = 2
        while true {
            let candidate = directory.appendingPathComponent("\(baseName) \(index)")
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    /// Moves `url` to the Trash. Returns the resulting trash URL when the
    /// platform reports one.
    @discardableResult
    static func moveToTrash(_ url: URL, fileManager: FileManager = .default) throws -> URL? {
        var resultingURL: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    /// Renames `url`'s last path component to `newName`, preserving its
    /// directory. A `newName` without an extension keeps `url`'s current
    /// extension. Throws `invalidName` for an empty or separator-bearing name
    /// and `destinationExists` when the target is already taken.
    @discardableResult
    static func rename(_ url: URL, to newName: String, fileManager: FileManager = .default) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            throw MutationError.invalidName(newName)
        }
        let directory = url.deletingLastPathComponent()
        let hasExtension = !(trimmed as NSString).pathExtension.isEmpty
        let finalName = hasExtension ? trimmed : "\(trimmed).\(url.pathExtension)"
        let destination = directory.appendingPathComponent(finalName)
        guard destination.standardizedFileURL != url.standardizedFileURL else { return url }
        if fileManager.fileExists(atPath: destination.path) {
            // On a case-insensitive volume the destination of a case-only rename is the file
            // being renamed; the volume will not move a file onto its own name, so go through
            // a temporary one. Anything else already there is a real collision.
            guard isSameFile(url, destination) else {
                throw MutationError.destinationExists(destination)
            }
            let temporary = directory.appendingPathComponent(".\(UUID().uuidString).rename")
            try fileManager.moveItem(at: url, to: temporary)
            do {
                try fileManager.moveItem(at: temporary, to: destination)
            } catch {
                try? fileManager.moveItem(at: temporary, to: url)
                throw error
            }
            return destination
        }
        try fileManager.moveItem(at: url, to: destination)
        return destination
    }

    private static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let firstIdentifier = try? first.resourceValues(forKeys: keys).fileResourceIdentifier,
              let secondIdentifier = try? second.resourceValues(forKeys: keys).fileResourceIdentifier else {
            return false
        }
        return firstIdentifier.isEqual(secondIdentifier)
    }
}
