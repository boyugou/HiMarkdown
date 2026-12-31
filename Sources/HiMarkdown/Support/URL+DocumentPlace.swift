import Foundation

/// One file can be named in several ways: through a link, with other capitals
/// on a volume that ignores them, or with and without `/private`.
extension URL {
    /// Whether both name one file. The file itself can be gone.
    func isSameDocument(as other: URL) -> Bool {
        canonicalDocumentPath.names(sameFileAs: other.canonicalDocumentPath)
    }

    /// The rest of the path below `place`, a file or a folder that gets another
    /// place. Empty when this is `place`, nil when it is somewhere else. Ask
    /// before the change: afterwards no link leads to the old place.
    func path(below place: URL) -> String? {
        let place = place.standardizedFileURL.directoryEntry
        // First as it is spelled: a link inside the folder moves with it.
        for spelling in [standardizedFileURL, canonicalDocumentPath] {
            var ancestor = spelling
            var rest: [String] = []
            while ancestor.pathComponents.count > 1 {
                let name = ancestor.lastPathComponent
                if name.compare(place.lastPathComponent, options: .caseInsensitive) == .orderedSame,
                   ancestor.directoryEntry.names(sameFileAs: place) {
                    return rest.reversed().joined(separator: "/")
                }
                rest.append(name)
                ancestor.deleteLastPathComponent()
            }
        }
        return nil
    }

    /// Where a file is that was at `path` below a place that is this URL now.
    func appendingPath(below path: String) -> URL {
        path.isEmpty ? self : appendingPathComponent(path, isDirectory: false)
    }

    /// With the capitals that the file has on a disk that ignores them.
    var spelledAsOnDisk: URL {
        guard let name = try? resourceValues(forKeys: [.nameKey]).name else { return self }
        return deletingLastPathComponent().appendingPathComponent(name, isDirectory: hasDirectoryPath)
    }

    var isDirectoryOnDisk: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Disks other than the startup disk are mounted in `/Volumes`.
    var isOnDisconnectedDisk: Bool {
        let parts = standardizedFileURL.pathComponents
        return parts.count > 2 && parts[1] == "Volumes"
            && !FileManager.default.fileExists(atPath: "/Volumes/\(parts[2])")
    }

    /// The path with all links resolved but one at its end: a rename or a move
    /// changes the link and not its target.
    private var directoryEntry: URL {
        deletingLastPathComponent().canonicalDocumentPath.appendingPathComponent(lastPathComponent, isDirectory: false)
    }

    fileprivate func names(sameFileAs other: URL) -> Bool {
        guard path != other.path else { return true }
        guard path.compare(other.path, options: .caseInsensitive) == .orderedSame else { return false }
        if let isSame = WorkspaceFileMutation.isSameFileIfPresent(self, other) { return isSame }
        return isOnVolumeIgnoringCase
    }

    var isOnVolumeIgnoringCase: Bool {
        var folder = self
        while true {
            let values = try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            if let distinguishes = values?.volumeSupportsCaseSensitiveNames { return !distinguishes }
            guard folder.pathComponents.count > 1 else { return false }
            folder.deleteLastPathComponent()
        }
    }
}

/// Short-lived while applying one batch of open files. Resolve each spelling
/// once. Only names that differ by case can require a volume or file check.
struct DocumentPathIndex<Value> {
    private var buckets: [String: [(url: URL, value: Value)]] = [:]

    /// Returns the earlier entry, or records this one if the path is free.
    @discardableResult
    mutating func register(_ value: Value, at url: URL) -> Value? {
        let path = url.canonicalDocumentPath
        let key = path.path.folding(options: .caseInsensitive, locale: nil)
        if let prior = buckets[key]?.first(where: { $0.url.names(sameFileAs: path) }) {
            return prior.value
        }
        buckets[key, default: []].append((path, value))
        return nil
    }

    func contains(_ url: URL) -> Bool {
        let path = url.canonicalDocumentPath
        let key = path.path.folding(options: .caseInsensitive, locale: nil)
        return buckets[key]?.contains { $0.url.names(sameFileAs: path) } == true
    }
}
