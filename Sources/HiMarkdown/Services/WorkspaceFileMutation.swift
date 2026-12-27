import Foundation
import PlatformKit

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
    static func duplicate(
        _ url: URL, fileManager: FileManager = .default, isTaken: (URL) -> Bool = { _ in false }
    ) throws -> URL {
        let destination = uniqueCopyURL(for: url, fileManager: fileManager, isTaken: isTaken)
        try fileManager.copyItem(at: url, to: destination)
        return destination
    }

    /// Computes the `… copy[N]` destination URL for duplicating `url`.
    static func uniqueCopyURL(
        for url: URL, fileManager: FileManager = .default, isTaken: (URL) -> Bool = { _ in false }
    ) -> URL {
        let directory = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = (url.lastPathComponent as NSString).deletingPathExtension
        func candidate(_ suffix: String) -> URL {
            let name = ext.isEmpty ? "\(base)\(suffix)" : "\(base)\(suffix).\(ext)"
            return directory.appendingPathComponent(name)
        }
        let first = candidate(" copy")
        if !fileManager.fileExists(atPath: first.path), !isTaken(first) { return first }
        var index = 2
        while true {
            let next = candidate(" copy \(index)")
            if !fileManager.fileExists(atPath: next.path), !isTaken(next) { return next }
            index += 1
        }
    }

    /// Creates a new subdirectory in `directory` with a non-colliding name
    /// (`untitled folder`, then `untitled folder 2`, …) and returns its URL.
    @discardableResult
    static func createFolder(
        in directory: URL,
        baseName: String = "untitled folder",
        fileManager: FileManager = .default,
        isTaken: (URL) -> Bool = { _ in false }
    ) throws -> URL {
        let url = uniqueFolderURL(in: directory, baseName: baseName, fileManager: fileManager, isTaken: isTaken)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    /// Computes a non-colliding folder URL in `directory`.
    static func uniqueFolderURL(
        in directory: URL,
        baseName: String = "untitled folder",
        fileManager: FileManager = .default,
        isTaken: (URL) -> Bool = { _ in false }
    ) -> URL {
        let first = directory.appendingPathComponent(baseName)
        if !fileManager.fileExists(atPath: first.path), !isTaken(first) { return first }
        var index = 2
        while true {
            let candidate = directory.appendingPathComponent("\(baseName) \(index)")
            if !fileManager.fileExists(atPath: candidate.path), !isTaken(candidate) { return candidate }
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

    /// Returns a file or folder from the Trash as it was. A link that leads nowhere has done
    /// so before.
    static func putBack(_ trashed: URL, to place: URL) throws {
        guard place.isMissingItem else { throw MutationError.destinationExists(place) }
        try FileManager.default.moveItem(at: trashed, to: place)
    }

    /// Renames `url`'s last path component to `newName`, preserving its
    /// directory. Throws `invalidName` for an empty or separator-bearing name
    /// and `destinationExists` when the target is already taken: by a file, or
    /// by what `isTaken` knows about.
    @discardableResult
    static func rename(
        _ url: URL, to newName: String, fileManager: FileManager = .default, isTaken: (URL) -> Bool = { _ in false }
    ) throws -> URL {
        let destination = try renamedURL(url, to: newName)
        guard destination.standardizedFileURL != url.standardizedFileURL else { return url }
        guard !isTaken(destination) else { throw MutationError.destinationExists(destination) }
        try move(url, to: destination, fileManager: fileManager)
        return destination
    }

    /// Where `url` is once it has the name `newName`.
    static func renamedURL(_ url: URL, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            throw MutationError.invalidName(newName)
        }
        return url.deletingLastPathComponent().appendingPathComponent(fileName(trimmed, for: url))
    }

    /// Nothing is ever replaced: another file at `destination` is an error.
    static func move(_ url: URL, to destination: URL, fileManager: FileManager = .default) throws {
        guard fileManager.fileExists(atPath: destination.path) else {
            try fileManager.moveItem(at: url, to: destination)
            if !fileManager.fileExists(atPath: destination.path) {
                // It is a link whose path begins at its own folder, and leads nowhere from here.
                try fileManager.moveItem(at: destination, to: url)
                throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: destination.path])
            }
            return
        }
        // On a case-insensitive volume the destination of a case-only rename is the file
        // being renamed. Anything else already there is a real collision.
        guard isSameFile(url, destination) else { throw MutationError.destinationExists(destination) }
        // The volume gives a file other capitals at once. `moveItem` refuses that, and a
        // temporary name needs more permission than the sandbox gives for one opened file.
        if isOtherSpelling(url, destination), Darwin.rename(url.path, destination.path) == 0 { return }
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).rename")
        try fileManager.moveItem(at: url, to: temporary)
        do {
            try fileManager.moveItem(at: temporary, to: destination)
        } catch {
            try? fileManager.moveItem(at: temporary, to: url)
            throw error
        }
    }

    /// One of several files that could not be moved.
    struct Failure: Error {
        let file: URL
        let error: Error
    }

    /// Moves all of them or none.
    static func move(_ moves: [FileMove]) throws {
        for (index, move) in moves.enumerated() {
            do {
                try Self.move(move.from, to: move.to)
            } catch {
                for made in moves[..<index].reversed() { try? Self.move(made.to, to: made.from) }
                throw Failure(file: move.from, error: error)
            }
        }
    }

    /// The name of a folder is used as it is. A document stays one: "Plan 2.1" is
    /// a name without an extension, and the folder list would no longer show it.
    private static func fileName(_ name: String, for url: URL) -> String {
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        guard !isFolder, !url.pathExtension.isEmpty else { return name }
        let new = (name as NSString).pathExtension
        let isComplete = MarkdownFileTypes.isDocument(url)
            ? MarkdownFileTypes.extensions.contains(new.lowercased())
            : !new.isEmpty
        return isComplete ? name : "\(name).\(url.pathExtension)"
    }

    /// One entry of a folder, not two links to one file: a rename leaves those as they are.
    private static func isOtherSpelling(_ url: URL, _ other: URL) -> Bool {
        url.isOnVolumeIgnoringCase
            && url.lastPathComponent.compare(other.lastPathComponent, options: .caseInsensitive) == .orderedSame
            && isSameFile(url.deletingLastPathComponent(), other.deletingLastPathComponent())
    }

    static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        isSameFileIfPresent(first, second) ?? false
    }

    /// Nil when one of them does not exist.
    static func isSameFileIfPresent(_ first: URL, _ second: URL) -> Bool? {
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let firstIdentifier = try? first.resourceValues(forKeys: keys).fileResourceIdentifier,
              let secondIdentifier = try? second.resourceValues(forKeys: keys).fileResourceIdentifier else {
            return nil
        }
        return firstIdentifier.isEqual(secondIdentifier)
    }
}
